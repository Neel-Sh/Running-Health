import Foundation
import SwiftUI

// MARK: - Running Goal with Target Time
/// Professional running goals with specific time targets
struct RunningTimeGoal: Identifiable, Codable, Equatable {
    let id: UUID
    var goalType: RunningGoalType
    var targetTime: TimeInterval // Target finish time in seconds
    var targetDate: Date? // Optional deadline
    var isActive: Bool
    var createdDate: Date
    var currentBestTime: TimeInterval? // User's current best for this distance
    
    init(
        id: UUID = UUID(),
        goalType: RunningGoalType,
        targetTime: TimeInterval,
        targetDate: Date? = nil,
        isActive: Bool = true,
        createdDate: Date = Date(),
        currentBestTime: TimeInterval? = nil
    ) {
        self.id = id
        self.goalType = goalType
        self.targetTime = targetTime
        self.targetDate = targetDate
        self.isActive = isActive
        self.createdDate = createdDate
        self.currentBestTime = currentBestTime
    }
    
    // MARK: - Computed Properties
    
    var targetPace: Double {
        targetTime / goalType.distance // seconds per km
    }
    
    var formattedTargetTime: String {
        RunCoachingFormatter.formatDuration(targetTime)
    }
    
    var formattedTargetPace: String {
        RunCoachingFormatter.formatPace(targetPace)
    }
    
    var progressPercentage: Double {
        guard let current = currentBestTime, current > 0 else { return 0 }
        // Calculate how close they are to goal (higher = better)
        let improvement = (current - targetTime) / current
        return max(0, min(100, (1 - improvement / max(0.5, improvement)) * 100))
    }
    
    var timeToGoal: TimeInterval? {
        guard let current = currentBestTime else { return nil }
        return current - targetTime
    }
    
    var daysRemaining: Int? {
        guard let deadline = targetDate else { return nil }
        return Calendar.current.dateComponents([.day], from: Date(), to: deadline).day
    }
    
    // MARK: - Preset Goals
    
    static func preset5K30Min() -> RunningTimeGoal {
        RunningTimeGoal(goalType: .fiveK, targetTime: 30 * 60)
    }
    
    static func preset5K25Min() -> RunningTimeGoal {
        RunningTimeGoal(goalType: .fiveK, targetTime: 25 * 60)
    }
    
    static func preset5K20Min() -> RunningTimeGoal {
        RunningTimeGoal(goalType: .fiveK, targetTime: 20 * 60)
    }
    
    static func preset10K60Min() -> RunningTimeGoal {
        RunningTimeGoal(goalType: .tenK, targetTime: 60 * 60)
    }
    
    static func preset10K50Min() -> RunningTimeGoal {
        RunningTimeGoal(goalType: .tenK, targetTime: 50 * 60)
    }
    
    static func presetHalfMarathon2Hours() -> RunningTimeGoal {
        RunningTimeGoal(goalType: .halfMarathon, targetTime: 2 * 60 * 60)
    }
    
    static func presetMarathon4Hours() -> RunningTimeGoal {
        RunningTimeGoal(goalType: .marathon, targetTime: 4 * 60 * 60)
    }
    
    static var presets: [RunningTimeGoal] {
        [
            preset5K30Min(),
            preset5K25Min(),
            preset5K20Min(),
            preset10K60Min(),
            preset10K50Min(),
            presetHalfMarathon2Hours(),
            presetMarathon4Hours()
        ]
    }
}

// MARK: - Goal Types
enum RunningGoalType: String, Codable, CaseIterable {
    case oneK = "1K"
    case threeK = "3K"
    case fiveK = "5K"
    case tenK = "10K"
    case halfMarathon = "Half Marathon"
    case marathon = "Marathon"
    case custom = "Custom"
    
    var distance: Double {
        switch self {
        case .oneK: return 1.0
        case .threeK: return 3.0
        case .fiveK: return 5.0
        case .tenK: return 10.0
        case .halfMarathon: return 21.0975
        case .marathon: return 42.195
        case .custom: return 0
        }
    }
    
    var icon: String {
        switch self {
        case .oneK: return "1.circle.fill"
        case .threeK: return "3.circle.fill"
        case .fiveK: return "5.circle.fill"
        case .tenK: return "10.circle.fill"
        case .halfMarathon: return "medal.fill"
        case .marathon: return "trophy.fill"
        case .custom: return "slider.horizontal.3"
        }
    }
    
    var color: String {
        switch self {
        case .oneK: return "10B981"
        case .threeK: return "34D399"
        case .fiveK: return "3B82F6"
        case .tenK: return "8B5CF6"
        case .halfMarathon: return "F59E0B"
        case .marathon: return "EC4899"
        case .custom: return "6B7280"
        }
    }
    
    var displayName: String {
        rawValue
    }
}

// MARK: - Workout Classification
/// Classifies each workout based on metrics and goal context
enum WorkoutClassification: String, Codable, CaseIterable {
    case easyBase = "Easy/Base"
    case aerobicEndurance = "Aerobic Endurance"
    case tempo = "Tempo"
    case intervals = "Intervals"
    case longRun = "Long Run"
    case recovery = "Recovery"
    case race = "Race"
    case speedWork = "Speed Work"
    case hillTraining = "Hill Training"
    
    var description: String {
        switch self {
        case .easyBase:
            return "Builds aerobic foundation at conversational pace"
        case .aerobicEndurance:
            return "Develops cardiovascular efficiency in zone 2-3"
        case .tempo:
            return "Improves lactate threshold at comfortably hard pace"
        case .intervals:
            return "Boosts VO2 max through high-intensity repeats"
        case .longRun:
            return "Builds endurance and mental fortitude"
        case .recovery:
            return "Promotes active recovery and reduces fatigue"
        case .race:
            return "Race day or time trial effort"
        case .speedWork:
            return "Develops neuromuscular speed and running economy"
        case .hillTraining:
            return "Builds power and running strength"
        }
    }
    
    var icon: String {
        switch self {
        case .easyBase: return "figure.walk"
        case .aerobicEndurance: return "heart.fill"
        case .tempo: return "speedometer"
        case .intervals: return "bolt.horizontal.fill"
        case .longRun: return "arrow.right.to.line.alt"
        case .recovery: return "bed.double.fill"
        case .race: return "flag.checkered"
        case .speedWork: return "bolt.fill"
        case .hillTraining: return "mountain.2.fill"
        }
    }
    
    var color: String {
        switch self {
        case .easyBase: return "34D399"
        case .aerobicEndurance: return "10B981"
        case .tempo: return "F59E0B"
        case .intervals: return "EF4444"
        case .longRun: return "3B82F6"
        case .recovery: return "8B5CF6"
        case .race: return "EC4899"
        case .speedWork: return "F97316"
        case .hillTraining: return "9333EA"
        }
    }
    
    /// Primary training benefit
    var trainingBenefit: TrainingBenefit {
        switch self {
        case .easyBase, .aerobicEndurance, .longRun:
            return .endurance
        case .tempo, .intervals, .speedWork:
            return .speed
        case .recovery:
            return .recovery
        case .race:
            return .performance
        case .hillTraining:
            return .strength
        }
    }
    
    /// Recommended heart rate zone range
    var targetHRZones: ClosedRange<Int> {
        switch self {
        case .recovery: return 1...1
        case .easyBase: return 1...2
        case .aerobicEndurance: return 2...3
        case .tempo: return 3...4
        case .longRun: return 2...3
        case .intervals, .speedWork: return 4...5
        case .race: return 3...5
        case .hillTraining: return 3...4
        }
    }
    
    /// Expected RPE (Rate of Perceived Exertion) 1-10
    var expectedRPE: ClosedRange<Int> {
        switch self {
        case .recovery: return 2...3
        case .easyBase: return 3...4
        case .aerobicEndurance: return 4...5
        case .tempo: return 6...7
        case .longRun: return 4...6
        case .intervals: return 8...9
        case .speedWork: return 8...10
        case .race: return 7...10
        case .hillTraining: return 7...8
        }
    }
}

// MARK: - Training Benefit
enum TrainingBenefit: String, Codable {
    case endurance = "Endurance"
    case speed = "Speed"
    case recovery = "Recovery"
    case strength = "Strength"
    case performance = "Performance"
    
    var icon: String {
        switch self {
        case .endurance: return "heart.fill"
        case .speed: return "bolt.fill"
        case .recovery: return "bed.double.fill"
        case .strength: return "figure.strengthtraining.traditional"
        case .performance: return "star.fill"
        }
    }
    
    var color: String {
        switch self {
        case .endurance: return "3B82F6"
        case .speed: return "F59E0B"
        case .recovery: return "8B5CF6"
        case .strength: return "EF4444"
        case .performance: return "10B981"
        }
    }
}

// MARK: - Post-Run Feedback
/// Comprehensive feedback generated after each run
struct PostRunFeedback: Identifiable {
    let id = UUID()
    let runDate: Date
    let runId: UUID
    
    // Classification
    let classification: WorkoutClassification
    let trainingBenefit: TrainingBenefit
    
    // Analysis
    let performanceScore: Double // 0-100
    let effortAssessment: EffortAssessment
    let paceAnalysis: PaceAnalysis
    let heartRateAnalysis: HeartRateAnalysis
    
    // Plain language insight
    let insightTitle: String
    let insightBody: String
    let keyTakeaways: [String]
    
    // Warnings (if any)
    let warnings: [CoachingWarning]
    
    // Goal contribution
    let goalContribution: GoalContribution?
}

// MARK: - Effort Assessment
struct EffortAssessment {
    let perceivedDifficulty: PerceivedDifficulty
    let explanation: String
    let factors: [EffortFactor]
}

enum PerceivedDifficulty: String {
    case veryEasy = "Very Easy"
    case easy = "Easy"
    case moderate = "Moderate"
    case challenging = "Challenging"
    case hard = "Hard"
    case veryHard = "Very Hard"
    case maximal = "Maximal"
    
    var color: String {
        switch self {
        case .veryEasy, .easy: return "10B981"
        case .moderate: return "34D399"
        case .challenging: return "F59E0B"
        case .hard: return "F97316"
        case .veryHard, .maximal: return "EF4444"
        }
    }
}

struct EffortFactor: Identifiable {
    let id = UUID()
    let factor: String
    let impact: EffortImpact
    let description: String
}

enum EffortImpact: String {
    case increased = "Increased Effort"
    case decreased = "Decreased Effort"
    case neutral = "Neutral"
    
    var color: String {
        switch self {
        case .increased: return "EF4444"
        case .decreased: return "10B981"
        case .neutral: return "6B7280"
        }
    }
    
    var icon: String {
        switch self {
        case .increased: return "arrow.up"
        case .decreased: return "arrow.down"
        case .neutral: return "minus"
        }
    }
}

// MARK: - Pace Analysis
struct PaceAnalysis {
    let averagePace: Double // sec/km
    let variability: PaceVariability
    let consistencyScore: Double // 0-100
    let splitAnalysis: String
    let targetComparison: String? // vs goal pace if applicable
}

enum PaceVariability: String {
    case veryConsistent = "Very Consistent"
    case consistent = "Consistent"
    case moderate = "Moderate Variation"
    case variable = "Variable"
    case erratic = "Erratic"
    
    var color: String {
        switch self {
        case .veryConsistent, .consistent: return "10B981"
        case .moderate: return "F59E0B"
        case .variable, .erratic: return "EF4444"
        }
    }
}

// MARK: - Heart Rate Analysis
struct HeartRateAnalysis {
    let averageHR: Int
    let maxHR: Int
    let percentOfMaxHR: Double
    let dominantZone: Int
    let zoneDistribution: [Int: Double] // Zone -> percentage of time
    let cardiacDrift: Double? // HR increase over time (cardiac drift %)
    let aerobicDecoupling: Double? // Pace:HR decoupling percentage
    let interpretation: String
    let limitationIdentified: HeartRateLimitation?
}

enum HeartRateLimitation: String {
    case aerobicBaseWeak = "Aerobic Foundation Building"
    case lactateThresholdLow = "Threshold Development Needed"
    case cardiacDriftHigh = "Cardiac Drift Elevated"
    case overexertion = "Recovery Needed"
    case dehydration = "Possible Dehydration"
    case fatigue = "Accumulated Fatigue"
    
    var explanation: String {
        switch self {
        case .aerobicBaseWeak:
            return "Your heart rate is elevated for this pace, which indicates your aerobic base is still developing. This is completely normal and expected—it means your cardiovascular system is building the efficiency that makes faster running possible later."
        case .lactateThresholdLow:
            return "When lactate builds up faster than your body can clear it, you feel that burning sensation and need to slow down. Your threshold improves with targeted tempo work, but only after your aerobic foundation can support it."
        case .cardiacDriftHigh:
            return "Your heart rate increased during the run while pace stayed steady. This 'cardiac drift' suggests the duration or intensity was challenging for your current fitness. It's useful feedback, not a failure."
        case .overexertion:
            return "Heart rate data shows extended time at or near maximum effort. While hard efforts drive adaptation, balance with recovery is essential for the gains to stick."
        case .dehydration:
            return "Heart rate pattern suggests possible dehydration—when blood volume drops, your heart works harder to deliver oxygen. This can make runs feel harder than they should."
        case .fatigue:
            return "Higher than expected heart rate at this pace often indicates accumulated fatigue from recent training. Your body is signaling it needs more recovery time."
        }
    }
    
    var recommendation: String {
        switch self {
        case .aerobicBaseWeak:
            return "Focus on relaxed, easy running with heart rate in a comfortable range (aim for conversational pace). Walk uphills or take walk breaks whenever HR stays elevated for 60+ seconds. This builds your aerobic base effectively."
        case .lactateThresholdLow:
            return "Continue building your aerobic foundation with 4-6 weeks of easy running. Tempo runs will become available when your efficiency improves—speaking in short phrases only."
        case .cardiacDriftHigh:
            return "Try shorter runs (20-30 min) at a relaxed pace where HR stays stable. Build duration gradually—add time only when drift stays manageable."
        case .overexertion:
            return "Your next 2-3 runs should be genuinely easy—prioritize relaxed effort. Sleep and nutrition are when adaptation happens. Hard efforts require recovery to produce results."
        case .dehydration:
            return "Hydrate well before runs (pale urine is the goal). For runs over 45 minutes, bring water. Consider electrolytes in hot weather."
        case .fatigue:
            return "Take 1-2 genuinely easy days. Sleep is when adaptation happens—aim for 7-9 hours. If tired, short recovery runs beat pushing through."
        }
    }
}

// MARK: - Coaching Warning
struct CoachingWarning: Identifiable {
    let id = UUID()
    let type: WarningType
    let severity: WarningSeverity
    let title: String
    let message: String
    let recommendation: String
}

enum WarningType: String {
    case overtraining = "Overtraining Risk"
    case highHRExposure = "High HR Zone Exposure"
    case insufficientRecovery = "Insufficient Recovery"
    case paceHRMismatch = "Pace/HR Mismatch"
    case trainingImbalance = "Training Imbalance"
    case injuryRisk = "Injury Risk"
    case progressionTooFast = "Progression Too Fast"
}

enum WarningSeverity: String {
    case info = "Info"
    case caution = "Caution"
    case warning = "Warning"
    case critical = "Critical"
    
    var color: String {
        switch self {
        case .info: return "3B82F6"
        case .caution: return "F59E0B"
        case .warning: return "F97316"
        case .critical: return "EF4444"
        }
    }
    
    var icon: String {
        switch self {
        case .info: return "info.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .warning: return "exclamationmark.circle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }
}

// MARK: - Goal Contribution
struct GoalContribution {
    let goal: RunningTimeGoal
    let contributionType: ContributionType
    let percentageTowardsGoal: Double
    let estimatedTimeToGoal: Int? // Days
    let explanation: String
}

enum ContributionType: String {
    case directProgress = "Direct Progress"
    case buildingBase = "Building Base"
    case speedDevelopment = "Speed Development"
    case recovery = "Active Recovery"
    case maintenance = "Maintenance"
    
    var icon: String {
        switch self {
        case .directProgress: return "arrow.up.circle.fill"
        case .buildingBase: return "building.2.fill"
        case .speedDevelopment: return "bolt.circle.fill"
        case .recovery: return "heart.circle.fill"
        case .maintenance: return "equal.circle.fill"
        }
    }
    
    var color: String {
        switch self {
        case .directProgress: return "10B981"
        case .buildingBase: return "3B82F6"
        case .speedDevelopment: return "F59E0B"
        case .recovery: return "8B5CF6"
        case .maintenance: return "6B7280"
        }
    }
}

// MARK: - Next Run Recommendation
struct NextRunRecommendation: Identifiable {
    let id = UUID()
    let workoutType: WorkoutClassification
    let suggestedDistance: ClosedRange<Double> // km
    let suggestedDuration: ClosedRange<Int> // minutes
    let targetPaceRange: ClosedRange<Double> // sec/km
    let targetHRZone: ClosedRange<Int>
    let priority: RecommendationPriority
    let rationale: String
    let detailedDescription: String
    let warmupSuggestion: String
    let cooldownSuggestion: String
    let alternatives: [WorkoutClassification]
    
    // MARK: - Smart Computed Values (based on user's actual data)
    
    /// Precise recommended distance based on user's training history
    var smartDistance: Double?
    
    /// Precise recommended duration based on user's training history
    var smartDuration: Int?
    
    /// Target heart rate range in actual BPM (not just zone numbers)
    var smartHRTarget: ClosedRange<Int>?
    
    /// The user's typical easy run distance (for context)
    var userTypicalEasyDistance: Double?
    
    /// The user's typical easy run HR (for context)
    var userTypicalEasyHR: Int?
    
    /// Estimated pace range based on target HR and user's data
    var smartPaceRange: ClosedRange<Double>?
    
    /// Why this specific distance/duration was chosen
    var distanceRationale: String?
    
    /// Formatted display helpers
    var formattedSmartDistance: String {
        guard let dist = smartDistance else {
            let avg = (suggestedDistance.lowerBound + suggestedDistance.upperBound) / 2
            return String(format: "%.1f km", avg)
        }
        return String(format: "%.1f km", dist)
    }
    
    var formattedSmartDuration: String {
        guard let dur = smartDuration else {
            let avg = (suggestedDuration.lowerBound + suggestedDuration.upperBound) / 2
            return "\(avg) min"
        }
        return "\(dur) min"
    }
    
    var formattedSmartHR: String {
        guard let hr = smartHRTarget else {
            return "\(targetHRZone.lowerBound)–\(targetHRZone.upperBound) bpm"
        }
        return "\(hr.lowerBound)–\(hr.upperBound) bpm"
    }
    
    var formattedSmartPace: String? {
        guard let pace = smartPaceRange else { return nil }
        let lowMin = Int(pace.lowerBound) / 60
        let lowSec = Int(pace.lowerBound) % 60
        let highMin = Int(pace.upperBound) / 60
        let highSec = Int(pace.upperBound) % 60
        return String(format: "%d:%02d–%d:%02d /km", lowMin, lowSec, highMin, highSec)
    }
}

enum RecommendationPriority: String {
    case essential = "Essential"
    case recommended = "Recommended"
    case optional = "Optional"
    
    var color: String {
        switch self {
        case .essential: return "EF4444"
        case .recommended: return "F59E0B"
        case .optional: return "10B981"
        }
    }
}

// MARK: - Weekly Training Summary
struct WeeklyTrainingSummary: Identifiable {
    let id = UUID()
    let weekStartDate: Date
    let weekEndDate: Date
    
    // Volume
    let totalDistance: Double
    let totalDuration: TimeInterval
    let numberOfRuns: Int
    
    // Intensity distribution
    let easyRunPercentage: Double
    let moderateRunPercentage: Double
    let hardRunPercentage: Double
    
    // Zone distribution
    let zone1Time: TimeInterval
    let zone2Time: TimeInterval
    let zone3Time: TimeInterval
    let zone4Time: TimeInterval
    let zone5Time: TimeInterval
    
    // Training load
    let weeklyTSS: Double
    let loadChange: Double // % change from previous week
    let isProgressiveOverload: Bool
    
    // Balance assessment
    let trainingBalance: TrainingBalance
    let recommendations: [String]
    
    // Computed
    var totalZoneTime: TimeInterval {
        zone1Time + zone2Time + zone3Time + zone4Time + zone5Time
    }
    
    var highIntensityPercentage: Double {
        guard totalZoneTime > 0 else { return 0 }
        return ((zone4Time + zone5Time) / totalZoneTime) * 100
    }
    
    var formattedTotalDistance: String {
        String(format: "%.1f km", totalDistance)
    }
    
    var formattedTotalDuration: String {
        RunCoachingFormatter.formatDuration(totalDuration)
    }
}

enum TrainingBalance: String {
    case optimal = "Optimal"
    case tooEasy = "Too Easy"
    case tooHard = "Too Hard"
    case imbalanced = "Imbalanced"
    case undertrained = "Undertrained"
    case overtrained = "Overtrained"
    
    var color: String {
        switch self {
        case .optimal: return "10B981"
        case .tooEasy, .undertrained: return "3B82F6"
        case .tooHard, .imbalanced: return "F59E0B"
        case .overtrained: return "EF4444"
        }
    }
    
    var icon: String {
        switch self {
        case .optimal: return "checkmark.circle.fill"
        case .tooEasy, .undertrained: return "arrow.down.circle.fill"
        case .tooHard, .imbalanced: return "exclamationmark.triangle.fill"
        case .overtrained: return "xmark.circle.fill"
        }
    }
    
    var description: String {
        switch self {
        case .optimal:
            return "Great balance of easy and hard runs. Keep it up!"
        case .tooEasy:
            return "Training could be more challenging to drive adaptation."
        case .tooHard:
            return "Too much intensity. Add more easy days to avoid burnout."
        case .imbalanced:
            return "Mix of workouts needs adjustment for better progression."
        case .undertrained:
            return "Volume is lower than optimal for your goals."
        case .overtrained:
            return "Warning: High risk of overtraining. Prioritize recovery."
        }
    }
}

// MARK: - Full Training Calendar Plan
/// A complete multi-week training plan to achieve a goal
struct TrainingCalendarPlan: Identifiable, Codable {
    let id: UUID
    let goalId: UUID
    let goalType: RunningGoalType
    let targetTime: TimeInterval
    let startDate: Date
    let targetRaceDate: Date
    let totalWeeks: Int
    let currentWeek: Int
    let estimatedGoalAchievementDate: Date
    var weeks: [TrainingWeek]
    let fitnessAssessment: FitnessAssessment
    let planType: TrainingPlanType
    
    init(
        id: UUID = UUID(),
        goalId: UUID,
        goalType: RunningGoalType,
        targetTime: TimeInterval,
        startDate: Date = Date(),
        targetRaceDate: Date,
        totalWeeks: Int,
        currentWeek: Int = 1,
        estimatedGoalAchievementDate: Date,
        weeks: [TrainingWeek],
        fitnessAssessment: FitnessAssessment,
        planType: TrainingPlanType
    ) {
        self.id = id
        self.goalId = goalId
        self.goalType = goalType
        self.targetTime = targetTime
        self.startDate = startDate
        self.targetRaceDate = targetRaceDate
        self.totalWeeks = totalWeeks
        self.currentWeek = currentWeek
        self.estimatedGoalAchievementDate = estimatedGoalAchievementDate
        self.weeks = weeks
        self.fitnessAssessment = fitnessAssessment
        self.planType = planType
    }
    
    /// Days remaining until the user-selected goal deadline (if set) / target race date.
    var daysUntilGoal: Int {
        Calendar.current.dateComponents([.day], from: Date(), to: targetRaceDate).day ?? 0
    }

    /// Days remaining until the system-estimated date the goal is realistically achievable.
    var estimatedDaysUntilGoal: Int {
        Calendar.current.dateComponents([.day], from: Date(), to: estimatedGoalAchievementDate).day ?? 0
    }
    
    var weeksUntilGoal: Int {
        (daysUntilGoal + 6) / 7
    }
    
    var progressPercentage: Double {
        guard totalWeeks > 0 else { return 0 }
        return Double(currentWeek - 1) / Double(totalWeeks) * 100
    }
}

enum TrainingPlanType: String, Codable, CaseIterable {
    case beginner = "Beginner"
    case intermediate = "Intermediate"
    case advanced = "Advanced"
    case maintenance = "Maintenance"
    
    var description: String {
        switch self {
        case .beginner: return "Build aerobic base with gradual progression"
        case .intermediate: return "Balanced training with quality sessions"
        case .advanced: return "High volume with varied intensity"
        case .maintenance: return "Maintain fitness with consistent running"
        }
    }
    
    var runsPerWeek: ClosedRange<Int> {
        switch self {
        case .beginner: return 3...4
        case .intermediate: return 4...5
        case .advanced: return 5...6
        case .maintenance: return 3...4
        }
    }
}

// Note: RunningFitnessLevel is defined in AdvancedRunningService.swift

struct FitnessAssessment: Codable {
    let currentFitnessLevel: RunningFitnessLevel
    let estimatedVO2Max: Double
    let currentBestPace: Double // sec/km
    let weeklyMileage: Double
    let consistencyScore: Double // 0-100
    let strengthAreas: [String]
    let improvementAreas: [String]
    let recommendedPlanType: TrainingPlanType
    let estimatedWeeksToGoal: Int
}

// MARK: - Training Week
struct TrainingWeek: Identifiable, Codable {
    let id: UUID
    let weekNumber: Int
    let startDate: Date
    let endDate: Date
    let phase: TrainingPhase
    let targetMileage: Double
    let focusArea: String
    var days: [TrainingDay]
    let weekNotes: String
    
    init(
        id: UUID = UUID(),
        weekNumber: Int,
        startDate: Date,
        endDate: Date,
        phase: TrainingPhase,
        targetMileage: Double,
        focusArea: String,
        days: [TrainingDay],
        weekNotes: String
    ) {
        self.id = id
        self.weekNumber = weekNumber
        self.startDate = startDate
        self.endDate = endDate
        self.phase = phase
        self.targetMileage = targetMileage
        self.focusArea = focusArea
        self.days = days
        self.weekNotes = weekNotes
    }
    
    var completedMileage: Double {
        days.filter { $0.isCompleted }.reduce(0) { $0 + $1.targetDistance }
    }
    
    var completionPercentage: Double {
        let totalWorkouts = days.filter { !$0.isRestDay }.count
        let completedWorkouts = days.filter { $0.isCompleted }.count
        guard totalWorkouts > 0 else { return 0 }
        return Double(completedWorkouts) / Double(totalWorkouts) * 100
    }
    
    var isCurrentWeek: Bool {
        let now = Date()
        return now >= startDate && now <= endDate
    }
}

enum TrainingPhase: String, Codable, CaseIterable {
    case baseBuilding = "Foundation"
    case buildPhase = "Build"
    case peakPhase = "Sharpen"
    case taper = "Taper"
    case raceWeek = "Race Week"
    case recovery = "Recovery"
    
    var color: String {
        switch self {
        case .baseBuilding: return "34D399"
        case .buildPhase: return "3B82F6"
        case .peakPhase: return "F59E0B"
        case .taper: return "8B5CF6"
        case .raceWeek: return "EC4899"
        case .recovery: return "6EE7B7"
        }
    }
    
    var icon: String {
        switch self {
        case .baseBuilding: return "building.2.fill"
        case .buildPhase: return "chart.line.uptrend.xyaxis"
        case .peakPhase: return "bolt.fill"
        case .taper: return "arrow.down.right"
        case .raceWeek: return "flag.checkered"
        case .recovery: return "heart.fill"
        }
    }
    
    var description: String {
        switch self {
        case .baseBuilding: return "Building aerobic foundation through relaxed, easy running"
        case .buildPhase: return "Adding quality workouts as your aerobic base strengthens"
        case .peakPhase: return "Sharpening fitness with race-specific work"
        case .taper: return "Reducing volume while maintaining sharpness"
        case .raceWeek: return "Final preparation and race day"
        case .recovery: return "Post-race recovery and regeneration"
        }
    }
}

// MARK: - Training Day
struct TrainingDay: Identifiable, Codable {
    let id: UUID
    let date: Date
    let dayOfWeek: Int // 1 = Sunday
    let workoutType: WorkoutClassification
    let isRestDay: Bool
    let targetDistance: Double // km
    let targetDuration: Int // minutes
    let targetPaceRange: PaceRange
    let targetHRZone: HRZoneRange
    let workoutDescription: String
    let detailedInstructions: String
    let warmup: String
    let mainSet: String
    let cooldown: String
    var isCompleted: Bool
    var actualRunId: UUID?
    var notes: String
    
    init(
        id: UUID = UUID(),
        date: Date,
        dayOfWeek: Int,
        workoutType: WorkoutClassification,
        isRestDay: Bool,
        targetDistance: Double,
        targetDuration: Int,
        targetPaceRange: PaceRange,
        targetHRZone: HRZoneRange,
        workoutDescription: String,
        detailedInstructions: String,
        warmup: String = "",
        mainSet: String = "",
        cooldown: String = "",
        isCompleted: Bool = false,
        actualRunId: UUID? = nil,
        notes: String = ""
    ) {
        self.id = id
        self.date = date
        self.dayOfWeek = dayOfWeek
        self.workoutType = workoutType
        self.isRestDay = isRestDay
        self.targetDistance = targetDistance
        self.targetDuration = targetDuration
        self.targetPaceRange = targetPaceRange
        self.targetHRZone = targetHRZone
        self.workoutDescription = workoutDescription
        self.detailedInstructions = detailedInstructions
        self.warmup = warmup
        self.mainSet = mainSet
        self.cooldown = cooldown
        self.isCompleted = isCompleted
        self.actualRunId = actualRunId
        self.notes = notes
    }
    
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
    
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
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
    
    var isFuture: Bool {
        var cal = Calendar.current
        cal.locale = .current
        cal.timeZone = .current
        return date > cal.startOfDay(for: Date().addingTimeInterval(86400))
    }
}

struct PaceRange: Codable {
    let min: Double // sec/km
    let max: Double // sec/km
    
    var formatted: String {
        "\(RunCoachingFormatter.formatPace(min))-\(RunCoachingFormatter.formatPace(max))"
    }
}

struct HRZoneRange: Codable {
    let min: Int
    let max: Int
    
    var formatted: String {
        min == max ? "Zone \(min)" : "Zone \(min)-\(max)"
    }
}

// MARK: - Calendar Month View Model
struct CalendarMonth: Identifiable {
    let id = UUID()
    let date: Date
    let days: [CalendarDay]
    
    var monthName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }
}

struct CalendarDay: Identifiable {
    let id = UUID()
    let date: Date
    let dayNumber: Int
    let isCurrentMonth: Bool
    let isToday: Bool
    var trainingDay: TrainingDay?
    var completedRun: Bool
    
    var hasWorkout: Bool {
        trainingDay != nil && !(trainingDay?.isRestDay ?? true)
    }
}

// MARK: - Physiological Coaching Feedback
/// Extended feedback for physiological-first coaching

struct PhysiologicalCoachingFeedback: Identifiable {
    let id = UUID()
    let runId: UUID
    let runDate: Date
    
    // Core physiological assessment
    let physiologicalIntensity: String
    let hrPercentOfMax: Double
    let aerobicBaseStatus: String
    
    // Mismatch detection
    let hadIntensityMismatch: Bool
    let mismatchExplanation: String?
    
    // Actionable guidance
    let primaryAction: String
    let actionableSteps: [String]
    
    // Goal context
    let goalContextExplanation: String
    
    // Educational content
    let whyItMatters: String
    let longTermBenefit: String
}

/// Progression gate status for determining training readiness
struct ProgressionGateDisplay: Identifiable {
    let id = UUID()
    let gateName: String
    let isPassed: Bool
    let explanation: String
    let icon: String
    
    var color: String {
        isPassed ? "10B981" : "F59E0B"
    }
}

/// Run-walk strategy recommendation
struct RunWalkStrategy {
    let runDurationSeconds: Int
    let walkDurationSeconds: Int
    let targetHR: ClosedRange<Int>
    let totalDurationMinutes: Int
    let explanation: String
    
    var formatted: String {
        "Run \(runDurationSeconds / 60) min, Walk \(walkDurationSeconds / 60) min"
    }
    
    static var beginner: RunWalkStrategy {
        RunWalkStrategy(
            runDurationSeconds: 180, // 3 minutes
            walkDurationSeconds: 60, // 1 minute
            targetHR: 120...145,
            totalDurationMinutes: 25,
            explanation: "Start with 3:1 run-walk ratio. Aim for a relaxed effort during run portions. Walk whenever HR stays elevated for 60+ seconds—this builds fitness effectively."
        )
    }
    
    static var developing: RunWalkStrategy {
        RunWalkStrategy(
            runDurationSeconds: 300, // 5 minutes
            walkDurationSeconds: 60, // 1 minute
            targetHR: 125...150,
            totalDurationMinutes: 30,
            explanation: "5:1 run-walk ratio shows your aerobic base is progressing. Continue walking whenever HR climbs—you're building the foundation for continuous easy running."
        )
    }
}

// MARK: - Formatting Helpers
struct RunCoachingFormatter {
    static func formatDuration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = Int(seconds) % 3600 / 60
        let secs = Int(seconds) % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
    
    static func formatPace(_ secondsPerKm: Double) -> String {
        guard secondsPerKm > 0 && secondsPerKm.isFinite else { return "--:--" }
        let minutes = Int(secondsPerKm) / 60
        let seconds = Int(secondsPerKm) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    static func formatPaceWithUnit(_ secondsPerKm: Double) -> String {
        return "\(formatPace(secondsPerKm)) /km"
    }
    
    static func formatDistance(_ km: Double) -> String {
        if km >= 1 {
            return String(format: "%.1f km", km)
        }
        return String(format: "%.0f m", km * 1000)
    }
    
    static func formatHeartRate(_ bpm: Int) -> String {
        return "\(bpm) bpm"
    }
    
    static func formatPercentage(_ value: Double) -> String {
        return String(format: "%.0f%%", value)
    }
}

