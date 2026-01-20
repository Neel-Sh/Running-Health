import Foundation
import CoreData
import Combine
import SwiftUI

// MARK: - Run Goal Coaching Service
/// Professional-grade coaching engine for running goals
/// Analyzes runs, classifies workouts, and provides actionable feedback
/// Now powered by PhysiologicalCoachingEngine for HR-first analysis
@MainActor
class RunGoalCoachingService: ObservableObject {
    static let shared = RunGoalCoachingService()
    
    // MARK: - Dependencies
    private var viewContext: NSManagedObjectContext?
    private var advancedRunningService: AdvancedRunningService?
    private var userProfile: UserProfileManager { UserProfileManager.shared }
    
    /// The new HR-first physiological coaching engine
    private var physiologicalEngine: PhysiologicalCoachingEngine { PhysiologicalCoachingEngine.shared }
    
    /// Stable local calendar for all plan date math/formatting (prevents Sunday/Monday + timezone issues).
    private var localCalendar: Calendar {
        var cal = Calendar.current
        cal.locale = .current
        cal.timeZone = .current
        return cal
    }
    
    // MARK: - Published Properties
    @Published var activeGoal: RunningTimeGoal?
    @Published var allGoals: [RunningTimeGoal] = []
    @Published var latestFeedback: PostRunFeedback?
    @Published var nextRunRecommendation: NextRunRecommendation?
    @Published var weeklyTrainingSummary: WeeklyTrainingSummary?
    @Published var recentFeedback: [PostRunFeedback] = []
    @Published var trainingPlanWeek: [PlannedWorkout] = []
    @Published var overtrainingRisk: Double = 0.0 // 0-100
    @Published var isLoading = false
    @Published var fullTrainingPlan: TrainingCalendarPlan?
    @Published var calendarMonths: [CalendarMonth] = []
    
    // MARK: - Physiological Coaching State
    @Published var latestPhysiologicalAnalysis: PhysiologicalRunAnalysis?
    @Published var aerobicBaseStatus: AerobicBaseStatus = .unknown
    @Published var progressionReadiness: ProgressionGateEvaluation?
    @Published var trainingLoadAssessment: TrainingLoadAssessment?
    
    // MARK: - Data-Driven Coaching Output
    @Published var coachingOutput: CoachingOutput?
    
    // MARK: - Weekly Coaching Plan (for Your Progress Card)
    @Published var weeklyCoachingPlan: WeeklyCoachingPlan?
    
    // MARK: - UserDefaults Keys
    private let defaults = UserDefaults.standard
    private enum Keys {
        static let activeGoalId = "coaching_activeGoalId"
        static let allGoals = "coaching_allGoals"
        static let feedbackHistory = "coaching_feedbackHistory"
    }
    
    private init() {
        loadSavedData()
    }
    
    func configure(with context: NSManagedObjectContext, advancedService: AdvancedRunningService) {
        self.viewContext = context
        self.advancedRunningService = advancedService
        
        Task {
            await refreshCoachingData()
        }
    }
    
    // MARK: - Main Refresh
    func refreshCoachingData() async {
        isLoading = true
        defer { isLoading = false }
        
        // PHASE 1: Update training plans with latest run data first
        // This ensures completion status is accurate before we determine "next run"
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.updateGoalProgress() }
            group.addTask { await self.calculateWeeklySummary() }
            group.addTask { await self.buildWeeklyPlan() }
            group.addTask { await self.generateFullTrainingPlan() }
        }
        
        // PHASE 2: Now generate recommendations based on updated plan data
        // This must run AFTER training plans are updated so completion status is correct
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.generateNextRunRecommendation() }
            group.addTask { await self.assessOvertrainingRisk() }
            group.addTask { await self.generateWeeklyCoachingPlan() }
        }
    }
    
    // MARK: - Weekly Coaching Plan Generation
    /// Generates the weekly coaching plan for the "Your Progress" card
    private func generateWeeklyCoachingPlan() async {
        guard let service = advancedRunningService else { return }
        
        let runs = service.recentRuns
        let goalStartDate = activeGoal?.createdDate
        let totalWeeks = fullTrainingPlan?.totalWeeks ?? 8
        
        let plan = physiologicalEngine.generateWeeklyCoachingPlan(
            userHistory: runs,
            goalStartDate: goalStartDate,
            totalWeeks: totalWeeks
        )
        
        await MainActor.run {
            self.weeklyCoachingPlan = plan
        }
    }
    
    // MARK: - Goal Management
    
    func setActiveGoal(_ goal: RunningTimeGoal) {
        var updatedGoal = goal
        updatedGoal.isActive = true
        
        // Deactivate all other goals (single active goal across the app).
        allGoals = allGoals.map { g in
            var updated = g
            updated.isActive = (g.id == goal.id)
            return updated
        }
        
        // Add or update
        if let index = allGoals.firstIndex(where: { $0.id == goal.id }) {
            allGoals[index] = updatedGoal
        } else {
            allGoals.append(updatedGoal)
        }
        
        activeGoal = updatedGoal
        defaults.set(updatedGoal.id.uuidString, forKey: Keys.activeGoalId)
        saveGoals()
        
        Task {
            await refreshCoachingData()
        }
    }
    
    func removeGoal(_ goal: RunningTimeGoal) {
        allGoals.removeAll { $0.id == goal.id }
        if activeGoal?.id == goal.id {
            activeGoal = allGoals.first(where: { $0.isActive }) ?? allGoals.sorted(by: { $0.createdDate > $1.createdDate }).first
            defaults.set(activeGoal?.id.uuidString, forKey: Keys.activeGoalId)
        }
        saveGoals()
    }
    
    private func updateGoalProgress() async {
        guard let service = advancedRunningService, var goal = activeGoal else { return }
        
        // Find best time for goal distance from recent runs
        let tolerance = goal.goalType.distance * 0.1 // 10% tolerance
        let minDist = goal.goalType.distance - tolerance
        let maxDist = goal.goalType.distance + tolerance
        
        let qualifyingRuns = service.recentRuns.filter {
            $0.distance >= minDist && $0.distance <= maxDist
        }
        
        if let bestRun = qualifyingRuns.min(by: { $0.duration < $1.duration }) {
            goal.currentBestTime = bestRun.duration
            
            // Update in arrays
            if let index = allGoals.firstIndex(where: { $0.id == goal.id }) {
                allGoals[index] = goal
            }
            activeGoal = goal
            saveGoals()
        }
    }
    
    // MARK: - Post-Run Analysis
    
    /// Generate comprehensive feedback for a completed run
    /// Now uses PhysiologicalCoachingEngine for HR-first analysis
    func analyzeRun(_ run: AdvancedRunData) async -> PostRunFeedback {
        // Get the planned workout type for this day (if any)
        let plannedType = getPlannedWorkoutType(for: run.date)
        
        // STEP 1: Run physiological analysis first (HR-first approach)
        let physioAnalysis = physiologicalEngine.analyzeRunPhysiologically(run, plannedType: plannedType)
        
        // STEP 2: Map physiological intensity to workout classification
        // This ensures we classify based on ACTUAL physiological response, not just pace
        let classification = mapPhysiologicalToClassification(physioAnalysis.actualPhysiologicalIntensity, originalRun: run)
        
        let effortAssessment = assessEffortPhysiologically(run: run, physioAnalysis: physioAnalysis)
        let paceAnalysis = analyzePace(run)
        let heartRateAnalysis = analyzeHeartRatePhysiologically(run: run, physioAnalysis: physioAnalysis)
        let warnings = generatePhysiologicalWarnings(run: run, physioAnalysis: physioAnalysis)
        
        // Generate insight using physiological feedback
        let (title, body, takeaways) = generatePhysiologicalInsight(
            run: run,
            physioAnalysis: physioAnalysis,
            classification: classification
        )
        
        // Goal contribution
        let goalContribution = activeGoal != nil ? calculateGoalContributionPhysiological(run, physioAnalysis: physioAnalysis) : nil
        
        let feedback = PostRunFeedback(
            runDate: run.date,
            runId: run.id,
            classification: classification,
            trainingBenefit: classification.trainingBenefit,
            performanceScore: calculatePerformanceScorePhysiological(run, physioAnalysis: physioAnalysis),
            effortAssessment: effortAssessment,
            paceAnalysis: paceAnalysis,
            heartRateAnalysis: heartRateAnalysis,
            insightTitle: title,
            insightBody: body,
            keyTakeaways: takeaways,
            warnings: warnings,
            goalContribution: goalContribution
        )
        
        // Store feedback and physiological analysis
        await MainActor.run {
            self.latestFeedback = feedback
            self.latestPhysiologicalAnalysis = physioAnalysis
            self.aerobicBaseStatus = self.physiologicalEngine.aerobicBaseStatus
            self.recentFeedback.insert(feedback, at: 0)
            if self.recentFeedback.count > 20 {
                self.recentFeedback = Array(self.recentFeedback.prefix(20))
            }
        }
        
        // IMPORTANT: Regenerate the training plan FIRST to mark today's workout as completed
        // This must happen before generating the next run recommendation
        await generateFullTrainingPlan()
        await buildWeeklyPlan()
        
        // Now generate the next run recommendation (will see updated completion status)
        await generateNextRunRecommendationPhysiological()
        
        // Update progression gates
        await updateProgressionGates()
        
        return feedback
    }
    
    /// Get the planned workout type for a given date
    private func getPlannedWorkoutType(for date: Date) -> WorkoutClassification? {
        let calendar = localCalendar
        let dayStart = calendar.startOfDay(for: date)
        
        // Check weekly plan
        if let planned = trainingPlanWeek.first(where: { calendar.startOfDay(for: $0.date) == dayStart }) {
            return planned.workoutType
        }
        
        // Check full training plan
        if let plan = fullTrainingPlan {
            for week in plan.weeks {
                if let day = week.days.first(where: { calendar.startOfDay(for: $0.date) == dayStart }) {
                    return day.workoutType
                }
            }
        }
        
        return nil
    }
    
    /// Maps physiological intensity to workout classification
    private func mapPhysiologicalToClassification(_ intensity: PhysiologicalIntensity, originalRun: AdvancedRunData) -> WorkoutClassification {
        // Duration also matters for classification
        let duration = originalRun.duration
        
        switch intensity {
        case .recovery:
            return .recovery
        case .aerobicBase:
            if duration >= 3600 { // > 60 minutes
                return .longRun
            }
            return .easyBase
        case .aerobicEndurance:
            if duration >= 3600 {
                return .longRun
            }
            return .aerobicEndurance
        case .tempo:
            return .tempo
        case .threshold:
            // Check if intervals based on HR variability
            let paceVariation = calculatePaceVariation(originalRun.splits)
            if paceVariation > 0.15 {
                return .intervals
            }
            return .tempo
        case .vo2Max:
            let paceVariation = calculatePaceVariation(originalRun.splits)
            if paceVariation > 0.15 {
                return .intervals
            }
            return .speedWork
        case .anaerobic:
            return .speedWork
        }
    }

    /// Non-mutating feedback for display purposes (does not overwrite `latestFeedback` / `recentFeedback`).
    func feedbackSnapshot(for run: AdvancedRunData) -> PostRunFeedback {
        let plannedType = getPlannedWorkoutType(for: run.date)
        let physioAnalysis = physiologicalEngine.analyzeRunPhysiologically(run, plannedType: plannedType)
        let classification = mapPhysiologicalToClassification(physioAnalysis.actualPhysiologicalIntensity, originalRun: run)
        
        let effortAssessment = assessEffortPhysiologically(run: run, physioAnalysis: physioAnalysis)
        let paceAnalysis = analyzePace(run)
        let heartRateAnalysis = analyzeHeartRatePhysiologically(run: run, physioAnalysis: physioAnalysis)
        let warnings = generatePhysiologicalWarnings(run: run, physioAnalysis: physioAnalysis)
        let (title, body, takeaways) = generatePhysiologicalInsight(
            run: run,
            physioAnalysis: physioAnalysis,
            classification: classification
        )
        let goalContribution = activeGoal != nil ? calculateGoalContributionPhysiological(run, physioAnalysis: physioAnalysis) : nil
        
        return PostRunFeedback(
            runDate: run.date,
            runId: run.id,
            classification: classification,
            trainingBenefit: classification.trainingBenefit,
            performanceScore: calculatePerformanceScorePhysiological(run, physioAnalysis: physioAnalysis),
            effortAssessment: effortAssessment,
            paceAnalysis: paceAnalysis,
            heartRateAnalysis: heartRateAnalysis,
            insightTitle: title,
            insightBody: body,
            keyTakeaways: takeaways,
            warnings: warnings,
            goalContribution: goalContribution
        )
    }
    
    // MARK: - Physiological Assessment Methods
    
    /// Assess effort using physiological data
    private func assessEffortPhysiologically(run: AdvancedRunData, physioAnalysis: PhysiologicalRunAnalysis) -> EffortAssessment {
        let intensity = physioAnalysis.actualPhysiologicalIntensity
        
        let difficulty: PerceivedDifficulty
        switch intensity {
        case .recovery:
            difficulty = .veryEasy
        case .aerobicBase:
            difficulty = .easy
        case .aerobicEndurance:
            difficulty = .moderate
        case .tempo:
            difficulty = .challenging
        case .threshold:
            difficulty = .hard
        case .vo2Max:
            difficulty = .veryHard
        case .anaerobic:
            difficulty = .maximal
        }
        
        var factors: [EffortFactor] = []
        
        // Add aerobic base issues as factors
        for issue in physioAnalysis.aerobicBaseIssues {
            factors.append(EffortFactor(
                factor: issue.title,
                impact: .increased,
                description: issue.explanation
            ))
        }
        
        // Add cardiac drift if significant
        if physioAnalysis.hasHighCardiacDrift {
            factors.append(EffortFactor(
                factor: "Cardiac Drift",
                impact: .increased,
                description: "Heart rate increased \(Int(physioAnalysis.cardiacDriftPercent))% during the run"
            ))
        }
        
        // Add mismatch as factor
        if let mismatch = physioAnalysis.intensityMismatch {
            factors.append(EffortFactor(
                factor: "Intensity Mismatch",
                impact: .increased,
                description: mismatch.explanation
            ))
        }
        
        let explanation = physioAnalysis.physiologicalFeedback.body
        
        return EffortAssessment(
            perceivedDifficulty: difficulty,
            explanation: explanation,
            factors: factors
        )
    }
    
    /// Analyze heart rate with physiological context
    private func analyzeHeartRatePhysiologically(run: AdvancedRunData, physioAnalysis: PhysiologicalRunAnalysis) -> HeartRateAnalysis {
        let avgHR = run.avgHeartRate
        let maxHR = run.maxHeartRate
        let userMaxHR = userProfile.maxHeartRate
        let percentOfMax = physioAnalysis.hrPercentOfMax
        
        // Zone distribution
        var zoneDistribution: [Int: Double] = [:]
        let totalZoneTime = run.heartRateZones.reduce(0) { $0 + $1.duration }
        for zone in run.heartRateZones {
            zoneDistribution[zone.zone] = totalZoneTime > 0 ? (zone.duration / totalZoneTime) * 100 : 0
        }
        
        // Dominant zone from physiological intensity
        let dominantZone: Int
        switch physioAnalysis.actualPhysiologicalIntensity {
        case .recovery: dominantZone = 1
        case .aerobicBase: dominantZone = 2
        case .aerobicEndurance: dominantZone = 2
        case .tempo: dominantZone = 3
        case .threshold: dominantZone = 4
        case .vo2Max: dominantZone = 5
        case .anaerobic: dominantZone = 5
        }
        
        // Identify limitation from physiological analysis
        let limitation: HeartRateLimitation?
        if !physioAnalysis.aerobicBaseIssues.isEmpty {
            limitation = .aerobicBaseWeak
        } else if physioAnalysis.hasHighCardiacDrift {
            limitation = .cardiacDriftHigh
        } else if percentOfMax > 92 {
            limitation = .overexertion
        } else {
            limitation = nil
        }
        
        // Generate interpretation
        let interpretation = generatePhysiologicalHRInterpretation(
            intensity: physioAnalysis.actualPhysiologicalIntensity,
            percentOfMax: percentOfMax,
            aerobicIssues: physioAnalysis.aerobicBaseIssues,
            hasIntensityMismatch: physioAnalysis.intensityMismatch != nil
        )
        
        return HeartRateAnalysis(
            averageHR: avgHR,
            maxHR: maxHR,
            percentOfMaxHR: percentOfMax,
            dominantZone: dominantZone,
            zoneDistribution: zoneDistribution,
            cardiacDrift: physioAnalysis.cardiacDriftPercent / 100, // Convert to decimal
            aerobicDecoupling: nil, // Can be added later
            interpretation: interpretation,
            limitationIdentified: limitation
        )
    }
    
    private func generatePhysiologicalHRInterpretation(
        intensity: PhysiologicalIntensity,
        percentOfMax: Double,
        aerobicIssues: [AerobicBaseIssue],
        hasIntensityMismatch: Bool
    ) -> String {
        var interpretation = ""
        
        if !aerobicIssues.isEmpty {
            interpretation = "Your heart rate response indicates your aerobic system is still developing. "
            interpretation += "At \(Int(percentOfMax))% of max HR, your body is working harder than optimal for building aerobic base. "
            interpretation += "Slowing down will paradoxically help you get faster by improving aerobic efficiency."
        } else if hasIntensityMismatch {
            interpretation = "Heart rate data shows this run was physiologically more demanding than the planned workout type. "
            interpretation += "This isn't necessarily bad, but for optimal adaptation, try to match effort to the intended training stimulus."
        } else {
            interpretation = "Heart rate response was appropriate for a \(intensity.displayName) effort. "
            switch intensity {
            case .recovery, .aerobicBase:
                interpretation += "Excellent aerobic base building—this is where endurance is built."
            case .aerobicEndurance:
                interpretation += "Good cardiovascular development in the upper aerobic zone."
            case .tempo:
                interpretation += "Effective lactate threshold training."
            case .threshold, .vo2Max:
                interpretation += "Strong high-intensity work challenging your oxygen systems."
            case .anaerobic:
                interpretation += "Maximum intensity registered—ensure this was intentional."
            }
        }
        
        return interpretation
    }
    
    /// Generate warnings based on physiological analysis
    private func generatePhysiologicalWarnings(run: AdvancedRunData, physioAnalysis: PhysiologicalRunAnalysis) -> [CoachingWarning] {
        var warnings: [CoachingWarning] = []
        
        // Warning for intensity mismatch
        if let mismatch = physioAnalysis.intensityMismatch {
            warnings.append(CoachingWarning(
                type: .paceHRMismatch,
                severity: .caution,
                title: "Effort Higher Than Planned",
                message: mismatch.explanation,
                recommendation: mismatch.recommendation
            ))
        }
        
        // Warning for aerobic base issues (but educational, not alarming)
        if !physioAnalysis.aerobicBaseIssues.isEmpty && physioAnalysis.aerobicBaseIssues.count >= 2 {
            warnings.append(CoachingWarning(
                type: .trainingImbalance,
                severity: .info,
                title: "Aerobic Base Developing",
                message: "Multiple indicators suggest your aerobic base is still building. This is normal and expected for developing runners.",
                recommendation: "Focus on keeping easy runs truly easy (by heart rate, not pace). Consider run-walk intervals to maintain target HR."
            ))
        }
        
        // Warning for high cardiac drift
        if physioAnalysis.hasHighCardiacDrift {
            warnings.append(CoachingWarning(
                type: .paceHRMismatch,
                severity: .caution,
                title: "High Cardiac Drift",
                message: "Your heart rate increased \(Int(physioAnalysis.cardiacDriftPercent))% while maintaining pace. This indicates aerobic fatigue during the run.",
                recommendation: "Try shorter runs or add walk breaks. Hydration and pacing strategy can also help reduce drift."
            ))
        }
        
        // Check overtraining risk using trend-based analysis (not single run)
        if let service = advancedRunningService {
            let recentRuns = Array(service.recentRuns.prefix(14))
            let assessment = physiologicalEngine.assessTrainingLoadSafety(
                recentRuns: recentRuns,
                weeklyTrends: weeklyTrainingSummary != nil ? [weeklyTrainingSummary!] : []
            )
            
            if assessment.status == .critical || assessment.status == .high {
                warnings.append(CoachingWarning(
                    type: .overtraining,
                    severity: assessment.status == .critical ? .critical : .warning,
                    title: "Elevated Training Load",
                    message: "Your recent training pattern shows accumulated stress. This is based on trends, not just this single run.",
                    recommendation: assessment.recommendation
                ))
            }
        }
        
        return warnings
    }
    
    /// Generate insight using physiological feedback
    private func generatePhysiologicalInsight(
        run: AdvancedRunData,
        physioAnalysis: PhysiologicalRunAnalysis,
        classification: WorkoutClassification
    ) -> (title: String, body: String, takeaways: [String]) {
        let feedback = physioAnalysis.physiologicalFeedback
        
        var takeaways: [String] = []
        
        // Key insight from physiological analysis
        takeaways.append(feedback.keyInsight)
        
        // Actionable steps
        for step in physioAnalysis.actionableSteps.prefix(3) {
            takeaways.append(step.title + ": " + step.description.prefix(100) + "...")
        }
        
        // Goal context
        if !feedback.goalContext.isEmpty {
            takeaways.append(feedback.goalContext)
        }
        
        // Training benefit
        let benefit = physioAnalysis.trainingBenefit
        if benefit.adaptationOptimal {
            takeaways.append("✓ " + benefit.description)
        } else {
            takeaways.append("💡 " + benefit.description)
        }
        
        return (feedback.title, feedback.body, takeaways)
    }
    
    /// Calculate performance score using physiological data
    private func calculatePerformanceScorePhysiological(_ run: AdvancedRunData, physioAnalysis: PhysiologicalRunAnalysis) -> Double {
        var score = 50.0
        
        // Reward training at appropriate physiological intensity
        if physioAnalysis.intensityMismatch == nil {
            score += 25 // Matched intended intensity
        } else {
            score += 10 // Partially credit for effort
        }
        
        // Reward clean aerobic runs without issues
        if physioAnalysis.aerobicBaseIssues.isEmpty {
            score += 15
        }
        
        // Reward low cardiac drift
        if !physioAnalysis.hasHighCardiacDrift {
            score += 10
        }
        
        return min(100, score)
    }
    
    /// Calculate goal contribution with physiological context
    private func calculateGoalContributionPhysiological(_ run: AdvancedRunData, physioAnalysis: PhysiologicalRunAnalysis) -> GoalContribution? {
        guard let goal = activeGoal else { return nil }
        
        let intensity = physioAnalysis.actualPhysiologicalIntensity
        let trainingBenefit = physioAnalysis.trainingBenefit
        
        let contributionType: ContributionType
        let percentage: Double
        var explanation: String
        
        // Contribution based on actual physiological benefit, not planned workout
        if !trainingBenefit.adaptationOptimal {
            contributionType = .maintenance
            percentage = 10
            explanation = "While this run added training stress, the physiological response wasn't optimal for \(goal.goalType.displayName) preparation. Adjusting intensity will improve training efficiency."
        } else {
            switch intensity {
            case .recovery:
                contributionType = .recovery
                percentage = 15
                explanation = "Recovery effort supporting adaptation from previous training."
                
            case .aerobicBase:
                contributionType = .buildingBase
                percentage = 20
                explanation = "Excellent aerobic base building—the foundation for your \(goal.goalType.displayName) goal."
                
            case .aerobicEndurance:
                contributionType = .buildingBase
                percentage = 20
                explanation = "Solid aerobic work developing the endurance needed for \(goal.goalType.displayName)."
                
            case .tempo:
                contributionType = .speedDevelopment
                percentage = 30
                explanation = "Threshold work directly improving your \(goal.goalType.displayName) pace capability."
                
            case .threshold:
                contributionType = .speedDevelopment
                percentage = 30
                explanation = "Hard threshold effort pushing your lactate processing for faster \(goal.goalType.displayName) times."
                
            case .vo2Max, .anaerobic:
                contributionType = .speedDevelopment
                percentage = 25
                explanation = "High-intensity work developing speed for \(goal.goalType.displayName). Balance with recovery."
            }
        }
        
        return GoalContribution(
            goal: goal,
            contributionType: contributionType,
            percentageTowardsGoal: percentage,
            estimatedTimeToGoal: calculateEstimatedTimeToGoal(goal),
            explanation: explanation
        )
    }
    
    // MARK: - Physiological Recommendation Generation
    
    /// Generate next run recommendation using physiological data
    private func generateNextRunRecommendationPhysiological() async {
        guard let service = advancedRunningService else { return }
        
        let recentRuns = Array(service.recentRuns.prefix(10))
        
        // ALWAYS generate the coaching output for upcomingRuns (next 3 runs preview)
        // This is needed regardless of whether we use a scheduled workout or not
        let coaching = physiologicalEngine.generateCoaching(
            for: recentRuns.first,
            userHistory: recentRuns
        )
        
        // PRIORITY 1: Check if there's a scheduled workout from the training plan
        // that hasn't been completed yet. This ensures "Your next run" doesn't
        // advance at midnight before the user has done their run.
        if let scheduledWorkout = getNextScheduledWorkout() {
            let recommendation = createRecommendationFromScheduledWorkout(scheduledWorkout)
            await MainActor.run {
                self.nextRunRecommendation = recommendation
                // Still set coachingOutput so upcomingRuns (next 3 runs) is available
                self.coachingOutput = coaching
                self.aerobicBaseStatus = self.mapPhaseToAerobicStatus(coaching.phase)
            }
            return
        }
        
        // PRIORITY 2: Fall back to physiological recommendation
        
        // Evaluate progression gates
        let progression = physiologicalEngine.evaluateProgressionReadiness(recentRuns: recentRuns)
        
        // Assess training load
        let loadAssessment = physiologicalEngine.assessTrainingLoadSafety(
            recentRuns: recentRuns,
            weeklyTrends: weeklyTrainingSummary != nil ? [weeklyTrainingSummary!] : []
        )
        
        // Determine aerobic base status
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        var recommendation: NextRunRecommendation
        
        // Priority 1: If training load is critical, recommend recovery
        if loadAssessment.status == .critical {
            recommendation = createRecommendation(
                type: .recovery,
                priority: .essential,
                rationale: "Your body needs recovery. Multiple indicators show accumulated training stress. Rest today enables better training tomorrow."
            )
        }
        // Priority 2: If aerobic base needs development, prioritize easy running
        else if aerobicStatus == .needsDevelopment {
            if progression.overallReadiness == .buildingBase {
                recommendation = createPhysiologicalRecommendation(
                    type: .easyBase,
                    priority: .essential,
                    rationale: "You're in the foundation phase. Easy running at relaxed effort is the most effective path to improvement right now.",
                    physioGuidance: PhysiologicalGuidance(
                        targetHRRange: physiologicalEngine.zone2Range,
                        paceGuidance: "Ignore pace—aim for relaxed effort around \(physiologicalEngine.easyRunHRRange.lowerBound)–\(physiologicalEngine.easyRunHRRange.upperBound) bpm. Walk if HR stays elevated.",
                        durationGuidance: "20-30 minutes is ideal while building your foundation.",
                        runWalkRecommended: true
                    )
                )
            } else {
                recommendation = createRecommendation(
                    type: .easyBase,
                    priority: .recommended,
                    rationale: "Continue building your aerobic foundation with easy running. Your body is responding well."
                )
            }
        }
        // Priority 3: Based on progression readiness
        else if progression.overallReadiness == .readyForSpeedWork {
            // Check when last hard session was
            let lastRunDate = recentRuns.first?.date ?? Date().addingTimeInterval(-86400)
            let hoursSinceLastRun = Date().timeIntervalSince(lastRunDate) / 3600
            
            if hoursSinceLastRun < 48 {
                // Recent run - suggest easy
                recommendation = createRecommendation(
                    type: .easyBase,
                    priority: .recommended,
                    rationale: "Recovery day before next quality session. Easy running maintains fitness while allowing adaptation."
                )
            } else {
                recommendation = createRecommendation(
                    type: .tempo,
                    priority: .recommended,
                    rationale: "Your aerobic base is solid. Time for a tempo run to push your threshold. Keep it controlled—comfortably hard, not racing."
                )
            }
        } else if progression.overallReadiness == .readyForTempo {
            // Check recent intensity distribution
            let recentHighIntensity = recentRuns.prefix(5).filter { run in
                let hrPercent = Double(run.avgHeartRate) / Double(userProfile.maxHeartRate) * 100
                return hrPercent > 80
            }
            
            if recentHighIntensity.count >= 2 {
                recommendation = createRecommendation(
                    type: .easyBase,
                    priority: .recommended,
                    rationale: "Balance out recent harder efforts with easy aerobic running. This is when adaptation happens."
                )
            } else {
                recommendation = createRecommendation(
                    type: .aerobicEndurance,
                    priority: .recommended,
                    rationale: "Steady aerobic work at upper Zone 2. Building toward tempo capability while maintaining base."
                )
            }
        }
        // Default: easy running
        else {
            recommendation = createPhysiologicalRecommendation(
                type: .easyBase,
                priority: .recommended,
                rationale: progression.recommendation,
                physioGuidance: PhysiologicalGuidance(
                    targetHRRange: physiologicalEngine.zone2Range,
                    paceGuidance: "Let heart rate guide you, not pace. Stay conversational.",
                    durationGuidance: "20-40 minutes is ideal for base building.",
                    runWalkRecommended: aerobicStatus == .needsDevelopment || aerobicStatus == .developing
                )
            )
        }
        
        await MainActor.run {
            self.nextRunRecommendation = recommendation
            self.progressionReadiness = progression
            self.trainingLoadAssessment = loadAssessment
        }
    }
    
    /// Create a recommendation with physiological guidance
    private func createPhysiologicalRecommendation(
        type: WorkoutClassification,
        priority: RecommendationPriority,
        rationale: String,
        physioGuidance: PhysiologicalGuidance
    ) -> NextRunRecommendation {
        let (distRange, durRange, _, hrZone) = getWorkoutParameters(type)
        
        // Override pace range with HR-based guidance
        let paceRange: ClosedRange<Double>
        if physioGuidance.runWalkRecommended {
            // Very slow pace range for run-walk
            paceRange = 480.0...720.0 // 8:00-12:00/km
        } else {
            paceRange = 360.0...540.0 // 6:00-9:00/km (will be ignored anyway)
        }
        
        var detailedDescription = type.description
        detailedDescription += "\n\n"
        detailedDescription += "💓 Target: relaxed effort around \(physioGuidance.targetHRRange.lowerBound)–\(physioGuidance.targetHRRange.upperBound) bpm\n"
        detailedDescription += "🏃 " + physioGuidance.paceGuidance + "\n"
        detailedDescription += "⏱️ " + physioGuidance.durationGuidance
        
        if physioGuidance.runWalkRecommended {
            detailedDescription += "\n\n🚶 Run-Walk Recommended: Try 3 minutes running, 1 minute walking. Walk whenever HR stays elevated for 60+ seconds—this is effective training, not a limitation."
        }
        
        // Compute smart values based on user's actual data
        let smartValues = computeSmartRecommendationValues(for: type)
        
        return NextRunRecommendation(
            workoutType: type,
            suggestedDistance: distRange,
            suggestedDuration: durRange,
            targetPaceRange: paceRange,
            targetHRZone: hrZone,
            priority: priority,
            rationale: rationale,
            detailedDescription: detailedDescription,
            warmupSuggestion: getWarmupSuggestion(type),
            cooldownSuggestion: getCooldownSuggestion(type),
            alternatives: getAlternatives(type),
            smartDistance: smartValues.distance,
            smartDuration: smartValues.duration,
            smartHRTarget: smartValues.hrTarget,
            userTypicalEasyDistance: smartValues.typicalEasyDistance,
            userTypicalEasyHR: smartValues.typicalEasyHR,
            smartPaceRange: smartValues.paceRange,
            distanceRationale: smartValues.distanceRationale
        )
    }
    
    // MARK: - Smart Recommendation Computation
    
    /// Computes personalized recommendation values based on user's actual run history
    private func computeSmartRecommendationValues(for type: WorkoutClassification) -> SmartRecommendationValues {
        let recentRuns = advancedRunningService?.recentRuns ?? []
        let maxHR = Double(userProfile.maxHeartRate)
        
        guard !recentRuns.isEmpty else {
            // No data - return defaults based on workout type
            return defaultSmartValues(for: type)
        }
        
        // Analyze user's run patterns
        let runAnalysis = analyzeUserRunPatterns(recentRuns: recentRuns, maxHR: maxHR)
        
        // Compute values based on workout type and user's history
        switch type {
        case .recovery:
            return computeRecoveryValues(analysis: runAnalysis, maxHR: maxHR)
        case .easyBase:
            return computeEasyRunValues(analysis: runAnalysis, maxHR: maxHR)
        case .aerobicEndurance:
            return computeAerobicEnduranceValues(analysis: runAnalysis, maxHR: maxHR)
        case .longRun:
            return computeLongRunValues(analysis: runAnalysis, maxHR: maxHR)
        case .tempo:
            return computeTempoValues(analysis: runAnalysis, maxHR: maxHR)
        case .intervals, .speedWork:
            return computeIntervalsValues(analysis: runAnalysis, maxHR: maxHR)
        case .hillTraining:
            return computeHillValues(analysis: runAnalysis, maxHR: maxHR)
        case .race:
            return computeRaceValues(analysis: runAnalysis, maxHR: maxHR)
        }
    }
    
    /// Analyzes user's ACTUAL run data to build personalized recommendations
    /// Uses PRACTICAL running zones - not theoretical walking zones
    private func analyzeUserRunPatterns(recentRuns: [AdvancedRunData], maxHR: Double) -> UserRunPatterns {
        // PRACTICAL RUNNING thresholds using HRR-based zones (Zone 2 = true easy)
        let zones = userProfile.getHeartRateZones()
        let easyUpperLimit = zones.zone2Max          // True easy ceiling
        let moderateLimit = zones.zone3Max           // Upper aerobic/tempo ceiling
        let trueEasyHR = zones.zone2Max
        
        guard !recentRuns.isEmpty else {
            // No data yet - return conservative beginner defaults with CORRECT HR
            return UserRunPatterns(
                avgEasyDistance: 2.0,
                avgEasyDuration: 20.0,
                avgEasyHR: trueEasyHR,  // Physiologically correct, not arbitrary
                avgEasyPace: 480.0, // 8:00/km - realistic beginner pace
                bestEasyPace: 450.0,
                longestDistance: 2.0,
                longestDuration: 20.0,
                weeklyDistance: 0,
                weeklyRunCount: 0,
                avgTempoPace: 420.0,
                avgTempoHR: zones.zone4Max,  // Tempo/threshold range ceiling
                hasEnoughData: false,
                easyRunCount: 0,
                hardRunCount: 0,
                longRunCount: 0
            )
        }
        
        // STEP 1: Get ALL runs with valid HR data
        let runsWithHR = recentRuns.filter { $0.avgHeartRate > 0 }
        
        // STEP 2: Classify runs by ABSOLUTE physiological zones, NOT relative to observed
        // A run is only "easy" if it's actually in Zone 2 (below 70% of max)
        let trueEasyRuns = runsWithHR.filter { $0.avgHeartRate <= easyUpperLimit }
        let moderateRuns = runsWithHR.filter { $0.avgHeartRate > easyUpperLimit && $0.avgHeartRate <= moderateLimit }
        let hardRuns = runsWithHR.filter { $0.avgHeartRate > moderateLimit }
        
        // STEP 3: Get distance/duration from ALL runs (user's actual capabilities)
        let avgDistance = recentRuns.reduce(0.0) { $0 + $1.distance } / Double(recentRuns.count)
        let avgDuration = recentRuns.reduce(0.0) { $0 + $1.duration / 60 } / Double(recentRuns.count)
        let avgPace = recentRuns.reduce(0.0) { $0 + $1.pace } / Double(recentRuns.count)
        
        // STEP 4: Determine the "easy HR" target
        // CRITICAL: If user has NO true easy runs, use physiologically correct default
        // NOT their observed HR (which might all be from hard efforts)
        let avgEasyHR: Int
        let hasActualEasyRuns = !trueEasyRuns.isEmpty
        
        if hasActualEasyRuns {
            // User has some true easy runs - use their actual data
            avgEasyHR = trueEasyRuns.reduce(0) { $0 + $1.avgHeartRate } / trueEasyRuns.count
        } else {
            // User has NO true easy runs - all their runs are at high intensity
            // Use physiologically correct Zone 2 target (60-70% of max)
            // This is THE KEY FIX: don't use observed hard HR as "easy" target
            avgEasyHR = trueEasyHR
        }
        
        // STEP 5: Calculate easy pace estimate
        // If all runs are hard, easy pace should be ~20-30% slower than observed
        let avgEasyPace: Double
        if hasActualEasyRuns {
            avgEasyPace = trueEasyRuns.reduce(0.0) { $0 + $1.pace } / Double(trueEasyRuns.count)
        } else {
            // All runs are hard - easy pace should be significantly slower
            avgEasyPace = avgPace * 1.25 // 25% slower for true easy
        }
        
        // STEP 6: Find longest runs
        let longestRun = recentRuns.max(by: { $0.distance < $1.distance })
        let longestDistance = longestRun?.distance ?? avgDistance
        let longestDuration = (longestRun?.duration ?? avgDuration * 60) / 60
        
        // Best pace from actual runs
        let bestPace = recentRuns.min(by: { $0.pace < $1.pace })?.pace ?? avgPace
        
        // STEP 7: Weekly stats
        let calendar = Calendar.current
        let oneWeekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let weeklyRuns = recentRuns.filter { $0.date >= oneWeekAgo }
        let weeklyDistance = weeklyRuns.reduce(0.0) { $0 + $1.distance }
        let weeklyRunCount = weeklyRuns.count
        
        // STEP 8: Tempo stats (80-88% of max HR)
        let avgTempoPace: Double
        let avgTempoHR: Int
        
        if !hardRuns.isEmpty {
            avgTempoPace = hardRuns.reduce(0.0) { $0 + $1.pace } / Double(hardRuns.count)
            avgTempoHR = hardRuns.reduce(0) { $0 + $1.avgHeartRate } / hardRuns.count
        } else if !moderateRuns.isEmpty {
            avgTempoPace = moderateRuns.reduce(0.0) { $0 + $1.pace } / Double(moderateRuns.count) * 0.95
            avgTempoHR = Int(maxHR * 0.85)
        } else {
            avgTempoPace = avgPace * 0.90
            avgTempoHR = Int(maxHR * 0.85)
        }
        
        // STEP 9: Long runs (>30 min OR significantly longer than average)
        let longRuns = recentRuns.filter { run in
            let durationMinutes = run.duration / 60
            return durationMinutes >= 30 || run.distance >= avgDistance * 1.3
        }
        
        return UserRunPatterns(
            avgEasyDistance: avgDistance, // Use observed distance (that's valid)
            avgEasyDuration: avgDuration, // Use observed duration (that's valid)
            avgEasyHR: avgEasyHR,          // CORRECTED: physiologically accurate
            avgEasyPace: avgEasyPace,      // CORRECTED: adjusted for true easy
            bestEasyPace: bestPace,
            longestDistance: longestDistance,
            longestDuration: longestDuration,
            weeklyDistance: weeklyDistance,
            weeklyRunCount: weeklyRunCount,
            avgTempoPace: avgTempoPace,
            avgTempoHR: avgTempoHR,
            hasEnoughData: recentRuns.count >= 2,
            easyRunCount: trueEasyRuns.count,  // True easy runs only
            hardRunCount: hardRuns.count + moderateRuns.count,  // All non-easy runs
            longRunCount: longRuns.count
        )
    }
    
    // MARK: - Workout-Specific Smart Value Computation (ACTUAL DATA DRIVEN)
    
    /// Recovery: Use ACTUAL user data - shorter distance, slightly lower than their typical HR
    private func computeRecoveryValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        // Distance: 60% of what they typically run, minimum 1.5km
        let distance = max(1.5, analysis.avgEasyDistance * 0.6)
        
        // Duration: estimate from distance at slow walk/jog pace
        let recoveryPace = analysis.avgEasyPace * 1.25 // 25% slower
        let duration = max(15, Int(distance * recoveryPace / 60))
        
        // HR: Recovery zone (55-65% of max HR) - walk/very slow jog
        let recoveryLower = Int(maxHR * 0.55)
        let recoveryUpper = Int(maxHR * 0.65)
        
        let paceRange = recoveryPace * 0.90 ... recoveryPace * 1.20
        
        return SmartRecommendationValues(
            distance: distance,
            duration: duration,
            hrTarget: recoveryLower...recoveryUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: recoveryUpper,
            paceRange: paceRange,
            distanceRationale: "Recovery walk/jog—walk whenever needed to keep HR low"
        )
    }
    
    /// Easy run: Use ACTUAL user patterns - what they typically run
    private func computeEasyRunValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        // Distance: based on what they actually run
        var distance = analysis.avgEasyDistance
        
        // For very new runners, cap the recommendation
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        if aerobicStatus == .needsDevelopment && analysis.avgEasyDistance < 2.5 {
            distance = min(distance, 2.5) // Keep it manageable
        }
        
        // Duration: slightly longer than typical (easy pace is a bit slower)
        let duration = Int(analysis.avgEasyDuration * 1.1)
        
        // HR: Based on user's ACTUAL running data
        // If they run at 160 avg, their "easy" is ~10-20 below that = 140-150
        let hrLower: Int
        let hrUpper: Int
        
        if analysis.avgEasyHR > 100 {
            // Use observed data - easy is below their typical
            hrLower = max(Int(maxHR * 0.70), analysis.avgEasyHR - 20)
            hrUpper = min(Int(maxHR * 0.88), analysis.avgEasyHR - 5)
        } else {
            hrLower = Int(maxHR * 0.70)
            hrUpper = Int(maxHR * 0.80)
        }
        
        // Ensure valid range
        let finalHRLower = min(hrLower, hrUpper - 5)
        let finalHRUpper = max(hrUpper, hrLower + 10)
        
        let paceRange = analysis.avgEasyPace * 0.95 ... analysis.avgEasyPace * 1.10
        
        var rationale: String
        if analysis.easyRunCount > 0 {
            rationale = "Easy run—conversational pace, should feel comfortable"
        } else {
            rationale = "Easy run—slow down if you can't hold a conversation"
        }
        
        return SmartRecommendationValues(
            distance: distance,
            duration: duration,
            hrTarget: finalHRLower...finalHRUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: (finalHRLower + finalHRUpper) / 2,
            paceRange: paceRange,
            distanceRationale: rationale
        )
    }
    
    /// Aerobic endurance: Slightly longer than their easy runs, same HR range
    private func computeAerobicEnduranceValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        // Distance: 10-20% longer than typical
        let distance = analysis.avgEasyDistance * 1.15
        
        // Duration: proportionally longer
        let duration = Int(analysis.avgEasyDuration * 1.20)
        
        // HR: Easy-moderate zone (72-82% of max) - comfortable running
        let hrLower = Int(maxHR * 0.72)
        let hrUpper = Int(maxHR * 0.82)
        
        let paceRange = analysis.avgEasyPace * 0.95 ... analysis.avgEasyPace * 1.10
        
        return SmartRecommendationValues(
            distance: distance,
            duration: duration,
            hrTarget: hrLower...hrUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: (hrLower + hrUpper) / 2,
            paceRange: paceRange,
            distanceRationale: "Aerobic endurance—longer run at comfortable pace"
        )
    }
    
    /// Long run: Progressive from their longest, using their actual HR
    private func computeLongRunValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        // Distance: Either 10% more than their longest, or 30% more than typical (whichever is smaller)
        var targetDistance = min(analysis.longestDistance * 1.1, analysis.avgEasyDistance * 1.5)
        
        // Factor in goal
        if let goal = activeGoal {
            let raceDistance = goal.goalType.distance
            let targetLongRunDistance = raceDistance * 0.7
            targetDistance = min(targetDistance, targetLongRunDistance)
        }
        
        // Duration: estimate from distance at easy running pace
        let targetDuration = Int(targetDistance * analysis.avgEasyPace * 1.1 / 60)
        
        // HR: Easy running zone (70-80% of max) - achievable while running
        let hrLower = Int(maxHR * 0.70)
        let hrUpper = Int(maxHR * 0.80)
        
        let paceRange = analysis.avgEasyPace * 0.98 ... analysis.avgEasyPace * 1.15
        
        var rationale: String
        if analysis.longestDistance > 0 {
            rationale = "Long run at easy effort—conversational pace throughout"
        } else {
            rationale = "Long run—focus on time on feet, not pace"
        }
        
        return SmartRecommendationValues(
            distance: targetDistance,
            duration: targetDuration,
            hrTarget: hrLower...hrUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: (hrLower + hrUpper) / 2,
            paceRange: paceRange,
            distanceRationale: rationale
        )
    }
    
    /// Tempo: Use their ACTUAL harder run data
    private func computeTempoValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        // Distance: slightly less than easy (quality over quantity)
        let distance = analysis.avgEasyDistance * 0.85
        
        // Duration: shorter overall workout
        let duration = max(20, Int(analysis.avgEasyDuration * 0.75))
        
        // HR: TRUE tempo zone (80-88% of max HR) - lactate threshold work
        let tempoLower = Int(maxHR * 0.80)
        let tempoUpper = Int(maxHR * 0.88)
        
        let paceRange = analysis.avgTempoPace * 0.95 ... analysis.avgTempoPace * 1.05
        
        let tempoMinutes = Int(Double(duration) * 0.5)
        return SmartRecommendationValues(
            distance: distance,
            duration: duration,
            hrTarget: tempoLower...tempoUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: Int(maxHR * 0.65), // Easy HR for reference
            paceRange: paceRange,
            distanceRationale: "~\(tempoMinutes) min at tempo effort (80-88% max HR)"
        )
    }
    
    /// Intervals: Higher intensity based on their actual hard run data
    private func computeIntervalsValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        // Distance: 60-70% of typical (short, quality focused)
        let distance = analysis.avgEasyDistance * 0.65
        
        // Duration: shorter overall (quality session)
        let duration = max(25, Int(analysis.avgEasyDuration * 0.7))
        
        // HR: Zone 4-5 for hard efforts (88-95% of max)
        let intervalLower = Int(maxHR * 0.88)
        let intervalUpper = Int(maxHR * 0.95)
        
        let intervalPace = analysis.avgTempoPace * 0.85 // Faster than tempo
        let paceRange = intervalPace * 0.90 ... intervalPace * 1.05
        
        return SmartRecommendationValues(
            distance: distance,
            duration: duration,
            hrTarget: intervalLower...intervalUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: Int(maxHR * 0.65),
            paceRange: paceRange,
            distanceRationale: "Intervals: warmup, hard efforts at 88-95% max HR, cooldown"
        )
    }
    
    /// Hill training: Similar to tempo, using actual data
    private func computeHillValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        let distance = analysis.avgEasyDistance * 0.75
        let duration = Int(analysis.avgEasyDuration * 0.85)
        
        // HR will naturally rise on hills - expect Zone 3-4 (75-88% max)
        let hillLower = Int(maxHR * 0.75)
        let hillUpper = Int(maxHR * 0.88)
        
        let paceRange = analysis.avgEasyPace * 0.9 ... analysis.avgEasyPace * 1.3
        
        return SmartRecommendationValues(
            distance: distance,
            duration: duration,
            hrTarget: hillLower...hillUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: Int(maxHR * 0.65),
            paceRange: paceRange,
            distanceRationale: "Hill repeats: focus on effort, not pace. HR naturally rises."
        )
    }
    
    /// Race: From goal data or actual performance
    private func computeRaceValues(analysis: UserRunPatterns, maxHR: Double) -> SmartRecommendationValues {
        var distance = 5.0
        var duration = 30
        
        if let goal = activeGoal {
            distance = goal.goalType.distance
            duration = Int(goal.targetTime / 60)
        }
        
        // Race HR: above tempo
        let hrLower = analysis.avgTempoHR
        let hrUpper = min(analysis.avgTempoHR + 15, Int(maxHR * 0.95))
        
        var racePace: Double = analysis.avgTempoPace * 0.95
        if let goal = activeGoal {
            racePace = goal.targetTime / (goal.goalType.distance * 1000)
        }
        let paceRange = racePace * 0.98 ... racePace * 1.02
        
        return SmartRecommendationValues(
            distance: distance,
            duration: duration,
            hrTarget: hrLower...hrUpper,
            typicalEasyDistance: analysis.avgEasyDistance,
            typicalEasyHR: analysis.avgEasyHR,
            paceRange: paceRange,
            distanceRationale: "Race day—trust your training!"
        )
    }
    
    /// Default values for users with no data - realistic beginner targets
    private func defaultSmartValues(for type: WorkoutClassification) -> SmartRecommendationValues {
        // Use REALISTIC beginner values, not theoretical zones
        // A beginner's easy HR is often 145-165, not 60-70% of max
        
        switch type {
        case .recovery:
            return SmartRecommendationValues(
                distance: 1.5, duration: 15,
                hrTarget: 135...145,  // Realistic recovery for beginners
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 540.0...660.0, // 9:00-11:00/km
                distanceRationale: "Short recovery run—walking is fine"
            )
        case .easyBase:
            return SmartRecommendationValues(
                distance: 2.0, duration: 20,
                hrTarget: 145...160,  // Realistic easy HR for beginners
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 480.0...600.0, // 8:00-10:00/km
                distanceRationale: "Building your base—will personalize with more runs"
            )
        case .aerobicEndurance:
            return SmartRecommendationValues(
                distance: 3.0, duration: 30,
                hrTarget: 150...165,
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 450.0...540.0,
                distanceRationale: "Steady aerobic effort"
            )
        case .longRun:
            return SmartRecommendationValues(
                distance: 5.0, duration: 50,
                hrTarget: 145...160,
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 480.0...600.0,
                distanceRationale: "Time on feet matters more than pace"
            )
        case .tempo:
            return SmartRecommendationValues(
                distance: 3.0, duration: 25,
                hrTarget: 165...178,
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 360.0...450.0,
                distanceRationale: "Comfortably hard—can speak a few words"
            )
        case .intervals, .speedWork:
            return SmartRecommendationValues(
                distance: 2.5, duration: 25,
                hrTarget: 170...185,
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 300.0...400.0,
                distanceRationale: "Quality over quantity"
            )
        case .hillTraining:
            return SmartRecommendationValues(
                distance: 3.0, duration: 30,
                hrTarget: 160...175,
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 420.0...540.0,
                distanceRationale: "Hills build strength"
            )
        case .race:
            return SmartRecommendationValues(
                distance: 5.0, duration: 30,
                hrTarget: 170...185,
                typicalEasyDistance: nil, typicalEasyHR: nil,
                paceRange: 330.0...400.0,
                distanceRationale: "Race day!"
            )
        }
    }
    
    /// Update progression gates status
    private func updateProgressionGates() async {
        guard let service = advancedRunningService else { return }
        
        let recentRuns = Array(service.recentRuns.prefix(15))
        let evaluation = physiologicalEngine.evaluateProgressionReadiness(recentRuns: recentRuns)
        
        await MainActor.run {
            self.progressionReadiness = evaluation
            self.progressionGateStatus = evaluation.overallReadiness
        }
    }
    
    /// Published progression gate status
    @Published var progressionGateStatus: ProgressionGateStatus = .buildingBase

    func run(for id: UUID?) -> AdvancedRunData? {
        guard let id else { return nil }
        return advancedRunningService?.recentRuns.first(where: { $0.id == id })
    }
    
    // MARK: - Workout Classification
    
    /// HR-FIRST workout classification
    /// Prioritizes physiological response (heart rate) over pace
    /// A run is only "easy" if HR was actually easy, regardless of pace
    func classifyWorkout(_ run: AdvancedRunData) -> WorkoutClassification {
        let avgHR = run.avgHeartRate
        let maxHR = userProfile.maxHeartRate
        let hrPercentage = Double(avgHR) / Double(maxHR)
        let duration = run.duration
        let distance = run.distance
        
        // CRITICAL: HR-first classification
        // The physiological response determines the training stimulus, not pace
        
        // Step 1: Determine physiological intensity from HR (primary classifier)
        let physioIntensity: PhysiologicalIntensity
        switch hrPercentage * 100 {
        case ..<60:
            physioIntensity = .recovery
        case 60..<70:
            physioIntensity = .aerobicBase
        case 70..<75:
            physioIntensity = .aerobicEndurance
        case 75..<80:
            physioIntensity = .tempo
        case 80..<88:
            physioIntensity = .threshold
        case 88..<95:
            physioIntensity = .vo2Max
        default:
            physioIntensity = .anaerobic
        }
        
        // Step 2: Consider duration for long run classification
        // A long run is duration-based BUT only if HR stayed aerobic
        if duration >= 3600 { // > 60 minutes
            switch physioIntensity {
            case .recovery, .aerobicBase, .aerobicEndurance:
            return .longRun
            case .tempo:
                // Long tempo is possible but rare for most runners
                return .tempo
            default:
                // If HR was high for a long run, it wasn't a proper long run
                // Return what it physiologically was
                break
            }
        }
        
        // Step 3: Check for recovery
        if physioIntensity == .recovery && duration < 2400 { // < 40 min at recovery HR
            return .recovery
        }
        
        // Step 4: Check for interval patterns (high pace variation + high intensity)
                let paceVariation = calculatePaceVariation(run.splits)
        if physioIntensity == .vo2Max || physioIntensity == .anaerobic {
            if paceVariation > 0.15 && run.splits.count >= 3 {
                    return .intervals
            }
            return .speedWork
        }
        
        // Step 5: Tempo/Threshold classification
        if physioIntensity == .tempo || physioIntensity == .threshold {
            // Check if sustained (tempo) vs variable (threshold work)
        let tempoTime = run.heartRateZones.filter { $0.zone == 3 || $0.zone == 4 }.reduce(0) { $0 + $1.duration }
        let tempoPercentage = duration > 0 ? tempoTime / duration : 0
        
            if tempoPercentage > 0.6 {
                return .tempo
            }
            // Mixed intensity at threshold level
            return .tempo
        }
        
        // Step 6: Hill training (secondary check - elevation + moderate-high HR)
        let elevationPerKm = distance > 0 ? run.elevationGain / distance : 0
        if elevationPerKm > 30 && hrPercentage >= 0.70 {
            return .hillTraining
        }
        
        // Step 7: Aerobic classifications
        if physioIntensity == .aerobicEndurance {
            return .aerobicEndurance
        }
        
        if physioIntensity == .aerobicBase {
        return .easyBase
        }
        
        // Default fallback based on HR
        // This ensures we don't mislabel runs
        switch physioIntensity {
        case .recovery:
            return .recovery
        case .aerobicBase:
            return .easyBase
        case .aerobicEndurance:
            return .aerobicEndurance
        case .tempo:
            return .tempo
        case .threshold:
            return .tempo
        case .vo2Max, .anaerobic:
            return .speedWork
        }
    }
    
    private func calculatePaceVariation(_ splits: [RunSplit]) -> Double {
        guard splits.count >= 2 else { return 0 }
        let paces = splits.map { $0.pace }
        let avgPace = paces.reduce(0, +) / Double(paces.count)
        guard avgPace > 0 else { return 0 }
        
        let variance = paces.reduce(0) { $0 + pow($1 - avgPace, 2) } / Double(paces.count)
        let stdDev = sqrt(variance)
        return stdDev / avgPace // Coefficient of variation
    }
    
    // MARK: - Effort Assessment
    
    private func assessEffort(_ run: AdvancedRunData, classification: WorkoutClassification) -> EffortAssessment {
        let hrPercentage = Double(run.avgHeartRate) / Double(userProfile.maxHeartRate)
        let expectedZones = classification.targetHRZones
        
        var factors: [EffortFactor] = []
        var difficulty: PerceivedDifficulty
        
        // Determine perceived difficulty from HR
        switch hrPercentage {
        case ..<0.60:
            difficulty = .veryEasy
        case 0.60..<0.70:
            difficulty = .easy
        case 0.70..<0.80:
            difficulty = .moderate
        case 0.80..<0.85:
            difficulty = .challenging
        case 0.85..<0.92:
            difficulty = .hard
        case 0.92..<0.97:
            difficulty = .veryHard
        default:
            difficulty = .maximal
        }
        
        // Analyze factors affecting effort
        
        // 1. Heart rate vs expected zone
        let avgZone = determineZone(run.avgHeartRate)
        if avgZone > expectedZones.upperBound {
            factors.append(EffortFactor(
                factor: "Heart rate above target zone",
                impact: .increased,
                description: "HR averaged zone \(avgZone), expected zones \(expectedZones.lowerBound)-\(expectedZones.upperBound)"
            ))
        } else if avgZone < expectedZones.lowerBound {
            factors.append(EffortFactor(
                factor: "Heart rate below target zone",
                impact: .decreased,
                description: "Could push harder in this workout type"
            ))
        }
        
        // 2. Pace consistency
        let paceVariation = calculatePaceVariation(run.splits)
        if paceVariation > 0.20 {
            factors.append(EffortFactor(
                factor: "Inconsistent pacing",
                impact: .increased,
                description: "Pace varied significantly, which is more taxing than steady effort"
            ))
        }
        
        // 3. Duration factor
        if run.duration > 5400 { // > 90 minutes
            factors.append(EffortFactor(
                factor: "Extended duration",
                impact: .increased,
                description: "Runs over 90 minutes require additional glycogen management"
            ))
        }
        
        // 4. Elevation
        if run.elevationGain > run.distance * 20 { // > 20m/km average
            factors.append(EffortFactor(
                factor: "Significant elevation gain",
                impact: .increased,
                description: "\(Int(run.elevationGain))m of climbing adds muscular demand"
            ))
        }
        
        // 5. Cardiac drift
        if let drift = calculateCardiacDrift(run), drift > 0.10 {
            factors.append(EffortFactor(
                factor: "Cardiac drift detected",
                impact: .increased,
                description: "HR increased \(Int(drift * 100))% during the run"
            ))
        }
        
        let explanation = generateEffortExplanation(
            difficulty: difficulty,
            classification: classification,
            factors: factors
        )
        
        return EffortAssessment(
            perceivedDifficulty: difficulty,
            explanation: explanation,
            factors: factors
        )
    }
    
    private func generateEffortExplanation(difficulty: PerceivedDifficulty, classification: WorkoutClassification, factors: [EffortFactor]) -> String {
        var explanation = "This \(classification.rawValue.lowercased()) felt \(difficulty.rawValue.lowercased())"
        
        let increasingFactors = factors.filter { $0.impact == .increased }
        let decreasingFactors = factors.filter { $0.impact == .decreased }
        
        if !increasingFactors.isEmpty {
            let reasons = increasingFactors.map { $0.factor.lowercased() }.joined(separator: " and ")
            explanation += " due to \(reasons)."
        } else if !decreasingFactors.isEmpty {
            explanation += ", with room to push harder."
        } else {
            explanation += ", matching expectations for this workout type."
        }
        
        return explanation
    }
    
    // MARK: - Pace Analysis
    
    private func analyzePace(_ run: AdvancedRunData) -> PaceAnalysis {
        let avgPace = run.pace
        let paceVariation = calculatePaceVariation(run.splits)
        
        let variability: PaceVariability
        switch paceVariation {
        case ..<0.05:
            variability = .veryConsistent
        case 0.05..<0.10:
            variability = .consistent
        case 0.10..<0.15:
            variability = .moderate
        case 0.15..<0.25:
            variability = .variable
        default:
            variability = .erratic
        }
        
        let consistencyScore = max(0, 100 - paceVariation * 500)
        
        // Split analysis
        let splitAnalysis = analyzeSplits(run.splits)
        
        // Compare to goal pace if applicable
        var targetComparison: String? = nil
        if let goal = activeGoal {
            let targetPace = goal.targetPace
            let paceDiff = avgPace - targetPace
            if abs(paceDiff) < 10 {
                targetComparison = "Right on target pace for your \(goal.goalType.displayName) goal"
            } else if paceDiff > 0 {
                targetComparison = "\(Int(paceDiff)) sec/km slower than goal pace"
            } else {
                targetComparison = "\(Int(-paceDiff)) sec/km faster than goal pace"
            }
        }
        
        return PaceAnalysis(
            averagePace: avgPace,
            variability: variability,
            consistencyScore: consistencyScore,
            splitAnalysis: splitAnalysis,
            targetComparison: targetComparison
        )
    }
    
    private func analyzeSplits(_ splits: [RunSplit]) -> String {
        guard splits.count >= 2 else { return "Not enough splits for analysis" }
        
        let firstHalfPaces = splits.prefix(splits.count / 2).map { $0.pace }
        let secondHalfPaces = splits.suffix(splits.count / 2).map { $0.pace }
        
        let firstHalfAvg = firstHalfPaces.reduce(0, +) / Double(firstHalfPaces.count)
        let secondHalfAvg = secondHalfPaces.reduce(0, +) / Double(secondHalfPaces.count)
        
        let diff = secondHalfAvg - firstHalfAvg
        
        if abs(diff) < 5 {
            return "Even pacing throughout - excellent execution"
        } else if diff > 15 {
            return "Positive split: slowed \(Int(diff)) sec/km in second half - consider more conservative start"
        } else if diff > 5 {
            return "Slight positive split: naturally slowed in the back half"
        } else if diff < -15 {
            return "Strong negative split: \(Int(-diff)) sec/km faster finish - great tactical running"
        } else {
            return "Slight negative split - controlled progression"
        }
    }
    
    // MARK: - Heart Rate Analysis
    
    private func analyzeHeartRate(_ run: AdvancedRunData) -> HeartRateAnalysis {
        let avgHR = run.avgHeartRate
        let maxHR = run.maxHeartRate
        let userMaxHR = userProfile.maxHeartRate
        let percentOfMax = Double(avgHR) / Double(userMaxHR) * 100
        
        // Zone distribution
        var zoneDistribution: [Int: Double] = [:]
        let totalZoneTime = run.heartRateZones.reduce(0) { $0 + $1.duration }
        for zone in run.heartRateZones {
            zoneDistribution[zone.zone] = totalZoneTime > 0 ? (zone.duration / totalZoneTime) * 100 : 0
        }
        
        // Dominant zone
        let dominantZone = run.heartRateZones.max(by: { $0.duration < $1.duration })?.zone ?? 2
        
        // Cardiac drift
        let cardiacDrift = calculateCardiacDrift(run)
        
        // Aerobic decoupling
        let decoupling = calculateAerobicDecoupling(run)
        
        // Identify limitations
        let limitation = identifyHeartRateLimitation(
            avgHR: avgHR,
            percentOfMax: percentOfMax,
            pace: run.pace,
            zoneDistribution: zoneDistribution,
            cardiacDrift: cardiacDrift,
            decoupling: decoupling
        )
        
        // Generate interpretation
        let interpretation = generateHRInterpretation(
            dominantZone: dominantZone,
            percentOfMax: percentOfMax,
            cardiacDrift: cardiacDrift,
            limitation: limitation
        )
        
        return HeartRateAnalysis(
            averageHR: avgHR,
            maxHR: maxHR,
            percentOfMaxHR: percentOfMax,
            dominantZone: dominantZone,
            zoneDistribution: zoneDistribution,
            cardiacDrift: cardiacDrift,
            aerobicDecoupling: decoupling,
            interpretation: interpretation,
            limitationIdentified: limitation
        )
    }
    
    private func calculateCardiacDrift(_ run: AdvancedRunData) -> Double? {
        // Need heart rate series to calculate drift
        let hrSeries = run.heartRateSeries
        guard hrSeries.count >= 10 else { return nil }
        
        let midpoint = hrSeries.count / 2
        let firstHalf = hrSeries.prefix(midpoint)
        let secondHalf = hrSeries.suffix(midpoint)
        
        let firstHalfAvg = Double(firstHalf.reduce(0) { $0 + $1.bpm }) / Double(firstHalf.count)
        let secondHalfAvg = Double(secondHalf.reduce(0) { $0 + $1.bpm }) / Double(secondHalf.count)
        
        guard firstHalfAvg > 0 else { return nil }
        return (secondHalfAvg - firstHalfAvg) / firstHalfAvg
    }
    
    private func calculateAerobicDecoupling(_ run: AdvancedRunData) -> Double? {
        // Aerobic decoupling = % difference between pace:HR ratio in first vs second half
        guard run.splits.count >= 4 else { return nil }
        
        let midpoint = run.splits.count / 2
        let firstHalfSplits = run.splits.prefix(midpoint)
        let secondHalfSplits = run.splits.suffix(midpoint)
        
        let firstHalfPaceHRRatio = firstHalfSplits.reduce(0) { acc, split in
            acc + (split.heartRate > 0 ? split.pace / Double(split.heartRate) : 0)
        } / Double(firstHalfSplits.count)
        
        let secondHalfPaceHRRatio = secondHalfSplits.reduce(0) { acc, split in
            acc + (split.heartRate > 0 ? split.pace / Double(split.heartRate) : 0)
        } / Double(secondHalfSplits.count)
        
        guard firstHalfPaceHRRatio > 0 else { return nil }
        return ((secondHalfPaceHRRatio - firstHalfPaceHRRatio) / firstHalfPaceHRRatio) * 100
    }
    
    private func identifyHeartRateLimitation(
        avgHR: Int,
        percentOfMax: Double,
        pace: Double,
        zoneDistribution: [Int: Double],
        cardiacDrift: Double?,
        decoupling: Double?
    ) -> HeartRateLimitation? {
        // Check for overexertion
        let zone5Time = zoneDistribution[5] ?? 0
        if zone5Time > 30 && percentOfMax > 92 {
            return .overexertion
        }
        
        // Check for cardiac drift issues
        if let drift = cardiacDrift, drift > 0.15 {
            return .cardiacDriftHigh
        }
        
        // Check for aerobic base issues
        // High HR for relatively slow pace suggests weak aerobic base
        if percentOfMax > 80 && pace > 360 { // 6 min/km
            return .aerobicBaseWeak
        }
        
        // Check for decoupling (pace slows while HR stays high)
        if let decouple = decoupling, decouple > 5 {
            return .aerobicBaseWeak
        }
        
        return nil
    }
    
    private func generateHRInterpretation(
        dominantZone: Int,
        percentOfMax: Double,
        cardiacDrift: Double?,
        limitation: HeartRateLimitation?
    ) -> String {
        var interpretation = "Primarily trained in Zone \(dominantZone) "
        
        switch dominantZone {
        case 1:
            interpretation += "(Recovery) - light effort promoting active recovery."
        case 2:
            interpretation += "(Aerobic Base) - building cardiovascular foundation efficiently."
        case 3:
            interpretation += "(Tempo) - developing lactate threshold and running economy."
        case 4:
            interpretation += "(Threshold) - pushing lactate clearance capacity."
        case 5:
            interpretation += "(VO2 Max) - maximizing oxygen uptake capability."
        default:
            interpretation += "- varied intensity throughout."
        }
        
        if let drift = cardiacDrift, drift > 0.10 {
            interpretation += " Cardiac drift of \(Int(drift * 100))% suggests some fatigue accumulated."
        }
        
        if let limit = limitation {
            interpretation += " \(limit.rawValue) detected."
        }
        
        return interpretation
    }
    
    private func determineZone(_ heartRate: Int) -> Int {
        let zones = userProfile.getHeartRateZones()
        return zones.zoneFor(heartRate: heartRate)
    }
    
    // MARK: - Insight Generation
    
    private func generateInsight(
        run: AdvancedRunData,
        classification: WorkoutClassification,
        effort: EffortAssessment,
        pace: PaceAnalysis,
        hr: HeartRateAnalysis
    ) -> (title: String, body: String, takeaways: [String]) {
        var title: String
        var body: String
        var takeaways: [String] = []
        
        // Title based on classification and effort
        switch (classification, effort.perceivedDifficulty) {
        case (.recovery, _):
            title = "Active Recovery Complete 🌱"
        case (.easyBase, .veryEasy), (.easyBase, .easy):
            title = "Solid Base Building 💪"
        case (.easyBase, _):
            title = "Easy Run (Push Lighter Next Time)"
        case (.aerobicEndurance, _):
            title = "Aerobic Engine Development 🔥"
        case (.tempo, .challenging), (.tempo, .hard):
            title = "Tempo Effort Nailed 🎯"
        case (.tempo, _):
            title = "Tempo Run Complete"
        case (.intervals, _):
            title = "Speed Session Complete ⚡"
        case (.longRun, _):
            title = "Long Run Achievement 🏆"
        case (.speedWork, _):
            title = "Speed Development 🚀"
        case (.hillTraining, _):
            title = "Hill Strength Builder 🏔️"
        case (.race, _):
            title = "Race Effort! 🏁"
        }
        
        // Generate body text
        body = generateInsightBody(run: run, classification: classification, effort: effort, hr: hr)
        
        // Generate takeaways
        takeaways = generateTakeaways(run: run, classification: classification, effort: effort, pace: pace, hr: hr)
        
        return (title, body, takeaways)
    }
    
    private func generateInsightBody(
        run: AdvancedRunData,
        classification: WorkoutClassification,
        effort: EffortAssessment,
        hr: HeartRateAnalysis
    ) -> String {
        var body = ""
        
        // Base description
        body = "Your \(RunCoachingFormatter.formatDistance(run.distance)) \(classification.rawValue.lowercased()) "
        body += "at \(RunCoachingFormatter.formatPaceWithUnit(run.pace)) "
        
        // Effort context
        if let limitation = hr.limitationIdentified {
            switch limitation {
            case .aerobicBaseWeak:
                body += "showed your heart rate running higher than expected for this pace. "
                body += "This typically indicates your aerobic base needs strengthening—your body is working harder than it needs to because it's not efficiently using oxygen at this effort level. "
                body += "The good news: consistent Zone 2 training will improve this significantly over 4-8 weeks."
                
            case .cardiacDriftHigh:
                body += "experienced notable cardiac drift—your heart rate climbed as the run progressed while maintaining pace. "
                body += "This is often caused by dehydration, heat, or insufficient base fitness for this duration. "
                body += "Try hydrating better before long runs and building duration gradually."
                
            case .overexertion:
                body += "pushed into maximum effort territory for extended periods. "
                body += "While occasional hard efforts drive adaptation, too much time at max HR stresses your body significantly. "
                body += "Make sure your next run is genuinely easy to allow proper recovery."
                
            case .lactateThresholdLow:
                body += "suggested your lactate threshold may be limiting performance. "
                body += "When we can't clear lactate efficiently, that burning sensation forces us to slow down. "
                body += "Tempo runs at comfortably hard effort will push this threshold higher."
                
            default:
                body += "completed successfully. "
            }
        } else {
            // No limitation - positive feedback
            switch classification {
            case .easyBase, .recovery:
                body += "was executed well within aerobic zones. "
                body += "This type of run builds your cardiovascular foundation without creating excessive fatigue. "
                body += "The key is consistency—these runs compound over time."
                
            case .tempo:
                body += "challenged your lactate threshold effectively. "
                body += "Running at this 'comfortably hard' effort teaches your body to clear lactate more efficiently, "
                body += "which directly translates to faster race paces."
                
            case .intervals, .speedWork:
                body += "targeted your anaerobic capacity and running economy. "
                body += "High-intensity efforts like this improve your body's ability to produce energy quickly "
                body += "and make faster paces feel more sustainable."
                
            case .longRun:
                body += "built endurance and taught your body to burn fat efficiently. "
                body += "Long runs are where aerobic adaptations happen—you're literally growing more capillaries "
                body += "and mitochondria to transport and use oxygen."
                
            default:
                body += "was completed successfully. "
            }
        }
        
        return body
    }
    
    private func generateTakeaways(
        run: AdvancedRunData,
        classification: WorkoutClassification,
        effort: EffortAssessment,
        pace: PaceAnalysis,
        hr: HeartRateAnalysis
    ) -> [String] {
        var takeaways: [String] = []
        
        // Classification-specific takeaway
        takeaways.append("\(classification.trainingBenefit.rawValue) benefit: \(classification.description)")
        
        // Pace takeaway
        if let targetComparison = pace.targetComparison {
            takeaways.append(targetComparison)
        }
        
        // HR zone takeaway
        let zone5Time = hr.zoneDistribution[5] ?? 0
        let zone4Time = hr.zoneDistribution[4] ?? 0
        let highIntensity = zone4Time + zone5Time
        
        if highIntensity > 20 {
            takeaways.append("\(Int(highIntensity))% time in high intensity zones (Zone 4-5)")
        }
        
        // Limitation takeaway
        if let limitation = hr.limitationIdentified {
            takeaways.append("Focus area: \(limitation.recommendation)")
        }
        
        // Split takeaway if notable
        if pace.variability == .variable || pace.variability == .erratic {
            takeaways.append("Consider working on even pacing for better efficiency")
        }
        
        return takeaways
    }
    
    // MARK: - Warning Generation
    
    private func generateWarnings(_ run: AdvancedRunData, hrAnalysis: HeartRateAnalysis) -> [CoachingWarning] {
        var warnings: [CoachingWarning] = []
        
        // Check for excessive high HR zone time
        let zone5Time = hrAnalysis.zoneDistribution[5] ?? 0
        let zone4Time = hrAnalysis.zoneDistribution[4] ?? 0
        let highIntensityTime = zone4Time + zone5Time
        
        if highIntensityTime > 40 {
            warnings.append(CoachingWarning(
                type: .highHRExposure,
                severity: .warning,
                title: "Extended High Intensity",
                message: "\(Int(highIntensityTime))% of this run was in Zone 4-5. Frequent high-intensity exposure without adequate recovery can lead to overtraining.",
                recommendation: "Ensure your next 2-3 runs are genuinely easy (Zone 1-2) before another hard session."
            ))
        }
        
        // Check cardiac drift
        if let drift = hrAnalysis.cardiacDrift, drift > 0.15 {
            warnings.append(CoachingWarning(
                type: .paceHRMismatch,
                severity: .caution,
                title: "Significant Cardiac Drift",
                message: "Heart rate increased \(Int(drift * 100))% during the run while pace remained steady. This may indicate dehydration or accumulated fatigue.",
                recommendation: "Hydrate well before and during runs. If this persists, consider additional recovery time."
            ))
        }
        
        // Check overtraining risk based on weekly load
        if overtrainingRisk > 70 {
            warnings.append(CoachingWarning(
                type: .overtraining,
                severity: .critical,
                title: "Overtraining Risk Elevated",
                message: "Your recent training load combined with this run puts you at elevated overtraining risk.",
                recommendation: "Take 1-2 complete rest days and prioritize sleep and nutrition."
            ))
        }
        
        return warnings
    }
    
    // MARK: - Performance Score
    
    private func calculatePerformanceScore(_ run: AdvancedRunData, classification: WorkoutClassification) -> Double {
        var score = 50.0
        
        // Did they hit the right zones for this workout type?
        let expectedZones = classification.targetHRZones
        let avgZone = determineZone(run.avgHeartRate)
        
        if expectedZones.contains(avgZone) {
            score += 20
        } else if abs(avgZone - expectedZones.lowerBound) <= 1 || abs(avgZone - expectedZones.upperBound) <= 1 {
            score += 10
        }
        
        // Pace consistency
        let paceVariation = calculatePaceVariation(run.splits)
        if classification != .intervals {
            if paceVariation < 0.05 {
                score += 15
            } else if paceVariation < 0.10 {
                score += 10
            } else if paceVariation < 0.15 {
                score += 5
            }
        } else {
            // For intervals, variation is expected
            if paceVariation > 0.15 {
                score += 10
            }
        }
        
        // Completed intended duration/distance
        score += 15 // Assume completion
        
        return min(100, score)
    }
    
    // MARK: - Goal Contribution
    
    private func calculateGoalContribution(_ run: AdvancedRunData, classification: WorkoutClassification) -> GoalContribution? {
        guard let goal = activeGoal else { return nil }
        
        let contributionType: ContributionType
        let percentage: Double
        var explanation: String
        
        switch classification {
        case .easyBase, .aerobicEndurance:
            contributionType = .buildingBase
            percentage = 15
            explanation = "Building the aerobic foundation essential for \(goal.goalType.displayName) success"
            
        case .tempo:
            contributionType = .speedDevelopment
            percentage = 25
            explanation = "Improving lactate threshold directly benefits \(goal.goalType.displayName) pace"
            
        case .intervals, .speedWork:
            contributionType = .speedDevelopment
            percentage = 30
            explanation = "Developing speed and VO2 max for faster \(goal.goalType.displayName) times"
            
        case .longRun:
            if goal.goalType.distance >= 10 {
                contributionType = .directProgress
                percentage = 35
                explanation = "Long runs are crucial for \(goal.goalType.displayName) endurance"
            } else {
                contributionType = .buildingBase
                percentage = 20
                explanation = "Building endurance beyond goal distance creates confidence"
            }
            
        case .recovery:
            contributionType = .recovery
            percentage = 10
            explanation = "Active recovery enables harder training and adaptation"
            
        default:
            contributionType = .maintenance
            percentage = 15
            explanation = "Contributing to overall fitness for \(goal.goalType.displayName)"
        }
        
        return GoalContribution(
            goal: goal,
            contributionType: contributionType,
            percentageTowardsGoal: percentage,
            estimatedTimeToGoal: calculateEstimatedTimeToGoal(goal),
            explanation: explanation
        )
    }
    
    private func calculateEstimatedTimeToGoal(_ goal: RunningTimeGoal) -> Int? {
        guard let currentBest = goal.currentBestTime else { return nil }
        let improvement = currentBest - goal.targetTime
        guard improvement > 0 else { return 0 }
        
        // Rough estimate: ~1-2% improvement per week with proper training
        let weeklyImprovement = currentBest * 0.015
        let weeksNeeded = improvement / weeklyImprovement
        
        return Int(weeksNeeded * 7)
    }
    
    // MARK: - Next Run Recommendation (Data-Driven)
    
    func generateNextRunRecommendation() async {
        guard let service = advancedRunningService else { return }
        
        let recentRuns = Array(service.recentRuns)
        
        // ALWAYS generate the coaching output for upcomingRuns (next 3 runs preview)
        // This is needed regardless of whether we use a scheduled workout or not
        let coaching = physiologicalEngine.generateCoaching(
            for: recentRuns.first, // Most recent run for context
            userHistory: recentRuns
        )
        
        // PRIORITY 1: Check if there's a scheduled workout from the training plan
        // that hasn't been completed yet. This ensures "Your next run" doesn't
        // advance at midnight before the user has done their run.
        if let scheduledWorkout = getNextScheduledWorkout() {
            let recommendation = createRecommendationFromScheduledWorkout(scheduledWorkout)
            await MainActor.run {
                self.nextRunRecommendation = recommendation
                // Still set coachingOutput so upcomingRuns (next 3 runs) is available
                self.coachingOutput = coaching
                self.aerobicBaseStatus = self.mapPhaseToAerobicStatus(coaching.phase)
            }
            return
        }
        
        // PRIORITY 2: Fall back to physiological/data-driven recommendation
        // if there's no training plan or all scheduled workouts are completed
        
        // Convert coaching output to NextRunRecommendation
        let prescription = coaching.nextRunPrescription
        
        // Map workout type
        let workoutType: WorkoutClassification
        switch prescription.workoutType {
        case .recovery:
            workoutType = .recovery
        case .easyRecovery:
            workoutType = .recovery
        case .easyBase:
            workoutType = .easyBase
        case .aerobicEndurance:
            workoutType = .aerobicEndurance
        case .tempo:
            workoutType = .tempo
        case .intervals:
            workoutType = .intervals
        case .longRun:
            workoutType = .longRun
        }
        
        // Create recommendation with ACTUAL data-driven values
        let recommendation = createDataDrivenRecommendation(
            type: workoutType,
            prescription: prescription,
            coaching: coaching
        )
        
        await MainActor.run {
            self.nextRunRecommendation = recommendation
            self.coachingOutput = coaching
            self.aerobicBaseStatus = self.mapPhaseToAerobicStatus(coaching.phase)
        }
    }
    
    /// Creates a NextRunRecommendation from a scheduled TrainingDay
    private func createRecommendationFromScheduledWorkout(_ workout: TrainingDay) -> NextRunRecommendation {
        let calendar = localCalendar
        let isToday = calendar.isDateInToday(workout.date)
        let isTomorrow = calendar.isDateInTomorrow(workout.date)
        
        // Build rationale based on when the workout is scheduled
        var rationale: String
        if isToday {
            rationale = "Today's scheduled workout from your training plan."
        } else if isTomorrow {
            rationale = "Tomorrow's scheduled workout. Today's workout is complete!"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEEE"
            let dayName = formatter.string(from: workout.date)
            rationale = "Next scheduled workout on \(dayName) from your training plan."
        }
        
        // Add workout-specific context
        if !workout.workoutDescription.isEmpty {
            rationale += " " + workout.workoutDescription
        }
        
        return NextRunRecommendation(
            workoutType: workout.workoutType,
            suggestedDistance: workout.targetDistance...workout.targetDistance,
            suggestedDuration: workout.targetDuration...workout.targetDuration,
            targetPaceRange: workout.targetPaceRange.min...workout.targetPaceRange.max,
            targetHRZone: workout.targetHRZone.min...workout.targetHRZone.max,
            priority: isToday ? .essential : .recommended,
            rationale: rationale,
            detailedDescription: workout.detailedInstructions.isEmpty ? workout.workoutType.description : workout.detailedInstructions,
            warmupSuggestion: workout.warmup.isEmpty ? getWarmupSuggestion(workout.workoutType) : workout.warmup,
            cooldownSuggestion: workout.cooldown.isEmpty ? getCooldownSuggestion(workout.workoutType) : workout.cooldown,
            alternatives: getAlternatives(workout.workoutType)
        )
    }
    
    /// Maps training phase to aerobic status for UI consistency
    private func mapPhaseToAerobicStatus(_ phase: TrainingPhaseType) -> AerobicBaseStatus {
        switch phase {
        case .base:
            return .needsDevelopment
        case .build:
            return .developing
        case .sharpen, .race:
            return .adequate
        case .recovery:
            return .developing
        }
    }
    
    /// Creates a recommendation using ACTUAL user data from the coaching engine
    private func createDataDrivenRecommendation(
        type: WorkoutClassification,
        prescription: NextRunPrescriptionOutput,
        coaching: CoachingOutput
    ) -> NextRunRecommendation {
        // Get base parameters
        let (distRange, durRange, paceRange, _) = getWorkoutParameters(type)
        
        // Build detailed description from coaching
        var detailedDescription = type.description
        detailedDescription += "\n\n"
        detailedDescription += "💓 Target: \(prescription.formattedHRBand)\n"
        if let runWalk = prescription.runWalkInstruction {
            detailedDescription += "🚶 \(runWalk)\n"
        }
        detailedDescription += "📊 Based on your actual run data (confidence: \(Int(coaching.confidence * 100))%)"
        
        return NextRunRecommendation(
            workoutType: type,
            suggestedDistance: distRange,
            suggestedDuration: durRange,
            targetPaceRange: paceRange,
            targetHRZone: prescription.hrBand.lowerBound...prescription.hrBand.upperBound,
                priority: .recommended,
            rationale: prescription.rationale,
            detailedDescription: detailedDescription,
            warmupSuggestion: getWarmupSuggestion(type),
            cooldownSuggestion: getCooldownSuggestion(type),
            alternatives: getAlternatives(type),
            smartDistance: prescription.distance,
            smartDuration: prescription.duration,
            smartHRTarget: prescription.hrBand,
            userTypicalEasyDistance: prescription.userTypicalDistance,
            userTypicalEasyHR: prescription.userTypicalHR,
            smartPaceRange: nil,
            distanceRationale: prescription.rationale
        )
    }
    
    /// Legacy create recommendation (fallback)
    private func createRecommendation(type: WorkoutClassification, priority: RecommendationPriority, rationale: String) -> NextRunRecommendation {
        let (distRange, durRange, paceRange, hrZone) = getWorkoutParameters(type)
        
        return NextRunRecommendation(
            workoutType: type,
            suggestedDistance: distRange,
            suggestedDuration: durRange,
            targetPaceRange: paceRange,
            targetHRZone: hrZone,
            priority: priority,
            rationale: rationale,
            detailedDescription: type.description,
            warmupSuggestion: getWarmupSuggestion(type),
            cooldownSuggestion: getCooldownSuggestion(type),
            alternatives: getAlternatives(type)
        )
    }
    
    private func getWorkoutParameters(_ type: WorkoutClassification) -> (ClosedRange<Double>, ClosedRange<Int>, ClosedRange<Double>, ClosedRange<Int>) {
        // Get actual user paces from HealthKit data
        let recentRuns = advancedRunningService?.recentRuns ?? []
        
        // Find the user's current best pace and typical easy pace from actual data
        let currentBestPace: Double
        let typicalEasyPace: Double
        
        if !recentRuns.isEmpty {
            // Best pace from recent runs
            currentBestPace = recentRuns.min(by: { $0.pace < $1.pace })?.pace ?? 360.0
            
            // Easy pace: look for runs where HR < 75% max or slower paced runs
            let maxHR = Double(userProfile.maxHeartRate)
            let easyRuns = recentRuns.filter { run in
                if run.avgHeartRate > 0 && maxHR > 0 {
                    return Double(run.avgHeartRate) < maxHR * 0.75
                }
                return run.pace > currentBestPace * 1.15
            }
            
            if !easyRuns.isEmpty {
                typicalEasyPace = easyRuns.reduce(0) { $0 + $1.pace } / Double(easyRuns.count)
            } else {
                // Default easy pace: 25% slower than best
                typicalEasyPace = currentBestPace * 1.25
            }
        } else {
            // Default values if no data
            currentBestPace = 360.0 // 6:00/km
            typicalEasyPace = 450.0 // 7:30/km
        }
        
        // Calculate realistic pace zones based on actual performance
        // Recovery: 35-45% slower than best (very easy)
        let recoveryPace = currentBestPace * 1.40
        
        // Easy: around user's typical easy pace
        let easyPaceMin = typicalEasyPace * 0.97
        let easyPaceMax = typicalEasyPace * 1.05
        
        // Tempo: 8-12% slower than best (comfortably hard)
        let tempoPaceMin = currentBestPace * 1.05
        let tempoPaceMax = currentBestPace * 1.12
        
        // Intervals: at or slightly faster than best
        let intervalPaceMin = currentBestPace * 0.92
        let intervalPaceMax = currentBestPace * 0.98
        
        switch type {
        case .recovery:
            return (3.0...5.0, 20...30, recoveryPace...(recoveryPace * 1.1), 1...1)
        case .easyBase:
            return (5.0...8.0, 30...50, easyPaceMin...easyPaceMax, 1...2)
        case .aerobicEndurance:
            return (6.0...10.0, 40...60, (typicalEasyPace * 0.95)...(typicalEasyPace * 1.0), 2...3)
        case .tempo:
            return (5.0...8.0, 25...40, tempoPaceMin...tempoPaceMax, 3...4)
        case .intervals:
            return (4.0...6.0, 30...45, intervalPaceMin...intervalPaceMax, 4...5)
        case .longRun:
            return (12.0...20.0, 60...120, easyPaceMin...easyPaceMax, 2...3)
        case .speedWork:
            return (4.0...6.0, 25...40, (currentBestPace * 0.88)...(currentBestPace * 0.95), 4...5)
        case .hillTraining:
            return (5.0...8.0, 30...45, tempoPaceMin...(typicalEasyPace * 0.98), 3...4)
        case .race:
            return (5.0...42.2, 20...240, (currentBestPace * 0.95)...(currentBestPace * 1.02), 3...5)
        }
    }
    
    private func getWarmupSuggestion(_ type: WorkoutClassification) -> String {
        switch type {
        case .recovery, .easyBase:
            return "Start walking, then ease into your run. No formal warmup needed."
        case .aerobicEndurance, .longRun:
            return "5-10 minutes very easy jogging, then settle into target pace."
        case .tempo:
            return "10-15 min easy jog, dynamic stretches, 4 strides to wake up your legs."
        case .intervals, .speedWork:
            return "15 min easy jog, dynamic stretches, leg swings, 4-6 progressive strides."
        case .hillTraining:
            return "10-15 min easy jog on flat ground, include some walking lunges."
        case .race:
            return "15-20 min easy jog, dynamic stretches, 4-6 strides finishing 5 min before start."
        }
    }
    
    private func getCooldownSuggestion(_ type: WorkoutClassification) -> String {
        switch type {
        case .recovery, .easyBase:
            return "Walk for 5 minutes, light stretching optional."
        case .aerobicEndurance, .longRun:
            return "5-10 min very easy jog slowing to walk, followed by stretching."
        case .tempo, .intervals, .speedWork:
            return "10-15 min easy jog, walk until heart rate drops, full stretching routine."
        case .hillTraining:
            return "10 min easy jog on flat, foam rolling for quads and calves."
        case .race:
            return "Walk until recovered, hydrate, light stretching when ready."
        }
    }
    
    private func getAlternatives(_ type: WorkoutClassification) -> [WorkoutClassification] {
        switch type {
        case .recovery:
            return [.easyBase]
        case .easyBase:
            return [.aerobicEndurance, .recovery]
        case .aerobicEndurance:
            return [.easyBase, .longRun]
        case .tempo:
            return [.aerobicEndurance, .intervals]
        case .intervals:
            return [.tempo, .speedWork]
        case .longRun:
            return [.aerobicEndurance]
        case .speedWork:
            return [.intervals, .tempo]
        case .hillTraining:
            return [.tempo, .aerobicEndurance]
        case .race:
            return []
        }
    }
    
    // MARK: - Weekly Summary
    
    private func calculateWeeklySummary() async {
        guard let service = advancedRunningService else { return }
        
        let calendar = Calendar.current
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let weekRuns = service.recentRuns.filter { $0.date >= weekAgo }
        
        guard !weekRuns.isEmpty else {
            await MainActor.run { self.weeklyTrainingSummary = nil }
            return
        }
        
        // Calculate totals
        let totalDistance = weekRuns.reduce(0) { $0 + $1.distance }
        let totalDuration = weekRuns.reduce(0) { $0 + $1.duration }
        
        // Classify all runs
        let classifications = weekRuns.map { classifyWorkout($0) }
        let totalRuns = Double(classifications.count)
        
        let easyRuns = Double(classifications.filter { $0 == .easyBase || $0 == .recovery || $0 == .aerobicEndurance }.count)
        let moderateRuns = Double(classifications.filter { $0 == .tempo || $0 == .longRun }.count)
        let hardRuns = Double(classifications.filter { $0 == .intervals || $0 == .speedWork }.count)
        
        // Zone distribution
        var zone1Total: TimeInterval = 0
        var zone2Total: TimeInterval = 0
        var zone3Total: TimeInterval = 0
        var zone4Total: TimeInterval = 0
        var zone5Total: TimeInterval = 0
        
        for run in weekRuns {
            for zone in run.heartRateZones {
                switch zone.zone {
                case 1: zone1Total += zone.duration
                case 2: zone2Total += zone.duration
                case 3: zone3Total += zone.duration
                case 4: zone4Total += zone.duration
                case 5: zone5Total += zone.duration
                default: break
                }
            }
        }
        
        // Training load
        let weeklyTSS = weekRuns.reduce(0) { $0 + $1.trainingStress }
        
        // Compare to previous week
        let twoWeeksAgo = calendar.date(byAdding: .day, value: -14, to: Date()) ?? Date()
        let previousWeekRuns = service.recentRuns.filter { $0.date >= twoWeeksAgo && $0.date < weekAgo }
        let previousTSS = previousWeekRuns.reduce(0) { $0 + $1.trainingStress }
        let loadChange = previousTSS > 0 ? ((weeklyTSS - previousTSS) / previousTSS) * 100 : 0
        
        // Determine balance
        let highIntensityPercent = totalRuns > 0 ? (hardRuns / totalRuns) * 100 : 0
        let trainingBalance: TrainingBalance
        
        if weekRuns.count < 2 {
            trainingBalance = .undertrained
        } else if highIntensityPercent > 40 {
            trainingBalance = .tooHard
        } else if highIntensityPercent < 10 && weekRuns.count >= 4 {
            trainingBalance = .tooEasy
        } else if easyRuns / totalRuns > 0.6 && hardRuns / totalRuns < 0.3 {
            trainingBalance = .optimal
        } else if loadChange > 30 {
            trainingBalance = .overtrained
        } else {
            trainingBalance = .optimal
        }
        
        // Generate recommendations
        var recommendations: [String] = []
        if highIntensityPercent > 30 {
            recommendations.append("Add more easy runs to support recovery")
        }
        if totalDistance < userProfile.weeklyRunningGoalKm * 0.8 {
            recommendations.append("Volume is below target—try adding another easy run")
        }
        if zone2Total < totalDuration * 0.5 {
            recommendations.append("Increase Zone 2 time for better aerobic development")
        }
        
        let summary = WeeklyTrainingSummary(
            weekStartDate: weekAgo,
            weekEndDate: Date(),
            totalDistance: totalDistance,
            totalDuration: totalDuration,
            numberOfRuns: weekRuns.count,
            easyRunPercentage: totalRuns > 0 ? (easyRuns / totalRuns) * 100 : 0,
            moderateRunPercentage: totalRuns > 0 ? (moderateRuns / totalRuns) * 100 : 0,
            hardRunPercentage: totalRuns > 0 ? (hardRuns / totalRuns) * 100 : 0,
            zone1Time: zone1Total,
            zone2Time: zone2Total,
            zone3Time: zone3Total,
            zone4Time: zone4Total,
            zone5Time: zone5Total,
            weeklyTSS: weeklyTSS,
            loadChange: loadChange,
            isProgressiveOverload: loadChange > 5 && loadChange < 20,
            trainingBalance: trainingBalance,
            recommendations: recommendations
        )
        
        await MainActor.run {
            self.weeklyTrainingSummary = summary
        }
    }
    
    // MARK: - Overtraining Assessment (Trend-Based)
    
    /// Assesses overtraining risk using TRENDS, not single runs
    /// Only flags "High Risk" when trend-based overload is detected
    private func assessOvertrainingRisk() async {
        guard let summary = weeklyTrainingSummary, let service = advancedRunningService else {
            await MainActor.run { self.overtrainingRisk = 0 }
            return
        }
        
        // Use physiological engine for trend-based assessment
        let recentRuns = Array(service.recentRuns.prefix(14))
        let assessment = physiologicalEngine.assessTrainingLoadSafety(
            recentRuns: recentRuns,
            weeklyTrends: [summary]
        )
        
        // Convert assessment to risk percentage
        let risk: Double
        switch assessment.status {
        case .optimal:
            risk = max(0, 30 - assessment.safetyScore * 0.3) // 0-30 range
        case .elevated:
            risk = 30 + (100 - assessment.safetyScore) * 0.4 // 30-50 range
        case .high:
            risk = 50 + (100 - assessment.safetyScore) * 0.3 // 50-80 range
        case .critical:
            risk = 80 + (100 - assessment.safetyScore) * 0.2 // 80-100 range
        }
        
        await MainActor.run {
            self.overtrainingRisk = min(100, risk)
            self.trainingLoadAssessment = assessment
        }
    }
    
    // MARK: - Weekly Plan
    
    private func buildWeeklyPlan() async {
        guard let _ = activeGoal else {
            await MainActor.run { self.trainingPlanWeek = [] }
            return
        }
        
        var plan: [PlannedWorkout] = []
        let calendar = localCalendar
        let today = calendar.startOfDay(for: Date())
        let weekStart = startOfWeek(for: today, calendar: calendar)
        
        // Build 7-day plan
        for dayOffset in 0..<7 {
            guard let date = calendar.date(byAdding: .day, value: dayOffset, to: weekStart) else { continue }
            let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
            
            let workout: WorkoutClassification
            let isRestDay: Bool
            
            switch weekday {
            case 1: // Sunday - Long Run
                workout = .longRun
                isRestDay = false
            case 2: // Monday - Recovery or Rest
                workout = .recovery
                isRestDay = true
            case 3: // Tuesday - Quality
                workout = .tempo
                isRestDay = false
            case 4: // Wednesday - Easy
                workout = .easyBase
                isRestDay = false
            case 5: // Thursday - Quality
                workout = .intervals
                isRestDay = false
            case 6: // Friday - Easy/Rest
                workout = .recovery
                isRestDay = false
            case 7: // Saturday - Easy
                workout = .aerobicEndurance
                isRestDay = false
            default:
                workout = .easyBase
                isRestDay = false
            }
            
            let (distRange, durRange, paceRange, hrZone) = getWorkoutParameters(workout)
            
            let runMatch = matchRun(on: date, from: advancedRunningService?.recentRuns ?? [], calendar: calendar)
            
            plan.append(PlannedWorkout(
                date: date,
                workoutType: workout,
                suggestedDistance: distRange,
                suggestedDuration: durRange,
                targetPaceRange: paceRange,
                targetHRZone: hrZone,
                isRestDay: isRestDay,
                isCompleted: runMatch != nil,
                actualRunId: runMatch?.id
            ))
        }
        
        await MainActor.run {
            self.trainingPlanWeek = plan
        }
    }
    
    // MARK: - Full Training Plan Generation (Physiological-First)
    
    /// Generate a complete multi-week training plan based on PHYSIOLOGICAL readiness and goal
    /// The plan adapts based on aerobic base status and progression gates
    func generateFullTrainingPlan() async {
        guard let goal = activeGoal, let service = advancedRunningService else {
            await MainActor.run {
                self.fullTrainingPlan = nil
                self.calendarMonths = []
            }
            return
        }
        
        // First, update progression gates with latest data
        let recentRuns = Array(service.recentRuns.prefix(15))
        let progressionEval = physiologicalEngine.evaluateProgressionReadiness(recentRuns: recentRuns)
        
        await MainActor.run {
            self.progressionReadiness = progressionEval
            self.aerobicBaseStatus = self.physiologicalEngine.aerobicBaseStatus
        }
        
        // Assess current fitness with physiological context
        let assessment = assessCurrentFitness(service: service, goal: goal)
        
        let calendar = localCalendar
        
        // Start on local week start so weekdays render correctly and "today" isn't shifted.
        let startDate = startOfWeek(for: calendar.startOfDay(for: Date()), calendar: calendar)
        
        // PHYSIOLOGICAL ADJUSTMENT: Estimate weeks based on aerobic base status
        // If aerobic base needs work, add extra weeks for base building phase
        var estimatedWeeks = assessment.estimatedWeeksToGoal
        
        // Add base building time if needed (this is realistic, not pessimistic)
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        switch aerobicStatus {
        case .needsDevelopment:
            // Need significant base building before any quality work
            estimatedWeeks = max(estimatedWeeks, 10) // Minimum 10 weeks with weak base
        case .developing:
            estimatedWeeks = max(estimatedWeeks, 8) // Minimum 8 weeks
        case .adequate:
            estimatedWeeks = max(estimatedWeeks, 6) // Minimum 6 weeks
        case .strong, .unknown:
            break // Use calculated estimate
        }
        
        let estimatedDate = calendar.date(byAdding: .weekOfYear, value: estimatedWeeks, to: startDate) ?? startDate
        
        // If user set a deadline, use that but warn if unrealistic
        let targetDate = goal.targetDate.map { calendar.startOfDay(for: $0) } ?? estimatedDate
        
        // Ensure the calendar covers the user target date
        let totalWeeks = max(1, (calendar.dateComponents([.weekOfYear], from: startDate, to: targetDate).weekOfYear ?? 0) + 1)
        
        // Generate weeks
        var weeks: [TrainingWeek] = []
        
        for weekNum in 1...totalWeeks {
            guard let weekStart = calendar.date(byAdding: .weekOfYear, value: weekNum - 1, to: startDate),
                  let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart) else { continue }
            
            let phase = determineTrainingPhase(week: weekNum, totalWeeks: totalWeeks)
            let weekMileage = calculateWeeklyMileage(
                week: weekNum,
                totalWeeks: totalWeeks,
                baseMileage: assessment.weeklyMileage,
                planType: assessment.recommendedPlanType,
                phase: phase
            )
            
            let days = generateWeekDays(
                weekNumber: weekNum,
                weekStart: weekStart,
                phase: phase,
                targetMileage: weekMileage,
                goal: goal,
                assessment: assessment
            )
            
            weeks.append(TrainingWeek(
                weekNumber: weekNum,
                startDate: weekStart,
                endDate: weekEnd,
                phase: phase,
                targetMileage: weekMileage,
                focusArea: phase.description,
                days: days,
                weekNotes: generateWeekNotes(week: weekNum, phase: phase, mileage: weekMileage)
            ))
        }
        
        // Mark completed training days based on actual HealthKit runs (local day match).
        let runMap = mapRunsByDay(service.recentRuns, calendar: calendar)
        for w in weeks.indices {
            for d in weeks[w].days.indices {
                let key = calendar.startOfDay(for: weeks[w].days[d].date)
                if let run = runMap[key] {
                    weeks[w].days[d].isCompleted = true
                    weeks[w].days[d].actualRunId = run.id
                }
            }
        }
        
        // Determine current week
        let currentWeek = weeks.firstIndex(where: { $0.isCurrentWeek }) ?? 0
        
        let plan = TrainingCalendarPlan(
            goalId: goal.id,
            goalType: goal.goalType,
            targetTime: goal.targetTime,
            startDate: startDate,
            targetRaceDate: targetDate,
            totalWeeks: totalWeeks,
            currentWeek: currentWeek + 1,
            estimatedGoalAchievementDate: estimatedDate,
            weeks: weeks,
            fitnessAssessment: assessment,
            planType: assessment.recommendedPlanType
        )
        
        // Generate calendar months for display
        let months = generateCalendarMonths(from: plan)
        
        await MainActor.run {
            self.fullTrainingPlan = plan
            self.calendarMonths = months
        }
    }
    
    // MARK: - Fitness Assessment (Physiological-First)
    
    /// Analyzes actual HealthKit run data with HR-FIRST approach
    /// Prioritizes aerobic base status, cardiac drift, and physiological markers
    private func assessCurrentFitness(service: AdvancedRunningService, goal: RunningTimeGoal) -> FitnessAssessment {
        let recentRuns = service.recentRuns
        let calendar = Calendar.current
        
        // Get runs from last 4 weeks for accurate assessment
        let fourWeeksAgo = calendar.date(byAdding: .day, value: -28, to: Date()) ?? Date()
        let relevantRuns = recentRuns.filter { $0.date >= fourWeeksAgo }
        
        // Calculate weekly mileage (average over 4 weeks for stability)
        let totalDistance = relevantRuns.reduce(0) { $0 + $1.distance }
        let weeklyMileage = max(totalDistance / 4, relevantRuns.isEmpty ? 10 : relevantRuns.reduce(0) { $0 + $1.distance })
        
        // Calculate consistency
        let monthAgo = calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        let monthRuns = recentRuns.filter { $0.date >= monthAgo }
        var daysWithRuns = Set<Int>()
        for run in monthRuns {
            let dayOfYear = calendar.ordinality(of: .day, in: .year, for: run.date) ?? 0
            daysWithRuns.insert(dayOfYear)
        }
        let consistencyScore = min(100, Double(daysWithRuns.count) / 12 * 100) // 12 runs/month = 100%
        
        // Analyze actual paces from HealthKit data
        let paceAnalysis = analyzeActualPaces(runs: relevantRuns, goal: goal)
        
        // Use VO2 Max from HealthKit
        let estimatedVO2Max = service.vo2Max > 0 ? service.vo2Max : estimateVO2MaxFromPace(paceAnalysis.currentBestPace)
        
        // PHYSIOLOGICAL ASSESSMENT: Analyze HR response patterns
        let physiologicalStatus = assessPhysiologicalReadiness(runs: relevantRuns, goal: goal)
        
        // Determine fitness level based on PHYSIOLOGICAL markers, not just VO2/mileage
        let fitnessLevel = determineFitnessLevelPhysiological(
            vo2Max: estimatedVO2Max,
            weeklyMileage: weeklyMileage,
            aerobicBaseStatus: physiologicalStatus.aerobicBaseStatus,
            canRunZone2: physiologicalStatus.canMaintainZone2
        )
        
        // Determine plan type based on physiological readiness
        let planType: TrainingPlanType
        switch (fitnessLevel, physiologicalStatus.aerobicBaseStatus) {
        case (_, .needsDevelopment):
            planType = .beginner // Even "fit" runners need base work if aerobic system is weak
        case (.beginner, _):
            planType = .beginner
        case (.intermediate, .developing):
            planType = .beginner // Stay conservative until base is solid
        case (.intermediate, _):
            planType = .intermediate
        case (.advanced, .strong), (.competitive, .strong), (.elite, .strong):
            planType = .advanced
        case (.advanced, _), (.competitive, _), (.elite, _):
            planType = .intermediate // Can't handle advanced load without strong base
        }
        
        // Calculate realistic weeks to goal based on PHYSIOLOGICAL readiness
        let estimatedWeeks = calculatePhysiologicalWeeksToGoal(
            currentBestPace: paceAnalysis.currentBestPace,
            targetPace: goal.targetPace,
            weeklyMileage: weeklyMileage,
            consistencyScore: consistencyScore,
            goalDistance: goal.goalType.distance,
            aerobicBaseStatus: physiologicalStatus.aerobicBaseStatus,
            progressionGatesPassed: physiologicalStatus.progressionGatesPassed
        )
        
        // Identify strengths and improvement areas (physiological focus)
        var strengths: [String] = []
        var improvements: [String] = []
        
        // Aerobic base assessment (MOST IMPORTANT)
        switch physiologicalStatus.aerobicBaseStatus {
        case .strong:
            strengths.append("Strong aerobic base—ready for varied training")
        case .adequate:
            strengths.append("Solid aerobic foundation")
        case .developing:
            improvements.append("Continue building aerobic base with easy running")
        case .needsDevelopment:
            improvements.insert("Priority: Build aerobic base (HR stays high at easy paces)", at: 0)
        case .unknown:
            improvements.append("Need more run data to assess aerobic base")
        }
        
        // Cardiac drift assessment
        if physiologicalStatus.averageCardiacDrift > 12 {
            improvements.append("Reduce cardiac drift—shorten runs or slow down")
        } else if physiologicalStatus.averageCardiacDrift < 8 {
            strengths.append("Good cardiac stability during runs")
        }
        
        // Zone 2 capability
        if physiologicalStatus.canMaintainZone2 {
            strengths.append("Can maintain Zone 2 effort")
        } else {
            improvements.append("Learn to run in Zone 2 (may need walk breaks)")
        }
        
        if weeklyMileage >= 25 {
            strengths.append("Good weekly volume")
        } else {
            improvements.append("Gradually build weekly mileage")
        }
        
        if consistencyScore >= 60 {
            strengths.append("Consistent training")
        } else {
            improvements.append("Improve consistency")
        }
        
        // Check pace gap but contextualize with aerobic base
        let paceGapPercent = (paceAnalysis.currentBestPace - goal.targetPace) / goal.targetPace * 100
        if paceGapPercent <= 5 && physiologicalStatus.aerobicBaseStatus == .strong {
            strengths.append("Very close to goal with solid base!")
        } else if paceGapPercent <= 15 {
            if physiologicalStatus.aerobicBaseStatus == .needsDevelopment {
                improvements.append("Build aerobic base before targeting pace")
            } else {
            strengths.append("Good progress toward goal")
            }
        } else {
            if physiologicalStatus.aerobicBaseStatus != .strong {
                improvements.append("Aerobic base first, then race pace fitness")
        } else {
            improvements.append("Build race pace fitness")
        }
        }
        
        return FitnessAssessment(
            currentFitnessLevel: fitnessLevel,
            estimatedVO2Max: estimatedVO2Max,
            currentBestPace: paceAnalysis.currentBestPace,
            weeklyMileage: weeklyMileage,
            consistencyScore: consistencyScore,
            strengthAreas: strengths,
            improvementAreas: improvements,
            recommendedPlanType: planType,
            estimatedWeeksToGoal: estimatedWeeks
        )
    }
    
    // MARK: - Physiological Readiness Assessment
    
    private struct PhysiologicalReadinessStatus {
        let aerobicBaseStatus: AerobicBaseStatus
        let averageCardiacDrift: Double
        let canMaintainZone2: Bool
        let progressionGatesPassed: Int
        let runsWithHighHRAtEasyPace: Int
        let totalAnalyzedRuns: Int
    }
    
    /// Analyzes HR patterns to determine true physiological readiness
    private func assessPhysiologicalReadiness(runs: [AdvancedRunData], goal: RunningTimeGoal) -> PhysiologicalReadinessStatus {
        guard !runs.isEmpty else {
            return PhysiologicalReadinessStatus(
                aerobicBaseStatus: .unknown,
                averageCardiacDrift: 0,
                canMaintainZone2: false,
                progressionGatesPassed: 0,
                runsWithHighHRAtEasyPace: 0,
                totalAnalyzedRuns: 0
            )
        }
        
        let maxHR = Double(userProfile.maxHeartRate)
        var cardiacDrifts: [Double] = []
        var runsWithHighHRAtEasyPace = 0
        var zone2Runs = 0
        
        for run in runs {
            let hrPercent = Double(run.avgHeartRate) / maxHR * 100
            let pace = run.pace
            
            // Check for high HR at easy pace (aerobic base issue)
            // If HR > 80% at paces slower than 9:30/km, aerobic base needs work
            if hrPercent > 80 && pace > 570 {
                runsWithHighHRAtEasyPace += 1
            }
            
            // Check if this was a Zone 2 run
            if hrPercent >= 60 && hrPercent < 75 {
                zone2Runs += 1
            }
            
            // Calculate cardiac drift for this run
            let drift = calculateCardiacDriftForRun(run)
            if drift > 0 {
                cardiacDrifts.append(drift)
            }
        }
        
        let avgDrift = cardiacDrifts.isEmpty ? 0 : cardiacDrifts.reduce(0, +) / Double(cardiacDrifts.count)
        
        // Determine aerobic base status
        let issuePercentage = Double(runsWithHighHRAtEasyPace) / Double(runs.count) * 100
        let aerobicStatus: AerobicBaseStatus
        if issuePercentage > 70 {
            aerobicStatus = .needsDevelopment
        } else if issuePercentage > 40 {
            aerobicStatus = .developing
        } else if issuePercentage > 20 {
            aerobicStatus = .adequate
        } else if runs.count >= 5 {
            aerobicStatus = .strong
        } else {
            aerobicStatus = .unknown
        }
        
        // Can maintain Zone 2?
        let canMaintainZone2 = zone2Runs >= 2 && runsWithHighHRAtEasyPace < runs.count / 2
        
        // Count progression gates passed
        var gatesPassed = 0
        if avgDrift < 10 { gatesPassed += 1 }
        if canMaintainZone2 { gatesPassed += 1 }
        if aerobicStatus == .strong || aerobicStatus == .adequate { gatesPassed += 1 }
        if runs.count >= 8 { gatesPassed += 1 } // Consistency gate
        
        return PhysiologicalReadinessStatus(
            aerobicBaseStatus: aerobicStatus,
            averageCardiacDrift: avgDrift,
            canMaintainZone2: canMaintainZone2,
            progressionGatesPassed: gatesPassed,
            runsWithHighHRAtEasyPace: runsWithHighHRAtEasyPace,
            totalAnalyzedRuns: runs.count
        )
    }
    
    /// Calculate cardiac drift for a single run
    private func calculateCardiacDriftForRun(_ run: AdvancedRunData) -> Double {
        let hrSeries = run.heartRateSeries
        guard hrSeries.count >= 10 else { return 0 }
        
        let warmupCutoff = 5 * 60.0
        let cooldownCutoff = run.duration - 2 * 60
        
        let filteredSeries = hrSeries.filter { sample in
            sample.t >= warmupCutoff && sample.t <= cooldownCutoff
        }
        
        guard filteredSeries.count >= 6 else { return 0 }
        
        let midpoint = filteredSeries.count / 2
        let firstHalf = filteredSeries.prefix(midpoint)
        let secondHalf = filteredSeries.suffix(midpoint)
        
        let firstHalfAvg = Double(firstHalf.reduce(0) { $0 + $1.bpm }) / Double(firstHalf.count)
        let secondHalfAvg = Double(secondHalf.reduce(0) { $0 + $1.bpm }) / Double(secondHalf.count)
        
        guard firstHalfAvg > 0 else { return 0 }
        return ((secondHalfAvg - firstHalfAvg) / firstHalfAvg) * 100
    }
    
    /// Determines fitness level using physiological markers
    private func determineFitnessLevelPhysiological(
        vo2Max: Double,
        weeklyMileage: Double,
        aerobicBaseStatus: AerobicBaseStatus,
        canRunZone2: Bool
    ) -> RunningFitnessLevel {
        // Physiological markers can override raw fitness metrics
        // Someone with good VO2 but poor aerobic base should train like a beginner
        
        if aerobicBaseStatus == .needsDevelopment || !canRunZone2 {
            return .beginner // Regardless of other metrics
        }
        
        if aerobicBaseStatus == .developing {
            // Cap at intermediate even with good metrics
            let rawLevel = determineFitnessLevel(vo2Max: vo2Max, weeklyMileage: weeklyMileage)
            switch rawLevel {
            case .advanced, .competitive, .elite:
                return .intermediate
            default:
                return rawLevel
            }
        }
        
        // Strong aerobic base - use normal assessment
        return determineFitnessLevel(vo2Max: vo2Max, weeklyMileage: weeklyMileage)
    }
    
    /// Calculate weeks to goal with physiological factors
    private func calculatePhysiologicalWeeksToGoal(
        currentBestPace: Double,
        targetPace: Double,
        weeklyMileage: Double,
        consistencyScore: Double,
        goalDistance: Double,
        aerobicBaseStatus: AerobicBaseStatus,
        progressionGatesPassed: Int
    ) -> Int {
        // Start with pace-based estimate
        var baseWeeks = calculateRealisticWeeksToGoal(
            currentBestPace: currentBestPace,
            targetPace: targetPace,
            weeklyMileage: weeklyMileage,
            consistencyScore: consistencyScore,
            goalDistance: goalDistance
        )
        
        // Add time for aerobic base development if needed
        switch aerobicBaseStatus {
        case .needsDevelopment:
            baseWeeks += 6 // Need significant base building first
        case .developing:
            baseWeeks += 3 // Some additional base work needed
        case .adequate:
            baseWeeks += 1 // Minor base refinement
        case .strong, .unknown:
            break // No adjustment
        }
        
        // Adjust for progression gates
        if progressionGatesPassed < 2 {
            baseWeeks += 2 // Not ready for intensity yet
        }
        
        return min(24, max(4, baseWeeks)) // 4-24 week range
    }
    
    // MARK: - User Pace Data from HealthKit
    
    private struct UserPaceData {
        let currentBestPace: Double      // Best recent pace at goal distance (sec/km)
        let averageEasyPace: Double      // Typical easy run pace (sec/km)
        let averageHardPace: Double      // Typical hard effort pace (sec/km)
        let recoveryPace: Double         // Recommended recovery pace (sec/km)
    }
    
    /// Analyzes actual run data to determine user's real pace zones
    private func analyzeActualPaces(runs: [AdvancedRunData], goal: RunningTimeGoal) -> UserPaceData {
        guard !runs.isEmpty else {
            // Default paces if no data - conservative estimates
            let defaultPace = goal.targetPace * 1.2
            return UserPaceData(
                currentBestPace: defaultPace,
                averageEasyPace: defaultPace * 1.25,
                averageHardPace: defaultPace * 0.95,
                recoveryPace: defaultPace * 1.40
            )
        }
        
        // Find best pace at or near goal distance
        let goalDistance = goal.goalType.distance
        let qualifyingRuns = runs.filter { $0.distance >= goalDistance * 0.8 }
        let currentBestPace: Double
        
        if let bestRun = qualifyingRuns.min(by: { $0.pace < $1.pace }) {
            currentBestPace = bestRun.pace
        } else {
            // Estimate from shorter runs with adjustment
            let bestShortRun = runs.min(by: { $0.pace < $1.pace })
            currentBestPace = (bestShortRun?.pace ?? goal.targetPace * 1.2) * 1.05 // 5% slower for longer distance
        }
        
        // Calculate average easy pace (runs where avg HR < 75% max HR or slower paced runs)
        let maxHR = Double(userProfile.maxHeartRate)
        let easyRuns = runs.filter { run in
            if run.avgHeartRate > 0 && maxHR > 0 {
                return Double(run.avgHeartRate) < maxHR * 0.75
            }
            // Fallback: runs slower than 85% of best pace
            return run.pace > currentBestPace * 1.15
        }
        
        let averageEasyPace: Double
        if !easyRuns.isEmpty {
            averageEasyPace = easyRuns.reduce(0) { $0 + $1.pace } / Double(easyRuns.count)
        } else {
            // Use 20-25% slower than best pace as easy pace
            averageEasyPace = currentBestPace * 1.22
        }
        
        // Calculate average hard effort pace (tempo/interval type efforts)
        let hardRuns = runs.filter { run in
            if run.avgHeartRate > 0 && maxHR > 0 {
                return Double(run.avgHeartRate) > maxHR * 0.82
            }
            return run.pace < currentBestPace * 1.05
        }
        
        let averageHardPace: Double
        if !hardRuns.isEmpty {
            averageHardPace = hardRuns.reduce(0) { $0 + $1.pace } / Double(hardRuns.count)
        } else {
            averageHardPace = currentBestPace * 0.98
        }
        
        // Recovery pace should be very easy - 35-45% slower than race pace
        // This ensures Zone 1 running is actually achievable
        let recoveryPace = averageEasyPace * 1.15 // 15% slower than easy pace
        
        return UserPaceData(
            currentBestPace: currentBestPace,
            averageEasyPace: averageEasyPace,
            averageHardPace: averageHardPace,
            recoveryPace: recoveryPace
        )
    }
    
    private func estimateVO2MaxFromPace(_ pacePerKm: Double) -> Double {
        // Estimate VO2 Max using Jack Daniels formula approximation
        // pace in sec/km -> speed in m/min -> VO2 estimate
        let speedMetersPerMin = 1000 / (pacePerKm / 60)
        // Simplified formula
        let vo2 = speedMetersPerMin * 0.2 + 3.5
        return min(80, max(25, vo2))
    }
    
    private func determineFitnessLevel(vo2Max: Double, weeklyMileage: Double) -> RunningFitnessLevel {
        // Combine VO2 Max and weekly mileage for assessment
        let vo2Score: Double
        switch vo2Max {
        case ..<35: vo2Score = 1
        case 35..<42: vo2Score = 2
        case 42..<50: vo2Score = 3
        case 50..<58: vo2Score = 4
        default: vo2Score = 5
        }
        
        let mileageScore: Double
        switch weeklyMileage {
        case ..<15: mileageScore = 1
        case 15..<25: mileageScore = 2
        case 25..<40: mileageScore = 3
        case 40..<60: mileageScore = 4
        default: mileageScore = 5
        }
        
        let combinedScore = (vo2Score + mileageScore) / 2
        
        switch combinedScore {
        case ..<1.5: return .beginner
        case 1.5..<2.5: return .intermediate
        case 2.5..<3.5: return .advanced
        case 3.5..<4.5: return .competitive
        default: return .elite
        }
    }
    
    /// Calculates a realistic number of weeks needed to achieve the goal
    private func calculateRealisticWeeksToGoal(
        currentBestPace: Double,
        targetPace: Double,
        weeklyMileage: Double,
        consistencyScore: Double,
        goalDistance: Double
    ) -> Int {
        let paceGap = currentBestPace - targetPace // seconds/km needed to improve
        
        // Already at or better than goal pace
        if paceGap <= 0 {
            return 3 // Just need a short taper/prep period
        }
        
        // Percentage improvement needed
        let improvementPercent = (paceGap / currentBestPace) * 100
        
        // Base weeks calculation
        // Typical improvement rate: 1-2% per month with proper training
        // Conservative estimate: 1.5% per month
        let monthsNeeded = improvementPercent / 1.5
        var weeksNeeded = Int(ceil(monthsNeeded * 4.3))
        
        // Adjust for fitness factors
        if weeklyMileage < 15 {
            weeksNeeded += 2 // Need to build base first
        }
        if consistencyScore < 50 {
            weeksNeeded += 1 // Need more consistency
        }
        
        // For short races like 5K, pace improvements come faster
        if goalDistance <= 5 {
            weeksNeeded = Int(Double(weeksNeeded) * 0.8)
        }
        
        // Add 1 week for taper
        weeksNeeded += 1
        
        // Practical bounds
        // Minimum 4 weeks for any structured plan
        // Maximum 12 weeks for a 5K goal (anything more and the goal may be too ambitious)
        return min(12, max(4, weeksNeeded))
    }
    
    // MARK: - Training Phase (Physiological-First)
    
    /// Determines training phase based on physiological readiness, not just calendar position
    /// Only advances to harder phases when progression gates are met
    private func determineTrainingPhase(week: Int, totalWeeks: Int) -> TrainingPhase {
        let progressRatio = Double(week) / Double(totalWeeks)
        
        // Race week is always race week
        if week == totalWeeks {
            return .raceWeek
        }
        
        // Taper is 1-2 weeks before race
        if week >= totalWeeks - 1 {
            return .taper
        }
        
        // Check physiological readiness via progression gates
        let progressionStatus = progressionReadiness?.overallReadiness ?? .buildingBase
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        // CRITICAL: Don't advance just because time passed
        // Only move to harder phases when physiologically ready
        
        switch (progressionStatus, aerobicStatus) {
        case (.buildingBase, _), (_, .needsDevelopment):
            // Stay in base building regardless of calendar
            // This is where most beginners should spend 4-8 weeks
            return .baseBuilding
            
        case (.readyForTempo, .developing):
            // Can start some tempo work but still mostly base
            if progressRatio >= 0.3 {
                return .buildPhase
            }
            return .baseBuilding
            
        case (.readyForTempo, .adequate), (.readyForTempo, .strong):
            // Ready for build phase
            if progressRatio >= 0.7 {
            return .peakPhase
        } else if progressRatio >= 0.3 {
            return .buildPhase
            }
            return .baseBuilding
            
        case (.readyForSpeedWork, .strong), (.readyForSpeedWork, .adequate):
            // Physiologically ready for full training spectrum
            if progressRatio >= 0.7 {
                return .peakPhase
            } else if progressRatio >= 0.3 {
                return .buildPhase
            }
            return .baseBuilding
            
        case (.readyForSpeedWork, .developing):
            // Has speed but base is still building
            // Cap at build phase, prioritize aerobic work
            if progressRatio >= 0.5 {
                return .buildPhase
            }
            return .baseBuilding
            
        default:
            // Default to calendar-based with conservative approach
            if progressRatio >= 0.7 {
                return .peakPhase
            } else if progressRatio >= 0.4 {
                return .buildPhase
            }
            return .baseBuilding
        }
    }
    
    // MARK: - Weekly Mileage
    
    private func calculateWeeklyMileage(
        week: Int,
        totalWeeks: Int,
        baseMileage: Double,
        planType: TrainingPlanType,
        phase: TrainingPhase
    ) -> Double {
        // Start from current or minimum mileage
        let startMileage = max(baseMileage, 15.0)
        
        // Peak mileage depends on goal distance and plan type
        let peakMultiplier: Double
        switch planType {
        case .beginner: peakMultiplier = 1.3
        case .intermediate: peakMultiplier = 1.5
        case .advanced: peakMultiplier = 1.7
        case .maintenance: peakMultiplier = 1.0
        }
        
        let peakMileage = startMileage * peakMultiplier
        
        // Adjust based on phase
        switch phase {
        case .baseBuilding:
            // Gradual increase (10% rule)
            let buildWeeks = Int(Double(totalWeeks) * 0.3)
            let weekInPhase = min(week, buildWeeks)
            return startMileage * (1.0 + Double(weekInPhase) * 0.08)
            
        case .buildPhase:
            // Continue building to peak
            let progress = Double(week) / Double(totalWeeks)
            return startMileage + (peakMileage - startMileage) * (progress / 0.7)
            
        case .peakPhase:
            // Maintain peak with slight variations (recovery weeks every 4th week)
            let isRecoveryWeek = week % 4 == 0
            return isRecoveryWeek ? peakMileage * 0.75 : peakMileage
            
        case .taper:
            // Reduce by 30-50%
            return peakMileage * 0.6
            
        case .raceWeek:
            // Minimal volume
            return peakMileage * 0.3
            
        case .recovery:
            return startMileage * 0.5
        }
    }
    
    // MARK: - Generate Week Days
    
    private func generateWeekDays(
        weekNumber: Int,
        weekStart: Date,
        phase: TrainingPhase,
        targetMileage: Double,
        goal: RunningTimeGoal,
        assessment: FitnessAssessment
    ) -> [TrainingDay] {
        var days: [TrainingDay] = []
        let calendar = Calendar.current
        
        // Get actual pace data from recent runs for realistic targets
        let paceData = getActualPaceZones(assessment: assessment, goal: goal)
        
        // Workout distribution based on plan type and phase
        let workoutPattern = getWorkoutPattern(phase: phase, planType: assessment.recommendedPlanType)
        
        for dayOffset in 0..<7 {
            guard let dayDate = calendar.date(byAdding: .day, value: dayOffset, to: weekStart) else { continue }
            let weekday = calendar.component(.weekday, from: dayDate) // 1 = Sunday
            
            let workoutInfo = workoutPattern[weekday - 1]
            let (distance, duration) = calculateDayVolume(
                workoutType: workoutInfo.type,
                weeklyMileage: targetMileage,
                isRestDay: workoutInfo.isRest,
                paceData: paceData
            )
            
            let paceRange = calculateRealisticTargetPace(
                workoutType: workoutInfo.type,
                paceData: paceData
            )
            
            let hrZone = getTargetHRZone(workoutType: workoutInfo.type)
            
            let (warmup, mainSet, cooldown) = generateWorkoutStructure(
                workoutType: workoutInfo.type,
                distance: distance,
                paceRange: paceRange,
                phase: phase
            )
            
            days.append(TrainingDay(
                date: dayDate,
                dayOfWeek: weekday,
                workoutType: workoutInfo.type,
                isRestDay: workoutInfo.isRest,
                targetDistance: distance,
                targetDuration: duration,
                targetPaceRange: paceRange,
                targetHRZone: hrZone,
                workoutDescription: workoutInfo.type.description,
                detailedInstructions: generateDetailedInstructions(workoutInfo.type, phase: phase, distance: distance),
                warmup: warmup,
                mainSet: mainSet,
                cooldown: cooldown
            ))
        }
        
        return days
    }
    
    // MARK: - Actual Pace Zones from HealthKit
    
    private struct UserPaceZones {
        let recoveryPace: Double      // Zone 1: Very easy (sec/km)
        let easyPace: Double          // Zone 2: Conversational (sec/km)
        let aerobicPace: Double       // Zone 2-3: Steady (sec/km)
        let tempoPace: Double         // Zone 3-4: Comfortably hard (sec/km)
        let thresholdPace: Double     // Zone 4: Hard (sec/km)
        let intervalPace: Double      // Zone 4-5: Very hard (sec/km)
        let racePace: Double          // Race effort (sec/km)
        let goalPace: Double          // Target goal pace (sec/km)
    }
    
    /// Calculates realistic pace zones based on actual HealthKit data
    private func getActualPaceZones(assessment: FitnessAssessment, goal: RunningTimeGoal) -> UserPaceZones {
        let currentBest = assessment.currentBestPace
        let goalPace = goal.targetPace
        
        // Calculate paces based on current fitness, NOT goal pace
        // Recovery: 35-45% slower than current best - should feel very easy
        let recoveryPace = currentBest * 1.40
        
        // Easy: 20-30% slower than current best - conversational
        let easyPace = currentBest * 1.25
        
        // Aerobic: 15-20% slower than current best
        let aerobicPace = currentBest * 1.18
        
        // Tempo: 8-12% slower than current best - comfortably hard
        let tempoPace = currentBest * 1.08
        
        // Threshold: 3-5% slower than current best
        let thresholdPace = currentBest * 1.03
        
        // Interval: at or slightly faster than current best
        let intervalPace = currentBest * 0.95
        
        // Race pace: between current and goal (progressive)
        let racePace = (currentBest + goalPace) / 2
        
        return UserPaceZones(
            recoveryPace: recoveryPace,
            easyPace: easyPace,
            aerobicPace: aerobicPace,
            tempoPace: tempoPace,
            thresholdPace: thresholdPace,
            intervalPace: intervalPace,
            racePace: racePace,
            goalPace: goalPace
        )
    }
    
    /// Calculates target pace range based on actual user fitness data
    private func calculateRealisticTargetPace(
        workoutType: WorkoutClassification,
        paceData: UserPaceZones
    ) -> PaceRange {
        switch workoutType {
        case .recovery:
            // Recovery: very slow, 5-10% variance
            return PaceRange(min: paceData.recoveryPace, max: paceData.recoveryPace * 1.10)
            
        case .easyBase:
            // Easy runs: comfortable, slight variance
            return PaceRange(min: paceData.easyPace * 0.97, max: paceData.easyPace * 1.05)
            
        case .aerobicEndurance:
            // Aerobic: slightly faster than easy
            return PaceRange(min: paceData.aerobicPace * 0.97, max: paceData.aerobicPace * 1.03)
            
        case .longRun:
            // Long runs: easy to aerobic pace
            return PaceRange(min: paceData.easyPace * 0.95, max: paceData.aerobicPace * 1.02)
            
        case .tempo:
            // Tempo: comfortably hard, tight range
            return PaceRange(min: paceData.tempoPace * 0.98, max: paceData.tempoPace * 1.02)
            
        case .intervals:
            // Intervals: hard efforts
            return PaceRange(min: paceData.intervalPace * 0.95, max: paceData.intervalPace * 1.02)
            
        case .speedWork:
            // Speed work: faster than intervals
            return PaceRange(min: paceData.intervalPace * 0.90, max: paceData.intervalPace * 0.97)
            
        case .race:
            // Race: target pace
            return PaceRange(min: paceData.racePace * 0.98, max: paceData.racePace * 1.02)
            
        case .hillTraining:
            // Hills: effort-based, pace varies
            return PaceRange(min: paceData.tempoPace * 0.95, max: paceData.aerobicPace * 1.05)
        }
    }
    
    private struct DayWorkoutInfo {
        let type: WorkoutClassification
        let isRest: Bool
    }
    
    /// Returns workout pattern based on phase AND physiological readiness
    /// Key principle: 80% easy, 20% hard - but only if aerobic base supports it
    private func getWorkoutPattern(phase: TrainingPhase, planType: TrainingPlanType) -> [DayWorkoutInfo] {
        // Check current physiological status
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        let progressionStatus = progressionReadiness?.overallReadiness ?? .buildingBase
        
        // CRITICAL: If aerobic base is weak, ALL phases become base building
        // No intervals or tempo until physiologically ready
        if aerobicStatus == .needsDevelopment {
            return getBaseOnlyPattern()
        }
        
        // If developing aerobic base, limit intensity even in later phases
        if aerobicStatus == .developing && progressionStatus == .buildingBase {
            return getBaseWithLightTempoPattern()
        }
        
        // Pattern for each day: Sunday(1) to Saturday(7)
        switch (phase, planType) {
        case (.baseBuilding, .beginner):
            // ALL easy running - no exceptions
            // Focus: Learn to run by HR, not pace
            return [
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Sunday - Easy (longer)
                DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Tuesday - Easy
                DayWorkoutInfo(type: .recovery, isRest: true),      // Wednesday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Thursday - Easy
                DayWorkoutInfo(type: .recovery, isRest: true),      // Friday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Saturday - Easy
            ]
        case (.baseBuilding, .intermediate):
            // Mostly easy with ONE tempo only if progression gates passed
            if progressionStatus == .readyForTempo || progressionStatus == .readyForSpeedWork {
                return [
                    DayWorkoutInfo(type: .longRun, isRest: false),      // Sunday - Long run (Zone 2)
                    DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
                    DayWorkoutInfo(type: .easyBase, isRest: false),     // Tuesday - Easy
                    DayWorkoutInfo(type: .easyBase, isRest: false),     // Wednesday - Easy
                    DayWorkoutInfo(type: .tempo, isRest: false),        // Thursday - Tempo (only if ready)
                    DayWorkoutInfo(type: .recovery, isRest: true),      // Friday - Rest
                    DayWorkoutInfo(type: .easyBase, isRest: false),     // Saturday - Easy
                ]
            } else {
                // Not ready for tempo - stay easy
                return getBaseOnlyPattern()
            }
        case (.baseBuilding, .advanced):
            // Advanced runners still need base phases
            return [
                DayWorkoutInfo(type: .longRun, isRest: false),      // Sunday - Long run
                DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
                DayWorkoutInfo(type: .aerobicEndurance, isRest: false), // Tuesday - Aerobic
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Wednesday - Easy
                DayWorkoutInfo(type: .tempo, isRest: false),        // Thursday - Tempo
                DayWorkoutInfo(type: .recovery, isRest: true),      // Friday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Saturday - Easy
            ]
        case (.buildPhase, _):
            // Only add intervals if physiologically ready
            if progressionStatus == .readyForSpeedWork && aerobicStatus == .strong {
            return [
                DayWorkoutInfo(type: .longRun, isRest: false),      // Sunday - Long run
                DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest/Recovery
                DayWorkoutInfo(type: .intervals, isRest: false),    // Tuesday - Intervals
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Wednesday - Easy
                DayWorkoutInfo(type: .tempo, isRest: false),        // Thursday - Tempo
                DayWorkoutInfo(type: .recovery, isRest: true),      // Friday - Rest
                    DayWorkoutInfo(type: .easyBase, isRest: false),     // Saturday - Easy
                ]
            } else {
                // Not ready for intervals - tempo only
                return [
                    DayWorkoutInfo(type: .longRun, isRest: false),
                    DayWorkoutInfo(type: .recovery, isRest: true),
                    DayWorkoutInfo(type: .aerobicEndurance, isRest: false),
                    DayWorkoutInfo(type: .easyBase, isRest: false),
                    DayWorkoutInfo(type: .tempo, isRest: false),
                    DayWorkoutInfo(type: .recovery, isRest: true),
                    DayWorkoutInfo(type: .easyBase, isRest: false),
                ]
            }
        case (.peakPhase, _):
            // Peak only if fully ready
            if progressionStatus == .readyForSpeedWork && aerobicStatus == .strong {
                return [
                    DayWorkoutInfo(type: .longRun, isRest: false),      // Sunday - Long run
                    DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
                    DayWorkoutInfo(type: .intervals, isRest: false),    // Tuesday - Intervals
                    DayWorkoutInfo(type: .easyBase, isRest: false),     // Wednesday - Easy
                    DayWorkoutInfo(type: .tempo, isRest: false),        // Thursday - Tempo
                    DayWorkoutInfo(type: .easyBase, isRest: false),     // Friday - Easy
                    DayWorkoutInfo(type: .aerobicEndurance, isRest: false), // Saturday - Aerobic
            ]
            } else {
                // Fall back to build phase pattern
                return [
                    DayWorkoutInfo(type: .longRun, isRest: false),
                    DayWorkoutInfo(type: .recovery, isRest: true),
                    DayWorkoutInfo(type: .aerobicEndurance, isRest: false),
                    DayWorkoutInfo(type: .easyBase, isRest: false),
                    DayWorkoutInfo(type: .tempo, isRest: false),
                    DayWorkoutInfo(type: .recovery, isRest: true),
                    DayWorkoutInfo(type: .easyBase, isRest: false),
                ]
            }
        case (.taper, _):
            return [
                DayWorkoutInfo(type: .aerobicEndurance, isRest: false), // Sunday - Easy long
                DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
                DayWorkoutInfo(type: .speedWork, isRest: false),    // Tuesday - Short speed
                DayWorkoutInfo(type: .recovery, isRest: true),      // Wednesday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Thursday - Easy
                DayWorkoutInfo(type: .recovery, isRest: true),      // Friday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Saturday - Shakeout
            ]
        case (.raceWeek, _):
            return [
                DayWorkoutInfo(type: .race, isRest: false),         // Sunday - RACE DAY
                DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
                DayWorkoutInfo(type: .recovery, isRest: true),      // Tuesday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Wednesday - Shakeout
                DayWorkoutInfo(type: .recovery, isRest: true),      // Thursday - Rest
                DayWorkoutInfo(type: .easyBase, isRest: false),     // Friday - Easy strides
                DayWorkoutInfo(type: .recovery, isRest: true),      // Saturday - Rest
            ]
        default:
            return getBaseOnlyPattern()
        }
    }
    
    /// Pattern for runners who need pure aerobic base building
    private func getBaseOnlyPattern() -> [DayWorkoutInfo] {
            return [
            DayWorkoutInfo(type: .easyBase, isRest: false),     // Sunday - Easy (slightly longer)
            DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
            DayWorkoutInfo(type: .easyBase, isRest: false),     // Tuesday - Easy
            DayWorkoutInfo(type: .recovery, isRest: true),      // Wednesday - Rest
            DayWorkoutInfo(type: .easyBase, isRest: false),     // Thursday - Easy
            DayWorkoutInfo(type: .recovery, isRest: true),      // Friday - Rest
            DayWorkoutInfo(type: .easyBase, isRest: false),     // Saturday - Easy
        ]
    }
    
    /// Pattern for runners developing aerobic base with light tempo introduction
    private func getBaseWithLightTempoPattern() -> [DayWorkoutInfo] {
        return [
            DayWorkoutInfo(type: .easyBase, isRest: false),     // Sunday - Easy (longer)
            DayWorkoutInfo(type: .recovery, isRest: true),      // Monday - Rest
            DayWorkoutInfo(type: .easyBase, isRest: false),     // Tuesday - Easy
            DayWorkoutInfo(type: .recovery, isRest: true),      // Wednesday - Rest
            DayWorkoutInfo(type: .aerobicEndurance, isRest: false), // Thursday - Upper aerobic (not tempo)
            DayWorkoutInfo(type: .recovery, isRest: true),      // Friday - Rest
            DayWorkoutInfo(type: .easyBase, isRest: false),     // Saturday - Easy
            ]
    }
    
    private func calculateDayVolume(workoutType: WorkoutClassification, weeklyMileage: Double, isRestDay: Bool, paceData: UserPaceZones) -> (Double, Int) {
        guard !isRestDay else { return (0, 0) }
        
        let distanceRatio: Double
        let avgPaceForType: Double
        
        switch workoutType {
        case .longRun:
            distanceRatio = 0.30
            avgPaceForType = paceData.easyPace
        case .tempo:
            distanceRatio = 0.15
            avgPaceForType = paceData.tempoPace
        case .intervals, .speedWork:
            distanceRatio = 0.12
            avgPaceForType = paceData.intervalPace
        case .aerobicEndurance:
            distanceRatio = 0.18
            avgPaceForType = paceData.aerobicPace
        case .easyBase:
            distanceRatio = 0.12
            avgPaceForType = paceData.easyPace
        case .recovery:
            distanceRatio = 0.08
            avgPaceForType = paceData.recoveryPace
        case .race:
            distanceRatio = 0.20
            avgPaceForType = paceData.racePace
        case .hillTraining:
            distanceRatio = 0.12
            avgPaceForType = paceData.tempoPace
        }
        
        let distance = weeklyMileage * distanceRatio
        // Calculate duration based on actual expected pace
        let durationSeconds = distance * avgPaceForType
        let durationMinutes = Int(durationSeconds / 60)
        
        return (max(2, distance), max(15, durationMinutes))
    }
    
    private func getTargetHRZone(workoutType: WorkoutClassification) -> HRZoneRange {
        switch workoutType {
        case .recovery: return HRZoneRange(min: 1, max: 1)
        case .easyBase: return HRZoneRange(min: 1, max: 2)
        case .aerobicEndurance: return HRZoneRange(min: 2, max: 3)
        case .longRun: return HRZoneRange(min: 2, max: 3)
        case .tempo: return HRZoneRange(min: 3, max: 4)
        case .intervals: return HRZoneRange(min: 4, max: 5)
        case .speedWork: return HRZoneRange(min: 4, max: 5)
        case .race: return HRZoneRange(min: 3, max: 5)
        case .hillTraining: return HRZoneRange(min: 3, max: 4)
        }
    }
    
    private func generateWorkoutStructure(
        workoutType: WorkoutClassification,
        distance: Double,
        paceRange: PaceRange,
        phase: TrainingPhase
    ) -> (warmup: String, mainSet: String, cooldown: String) {
        switch workoutType {
        case .recovery:
            return ("", "Rest day - light stretching optional", "")
            
        case .easyBase:
            return (
                "5 min easy jog",
                "\(String(format: "%.1f", distance)) km at easy pace (\(paceRange.formatted) /km)",
                "5 min walk, stretch"
            )
            
        case .aerobicEndurance:
            return (
                "10 min easy jog, dynamic stretches",
                "\(String(format: "%.1f", distance)) km steady at \(paceRange.formatted) /km",
                "5-10 min easy jog, stretch"
            )
            
        case .longRun:
            return (
                "10 min very easy jog",
                "\(String(format: "%.1f", distance)) km at conversational pace (\(paceRange.formatted) /km). Stay in Zone 2-3.",
                "10 min walk, thorough stretch"
            )
            
        case .tempo:
            let tempoDistance = distance * 0.6
            return (
                "15 min easy jog + 4 strides",
                "\(String(format: "%.1f", tempoDistance)) km tempo at \(paceRange.formatted) /km (Zone 3-4)",
                "10 min easy jog + stretch"
            )
            
        case .intervals:
            let reps = Int(distance / 1.2)
            return (
                "15 min jog + dynamic stretches + 4-6 strides",
                "\(reps)x 800m at \(paceRange.formatted) /km with 400m recovery jog",
                "10-15 min easy jog + stretch"
            )
            
        case .speedWork:
            let reps = Int(distance / 0.6)
            return (
                "15 min jog + drills + 4-6 strides",
                "\(reps)x 400m at \(paceRange.formatted) /km with 200m recovery",
                "10 min jog + stretch"
            )
            
        case .race:
            return (
                "20 min easy jog + 4 strides (finish 5 min before start)",
                "Race day! Run your goal pace \(paceRange.formatted) /km",
                "Walk until recovered, hydrate"
            )
            
        case .hillTraining:
            return (
                "15 min jog on flat + dynamic stretches",
                "6-8 x 60-90 sec hill repeats at hard effort, jog down recovery",
                "10 min easy jog on flat + stretch"
            )
        }
    }
    
    private func generateDetailedInstructions(_ type: WorkoutClassification, phase: TrainingPhase, distance: Double) -> String {
        // Get HR zones for personalized guidance
        let zones = userProfile.getHeartRateZones()
        let resting = userProfile.restingHeartRate ?? 60
        let zone1Upper = zones.zone1Max
        let zone2Range = "\(zones.zone1Max + 1)-\(zones.zone2Max)"
        let zone3Range = "\(zones.zone2Max + 1)-\(zones.zone3Max)"
        let zone4Range = "\(zones.zone3Max + 1)-\(zones.zone4Max)"
        
        switch type {
        case .recovery:
            return """
            Complete rest or very light activity. Focus on sleep, nutrition, and hydration. Light stretching or yoga is beneficial.
            
            If you do move: Aim for very relaxed effort around \(resting)–\(zone1Upper) bpm. Walking is perfect.
            """
            
        case .easyBase:
            return """
            💓 TARGET: Relaxed effort around \(zone2Range) bpm
            
            IGNORE YOUR PACE. Run at whatever speed keeps your heart rate in a relaxed range. This might feel frustratingly slow—that's expected and correct.
            
            • You should be able to speak in full sentences
            • If HR stays elevated for 60+ seconds, slow down or walk—this is smart training
            • Run-walk is perfectly fine and often better for building your foundation
            • Focus: Breathing should be easy, legs should feel relaxed
            
            WHY: This builds your aerobic engine. Every minute at relaxed effort grows more capillaries and mitochondria.
            """
            
        case .aerobicEndurance:
            return """
            💓 TARGET: \(zone2Range) bpm, can drift to lower Zone 3
            
            Upper aerobic zone work. Slightly faster than pure easy running but still controlled.
            
            • Should be able to speak 3-4 words at a time
            • If HR stays elevated for 60+ seconds, slow down
            • If HR rises steadily (cardiac drift), slow down
            
            WHY: Builds cardiovascular efficiency while staying aerobic.
            """
            
        case .longRun:
            return """
            💓 TARGET: Relaxed effort around \(zone2Range) bpm throughout
            
            Your most important run of the week. The goal is TIME ON FEET at easy effort, not pace.
            
            • Start SLOWER than you think you need to
            • Watch for cardiac drift—if HR rises >10%, you started too fast
            • Walk uphills if needed to keep effort relaxed
            • Bring hydration for runs over 75 min
            • Practice race-day nutrition
            
            WHY: Long slow runs build endurance through aerobic adaptation, not suffering. Running at relaxed effort is what builds your foundation.
            """
            
        case .tempo:
            return """
            💓 TARGET: \(zone3Range) bpm (comfortably hard)
            
            Comfortably hard effort—you can say a few words but not hold a conversation.
            
            • Find a pace where HR stabilizes in Zone 3-4
            • Don't race—stay controlled
            • If you can't maintain the effort, slow down (threshold is personal)
            • Include good warmup and cooldown
            
            WHY: Tempo runs improve your lactate threshold—the pace you can sustain for extended periods.
            """
            
        case .intervals:
            return """
            💓 TARGET: \(zone4Range) bpm during intervals (high effort)
            
            High-intensity repeats that develop VO2 max.
            
            • Warm up thoroughly (15+ min easy)
            • Run each rep at consistent effort (not all-out)
            • Recovery: let HR drop significantly between intervals
            • Focus on form when tired
            • Total hard running: 15-20 min max
            
            WHY: Intervals challenge your oxygen uptake system. The adaptation happens during recovery—don't skip easy days after.
            """
            
        case .speedWork:
            return """
            💓 TARGET HR: Peak to \(zone4Range) bpm range
            
            Fast but controlled efforts developing neuromuscular speed.
            
            • Focus on quick turnover and relaxed form
            • Don't strain—speed should feel smooth
            • Full recovery between reps (HR drops significantly)
            • Quality over quantity
            
            WHY: Teaches your legs to turn over quickly. Different adaptation than aerobic work.
            """
            
        case .race:
            return """
            💓 RACE EFFORT: Start conservative, build if feeling good
            
            Trust your training! Your aerobic base will carry you.
            
            • Start at goal pace (don't go out too fast!)
            • First km should feel too easy
            • Focus on even splits or slight negative split
            • Save energy for the final third
            
            REMEMBER: Starting slower means finishing stronger.
            """
            
        case .hillTraining:
            return """
            💓 TARGET HR: \(zone3Range) bpm on climbs (Zone 3-4)
            
            Effort-based, not pace-based. Hills should feel hard but sustainable.
            
            • Short, quick steps on the climb
            • Drive your arms and lean slightly forward
            • Easy jog down for recovery (HR should drop)
            • Focus on effort, not speed
            
            WHY: Hills build strength and power while keeping aerobic stress manageable.
            """
        }
    }
    
    private func generateWeekNotes(week: Int, phase: TrainingPhase, mileage: Double) -> String {
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        let progressionStatus = progressionReadiness?.overallReadiness ?? .buildingBase
        
        var notes = "Week \(week) • \(phase.rawValue) • \(String(format: "%.0f", mileage)) km target\n\n"
        
        // Add physiological context
        switch phase {
        case .baseBuilding:
            notes += "🎯 FOCUS: Building your aerobic foundation\n\n"
            
            switch aerobicStatus {
            case .needsDevelopment:
                notes += "You're in the foundation phase. This is the most important phase—don't rush it.\n\n"
                notes += "• Run by feel, not pace—conversational effort\n"
                notes += "• Walk whenever HR stays elevated for 60+ seconds\n"
                notes += "• Ignore pace completely this week\n"
                notes += "• The patient work now pays dividends later"
            case .developing:
                notes += "Your aerobic base is progressing! Keep building with relaxed effort.\n\n"
                notes += "• Continue focusing on relaxed effort, not pace\n"
                notes += "• Watch cardiac drift—if HR rises steadily, slow down\n"
                notes += "• You're building the engine that powers everything else"
            case .adequate, .strong:
                notes += "Solid aerobic foundation. Keep all runs easy this week.\n\n"
                notes += "• Easy runs should feel easy—don't turn them into tempo\n"
                notes += "• This aerobic work compounds over time\n"
                notes += "• Trust the process"
            case .unknown:
                notes += "Focus on consistent, easy running. We're building your aerobic base.\n\n"
                notes += "• Run by feel—conversational pace\n"
                notes += "• Listen to your body"
            }
            
        case .buildPhase:
            notes += "🎯 FOCUS: Adding quality while maintaining base\n\n"
            
            if progressionStatus == .readyForSpeedWork {
                notes += "You've earned harder workouts through consistent base building.\n\n"
                notes += "• Quality days should feel hard—easy days should feel EASY\n"
                notes += "• Don't add extra intensity\n"
                notes += "• Recovery between hard days is essential"
            } else {
                notes += "We're carefully introducing harder efforts.\n\n"
                notes += "• Most of your running should still be easy\n"
                notes += "• If tempo feels too hard, drop back to aerobic pace\n"
                notes += "• Don't force intensity your body isn't ready for"
            }
            
        case .peakPhase:
            notes += "🎯 FOCUS: Race-specific fitness while protecting aerobic gains\n\n"
            notes += "Peak training load—this is demanding.\n\n"
            notes += "• Prioritize sleep (8+ hours) and nutrition\n"
            notes += "• Don't add extra workouts\n"
            notes += "• Easy days are critical for adaptation\n"
            notes += "• Trust the training you've done"
            
        case .taper:
            notes += "🎯 FOCUS: Rest and sharpen\n\n"
            notes += "Reducing volume while keeping some intensity.\n\n"
            notes += "• You may feel restless—that's normal and good!\n"
            notes += "• Don't add miles because you feel 'too fresh'\n"
            notes += "• Sleep extra, eat well\n"
            notes += "• Your fitness is locked in—now let your body recover"
            
        case .raceWeek:
            notes += "🏁 RACE WEEK\n\n"
            notes += "Stay calm and trust your training.\n\n"
            notes += "• Light movement only—no proving anything\n"
            notes += "• Prioritize sleep\n"
            notes += "• Eat familiar foods\n"
            notes += "• Visualize your race going well"
            
        case .recovery:
            notes += "🎯 FOCUS: Active recovery\n\n"
            notes += "No hard efforts this week. Let your body adapt.\n\n"
            notes += "• Very easy running only (or rest)\n"
            notes += "• Sleep, nutrition, light stretching\n"
            notes += "• This is when you actually get stronger"
        }
        
        return notes
    }
    
    // MARK: - Calendar Generation
    
    private func generateCalendarMonths(from plan: TrainingCalendarPlan) -> [CalendarMonth] {
        var months: [CalendarMonth] = []
        let calendar = localCalendar
        
        // Get all days from the plan
        var trainingDayMap: [Date: TrainingDay] = [:]
        for week in plan.weeks {
            for day in week.days {
                let dayStart = calendar.startOfDay(for: day.date)
                trainingDayMap[dayStart] = day
            }
        }
        
        // Generate months from start to end (covers both user target date and estimate horizon if later)
        var currentMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: plan.startDate))!
        let horizon = max(plan.targetRaceDate, plan.estimatedGoalAchievementDate)
        let endMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: horizon))!
        
        while currentMonth <= endMonth {
            let days = generateCalendarDays(for: currentMonth, trainingDays: trainingDayMap)
            months.append(CalendarMonth(date: currentMonth, days: days))
            
            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: currentMonth) else { break }
            currentMonth = nextMonth
        }
        
        return months
    }
    
    private func generateCalendarDays(for month: Date, trainingDays: [Date: TrainingDay]) -> [CalendarDay] {
        var days: [CalendarDay] = []
        let calendar = localCalendar
        
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: month))!
        let monthRange = calendar.range(of: .day, in: .month, for: month)!
        
        // Get the weekday of the first day (1 = Sunday)
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        
        // Add leading days from previous month
        for i in 1..<firstWeekday {
            guard let date = calendar.date(byAdding: .day, value: -(firstWeekday - i), to: monthStart) else { continue }
            let dayNumber = calendar.component(.day, from: date)
            let dayStart = calendar.startOfDay(for: date)
            
            days.append(CalendarDay(
                date: date,
                dayNumber: dayNumber,
                isCurrentMonth: false,
                isToday: calendar.isDateInToday(date),
                trainingDay: trainingDays[dayStart],
                completedRun: trainingDays[dayStart]?.isCompleted ?? false
            ))
        }
        
        // Add days of the month
        for day in monthRange {
            guard let date = calendar.date(bySetting: .day, value: day, of: monthStart) else { continue }
            let dayStart = calendar.startOfDay(for: date)
            
            days.append(CalendarDay(
                date: date,
                dayNumber: day,
                isCurrentMonth: true,
                isToday: calendar.isDateInToday(date),
                trainingDay: trainingDays[dayStart],
                completedRun: trainingDays[dayStart]?.isCompleted ?? false
            ))
        }
        
        // Add trailing days to complete the grid (6 rows x 7 days = 42)
        let remaining = 42 - days.count
        if remaining > 0 && remaining < 14 {
            let lastDate = days.last?.date ?? month
            for i in 1...remaining {
                guard let date = calendar.date(byAdding: .day, value: i, to: lastDate) else { continue }
                let dayNumber = calendar.component(.day, from: date)
                let dayStart = calendar.startOfDay(for: date)
                
                days.append(CalendarDay(
                    date: date,
                    dayNumber: dayNumber,
                    isCurrentMonth: false,
                    isToday: calendar.isDateInToday(date),
                    trainingDay: trainingDays[dayStart],
                    completedRun: trainingDays[dayStart]?.isCompleted ?? false
                ))
            }
        }
        
        return days
    }
    
    // MARK: - Next Scheduled Workout Logic
    
    /// Gets the next uncompleted scheduled workout from the training plan.
    /// This ensures "Your next run" doesn't advance until the current workout is completed.
    /// Returns nil if there's no training plan or all workouts are completed.
    func getNextScheduledWorkout() -> TrainingDay? {
        guard let plan = fullTrainingPlan else { return nil }
        
        let calendar = localCalendar
        let today = calendar.startOfDay(for: Date())
        
        // Flatten all training days from all weeks
        let allDays = plan.weeks.flatMap { $0.days }
        
        // First, check if today has an uncompleted non-rest workout
        if let todayWorkout = allDays.first(where: { 
            calendar.startOfDay(for: $0.date) == today && 
            !$0.isRestDay && 
            !$0.isCompleted 
        }) {
            return todayWorkout
        }
        
        // If today's workout is completed (or it's a rest day), find the next uncompleted workout
        // Only look at future dates (not past uncompleted ones)
        let futureWorkouts = allDays.filter { day in
            let dayStart = calendar.startOfDay(for: day.date)
            return dayStart > today && !day.isRestDay && !day.isCompleted
        }.sorted { $0.date < $1.date }
        
        return futureWorkouts.first
    }
    
    /// Gets today's scheduled workout from the training plan, regardless of completion status.
    /// This is useful for displaying what was scheduled for today.
    func getTodayScheduledWorkout() -> TrainingDay? {
        guard let plan = fullTrainingPlan else { return nil }
        
        let calendar = localCalendar
        let today = calendar.startOfDay(for: Date())
        
        for week in plan.weeks {
            if let todayWorkout = week.days.first(where: { 
                calendar.startOfDay(for: $0.date) == today 
            }) {
                return todayWorkout
            }
        }
        
        return nil
    }
    
    /// Checks if today's scheduled workout has been completed
    var isTodayWorkoutCompleted: Bool {
        guard let todayWorkout = getTodayScheduledWorkout() else { return true }
        return todayWorkout.isCompleted || todayWorkout.isRestDay
    }
    
    // MARK: - Date Helpers / Run Matching
    
    private func startOfWeek(for date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }
    
    private func mapRunsByDay(_ runs: [AdvancedRunData], calendar: Calendar) -> [Date: AdvancedRunData] {
        var map: [Date: AdvancedRunData] = [:]
        for run in runs {
            let key = calendar.startOfDay(for: run.date)
            if let existing = map[key] {
                map[key] = (run.duration >= existing.duration) ? run : existing
            } else {
                map[key] = run
            }
        }
        return map
    }
    
    private func matchRun(on date: Date, from runs: [AdvancedRunData], calendar: Calendar) -> AdvancedRunData? {
        let key = calendar.startOfDay(for: date)
        return mapRunsByDay(runs, calendar: calendar)[key]
    }
    
    // MARK: - Persistence
    
    private func loadSavedData() {
        if let data = defaults.data(forKey: Keys.allGoals),
           let decoded = try? JSONDecoder().decode([RunningTimeGoal].self, from: data) {
            allGoals = decoded
            
            // Prefer stored activeGoalId if present.
            if let idString = defaults.string(forKey: Keys.activeGoalId),
               let id = UUID(uuidString: idString),
               let found = allGoals.first(where: { $0.id == id }) {
                activeGoal = found
            } else {
                // Fallback: first explicitly active, else most recently created.
                activeGoal = allGoals.first(where: { $0.isActive }) ?? allGoals.sorted(by: { $0.createdDate > $1.createdDate }).first
                defaults.set(activeGoal?.id.uuidString, forKey: Keys.activeGoalId)
            }
            
            // Normalize: ensure only one goal is active.
            if let activeId = activeGoal?.id {
                var changed = false
                allGoals = allGoals.map { g in
                    var updated = g
                    let shouldBeActive = (g.id == activeId)
                    if updated.isActive != shouldBeActive {
                        updated.isActive = shouldBeActive
                        changed = true
                    }
                    return updated
                }
                if changed {
                    saveGoals()
                }
            }
        }
    }
    
    private func saveGoals() {
        if let encoded = try? JSONEncoder().encode(allGoals) {
            defaults.set(encoded, forKey: Keys.allGoals)
        }
    }
}

// MARK: - Physiological Guidance
/// Guidance for HR-first training
struct PhysiologicalGuidance {
    let targetHRRange: ClosedRange<Int>
    let paceGuidance: String
    let durationGuidance: String
    let runWalkRecommended: Bool
}

// MARK: - Planned Workout
struct PlannedWorkout: Identifiable {
    let id = UUID()
    let date: Date
    let workoutType: WorkoutClassification
    let suggestedDistance: ClosedRange<Double>
    let suggestedDuration: ClosedRange<Int>
    let targetPaceRange: ClosedRange<Double>
    let targetHRZone: ClosedRange<Int>
    let isRestDay: Bool
    var isCompleted: Bool
    var actualRunId: UUID?
    
    var dayName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        formatter.locale = .current
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
    
    var shortDayName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        formatter.locale = .current
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
    
    var isToday: Bool {
        var cal = Calendar.current
        cal.locale = .current
        cal.timeZone = .current
        return cal.isDateInToday(date)
    }
    
    var isPast: Bool {
        var cal = Calendar.current
        cal.locale = .current
        cal.timeZone = .current
        return date < cal.startOfDay(for: Date())
    }
}

// MARK: - Smart Recommendation Helper Structs

/// Computed smart values for a recommendation based on user's actual data
struct SmartRecommendationValues {
    let distance: Double?
    let duration: Int?
    let hrTarget: ClosedRange<Int>?
    let typicalEasyDistance: Double?
    let typicalEasyHR: Int?
    let paceRange: ClosedRange<Double>?
    let distanceRationale: String?
}

/// Analysis of user's historical run patterns
struct UserRunPatterns {
    let avgEasyDistance: Double
    let avgEasyDuration: Double
    let avgEasyHR: Int
    let avgEasyPace: Double
    let bestEasyPace: Double
    let longestDistance: Double
    let longestDuration: Double
    let weeklyDistance: Double
    let weeklyRunCount: Int
    let avgTempoPace: Double
    let avgTempoHR: Int
    let hasEnoughData: Bool
    let easyRunCount: Int
    let hardRunCount: Int
    let longRunCount: Int
}
