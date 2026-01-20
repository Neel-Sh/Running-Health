import Foundation
import SwiftUI

// MARK: - Physiological Coaching Engine
/// Data-driven coaching system that uses ACTUAL run data to make smart recommendations
/// Never uses fixed HR targets - all thresholds are derived from user's observed data

@MainActor
class PhysiologicalCoachingEngine: ObservableObject {
    static let shared = PhysiologicalCoachingEngine()
    
    // MARK: - Dependencies
    private var userProfile: UserProfileManager { UserProfileManager.shared }
    
    // MARK: - Published State
    @Published var aerobicBaseStatus: AerobicBaseStatus = .unknown
    @Published var progressionGateStatus: ProgressionGateStatus = .buildingBase
    @Published var recentPhysiologicalAnalyses: [PhysiologicalRunAnalysis] = []
    @Published var trainingReadiness: TrainingReadiness = .unknown
    
    // MARK: - Adaptive Thresholds (derived from ACTUAL data)
    @Published var estimatedHRMax: Int = 190
    @Published var estimatedAeT: Int = 145      // Aerobic threshold from drift analysis
    @Published var estimatedLTHR: Int = 165     // Lactate threshold HR
    @Published var easyHRBand: ClosedRange<Int> = 130...150
    @Published var currentPhase: TrainingPhaseType = .base
    @Published var dataConfidence: Double = 0.0  // 0-1 based on data sufficiency
    
    private init() {}
    
    // MARK: - ALGORITHM 1: HRmax Estimation
    /// Gets max HR from user profile FIRST, then estimates if not available
    /// PRIORITY: 1. User's saved max HR, 2. Observed from runs, 3. Age-based calculation
    func estimateHRMax(from runs: [AdvancedRunData], userAge: Int?) -> Int {
        // PRIORITY 1: Use user's saved max HR from profile if set and reasonable
        let savedMaxHR = userProfile.maxHeartRate
        if savedMaxHR > 150 && savedMaxHR < 220 {
            // User has a saved max HR - trust it
            self.estimatedHRMax = savedMaxHR
            return savedMaxHR
        }
        
        // PRIORITY 2: Observe from actual run data
        let ninetyDaysAgo = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        let recentRuns = runs.filter { $0.date >= ninetyDaysAgo && $0.avgHeartRate > 0 }
        
        // Use the MAXIMUM HR from each run, not the average
        let observedMaxes = recentRuns.compactMap { run -> Int? in
            // Use maxHeartRate if available, otherwise estimate from avgHeartRate + typical variation
            if run.maxHeartRate > 0 {
                return run.maxHeartRate
            } else if run.avgHeartRate > 0 {
                // If only avgHR available, max is typically 5-15 bpm higher during hard runs
                return run.avgHeartRate + 8
            }
            return nil
        }
        let observedPeak = observedMaxes.max() ?? 0
        
        // PRIORITY 3: Age-based estimate if available (Tanaka formula: 208 - 0.7 * age)
        var ageBased: Int? = nil
        if let age = userAge ?? userProfile.age, age > 0 {
            ageBased = 208 - Int(0.7 * Double(age))
        }
        
        // Determine final estimate
        var hrMaxEst: Int
        if observedPeak > 0 {
            // Have observed data - use it, but consider age-based if available
            if let ageEst = ageBased {
                hrMaxEst = max(observedPeak, ageEst - 5)
            } else {
                hrMaxEst = observedPeak + 5 // Small buffer since might not have hit true max
            }
        } else if let ageEst = ageBased {
            // No observed data - use age-based
            hrMaxEst = ageEst
        } else {
            // No data at all - use conservative default
            hrMaxEst = 185
        }
        
        // Clamp to reasonable range [160, 220]
        hrMaxEst = min(max(hrMaxEst, 160), 220)
        
        self.estimatedHRMax = hrMaxEst
        return hrMaxEst
    }
    
    // MARK: - ALGORITHM 2: HR Drift Calculation
    /// Calculates cardiac drift for a run (% HR rise at steady pace)
    func calculateHRDrift(for run: AdvancedRunData) -> Double {
        // Need HR zone data to calculate drift
        guard run.duration >= 600 else { return 0.0 } // Need at least 10 min
        
        // Use the HR zones as proxy for time segments
        // In a real implementation, you'd use the actual HR time series
        let zones = run.heartRateZones
        guard !zones.isEmpty else { return 0.0 }
        
        // Simplified drift calculation using average HR
        // Compare first vs second half of the run
        // For now, use avg HR as baseline and check against max
        let avgHR = Double(run.avgHeartRate)
        guard avgHR > 0 else { return 0.0 }
        
        // Estimate drift from the spread between zones
        // Higher time in upper zones late in run = more drift
        let zone4Plus = zones.filter { $0.zone >= 4 }.reduce(0.0) { $0 + $1.duration }
        let totalTime = run.duration
        let upperZoneRatio = zone4Plus / totalTime
        
        // Drift estimate: if lot of time in upper zones, likely drifted
        return min(upperZoneRatio * 0.3, 0.20) // Cap at 20% drift
    }
    
    // MARK: - ALGORITHM 3: AeT Estimation (Aerobic Threshold)
    /// Estimates aerobic threshold - the boundary between easy and moderate effort
    /// For beginners without true easy runs, uses ~70-75% of max HR (physiologically correct)
    func estimateAeT(from runs: [AdvancedRunData]) -> Int {
        if let derivedAeT = userProfile.derivedAerobicThresholdHR {
            self.estimatedAeT = derivedAeT
            return derivedAeT
        }

        let zones = userProfile.getHeartRateZones()
        self.estimatedAeT = zones.zone2Max
        return zones.zone2Max
    }
    
    // MARK: - ALGORITHM 4: Easy HR Band
    /// Calculates PRACTICAL easy running HR band
    /// Uses observed data to set achievable "easy" targets for actual running
    func calculateEasyHRBand() -> ClosedRange<Int> {
        let maxHR = Double(estimatedHRMax)
        
        // PRACTICAL RUNNING ZONES (not theoretical Zone 2):
        // - True Zone 2 (60-70%) is often walking pace for most people
        // - Practical "easy run" is 70-80% of max - slow but still running
        // - This is what most runners actually achieve on easy days
        
        let easyLower = Int(maxHR * 0.70)  // Can still run at this
        let easyUpper = Int(maxHR * 0.80)  // Upper limit of "easy"
        
        self.easyHRBand = easyLower...easyUpper
        return easyLower...easyUpper
    }
    
    // MARK: - ALGORITHM 5: LTHR Estimation (Lactate Threshold HR)
    /// Estimates lactate threshold from sustained hard efforts
    func estimateLTHR(from runs: [AdvancedRunData]) -> Int {
        let ninetyDaysAgo = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        let recentRuns = runs.filter { $0.date >= ninetyDaysAgo && $0.avgHeartRate > 0 }
        
        // Look for sustained hard efforts (tempo-ish runs)
        // Duration 20-60 min, higher HR
        let tempoishRuns = recentRuns.filter { run in
            let durationMin = run.duration / 60
            let hrPercent = Double(run.avgHeartRate) / Double(estimatedHRMax)
            return durationMin >= 15 && durationMin <= 60 && hrPercent >= 0.78
        }
        
        if !tempoishRuns.isEmpty {
            // LTHR = highest sustained avgHR from these runs
            let lthr = tempoishRuns.map { $0.avgHeartRate }.max() ?? Int(Double(estimatedHRMax) * 0.88)
            self.estimatedLTHR = lthr
            return lthr
        } else {
            // Default: 88% of HRmax
            let defaultLTHR = Int(Double(estimatedHRMax) * 0.88)
            self.estimatedLTHR = defaultLTHR
            return defaultLTHR
        }
    }
    
    // MARK: - ALGORITHM 6: Run Classification (Data-Driven)
    /// Classifies a run based on ACTUAL HR relative to user's observed range
    func classifyRunFromData(_ run: AdvancedRunData) -> DataDrivenRunClassification {
        let avgHR = run.avgHeartRate
        let drift = calculateHRDrift(for: run)
        
        // Use the user's actual AeT (now based on their real data)
        let userAeT = estimatedAeT
        
        // Calculate how this run compares to their typical threshold
        let hrAboveAeT = avgHR - userAeT
        let hrPercent = Double(avgHR) / Double(estimatedHRMax)
        
        // Classification based on HR relative to THEIR threshold
        let classification: RunEffortCategory
        let confidence: Double
        
        if hrAboveAeT <= 5 && drift <= 0.08 {
            // At or below their threshold with controlled drift = easy
            classification = .easy
            confidence = 0.8
        } else if hrAboveAeT <= 15 || (hrPercent >= 0.75 && hrPercent < 0.85) {
            // Moderately above threshold = moderate
            classification = .moderate
            confidence = 0.7
        } else if hrAboveAeT > 15 || hrPercent >= 0.85 {
            // Significantly above threshold or high %max = hard
            classification = .hard
            confidence = 0.8
        } else {
            classification = .moderate
            confidence = 0.5
        }
        
        // Calculate approximate percentages for reporting
        let percentAboveAeT = avgHR > userAeT ? Double(hrAboveAeT) / Double(userAeT) : 0
        let percentAboveThreshold = hrPercent > 0.85 ? (hrPercent - 0.85) / 0.15 : 0
        
        return DataDrivenRunClassification(
            category: classification,
            percentAboveAeT: percentAboveAeT,
            percentAboveThreshold: percentAboveThreshold,
            hrDrift: drift,
            confidence: confidence
        )
    }
    
    // MARK: - ALGORITHM 7: Readiness Check
    /// Determines if user should do easy/recovery based on recent training
    func checkReadiness(recentRuns: [AdvancedRunData], restingHRBaseline: Int? = nil, todayRestingHR: Int? = nil) -> ReadinessAssessment {
        let last7Days = recentRuns.filter {
            Calendar.current.dateComponents([.day], from: $0.date, to: Date()).day ?? 100 <= 7
        }
        
        // Check last run
        let lastRun = recentRuns.first
        var mustBeEasy = false
        var reasons: [String] = []
        
        if let last = lastRun {
            let lastClassification = classifyRunFromData(last)
            let hoursSinceLast = Date().timeIntervalSince(last.date) / 3600
            
            // If last run was hard and within 48 hours, force easy
            if lastClassification.category == .hard && hoursSinceLast < 48 {
                mustBeEasy = true
                reasons.append("Recovery needed after hard effort")
            }
        }
        
        // Count hard sessions in last 7 days
        let hardCount = last7Days.filter { classifyRunFromData($0).category == .hard }.count
        if hardCount >= 2 {
            mustBeEasy = true
            reasons.append("Already 2+ hard sessions this week")
        }
        
        // Check resting HR if available
        if let baseline = restingHRBaseline, let today = todayRestingHR {
            if today > baseline + 7 {
                mustBeEasy = true
                reasons.append("Elevated resting HR suggests fatigue")
            }
        }
        
        let status: ReadinessStatus = mustBeEasy ? .needsEasy : .readyForQuality
        return ReadinessAssessment(status: status, mustBeEasy: mustBeEasy, reasons: reasons)
    }
    
    // MARK: - ALGORITHM 8: Progression Gates
    /// Tracks fitness trends and determines when to unlock harder training
    func evaluateProgressionGates(recentRuns: [AdvancedRunData]) -> ProgressionGateResult {
        // Need at least 2-3 weeks of data (6+ runs)
        guard recentRuns.count >= 6 else {
            return ProgressionGateResult(
                phase: .base,
                hrEfficiencyImproving: false,
                driftControlled: false,
                recoveryStrong: false,
                gatesPassed: 0,
                unlockMessage: "Need more data to assess progression",
                confidence: 0.3
            )
        }
        
        let last2Weeks = recentRuns.filter {
            Calendar.current.dateComponents([.day], from: $0.date, to: Date()).day ?? 100 <= 14
        }
        let previous2Weeks = recentRuns.filter {
            let days = Calendar.current.dateComponents([.day], from: $0.date, to: Date()).day ?? 100
            return days > 14 && days <= 28
        }
        
        // Gate 1: HR Efficiency - same pace, lower HR
        var hrEfficiencyImproving = false
        if !last2Weeks.isEmpty && !previous2Weeks.isEmpty {
            let recentAvgHR = last2Weeks.reduce(0) { $0 + $1.avgHeartRate } / last2Weeks.count
            let previousAvgHR = previous2Weeks.reduce(0) { $0 + $1.avgHeartRate } / previous2Weeks.count
            // 10+ bpm improvement is significant
            hrEfficiencyImproving = recentAvgHR < previousAvgHR - 5
        }
        
        // Gate 2: Drift Controlled - multiple runs with drift <= 0.05
        let lowDriftRuns = last2Weeks.filter { calculateHRDrift(for: $0) <= 0.05 }
        let driftControlled = lowDriftRuns.count >= 2
        
        // Gate 3: Recovery Strong - HR drops quickly after runs
        // (Would need post-run HR data; simplified here)
        let recoveryStrong = last2Weeks.count >= 4 // Proxy: consistency indicates recovery
        
        // Count gates passed
        var gatesPassed = 0
        if hrEfficiencyImproving { gatesPassed += 1 }
        if driftControlled { gatesPassed += 1 }
        if recoveryStrong { gatesPassed += 1 }
        
        // Determine phase
        let phase: TrainingPhaseType
        let unlockMessage: String
        
        if gatesPassed >= 2 {
            phase = .build
            unlockMessage = "Ready for 1 quality session per week"
        } else {
            phase = .base
            unlockMessage = "Continue building aerobic base before adding intensity"
        }
        
        self.currentPhase = phase
        
        return ProgressionGateResult(
            phase: phase,
            hrEfficiencyImproving: hrEfficiencyImproving,
            driftControlled: driftControlled,
            recoveryStrong: recoveryStrong,
            gatesPassed: gatesPassed,
            unlockMessage: unlockMessage,
            confidence: min(1.0, Double(recentRuns.count) / 10.0)
        )
    }
    
    // MARK: - MAIN OUTPUT: Generate Coaching
    /// The main coaching function - produces verdict, analysis, and next run prescription
    func generateCoaching(for run: AdvancedRunData?, userHistory: [AdvancedRunData]) -> CoachingOutput {
        // Update all estimates from user's data
        let _ = estimateHRMax(from: userHistory, userAge: userProfile.age)
        let _ = estimateAeT(from: userHistory)
        let _ = estimateLTHR(from: userHistory)
        let _ = calculateEasyHRBand()
        
        let progressionResult = evaluateProgressionGates(recentRuns: userHistory)
        let readiness = checkReadiness(recentRuns: userHistory)
        
        // Calculate data confidence
        dataConfidence = min(1.0, Double(userHistory.count) / 10.0)
        
        // Check if user already ran today
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let ranToday = userHistory.contains { run in
            calendar.isDate(run.date, inSameDayAs: today)
        }
        
        // Analyze the specific run if provided
        var runAnalysis: RunAnalysisOutput? = nil
        if let run = run {
            let classification = classifyRunFromData(run)
            let drift = calculateHRDrift(for: run)
            
            runAnalysis = RunAnalysisOutput(
                classification: classification,
                drift: drift,
                avgHR: run.avgHeartRate,
                percentAboveAeT: classification.percentAboveAeT
            )
        }
        
        // Generate verdict
        let verdict = generateVerdict(
            runAnalysis: runAnalysis,
            phase: progressionResult.phase,
            readiness: readiness
        )
        
        // Generate what happened bullets
        let whatHappened = generateWhatHappened(runAnalysis: runAnalysis)
        
        // Generate why it matters
        let whyItMatters = generateWhyItMatters(
            runAnalysis: runAnalysis,
            phase: progressionResult.phase
        )
        
        // Generate next 3 runs preview FIRST (we may use this for prescription)
        let upcomingRuns = generateUpcomingRuns(userHistory: userHistory)
        
        // Generate next run prescription
        // If user ran today, use the first upcoming run (tomorrow) instead of generating for today
        let prescription: NextRunPrescriptionOutput
        if ranToday, let firstUpcoming = upcomingRuns.first {
            // User already ran today - prescription should be for the first upcoming run (tomorrow or later)
            prescription = NextRunPrescriptionOutput(
                workoutType: firstUpcoming.workoutType,
                distance: firstUpcoming.distance,
                duration: firstUpcoming.duration,
                hrBand: firstUpcoming.hrBand,
                runWalkInstruction: firstUpcoming.workoutType.isWalkingPace ? "Walk or very slow jog. Keep it genuinely easy." : nil,
                rationale: firstUpcoming.rationale,
                userTypicalDistance: upcomingRuns.count > 1 ? upcomingRuns[1].distance : firstUpcoming.distance,
                userTypicalHR: firstUpcoming.hrBand.lowerBound
            )
        } else {
            // User hasn't run today - generate normal prescription for today
            prescription = generateNextRunPrescription(
                userHistory: userHistory,
                readiness: readiness,
                phase: progressionResult.phase
            )
        }
        
        return CoachingOutput(
            verdict: verdict,
            whatHappened: whatHappened,
            whyItMatters: whyItMatters,
            nextRunPrescription: prescription,
            upcomingRuns: upcomingRuns,
            phase: progressionResult.phase,
            phaseDescription: progressionResult.unlockMessage,
            confidence: dataConfidence,
            estimatedHRMax: estimatedHRMax,
            estimatedAeT: estimatedAeT,
            easyHRBand: easyHRBand
        )
    }
    
    // MARK: - Coaching Text Generation
    
    private func generateVerdict(runAnalysis: RunAnalysisOutput?, phase: TrainingPhaseType, readiness: ReadinessAssessment) -> String {
        if let analysis = runAnalysis {
            switch analysis.classification.category {
            case .easy:
                if analysis.drift < 0.05 {
                    return "Excellent easy run—your heart rate stayed controlled, exactly what builds aerobic fitness."
                } else {
                    return "Good easy run, though your heart rate drifted a bit. Try starting even slower next time."
                }
            case .moderate:
                return "This was a moderate effort—useful for building fitness, but don't let every run be this hard."
            case .hard:
                return "That was a hard effort. Make sure your next run is genuinely easy to absorb this training."
            case .interval:
                return "High-intensity session completed. Recovery is critical over the next 48 hours."
            }
        }
        
        // No specific run - general phase verdict
        switch phase {
        case .base:
            return "You're building your aerobic foundation. Easy running now makes faster running possible later."
        case .build:
            return "Your base is solid. Time to add one quality session per week while keeping most runs easy."
        case .sharpen:
            return "Sharpening phase—race-specific intensity while maintaining the base you've built."
        case .race:
            return "Race week. Trust your training; stay relaxed and ready."
        case .recovery:
            return "Recovery focus. Let your body adapt to recent training."
        }
    }
    
    private func generateWhatHappened(runAnalysis: RunAnalysisOutput?) -> [String] {
        guard let analysis = runAnalysis else { return [] }
        
        var bullets: [String] = []
        
        // HR drift
        let driftPercent = Int(analysis.drift * 100)
        if driftPercent > 0 {
            bullets.append("HR drift: \(driftPercent)%\(driftPercent > 5 ? " (elevated)" : " (controlled)")")
        }
        
        // Time above AeT
        let aboveAeTPercent = Int(analysis.percentAboveAeT * 100)
        bullets.append("\(aboveAeTPercent)% of time above aerobic threshold")
        
        return bullets
    }
    
    private func generateWhyItMatters(runAnalysis: RunAnalysisOutput?, phase: TrainingPhaseType) -> String {
        guard let analysis = runAnalysis else {
            return "Consistent easy running builds the aerobic foundation that makes all other training effective. Without this base, harder efforts have limited benefit."
        }
        
        switch analysis.classification.category {
        case .easy:
            return "Easy runs build capillaries, grow mitochondria, and strengthen your heart. This is where endurance comes from. Over 6-8 weeks of consistent easy running, the same pace will feel noticeably easier."
        case .moderate:
            return "Moderate efforts have their place, but they don't build base as effectively as easy runs, and they're not hard enough to trigger speed adaptations. Aim to make most runs clearly easy or clearly hard."
        case .hard:
            return "Hard efforts push your lactate threshold and VO2max. But adaptation happens during recovery, not during the workout. Your next few runs should be genuinely easy to absorb this training."
        case .interval:
            return "High-intensity work develops speed and race-specific fitness. Recovery is non-negotiable—your body needs 48-72 hours of easy running before another hard session."
        }
    }
    
    private func generateNextRunPrescription(userHistory: [AdvancedRunData], readiness: ReadinessAssessment, phase: TrainingPhaseType) -> NextRunPrescriptionOutput {
        // Analyze user's ACTUAL patterns from their real runs
        let recentRuns = Array(userHistory.prefix(10))
        let runsWithHR = recentRuns.filter { $0.avgHeartRate > 0 }
        
        // STEP 1: Extract ACTUAL metrics from user's runs
        let avgDistance: Double
        let avgDuration: Int
        let observedAvgHR: Int   // Their ACTUAL average HR (likely from hard runs)
        let maxObservedHR: Int   // Their highest recorded HR
        let avgPace: Double      // sec/km
        
        if !runsWithHR.isEmpty {
            avgDistance = runsWithHR.reduce(0.0) { $0 + $1.distance } / Double(runsWithHR.count)
            avgDuration = Int(runsWithHR.reduce(0.0) { $0 + $1.duration / 60 } / Double(runsWithHR.count))
            observedAvgHR = runsWithHR.reduce(0) { $0 + $1.avgHeartRate } / runsWithHR.count
            maxObservedHR = runsWithHR.map { $0.avgHeartRate }.max() ?? observedAvgHR
            avgPace = runsWithHR.reduce(0.0) { $0 + $1.pace } / Double(runsWithHR.count)
        } else {
            // Defaults for new users - realistic beginner values
            avgDistance = 2.5
            avgDuration = 25
            observedAvgHR = 155
            maxObservedHR = 170
            avgPace = 540.0 // 9:00/km
        }
        
        // STEP 2: Calculate PRACTICAL HR zones based on MAX HR + observed data
        // These are RUNNING zones, not walking zones
        let maxHR = Double(estimatedHRMax)
        
        // Recovery Zone: 55-65% of max - this is walk/very slow jog
        let recoveryHRLower = Int(maxHR * 0.55)
        let recoveryHRUpper = Int(maxHR * 0.65)
        
        // SIMPLE APPROACH: Use observed data directly for realistic easy targets
        // If user runs at avg 160, their "easy" is ~10-20 below that = 140-150
        let easyHRLower: Int
        let easyHRUpper: Int
        
        if observedAvgHR > 100 {
            // User has real run data - base easy on their actual HR
            // Easy = ~10-20 bpm below their typical running HR
            easyHRLower = max(Int(maxHR * 0.70), observedAvgHR - 20)
            easyHRUpper = min(Int(maxHR * 0.88), observedAvgHR - 5)
            // Ensure valid range (lower < upper)
        } else {
            // No real data - use 70-80% of max
            easyHRLower = Int(maxHR * 0.70)
            easyHRUpper = Int(maxHR * 0.80)
        }
        
        // Ensure easyHRLower < easyHRUpper (fix invalid ranges)
        let finalEasyLower = min(easyHRLower, easyHRUpper - 5)
        let finalEasyUpper = max(easyHRUpper, easyHRLower + 10)
        
        // Tempo Zone: 85-92% of max HR - lactate threshold
        let tempoHRLower = Int(maxHR * 0.85)
        let tempoHRUpper = Int(maxHR * 0.92)
        
        // STEP 3: Calculate REALISTIC distance/duration based on their actual runs
        let workoutType: RecommendedWorkoutType
        var distance: Double
        var duration: Int
        var hrBand: ClosedRange<Int>
        var runWalkInstruction: String?
        var rationale: String
        
        if readiness.mustBeEasy {
            workoutType = .easyRecovery
            // Recovery: shorter distance, WALK/JOG (not run)
            distance = max(1.5, avgDistance * 0.7)
            duration = Int(distance * avgPace * 1.3 / 60) // Slower pace
            // HR target: Recovery zone - this is WALK/JOG territory
            hrBand = recoveryHRLower...recoveryHRUpper
            runWalkInstruction = "Walk or very slow jog only. If HR goes above \(recoveryHRUpper), walk until it drops."
            rationale = "Recovery walk/jog—your body needs rest, not running"
        } else if phase == .base {
            workoutType = .easyBase
            // Easy RUN: typical distance at controlled but RUNNING pace
            distance = avgDistance
            // Easy runs are ~10% slower than their typical pace
            duration = Int(distance * avgPace * 1.1 / 60)
            // HR target: Easy RUNNING zone - achievable while actually running
            hrBand = finalEasyLower...finalEasyUpper
            runWalkInstruction = "Run at conversational pace. Slow down if HR stays above \(finalEasyUpper) for 2+ minutes."
            rationale = "Easy run—building aerobic base while actually running"
        } else {
            // Build phase - can suggest quality
            let weekHardCount = recentRuns.filter {
                Calendar.current.dateComponents([.day], from: $0.date, to: Date()).day ?? 100 <= 7
            }.filter { classifyRunFromData($0).category == .hard }.count
            
            if weekHardCount == 0 {
                workoutType = .tempo
                // Tempo: similar distance, hard effort (85-92% max)
                distance = avgDistance * 0.9
                duration = Int(distance * avgPace * 0.95 / 60)
                hrBand = tempoHRLower...tempoHRUpper
                rationale = "Tempo run—push the pace, this should feel challenging"
            } else {
                workoutType = .easyBase
                distance = avgDistance
                duration = Int(distance * avgPace * 1.1 / 60)
                hrBand = finalEasyLower...finalEasyUpper
                runWalkInstruction = "Easy running pace. Keep it conversational."
                rationale = "Easy run between quality sessions"
            }
        }
        
        return NextRunPrescriptionOutput(
            workoutType: workoutType,
            distance: distance,
            duration: duration,
            hrBand: hrBand,
            runWalkInstruction: runWalkInstruction,
            rationale: rationale,
            userTypicalDistance: avgDistance,
            userTypicalHR: observedAvgHR
        )
    }
    
    // MARK: - Generate Next 3 Runs Preview
    /// Generates the next 3 recommended runs based on user's weekly frequency setting
    func generateUpcomingRuns(userHistory: [AdvancedRunData]) -> [UpcomingRun] {
        // Update estimates
        let _ = estimateHRMax(from: userHistory, userAge: userProfile.age)
        let _ = calculateEasyHRBand()
        
        let readiness = checkReadiness(recentRuns: userHistory)
        let progressionResult = evaluateProgressionGates(recentRuns: userHistory)
        
        // Get user's typical metrics
        let recentRuns = Array(userHistory.prefix(10))
        let runsWithHR = recentRuns.filter { $0.avgHeartRate > 0 }
        
        let avgDistance = runsWithHR.isEmpty ? 2.5 : runsWithHR.reduce(0.0) { $0 + $1.distance } / Double(runsWithHR.count)
        let avgDuration = runsWithHR.isEmpty ? 25 : Int(runsWithHR.reduce(0.0) { $0 + $1.duration / 60 } / Double(runsWithHR.count))
        let observedAvgHR = runsWithHR.isEmpty ? 155 : runsWithHR.reduce(0) { $0 + $1.avgHeartRate } / runsWithHR.count
        
        let maxHR = Double(estimatedHRMax)
        
        // Calculate practical zones
        let recoveryBand = Int(maxHR * 0.55)...Int(maxHR * 0.65)
        let easyRunBand = Int(maxHR * 0.70)...Int(maxHR * 0.80)
        let tempoBand = Int(maxHR * 0.85)...Int(maxHR * 0.92)
        
        // Blend with observed for more realistic targets
        let practicalEasyLower = max(easyRunBand.lowerBound, observedAvgHR - 15)
        let practicalEasyUpper = min(easyRunBand.upperBound, observedAvgHR + 5)
        let practicalEasyBand = practicalEasyLower...practicalEasyUpper
        
        // Get user's weekly run frequency preference (3-7 days/week)
        let weeklyFrequency = userProfile.weeklyRunFrequency
        
        // Calculate day spacing: 7 days / frequency
        // e.g., 7 days/week = every day, 3 days/week = every ~2.3 days
        let daySpacing: Int
        switch weeklyFrequency {
        case 7: daySpacing = 1  // Every day
        case 6: daySpacing = 1  // Every day (with 1 rest)
        case 5: daySpacing = 1  // Mostly every day (with 2 rest)
        case 4: daySpacing = 2  // Every other day-ish
        case 3: daySpacing = 2  // Every other day
        default: daySpacing = 1
        }
        
        // Check if user already ran today
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let ranToday = recentRuns.contains { run in
            calendar.isDate(run.date, inSameDayAs: today)
        }
        
        var upcomingRuns: [UpcomingRun] = []
        
        // Calculate first run day offset
        // If ran today, next run is tomorrow (for daily runners) or spacing days away
        var nextRunOffset: Int
        if ranToday {
            // Already ran today - next run based on frequency
            nextRunOffset = daySpacing
        } else {
            // Haven't run today - can run today
            nextRunOffset = 0
        }
        
        // Run 1: Next run (may be recovery if needed, otherwise easy)
        let run1NeedsRecovery = readiness.mustBeEasy && nextRunOffset == 0
        let run1Type: RecommendedWorkoutType = run1NeedsRecovery ? .recovery : .easyBase
        let run1Distance = run1NeedsRecovery ? max(1.5, avgDistance * 0.7) : avgDistance
        let run1Duration = run1NeedsRecovery ? Int(Double(avgDuration) * 0.8) : Int(Double(avgDuration) * 1.1)
        let run1HR = run1NeedsRecovery ? recoveryBand : practicalEasyBand
        let run1Rationale = run1NeedsRecovery ? "Recovery run—keep it very easy" : "Easy run—conversational pace"
        
        upcomingRuns.append(UpcomingRun(
            dayOffset: nextRunOffset,
            workoutType: run1Type,
            distance: run1Distance,
            duration: run1Duration,
            hrBand: run1HR,
            rationale: run1Rationale
        ))
        
        // Run 2: Next scheduled day
        let run2Offset = nextRunOffset + daySpacing
        upcomingRuns.append(UpcomingRun(
            dayOffset: run2Offset,
            workoutType: .easyBase,
            distance: avgDistance,
            duration: Int(Double(avgDuration) * 1.1),
            hrBand: practicalEasyBand,
            rationale: "Easy run—building aerobic base"
        ))
        
        // Run 3: Next scheduled day - varies by phase
        let run3Offset = run2Offset + daySpacing
        if progressionResult.phase == .base {
            // Long run for base phase (or easy if running daily)
            let isLongRunDay = weeklyFrequency <= 5 || run3Offset % 3 == 0
            if isLongRunDay {
                upcomingRuns.append(UpcomingRun(
                    dayOffset: run3Offset,
                    workoutType: .longRun,
                    distance: min(avgDistance * 1.3, 5.0),
                    duration: Int(Double(avgDuration) * 1.4),
                    hrBand: practicalEasyBand,
                    rationale: "Long run—time on feet at easy effort"
                ))
            } else {
                upcomingRuns.append(UpcomingRun(
                    dayOffset: run3Offset,
                    workoutType: .easyBase,
                    distance: avgDistance,
                    duration: Int(Double(avgDuration) * 1.0),
                    hrBand: practicalEasyBand,
                    rationale: "Easy run—maintaining consistency"
                ))
            }
        } else {
            // Build phase - quality session
            upcomingRuns.append(UpcomingRun(
                dayOffset: run3Offset,
                workoutType: .tempo,
                distance: avgDistance * 0.9,
                duration: Int(Double(avgDuration) * 0.9),
                hrBand: tempoBand,
                rationale: "Tempo run—controlled hard effort"
            ))
        }
        
        return upcomingRuns
    }
    
    // MARK: - Legacy Compatibility (keep existing zone properties working)
    
    /// User's max HR - prioritize profile setting, fall back to estimated
    var maxHR: Int {
        let profileHR = userProfile.maxHeartRate
        // Use profile if it's set to a reasonable value (not default 190)
        if profileHR > 150 && profileHR < 220 {
            return profileHR
        }
        return estimatedHRMax > 0 ? estimatedHRMax : 185
    }
    
    /// Zone 1: Recovery - Uses HRR (Karvonen) formula from user profile
    var zone1Range: ClosedRange<Int> {
        let zones = userProfile.getHeartRateZones()
        let resting = userProfile.restingHeartRate ?? 60
        return resting...zones.zone1Max
    }
    
    /// Zone 2: Aerobic Base - Uses HRR zones (60-70% HRR)
    var zone2Range: ClosedRange<Int> {
        let zones = userProfile.getHeartRateZones()
        return (zones.zone1Max + 1)...zones.zone2Max
    }
    
    /// Zone 3: Tempo/Aerobic (70-80% HRR)
    var zone3Range: ClosedRange<Int> {
        let zones = userProfile.getHeartRateZones()
        return (zones.zone2Max + 1)...zones.zone3Max
    }
    
    /// Zone 4: Threshold (80-90% HRR)
    var zone4Range: ClosedRange<Int> {
        let zones = userProfile.getHeartRateZones()
        return (zones.zone3Max + 1)...zones.zone4Max
    }
    
    /// Zone 5: VO2 Max (90%+ HRR)
    var zone5Range: ClosedRange<Int> {
        let zones = userProfile.getHeartRateZones()
        return (zones.zone4Max + 1)...zones.maxHR
    }
    
    /// Aerobic threshold - uses Zone 2 upper bound from HRR calculation
    var aerobicThreshold: Int {
        let zones = userProfile.getHeartRateZones()
        return zones.zone2Max
    }
    
    /// Easy run HR range - Zone 2 boundaries from HRR
    var easyRunHRRange: ClosedRange<Int> {
        zone2Range
    }
    
    /// Easy run ceiling - Zone 2 upper bound from HRR
    var easyRunHRCeiling: Int {
        let zones = userProfile.getHeartRateZones()
        return zones.zone2Max
    }
    
    // MARK: - Physiological Run Analysis
    
    /// Comprehensive physiological analysis of a completed run
    /// This is the heart of the HR-first coaching system
    func analyzeRunPhysiologically(_ run: AdvancedRunData, plannedType: WorkoutClassification?) -> PhysiologicalRunAnalysis {
        let avgHR = run.avgHeartRate
        let hrPercentOfMax = Double(avgHR) / Double(maxHR) * 100
        let pace = run.pace // seconds per km
        
        // Step 1: Classify based on HR (not pace)
        let actualPhysiologicalIntensity = classifyByHeartRate(avgHR: avgHR, hrPercentOfMax: hrPercentOfMax)
        
        // Step 2: Detect aerobic base issues
        let aerobicIssues = detectAerobicBaseIssues(run: run, hrPercentOfMax: hrPercentOfMax, pace: pace)
        
        // Step 3: Calculate cardiac drift (HR rise at steady pace)
        let cardiacDrift = calculateCardiacDrift(run)
        
        // Step 4: Check for run-walk recommendation
        let needsRunWalk = shouldRecommendRunWalk(run: run, aerobicIssues: aerobicIssues, cardiacDrift: cardiacDrift)
        
        // Step 5: Detect mismatch between planned and actual
        let mismatch = detectIntensityMismatch(
            planned: plannedType,
            actualIntensity: actualPhysiologicalIntensity,
            hrPercentOfMax: hrPercentOfMax
        )
        
        // Step 6: Generate coaching feedback (educational, not just data)
        let feedback = generatePhysiologicalFeedback(
            run: run,
            actualIntensity: actualPhysiologicalIntensity,
            aerobicIssues: aerobicIssues,
            cardiacDrift: cardiacDrift,
            mismatch: mismatch,
            needsRunWalk: needsRunWalk
        )
        
        // Step 7: Generate actionable next steps
        let actionableSteps = generateActionableSteps(
            aerobicIssues: aerobicIssues,
            cardiacDrift: cardiacDrift,
            needsRunWalk: needsRunWalk,
            actualIntensity: actualPhysiologicalIntensity
        )
        
        let analysis = PhysiologicalRunAnalysis(
            runId: run.id,
            runDate: run.date,
            avgHeartRate: avgHR,
            hrPercentOfMax: hrPercentOfMax,
            actualPhysiologicalIntensity: actualPhysiologicalIntensity,
            plannedWorkoutType: plannedType,
            aerobicBaseIssues: aerobicIssues,
            cardiacDriftPercent: cardiacDrift,
            hasHighCardiacDrift: cardiacDrift > 10,
            needsRunWalkStrategy: needsRunWalk,
            intensityMismatch: mismatch,
            physiologicalFeedback: feedback,
            actionableSteps: actionableSteps,
            trainingBenefit: determineActualTrainingBenefit(actualIntensity: actualPhysiologicalIntensity, aerobicIssues: aerobicIssues)
        )
        
        // Store for progression tracking
        recentPhysiologicalAnalyses.insert(analysis, at: 0)
        if recentPhysiologicalAnalyses.count > 50 {
            recentPhysiologicalAnalyses = Array(recentPhysiologicalAnalyses.prefix(50))
        }
        
        // Update aerobic base status
        updateAerobicBaseStatus()
        
        return analysis
    }
    
    // MARK: - HR-Based Classification
    
    /// Classifies run intensity based on heart rate using the user's actual HRR-based zones
    /// This now properly uses Heart Rate Reserve (Karvonen) zones from the user profile
    private func classifyByHeartRate(avgHR: Int, hrPercentOfMax: Double) -> PhysiologicalIntensity {
        // Use the user's actual HRR-based zone boundaries (same as Apple Fitness)
        let zones = userProfile.getHeartRateZones()
        
        // Classify based on actual zone the HR falls into
        let zone = zones.zoneFor(heartRate: avgHR)
        
        switch zone {
        case 1:
            return .recovery           // Zone 1: <60% HRR
        case 2:
            return .aerobicBase        // Zone 2: 60-70% HRR (true easy zone)
        case 3:
            return .aerobicEndurance   // Zone 3: 70-80% HRR (upper easy/tempo)
        case 4:
            return .threshold          // Zone 4: 80-90% HRR (threshold)
        case 5:
            // Differentiate between threshold high and VO2 max based on % of max
            if hrPercentOfMax >= 95 {
                return .anaerobic
            } else if hrPercentOfMax >= 88 {
                return .vo2Max
            } else {
                return .threshold
            }
        default:
            return .aerobicBase
        }
    }
    
    // MARK: - Aerobic Base Detection
    
    /// Detects signs of a weak aerobic base that needs building
    /// Now uses HRR-based zone boundaries for accurate detection
    private func detectAerobicBaseIssues(run: AdvancedRunData, hrPercentOfMax: Double, pace: Double) -> [AerobicBaseIssue] {
        var issues: [AerobicBaseIssue] = []
        
        // Get user's actual HRR-based zone boundaries
        let zones = userProfile.getHeartRateZones()
        let zone3Threshold = zones.zone3Max  // Threshold for "moderate" effort
        let zone2Upper = zones.zone2Max      // Upper bound of easy zone
        
        // Issue 1: High HR at slow pace
        // If HR is in Zone 4+ at paces slower than 9:30-10:00/km (570-600 sec/km)
        // This indicates the aerobic system is working too hard for a slow pace
        let slowPaceThreshold: Double = 570 // 9:30/km in seconds
        let isInHighZone = zones.zoneFor(heartRate: run.avgHeartRate) >= 4
        
        if pace >= slowPaceThreshold && isInHighZone {
            issues.append(.highHRAtSlowPace(
                currentHR: run.avgHeartRate,
                pace: pace,
                explanation: "Your heart rate of \(run.avgHeartRate) bpm (Zone \(zones.zoneFor(heartRate: run.avgHeartRate))) at \(formatPace(pace))/km indicates your aerobic system is working very hard for this pace. This is completely normal when building fitness—your body hasn't yet developed the aerobic efficiency to run easily at this speed."
            ))
        }
        
        // Issue 2: High HR for "easy" intensity
        // Only flag if HR is above Zone 3 (above 80% HRR) - previously used 75% of max which was too aggressive
        // This means the run was genuinely hard, not just moderate
        let isAboveAerobicZone = run.avgHeartRate > zone3Threshold && pace > 360 // faster than 6:00/km but HR in threshold zone
        
        if isAboveAerobicZone {
            issues.append(.aerobicThresholdExceeded(
                currentHR: run.avgHeartRate,
                threshold: zone2Upper,
                explanation: "Your average HR of \(run.avgHeartRate) bpm was above your aerobic zone (Zone 3+, above \(zone2Upper) bpm). For aerobic development, aim for Zone 2 effort (\(zones.zone1Max + 1)–\(zone2Upper) bpm). If your heart rate stays elevated for more than 60 seconds, slow down or walk—this is part of the process, not a failure."
            ))
        }
        
        // Issue 3: High cardiac drift (HR rising >10 bpm with steady pace)
        // This is calculated separately and passed in, but flag it here
        let drift = calculateCardiacDrift(run)
        if drift > 10 {
            issues.append(.highCardiacDrift(
                driftPercent: drift,
                explanation: "Your heart rate increased by \(Int(drift))% during the run while holding a steady pace. This 'cardiac drift' above 10% suggests your aerobic system fatigued during the effort—either the duration was too long for your current fitness, or you started too fast. Try shorter runs (20-30 minutes) at a truly easy effort."
            ))
        }
        
        return issues
    }
    
    // MARK: - Cardiac Drift Calculation
    
    /// Calculates how much HR increased during the run at steady pace
    /// High drift (>10%) indicates aerobic system stress
    private func calculateCardiacDrift(_ run: AdvancedRunData) -> Double {
        let hrSeries = run.heartRateSeries
        guard hrSeries.count >= 10 else { return 0 }
        
        // Skip first 5 minutes (warm-up) and last 2 minutes (might be sprinting to finish)
        let warmupCutoff = 5 * 60.0 // 5 minutes in seconds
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
        
        // Return drift as percentage increase
        return ((secondHalfAvg - firstHalfAvg) / firstHalfAvg) * 100
    }
    
    // MARK: - Run-Walk Recommendation
    
    /// Determines if user would benefit from run-walk intervals
    private func shouldRecommendRunWalk(run: AdvancedRunData, aerobicIssues: [AerobicBaseIssue], cardiacDrift: Double) -> Bool {
        // Recommend run-walk if:
        // 1. Multiple aerobic base issues detected
        // 2. High cardiac drift (>12%)
        // 3. HR stayed above aerobic threshold for most of the run
        
        if aerobicIssues.count >= 2 {
            return true
        }
        
        if cardiacDrift > 12 {
            return true
        }
        
        // Check time spent above aerobic threshold
        let timeAboveThreshold = run.heartRateZones
            .filter { zone in zone.zone >= 4 }
            .reduce(0) { $0 + $1.duration }
        
        let percentAboveThreshold = run.duration > 0 ? (timeAboveThreshold / run.duration) * 100 : 0
        
        if percentAboveThreshold > 40 {
            return true
        }
        
        return false
    }
    
    // MARK: - Intensity Mismatch Detection
    
    /// Detects when planned workout type doesn't match physiological reality
    /// Updated to use HRR zones: Recovery/Easy runs in Zone 1-2 are acceptable
    private func detectIntensityMismatch(
        planned: WorkoutClassification?,
        actualIntensity: PhysiologicalIntensity,
        hrPercentOfMax: Double
    ) -> IntensityMismatch? {
        guard let planned = planned else { return nil }
        
        // IMPORTANT: Recovery and Easy runs should accept Zone 1 AND Zone 2 (recovery AND aerobicBase)
        // Only flag if the intensity is significantly higher (Zone 3+ for easy runs, Zone 4+ for tempo)
        
        // For recovery runs: Zone 1 (recovery) and Zone 2 (aerobicBase) are both acceptable
        if planned == .recovery {
            // Only flag if actual intensity is tempo or harder (Zone 3+)
            guard actualIntensity.rawIntensityLevel >= PhysiologicalIntensity.tempo.rawIntensityLevel else {
                return nil
            }
        }
        
        // For easy/base runs: Zone 2 and Zone 3 are acceptable
        if planned == .easyBase || planned == .longRun {
            // Only flag if actual intensity is threshold or harder (Zone 4+)
            guard actualIntensity.rawIntensityLevel >= PhysiologicalIntensity.threshold.rawIntensityLevel else {
                return nil
            }
        }
        
        // Map planned workout to expected physiological intensity
        let expectedIntensity: PhysiologicalIntensity
        switch planned {
        case .recovery:
            expectedIntensity = .aerobicBase  // Recovery accepts up to Zone 2
        case .easyBase:
            expectedIntensity = .aerobicEndurance  // Easy accepts up to Zone 3
        case .aerobicEndurance:
            expectedIntensity = .aerobicEndurance
        case .longRun:
            expectedIntensity = .aerobicEndurance  // Long runs accept up to Zone 3
        case .tempo:
            expectedIntensity = .tempo
        case .intervals, .speedWork:
            expectedIntensity = .vo2Max
        case .hillTraining:
            expectedIntensity = .threshold
        case .race:
            expectedIntensity = .threshold
        }
        
        // Check if actual intensity is significantly higher than expected
        // Require at least 2 levels higher to trigger a mismatch
        guard actualIntensity.rawIntensityLevel > expectedIntensity.rawIntensityLevel + 1 else {
            return nil
        }
        
        let explanation: String
        let recommendation: String
        
        switch (planned, actualIntensity) {
        case (.easyBase, .threshold), (.easyBase, .vo2Max), (.easyBase, .anaerobic):
            explanation = "Although this run was planned as Easy, your heart rate indicates your body experienced it as a \(actualIntensity.displayName) effort (Zone 4+). This happens when your aerobic base is still developing."
            recommendation = "To build your aerobic base effectively, aim for Zone 2 effort where your HR stays around \(easyRunHRRange.lowerBound)–\(easyRunHRRange.upperBound) bpm. If your heart rate climbs higher for more than 60 seconds, slow down or walk."
            
        case (.longRun, .threshold), (.longRun, .vo2Max):
            explanation = "Your long run became a threshold effort based on your heart rate. Long runs should feel conversational—your HR suggests you pushed too hard."
            recommendation = "Long runs build endurance through time on feet, not pace. Slow down until you can speak in full sentences. Walk if needed."
            
        case (.recovery, .tempo), (.recovery, .threshold), (.recovery, .vo2Max):
            explanation = "This recovery run was physiologically a \(actualIntensity.displayName) effort (Zone 3+). Recovery runs should be very easy—Zone 1-2."
            recommendation = "For true recovery, aim for Zone 1-2 effort with HR around \(zone1Range.lowerBound)–\(zone2Range.upperBound) bpm. This might mean walking, and that's perfectly fine."
            
        default:
            explanation = "Your physiological response (\(actualIntensity.displayName)) was more intense than the planned \(planned.rawValue) workout suggests."
            recommendation = "Consider adjusting pace to match the intended training stimulus."
        }
        
        return IntensityMismatch(
            plannedType: planned,
            actualIntensity: actualIntensity,
            hrPercentOfMax: hrPercentOfMax,
            explanation: explanation,
            recommendation: recommendation
        )
    }
    
    // MARK: - Feedback Generation
    
    /// Generates educational, calm, and encouraging feedback
    private func generatePhysiologicalFeedback(
        run: AdvancedRunData,
        actualIntensity: PhysiologicalIntensity,
        aerobicIssues: [AerobicBaseIssue],
        cardiacDrift: Double,
        mismatch: IntensityMismatch?,
        needsRunWalk: Bool
    ) -> PhysiologicalFeedback {
        var title: String
        var body: String
        var tone: FeedbackTone
        
        // Determine tone based on findings
        if !aerobicIssues.isEmpty || mismatch != nil {
            tone = .educational
        } else if actualIntensity == .recovery || actualIntensity == .aerobicBase {
            tone = .encouraging
        } else {
            tone = .neutral
        }
        
        // Generate title
        if let mismatch = mismatch {
            title = "Effort Higher Than Planned 💡"
        } else if !aerobicIssues.isEmpty {
            title = "Let's Build Your Aerobic Engine 🔧"
        } else if actualIntensity == .aerobicBase || actualIntensity == .recovery {
            title = "Perfect Easy Effort! 🌱"
        } else {
            title = "\(actualIntensity.displayName) Run Complete ✓"
        }
        
        // Generate body text
        if !aerobicIssues.isEmpty {
            body = generateAerobicIssuesFeedback(issues: aerobicIssues, run: run)
        } else if let mismatch = mismatch {
            body = mismatch.explanation
        } else {
            body = generatePositiveFeedback(intensity: actualIntensity, run: run)
        }
        
        // Generate goal context
        let goalContext = generateGoalContext(intensity: actualIntensity, aerobicIssues: aerobicIssues)
        
        return PhysiologicalFeedback(
            title: title,
            body: body,
            tone: tone,
            goalContext: goalContext,
            keyInsight: generateKeyInsight(aerobicIssues: aerobicIssues, mismatch: mismatch, intensity: actualIntensity)
        )
    }
    
    private func generateAerobicIssuesFeedback(issues: [AerobicBaseIssue], run: AdvancedRunData) -> String {
        var feedback = ""
        
        if issues.contains(where: { if case .highHRAtSlowPace = $0 { return true } else { return false } }) {
            feedback += "Your heart rate tells an important story: your cardiovascular system is working hard at this pace. This isn't a problem—it's information. "
            feedback += "Think of it like this: right now, your 'easy' gear uses a lot of fuel. With consistent low-intensity training, your body will build more capillaries, grow mitochondria, and become dramatically more efficient. "
            feedback += "In 6-8 weeks of patient aerobic work, you'll run this same pace at a significantly lower heart rate."
        }
        
        if issues.contains(where: { if case .highCardiacDrift = $0 { return true } else { return false } }) {
            if !feedback.isEmpty { feedback += "\n\n" }
            feedback += "The cardiac drift (heart rate rising while pace stayed steady) shows your aerobic system fatigued during this run. This is valuable feedback! "
            feedback += "Consider this run slightly too challenging for your current fitness—next time, try shorter duration or add walk breaks to keep your heart rate stable throughout."
        }
        
        return feedback
    }
    
    private func generatePositiveFeedback(intensity: PhysiologicalIntensity, run: AdvancedRunData) -> String {
        switch intensity {
        case .recovery:
            return "Excellent recovery effort. Your heart rate stayed low, allowing your body to clear metabolic byproducts and repair muscle tissue. These easy sessions are when adaptation actually happens—you're not just resting, you're building."
            
        case .aerobicBase:
            return "This is exactly the kind of run that builds champions. Staying in Zone 2 develops your aerobic engine—you're literally growing more mitochondria and capillaries with every easy run. This effort today translates directly to faster sustainable paces in the future."
            
        case .aerobicEndurance:
            return "Solid aerobic work in the upper easy zone. This effort builds cardiovascular efficiency while still allowing recovery. You're training your body to deliver and use oxygen more effectively."
            
        case .tempo:
            return "Good tempo effort. Running at this 'comfortably hard' intensity teaches your body to process lactate more efficiently. Your threshold is where race fitness lives—this session directly improves your ability to hold faster paces."
            
        case .threshold:
            return "Strong threshold effort. This intensity challenges your lactate clearance system and builds race-specific fitness. Make sure to follow with easy days—your body needs time to adapt to this stress."
            
        case .vo2Max:
            return "High-intensity session complete. You've challenged your VO2 max—your body's ability to uptake and use oxygen. This is potent training stimulus. Recovery is crucial now; the gains come during rest."
            
        case .anaerobic:
            return "Maximum effort registered. This pushed your anaerobic system hard. While occasionally valuable, ensure this intensity is intentional and followed by adequate recovery."
        }
    }
    
    private func generateGoalContext(intensity: PhysiologicalIntensity, aerobicIssues: [AerobicBaseIssue]) -> String {
        // This will be customized based on active goal
        if !aerobicIssues.isEmpty {
            return "For your goal: Building a stronger aerobic base now means you'll be able to hold your target pace at a much lower heart rate. Instead of redlining, you'll have reserves. The patient work now pays dividends later."
        }
        
        switch intensity {
        case .recovery, .aerobicBase:
            return "For your goal: Easy runs like this develop the aerobic foundation that makes goal pace sustainable. Every Zone 2 minute is an investment in your future performance."
        case .tempo, .threshold:
            return "For your goal: Threshold work directly improves your ability to hold race pace. Your lactate threshold is rising."
        case .vo2Max, .anaerobic:
            return "For your goal: High-intensity sessions build top-end speed. Balance with easy days for optimal adaptation."
        default:
            return ""
        }
    }
    
    private func generateKeyInsight(aerobicIssues: [AerobicBaseIssue], mismatch: IntensityMismatch?, intensity: PhysiologicalIntensity) -> String {
        if let mismatch = mismatch {
            return "Your body experienced this as harder than planned. Adjusting pace to match HR targets will optimize training adaptations."
        }
        
        if !aerobicIssues.isEmpty {
            return "Slowing down actually speeds up your long-term development. Trust the process."
        }
        
        if intensity == .aerobicBase {
            return "Perfect aerobic effort—this is how endurance champions train 80% of the time."
        }
        
        return "Consistent training with appropriate intensity is key to reaching your goals."
    }
    
    // MARK: - Actionable Steps Generation
    
    /// Generates clear, specific actionable guidance
    private func generateActionableSteps(
        aerobicIssues: [AerobicBaseIssue],
        cardiacDrift: Double,
        needsRunWalk: Bool,
        actualIntensity: PhysiologicalIntensity
    ) -> [ActionableStep] {
        var steps: [ActionableStep] = []
        
        if needsRunWalk {
            steps.append(ActionableStep(
                icon: "figure.walk",
                title: "Try Run-Walk Intervals",
                description: "Start with 3 minutes running, 1 minute walking. Aim for a relaxed effort around \(easyRunHRRange.lowerBound)–\(easyRunHRRange.upperBound) bpm during run portions. Walk whenever your heart rate climbs and stays elevated for 60+ seconds. This builds aerobic fitness effectively.",
                priority: .high
            ))
        }
        
        if !aerobicIssues.isEmpty {
            steps.append(ActionableStep(
                icon: "timer",
                title: "Keep Runs Manageable",
                description: "For now, aim for 20-30 minutes of easy effort. As your aerobic base develops, you'll naturally be able to extend duration while staying relaxed.",
                priority: .high
            ))
            
            steps.append(ActionableStep(
                icon: "heart.fill",
                title: "Target: Relaxed Effort",
                description: "Aim for a conversational pace where your heart rate settles around \(zone2Range.lowerBound)–\(zone2Range.upperBound) bpm. Brief spikes are fine—if HR stays elevated for 60+ seconds, simply slow down or walk until it settles.",
                priority: .high
            ))
        }
        
        if cardiacDrift > 10 {
            steps.append(ActionableStep(
                icon: "waveform.path.ecg",
                title: "Watch Your Breathing",
                description: "If you can't hold a conversation, slow down. Nasal breathing is a good check—if you need to mouth-breathe, you're pushing too hard for easy running.",
                priority: .medium
            ))
        }
        
        if actualIntensity.rawIntensityLevel >= PhysiologicalIntensity.tempo.rawIntensityLevel {
            steps.append(ActionableStep(
                icon: "bed.double.fill",
                title: "Prioritize Recovery",
                description: "This was a demanding effort. Your next 1-2 runs should be genuinely easy (Zone 1-2). Sleep 7-9 hours tonight if possible.",
                priority: .medium
            ))
        }
        
        // Always include stride guidance for beginners with aerobic issues
        if !aerobicIssues.isEmpty {
            steps.append(ActionableStep(
                icon: "figure.run",
                title: "Shorten Your Stride",
                description: "Taking smaller, quicker steps (higher cadence) at the same pace actually reduces cardiac stress. Aim for 170-180 steps per minute.",
                priority: .medium
            ))
        }
        
        return steps
    }
    
    // MARK: - Training Benefit Determination
    
    /// Determines the actual training benefit based on physiological reality, not planned workout
    private func determineActualTrainingBenefit(actualIntensity: PhysiologicalIntensity, aerobicIssues: [AerobicBaseIssue]) -> ActualTrainingBenefit {
        // If there are aerobic issues, the run may not have provided the intended benefit
        if !aerobicIssues.isEmpty {
            return ActualTrainingBenefit(
                primary: .stressWithoutAdaptation,
                description: "While this run added training stress, the high heart rate response limited aerobic base development. Slowing down would improve training efficiency.",
                adaptationOptimal: false
            )
        }
        
        switch actualIntensity {
        case .recovery:
            return ActualTrainingBenefit(
                primary: .recovery,
                description: "Active recovery promoting blood flow and adaptation.",
                adaptationOptimal: true
            )
        case .aerobicBase:
            return ActualTrainingBenefit(
                primary: .aerobicDevelopment,
                description: "Optimal aerobic base building—capillary growth, mitochondrial development, fat oxidation.",
                adaptationOptimal: true
            )
        case .aerobicEndurance:
            return ActualTrainingBenefit(
                primary: .aerobicEndurance,
                description: "Upper aerobic zone work developing cardiovascular efficiency.",
                adaptationOptimal: true
            )
        case .tempo:
            return ActualTrainingBenefit(
                primary: .lactateThreshold,
                description: "Improving lactate clearance and threshold pace.",
                adaptationOptimal: true
            )
        case .threshold:
            return ActualTrainingBenefit(
                primary: .lactateThreshold,
                description: "Hard threshold effort challenging lactate processing.",
                adaptationOptimal: true
            )
        case .vo2Max:
            return ActualTrainingBenefit(
                primary: .vo2MaxDevelopment,
                description: "High-intensity oxygen uptake training.",
                adaptationOptimal: true
            )
        case .anaerobic:
            return ActualTrainingBenefit(
                primary: .anaerobicCapacity,
                description: "Anaerobic system development. Ensure this was intentional.",
                adaptationOptimal: false
            )
        }
    }
    
    // MARK: - Progression Gates System
    
    /// Evaluates if user is ready to progress to more intense training
    func evaluateProgressionReadiness(recentRuns: [AdvancedRunData]) -> ProgressionGateEvaluation {
        let analyses = recentRuns.prefix(10).map { run in
            analyzeRunPhysiologically(run, plannedType: nil)
        }
        
        // Gate 1: HR Efficiency Improvement
        // Same pace showing 10-15 bpm lower average HR across multiple runs
        let hrEfficiencyImproved = checkHREfficiencyImprovement(analyses: Array(analyses))
        
        // Gate 2: Recovery HR Drop
        // Post-run recovery HR drops ≥15-20 bpm in 1 minute
        let recoveryHRGood = checkRecoveryHR(runs: Array(recentRuns.prefix(5)))
        
        // Gate 3: Cardiac Drift Control
        // Drift staying under 10% on runs of similar duration
        let cardiacDriftControlled = checkCardiacDriftTrend(analyses: Array(analyses))
        
        // Gate 4: Consistent Low-HR Running
        // Able to complete runs with avg HR in Zone 2
        let canRunInZone2 = checkZone2Capability(analyses: Array(analyses))
        
        let passedGates = [hrEfficiencyImproved, recoveryHRGood, cardiacDriftControlled, canRunInZone2].filter { $0 }.count
        
        let readyForSpeedWork = passedGates >= 3
        let readyForTempo = passedGates >= 2
        
        let recommendation: String
        if readyForSpeedWork {
            recommendation = "You're on track—your aerobic base is responding well to training. Tempo runs (1x per week) can now complement your easy running. Continue prioritizing relaxed effort for 80% of your runs."
        } else if readyForTempo {
            recommendation = "Your body is adapting. Next focus: you can begin adding occasional tempo efforts while continuing to strengthen your aerobic foundation with easy running."
        } else {
            recommendation = "Your current focus: building aerobic efficiency through easy running and run-walk intervals. The markers we track—like same pace at lower heart rate—will show when harder training becomes productive. This foundation phase is where lasting fitness is built."
        }
        
        return ProgressionGateEvaluation(
            hrEfficiencyGatePassed: hrEfficiencyImproved,
            recoveryHRGatePassed: recoveryHRGood,
            cardiacDriftGatePassed: cardiacDriftControlled,
            zone2CapabilityGatePassed: canRunInZone2,
            overallReadiness: passedGates >= 3 ? .readyForSpeedWork : (passedGates >= 2 ? .readyForTempo : .buildingBase),
            recommendation: recommendation,
            weeksInCurrentPhase: calculateWeeksInPhase(analyses: Array(analyses))
        )
    }
    
    private func checkHREfficiencyImprovement(analyses: [PhysiologicalRunAnalysis]) -> Bool {
        // Need at least 4 runs to detect trend
        guard analyses.count >= 4 else { return false }
        
        // Compare HR at similar paces between earlier and recent runs
        // This is simplified—real implementation would need pace-normalized HR comparison
        let recentAvgHRPercent = analyses.prefix(2).map { $0.hrPercentOfMax }.reduce(0, +) / 2
        let olderAvgHRPercent = analyses.suffix(2).map { $0.hrPercentOfMax }.reduce(0, +) / 2
        
        // Looking for ~5-10% improvement in HR efficiency
        return recentAvgHRPercent < olderAvgHRPercent - 5
    }
    
    private func checkRecoveryHR(runs: [AdvancedRunData]) -> Bool {
        // This would ideally use actual recovery HR data from HealthKit
        // For now, use cardiac drift as a proxy—low drift suggests good recovery capacity
        for run in runs {
            let drift = calculateCardiacDrift(run)
            if drift > 12 {
                return false
            }
        }
        return runs.count >= 3
    }
    
    private func checkCardiacDriftTrend(analyses: [PhysiologicalRunAnalysis]) -> Bool {
        let recentDrifts = analyses.prefix(5).compactMap { $0.cardiacDriftPercent }
        guard recentDrifts.count >= 3 else { return false }
        
        let avgDrift = recentDrifts.reduce(0, +) / Double(recentDrifts.count)
        return avgDrift < 10
    }
    
    private func checkZone2Capability(analyses: [PhysiologicalRunAnalysis]) -> Bool {
        let zone2Runs = analyses.filter { $0.actualPhysiologicalIntensity == .aerobicBase }
        // Can they do Zone 2 runs without major issues?
        let zone2WithoutIssues = zone2Runs.filter { $0.aerobicBaseIssues.isEmpty }
        return zone2WithoutIssues.count >= 2
    }
    
    private func calculateWeeksInPhase(analyses: [PhysiologicalRunAnalysis]) -> Int {
        guard let oldest = analyses.last?.runDate else { return 0 }
        let weeks = Calendar.current.dateComponents([.weekOfYear], from: oldest, to: Date()).weekOfYear ?? 0
        return max(1, weeks)
    }
    
    // MARK: - Aerobic Base Status Update
    
    private func updateAerobicBaseStatus() {
        let recentAnalyses = Array(recentPhysiologicalAnalyses.prefix(10))
        
        guard !recentAnalyses.isEmpty else {
            aerobicBaseStatus = .unknown
            return
        }
        
        let runsWithIssues = recentAnalyses.filter { !$0.aerobicBaseIssues.isEmpty }
        let issuePercentage = Double(runsWithIssues.count) / Double(recentAnalyses.count) * 100
        
        if issuePercentage > 70 {
            aerobicBaseStatus = .needsDevelopment
        } else if issuePercentage > 40 {
            aerobicBaseStatus = .developing
        } else if issuePercentage > 20 {
            aerobicBaseStatus = .adequate
        } else {
            aerobicBaseStatus = .strong
        }
    }
    
    // MARK: - Training Load Safety (Trend-Based)
    
    /// Assesses overtraining risk based on trends, not single runs
    func assessTrainingLoadSafety(recentRuns: [AdvancedRunData], weeklyTrends: [WeeklyTrainingSummary]) -> TrainingLoadAssessment {
        var riskFactors: [TrainingRiskFactor] = []
        var safetyScore = 100.0
        
        // Factor 1: Week-over-week load increase
        if weeklyTrends.count >= 2 {
            let currentWeek = weeklyTrends[0]
            let lastWeek = weeklyTrends[1]
            let loadIncrease = lastWeek.totalDistance > 0 ?
                ((currentWeek.totalDistance - lastWeek.totalDistance) / lastWeek.totalDistance) * 100 : 0
            
            if loadIncrease > 30 {
                riskFactors.append(TrainingRiskFactor(
                    factor: "Rapid Volume Increase",
                    description: "Weekly distance increased \(Int(loadIncrease))%. Recommend keeping increases under 10% per week.",
                    severity: .warning
                ))
                safetyScore -= 25
            } else if loadIncrease > 20 {
                riskFactors.append(TrainingRiskFactor(
                    factor: "Elevated Volume Increase",
                    description: "Weekly distance increased \(Int(loadIncrease))%. Monitor for fatigue signs.",
                    severity: .caution
                ))
                safetyScore -= 10
            }
        }
        
        // Factor 2: High intensity frequency trend
        let recentHighIntensity = recentRuns.prefix(7).filter { run in
            let hrPercent = Double(run.avgHeartRate) / Double(maxHR) * 100
            return hrPercent > 85
        }
        
        if recentHighIntensity.count > 3 {
            riskFactors.append(TrainingRiskFactor(
                factor: "Too Many Hard Sessions",
                description: "\(recentHighIntensity.count) high-intensity runs in the past week. Recovery is compromised.",
                severity: .warning
            ))
            safetyScore -= 20
        }
        
        // Factor 3: Cardiac drift trend (worsening over time)
        let recentDrifts = recentRuns.prefix(5).map { calculateCardiacDrift($0) }
        if recentDrifts.count >= 3 {
            let avgRecentDrift = recentDrifts.prefix(2).reduce(0, +) / 2
            let avgOlderDrift = recentDrifts.suffix(2).reduce(0, +) / 2
            
            if avgRecentDrift > avgOlderDrift + 5 {
                riskFactors.append(TrainingRiskFactor(
                    factor: "Increasing Cardiac Drift",
                    description: "Heart rate is rising more during runs than before—a sign of accumulated fatigue.",
                    severity: .caution
                ))
                safetyScore -= 15
            }
        }
        
        // Factor 4: Lack of recovery runs
        let recoveryRuns = recentRuns.prefix(7).filter { run in
            let hrPercent = Double(run.avgHeartRate) / Double(maxHR) * 100
            return hrPercent < 65
        }
        
        if recoveryRuns.isEmpty && recentRuns.count >= 4 {
            riskFactors.append(TrainingRiskFactor(
                factor: "Missing Recovery Runs",
                description: "No true recovery runs detected this week. Easy days are essential for adaptation.",
                severity: .caution
            ))
            safetyScore -= 10
        }
        
        // Determine overall status
        let status: TrainingLoadStatus
        if safetyScore >= 80 {
            status = .optimal
        } else if safetyScore >= 60 {
            status = .elevated
        } else if safetyScore >= 40 {
            status = .high
        } else {
            status = .critical
        }
        
        return TrainingLoadAssessment(
            status: status,
            safetyScore: max(0, safetyScore),
            riskFactors: riskFactors,
            recommendation: generateLoadRecommendation(status: status, factors: riskFactors)
        )
    }
    
    private func generateLoadRecommendation(status: TrainingLoadStatus, factors: [TrainingRiskFactor]) -> String {
        switch status {
        case .optimal:
            return "Training load is well-balanced. Continue with your current plan."
        case .elevated:
            return "Training load is slightly elevated. Ensure your next 1-2 runs are genuinely easy and prioritize sleep."
        case .high:
            return "Training load is high. Consider an easy/rest day. Your body needs time to adapt to recent training stress."
        case .critical:
            return "Take a recovery day. Multiple indicators suggest accumulated fatigue. Rest now prevents injury and burnout later."
        }
    }
    
    // MARK: - Goal-Specific Training Parameters (Research-Based)
    
    /// Returns accurate training parameters based on the goal and current fitness
    /// Based on established running physiology research:
    /// - Easy/aerobic runs: 60-70% max HR (Zone 2)
    /// - Tempo runs: 75-85% max HR (lactate threshold)
    /// - Intervals: 85-95% max HR (VO2 max development)
    /// - 5K goal pace correlates to ~85-90% max HR for trained runners
    func getGoalSpecificGuidance(goal: RunningTimeGoal, aerobicStatus: AerobicBaseStatus) -> GoalSpecificGuidance {
        let targetPace = goal.targetPace // seconds per km
        
        // Research-based estimates:
        // For a 30min 5K (6:00/km pace), a beginner needs:
        // - Easy pace: ~7:30-8:30/km (125% of goal pace)
        // - Tempo pace: ~6:30-7:00/km (108-117% of goal pace)
        // - Interval pace: ~5:30-5:45/km (92-96% of goal pace)
        
        let easyPaceMin = targetPace * 1.30  // 30% slower than goal
        let easyPaceMax = targetPace * 1.50  // 50% slower than goal
        let tempoPaceMin = targetPace * 1.05 // 5% slower than goal
        let tempoPaceMax = targetPace * 1.15 // 15% slower than goal
        
        // For beginners with weak aerobic base, easy pace should be even slower
        let adjustedEasyPaceMin: Double
        let adjustedEasyPaceMax: Double
        
        switch aerobicStatus {
        case .needsDevelopment:
            // Run even slower, up to 70% slower than goal pace
            adjustedEasyPaceMin = targetPace * 1.40
            adjustedEasyPaceMax = targetPace * 1.70
        case .developing:
            adjustedEasyPaceMin = targetPace * 1.35
            adjustedEasyPaceMax = targetPace * 1.55
        case .adequate, .strong:
            adjustedEasyPaceMin = easyPaceMin
            adjustedEasyPaceMax = easyPaceMax
        case .unknown:
            adjustedEasyPaceMin = targetPace * 1.35
            adjustedEasyPaceMax = targetPace * 1.60
        }
        
        // HR targets (based on physiology research)
        // Easy running should be 60-70% max HR for aerobic development
        // Tempo should be 80-88% max HR (around lactate threshold)
        // Intervals should be 88-95% max HR
        
        let easyHRRange = Int(Double(maxHR) * 0.60)...Int(Double(maxHR) * 0.70)
        let tempoHRRange = Int(Double(maxHR) * 0.80)...Int(Double(maxHR) * 0.88)
        let intervalHRRange = Int(Double(maxHR) * 0.88)...Int(Double(maxHR) * 0.95)
        
        // Adjust easy HR range based on aerobic status - these are soft targets, not hard caps
        let adjustedEasyHRLower: Int
        let adjustedEasyHRCeiling: Int
        switch aerobicStatus {
        case .needsDevelopment:
            adjustedEasyHRLower = Int(Double(maxHR) * 0.55)
            adjustedEasyHRCeiling = Int(Double(maxHR) * 0.65)
        case .developing:
            adjustedEasyHRLower = Int(Double(maxHR) * 0.58)
            adjustedEasyHRCeiling = Int(Double(maxHR) * 0.68)
        case .adequate, .strong, .unknown:
            adjustedEasyHRLower = Int(Double(maxHR) * 0.60)
            adjustedEasyHRCeiling = Int(Double(maxHR) * 0.72)
        }
        
        let adjustedEasyHRRange = adjustedEasyHRLower...adjustedEasyHRCeiling
        
        // Estimated training duration to reach goal
        // Research suggests:
        // - Beginner (weak aerobic base) to 30min 5K: 12-16 weeks
        // - Intermediate (adequate base): 8-12 weeks
        // - Already close: 4-8 weeks
        let estimatedWeeksToGoal: Int
        switch aerobicStatus {
        case .needsDevelopment:
            estimatedWeeksToGoal = 16
        case .developing:
            estimatedWeeksToGoal = 12
        case .adequate:
            estimatedWeeksToGoal = 8
        case .strong:
            estimatedWeeksToGoal = 4
        case .unknown:
            estimatedWeeksToGoal = 12
        }
        
        // Weekly mileage recommendations (research-based)
        // For 5K goals, 15-25km/week is typically sufficient for beginners
        // More advanced runners may need 30-45km/week
        let weeklyMileageRange: ClosedRange<Double>
        switch aerobicStatus {
        case .needsDevelopment:
            weeklyMileageRange = 10.0...18.0
        case .developing:
            weeklyMileageRange = 15.0...25.0
        case .adequate:
            weeklyMileageRange = 20.0...35.0
        case .strong:
            weeklyMileageRange = 25.0...45.0
        case .unknown:
            weeklyMileageRange = 12.0...22.0
        }
        
        return GoalSpecificGuidance(
            goalType: goal.goalType,
            targetPace: targetPace,
            easyPaceRange: adjustedEasyPaceMin...adjustedEasyPaceMax,
            tempoPaceRange: tempoPaceMin...tempoPaceMax,
            easyHRRange: easyHRRange,
            tempoHRRange: tempoHRRange,
            intervalHRRange: intervalHRRange,
            adjustedEasyHRRange: adjustedEasyHRRange,
            adjustedEasyHRCeiling: adjustedEasyHRCeiling,
            estimatedWeeksToGoal: estimatedWeeksToGoal,
            weeklyMileageRange: weeklyMileageRange,
            currentAerobicStatus: aerobicStatus,
            primaryFocus: determineTrainingFocus(aerobicStatus: aerobicStatus),
            runWalkRecommended: aerobicStatus == .needsDevelopment || aerobicStatus == .developing
        )
    }
    
    private func determineTrainingFocus(aerobicStatus: AerobicBaseStatus) -> TrainingFocus {
        switch aerobicStatus {
        case .needsDevelopment:
            return .aerobicBase
        case .developing:
            return .aerobicBaseWithEndurance
        case .adequate:
            return .thresholdDevelopment
        case .strong:
            return .speedAndRacePrep
        case .unknown:
            return .aerobicBase
        }
    }
    
    // MARK: - Helpers
    
    private func formatPace(_ secondsPerKm: Double) -> String {
        let minutes = Int(secondsPerKm) / 60
        let seconds = Int(secondsPerKm) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    // MARK: - Weekly Coaching Plan Generation
    
    /// Generates a comprehensive weekly coaching plan based on physiological data
    /// This is the main function that powers the "Your Progress" card
    func generateWeeklyCoachingPlan(
        userHistory: [AdvancedRunData],
        goalStartDate: Date?,
        totalWeeks: Int = 8
    ) -> WeeklyCoachingPlan {
        // Calculate current week number
        let weekNumber = calculateCurrentWeek(from: goalStartDate, totalWeeks: totalWeeks)
        let phase = CoachingPhase.fromWeek(weekNumber)
        
        // Update all physiological estimates
        let _ = estimateHRMax(from: userHistory, userAge: userProfile.age)
        let _ = estimateAeT(from: userHistory)
        let _ = calculateEasyHRBand()
        
        // Evaluate progression gates
        let progressionResult = evaluateProgressionGates(recentRuns: userHistory)
        
        // Calculate confidence level based on data sufficiency
        let confidence = calculateConfidenceLevel(from: userHistory)
        
        // Get weekly readiness
        let readiness = assessWeeklyReadiness(userHistory: userHistory, weekNumber: weekNumber)
        
        // Generate progression gates for UI
        let gates = generateProgressionGatesUI(from: userHistory, progressionResult: progressionResult)
        
        // Generate physiological insights
        let insights = generatePhysiologicalInsights(from: userHistory)
        
        // Calculate weekly volume
        let volume = calculateWeeklyVolume(from: userHistory, weekNumber: weekNumber, phase: phase)
        
        // Count runs this week
        let (runsThisWeek, runsCompleted) = countWeeklyRuns(from: userHistory)
        
        // Generate coaching messages
        let weeklyFocus = generateWeeklyFocus(phase: phase, readiness: readiness)
        let whatWePush = generateWhatWePush(phase: phase, progressionResult: progressionResult)
        let whatWeHoldBack = generateWhatWeHoldBack(phase: phase, readiness: readiness)
        let verdict = generateCoachVerdict(
            phase: phase,
            readiness: readiness,
            progressionResult: progressionResult,
            volume: volume
        )
        let encouragement = generateEncouragement(
            phase: phase,
            weekNumber: weekNumber,
            readiness: readiness
        )
        let nextWeekPreview = weekNumber < totalWeeks ? generateNextWeekPreview(
            currentWeek: weekNumber,
            phase: phase,
            progressionResult: progressionResult
        ) : nil
        
        return WeeklyCoachingPlan(
            weekNumber: weekNumber,
            totalWeeks: totalWeeks,
            phase: phase,
            weeklyFocus: weeklyFocus,
            whatWePush: whatWePush,
            whatWeHoldBack: whatWeHoldBack,
            confidenceLevel: confidence,
            progressionGates: gates,
            weeklyReadiness: readiness,
            coachVerdict: verdict,
            encouragement: encouragement,
            nextWeekPreview: nextWeekPreview,
            physiologicalInsights: insights,
            weeklyVolume: volume,
            runsThisWeek: runsThisWeek,
            runsCompleted: runsCompleted,
            qualitySessionsAllowed: phase.qualitySessions
        )
    }
    
    // MARK: - Weekly Plan Helper Functions
    
    private func calculateCurrentWeek(from startDate: Date?, totalWeeks: Int) -> Int {
        guard let start = startDate else { return 1 }
        let calendar = Calendar.current
        let daysSinceStart = calendar.dateComponents([.day], from: start, to: Date()).day ?? 0
        let weekNumber = (daysSinceStart / 7) + 1
        return max(1, min(weekNumber, totalWeeks))
    }
    
    private func calculateConfidenceLevel(from runs: [AdvancedRunData]) -> ConfidenceLevel {
        let runsWithHR = runs.filter { $0.avgHeartRate > 0 }
        if runsWithHR.count >= 12 {
            return .high
        } else if runsWithHR.count >= 6 {
            return .medium
        } else {
            return .low
        }
    }
    
    private func assessWeeklyReadiness(userHistory: [AdvancedRunData], weekNumber: Int) -> WeeklyReadinessAssessment {
        let last14Days = userHistory.filter {
            Calendar.current.dateComponents([.day], from: $0.date, to: Date()).day ?? 100 <= 14
        }
        let last7Days = last14Days.filter {
            Calendar.current.dateComponents([.day], from: $0.date, to: Date()).day ?? 100 <= 7
        }
        
        // Calculate HR efficiency trend
        let hrEfficiencyTrend = calculateHREfficiencyTrend(recentRuns: last14Days)
        
        // Calculate drift trend
        let driftTrend = calculateDriftTrend(recentRuns: last14Days)
        
        // Calculate recovery quality
        let recoveryQuality = assessRecoveryQuality(recentRuns: last7Days)
        
        // Volume compliance
        let targetRunsPerWeek = userProfile.weeklyRunFrequency
        let volumeCompliance = targetRunsPerWeek > 0 ? Double(last7Days.count) / Double(targetRunsPerWeek) : 0.5
        
        // Determine overall status
        let status: WeeklyReadinessStatus
        var actionItems: [String] = []
        
        if hrEfficiencyTrend == .improving && driftTrend != .declining && recoveryQuality != .poor {
            status = volumeCompliance >= 0.8 ? .excellent : .good
        } else if recoveryQuality == .poor || driftTrend == .declining {
            status = .needsAttention
            if recoveryQuality == .poor {
                actionItems.append("Prioritize easy runs and sleep this week")
            }
            if driftTrend == .declining {
                actionItems.append("HR drift increasing—reduce duration or add walk breaks")
            }
        } else if volumeCompliance < 0.5 {
            status = .moderate
            actionItems.append("Consistency is key—aim for \(targetRunsPerWeek) runs this week")
        } else {
            status = .good
        }
        
        // Add phase-specific action items
        let phase = CoachingPhase.fromWeek(weekNumber)
        if phase == .foundation && actionItems.isEmpty {
            actionItems.append("Keep all runs at conversational pace")
        } else if phase == .build && actionItems.isEmpty {
            actionItems.append("One quality session this week, rest easy")
        }
        
        let explanation = generateReadinessExplanation(
            status: status,
            hrTrend: hrEfficiencyTrend,
            driftTrend: driftTrend,
            recovery: recoveryQuality
        )
        
        return WeeklyReadinessAssessment(
            status: status,
            hrEfficiencyTrend: hrEfficiencyTrend,
            driftTrend: driftTrend,
            recoveryQuality: recoveryQuality,
            volumeCompliance: min(1.0, volumeCompliance),
            explanation: explanation,
            actionItems: actionItems
        )
    }
    
    private func calculateHREfficiencyTrend(recentRuns: [AdvancedRunData]) -> TrendDirection {
        guard recentRuns.count >= 4 else { return .unknown }
        
        let sorted = recentRuns.sorted { $0.date < $1.date }
        let firstHalf = Array(sorted.prefix(sorted.count / 2))
        let secondHalf = Array(sorted.suffix(sorted.count / 2))
        
        let firstAvgHR = firstHalf.isEmpty ? 0 : firstHalf.reduce(0) { $0 + $1.avgHeartRate } / firstHalf.count
        let secondAvgHR = secondHalf.isEmpty ? 0 : secondHalf.reduce(0) { $0 + $1.avgHeartRate } / secondHalf.count
        
        if firstAvgHR == 0 || secondAvgHR == 0 { return .unknown }
        
        let change = secondAvgHR - firstAvgHR
        if change < -5 { return .improving }  // HR decreasing = improving
        if change > 5 { return .declining }    // HR increasing = declining
        return .stable
    }
    
    private func calculateDriftTrend(recentRuns: [AdvancedRunData]) -> TrendDirection {
        guard recentRuns.count >= 4 else { return .unknown }
        
        let sorted = recentRuns.sorted { $0.date < $1.date }
        let firstHalf = Array(sorted.prefix(sorted.count / 2))
        let secondHalf = Array(sorted.suffix(sorted.count / 2))
        
        let firstAvgDrift = firstHalf.isEmpty ? 0 : firstHalf.reduce(0.0) { $0 + calculateHRDrift(for: $1) } / Double(firstHalf.count)
        let secondAvgDrift = secondHalf.isEmpty ? 0 : secondHalf.reduce(0.0) { $0 + calculateHRDrift(for: $1) } / Double(secondHalf.count)
        
        let change = secondAvgDrift - firstAvgDrift
        if change < -0.02 { return .improving }  // Drift decreasing = improving
        if change > 0.02 { return .declining }   // Drift increasing = declining
        return .stable
    }
    
    private func assessRecoveryQuality(recentRuns: [AdvancedRunData]) -> RecoveryQuality {
        guard !recentRuns.isEmpty else { return .fair }
        
        // Check for back-to-back hard runs
        let sortedByDate = recentRuns.sorted { $0.date < $1.date }
        var consecutiveHardDays = 0
        var maxConsecutiveHard = 0
        
        for run in sortedByDate {
            let classification = classifyRunFromData(run)
            if classification.category == .hard {
                consecutiveHardDays += 1
                maxConsecutiveHard = max(maxConsecutiveHard, consecutiveHardDays)
            } else {
                consecutiveHardDays = 0
            }
        }
        
        // Check easy run percentage
        let easyRuns = sortedByDate.filter { classifyRunFromData($0).category == .easy }
        let easyPercentage = Double(easyRuns.count) / Double(sortedByDate.count)
        
        if maxConsecutiveHard >= 3 {
            return .poor
        } else if maxConsecutiveHard == 2 || easyPercentage < 0.5 {
            return .fair
        } else if easyPercentage >= 0.7 {
            return .excellent
        } else {
            return .good
        }
    }
    
    private func generateReadinessExplanation(
        status: WeeklyReadinessStatus,
        hrTrend: TrendDirection,
        driftTrend: TrendDirection,
        recovery: RecoveryQuality
    ) -> String {
        switch status {
        case .excellent:
            return "Your body is responding well to training. Aerobic efficiency improving, recovery strong."
        case .good:
            return "Training is on track. Continue the current approach with emphasis on easy running."
        case .moderate:
            return "Some indicators suggest room for improvement. Focus on consistency and recovery."
        case .needsAttention:
            if recovery == .poor {
                return "Recovery indicators suggest accumulated fatigue. Prioritize easy days."
            } else if driftTrend == .declining {
                return "Cardiac drift is increasing—a sign of aerobic stress. Dial back intensity."
            }
            return "Some physiological markers need attention. Listen to your body this week."
        case .recoveryFocus:
            return "This week is about letting your body adapt. Easy running only."
        }
    }
    
    private func generateProgressionGatesUI(
        from runs: [AdvancedRunData],
        progressionResult: ProgressionGateResult
    ) -> [ProgressionGate] {
        var gates: [ProgressionGate] = []
        
        // Gate 1: HR Efficiency
        let hrProgress = progressionResult.hrEfficiencyImproving ? 1.0 : calculateHREfficiencyProgress(from: runs)
        gates.append(ProgressionGate(
            name: "HR Efficiency",
            description: "Same pace at lower heart rate",
            isPassed: progressionResult.hrEfficiencyImproving,
            progressValue: hrProgress,
            metric: progressionResult.hrEfficiencyImproving ? "↓ 8+ bpm" : nil,
            icon: "heart.fill"
        ))
        
        // Gate 2: Drift Control
        let driftProgress = progressionResult.driftControlled ? 1.0 : calculateDriftControlProgress(from: runs)
        gates.append(ProgressionGate(
            name: "Drift Control",
            description: "HR stays stable during runs",
            isPassed: progressionResult.driftControlled,
            progressValue: driftProgress,
            metric: progressionResult.driftControlled ? "≤5%" : nil,
            icon: "waveform.path.ecg"
        ))
        
        // Gate 3: Recovery Strength
        let recoveryProgress = progressionResult.recoveryStrong ? 1.0 : 0.5
        gates.append(ProgressionGate(
            name: "Recovery",
            description: "Consistent training without spikes",
            isPassed: progressionResult.recoveryStrong,
            progressValue: recoveryProgress,
            metric: nil,
            icon: "arrow.counterclockwise.heart.fill"
        ))
        
        return gates
    }
    
    private func calculateHREfficiencyProgress(from runs: [AdvancedRunData]) -> Double {
        guard runs.count >= 4 else { return 0.2 }
        
        let recent = Array(runs.prefix(4))
        let older = Array(runs.suffix(from: min(4, runs.count)).prefix(4))
        
        guard !recent.isEmpty && !older.isEmpty else { return 0.3 }
        
        let recentAvgHR = recent.reduce(0) { $0 + $1.avgHeartRate } / recent.count
        let olderAvgHR = older.reduce(0) { $0 + $1.avgHeartRate } / older.count
        
        let improvement = olderAvgHR - recentAvgHR
        // 15 bpm improvement = 100%, 0 = 30%
        return min(1.0, max(0.2, 0.3 + Double(improvement) / 15.0 * 0.7))
    }
    
    private func calculateDriftControlProgress(from runs: [AdvancedRunData]) -> Double {
        guard runs.count >= 3 else { return 0.2 }
        
        let recent = Array(runs.prefix(5))
        let lowDriftRuns = recent.filter { calculateHRDrift(for: $0) <= 0.05 }
        
        // 2+ low drift runs = passed, scale from 0 to 2
        return min(1.0, Double(lowDriftRuns.count) / 2.0)
    }
    
    private func generatePhysiologicalInsights(from runs: [AdvancedRunData]) -> [PhysiologicalInsight] {
        var insights: [PhysiologicalInsight] = []
        
        guard !runs.isEmpty else {
            return [PhysiologicalInsight(
                title: "Getting Started",
                value: "Complete runs to see insights",
                trend: .unknown,
                explanation: "Your physiological data will appear here after your first few runs.",
                icon: "chart.line.uptrend.xyaxis"
            )]
        }
        
        // Estimated AeT
        let aet = estimatedAeT
        insights.append(PhysiologicalInsight(
            title: "Aerobic Threshold",
            value: "\(aet) bpm",
            trend: .stable,
            explanation: "Your current aerobic ceiling. Stay below this for easy runs.",
            icon: "heart.fill"
        ))
        
        // Easy HR Band
        insights.append(PhysiologicalInsight(
            title: "Easy Run Zone",
            value: "\(easyHRBand.lowerBound)–\(easyHRBand.upperBound) bpm",
            trend: .stable,
            explanation: "Target this range for 80% of your training.",
            icon: "gauge.with.dots.needle.bottom.50percent"
        ))
        
        // Average drift
        let recentDrifts = runs.prefix(5).map { calculateHRDrift(for: $0) }
        if !recentDrifts.isEmpty {
            let avgDrift = recentDrifts.reduce(0, +) / Double(recentDrifts.count)
            let driftTrend = calculateDriftTrend(recentRuns: Array(runs.prefix(10)))
            insights.append(PhysiologicalInsight(
                title: "Cardiac Drift",
                value: String(format: "%.0f%%", avgDrift * 100),
                trend: driftTrend,
                explanation: avgDrift <= 0.05 ? "Excellent control—your aerobic system is efficient." : "Working to improve—start slower or add walk breaks.",
                icon: "waveform.path.ecg"
            ))
        }
        
        return insights
    }
    
    private func calculateWeeklyVolume(
        from runs: [AdvancedRunData],
        weekNumber: Int,
        phase: CoachingPhase
    ) -> WeeklyVolumeTarget {
        let calendar = Calendar.current
        let now = Date()
        
        // Get this week's runs
        let thisWeekRuns = runs.filter { run in
            let daysSince = calendar.dateComponents([.day], from: run.date, to: now).day ?? 100
            return daysSince >= 0 && daysSince < 7
        }
        
        let completedDistance = thisWeekRuns.reduce(0.0) { $0 + $1.distance }
        let completedDuration = Int(thisWeekRuns.reduce(0.0) { $0 + $1.duration / 60 })
        
        // Calculate easy percentage
        let easyRuns = thisWeekRuns.filter { classifyRunFromData($0).category == .easy }
        let easyDuration = easyRuns.reduce(0.0) { $0 + $1.duration }
        let totalDuration = thisWeekRuns.reduce(0.0) { $0 + $1.duration }
        let actualEasyPercentage = totalDuration > 0 ? (easyDuration / totalDuration) * 100 : 80
        
        // Target volume based on user's average and phase
        let avgDistance = runs.isEmpty ? 15.0 : runs.prefix(20).reduce(0.0) { $0 + $1.distance } / Double(min(20, runs.count)) * Double(userProfile.weeklyRunFrequency)
        
        // Adjust for phase
        let phaseMultiplier: Double
        switch phase {
        case .foundation: phaseMultiplier = 0.85
        case .baseLightStimulus: phaseMultiplier = 0.95
        case .build: phaseMultiplier = 1.05
        case .sharpen: phaseMultiplier = 0.90
        case .taperTest: phaseMultiplier = 0.70
        }
        
        let targetDistance = avgDistance * phaseMultiplier
        let targetDuration = Int(targetDistance * 6.0)  // Rough estimate: 6 min/km
        
        return WeeklyVolumeTarget(
            targetDistance: targetDistance,
            completedDistance: completedDistance,
            targetDuration: targetDuration,
            completedDuration: completedDuration,
            easyPercentage: 80,
            actualEasyPercentage: actualEasyPercentage
        )
    }
    
    private func countWeeklyRuns(from runs: [AdvancedRunData]) -> (total: Int, completed: Int) {
        let calendar = Calendar.current
        let now = Date()
        
        let thisWeekRuns = runs.filter { run in
            let daysSince = calendar.dateComponents([.day], from: run.date, to: now).day ?? 100
            return daysSince >= 0 && daysSince < 7
        }
        
        return (userProfile.weeklyRunFrequency, thisWeekRuns.count)
    }
    
    // MARK: - Coach Message Generation
    
    private func generateWeeklyFocus(phase: CoachingPhase, readiness: WeeklyReadinessAssessment) -> String {
        if readiness.status == .needsAttention || readiness.status == .recoveryFocus {
            return "Recovery and consistency—listen to your body."
        }
        
        switch phase {
        case .foundation:
            return "Building aerobic base with HR control."
        case .baseLightStimulus:
            return "Base maintenance + light quality introduction."
        case .build:
            return "Adding structured intensity while protecting easy days."
        case .sharpen:
            return "Sharpening fitness with faster, shorter work."
        case .taperTest:
            return "Fresh legs for your goal attempt."
        }
    }
    
    private func generateWhatWePush(phase: CoachingPhase, progressionResult: ProgressionGateResult) -> String {
        switch phase {
        case .foundation:
            return "Time on feet, HR awareness"
        case .baseLightStimulus:
            if progressionResult.gatesPassed >= 2 {
                return "One short tempo or strides session"
            }
            return "Consistency in easy running"
        case .build:
            return "Goal pace exposure in controlled doses"
        case .sharpen:
            return "Short, fast confidence builders"
        case .taperTest:
            return "Freshness and mental readiness"
        }
    }
    
    private func generateWhatWeHoldBack(phase: CoachingPhase, readiness: WeeklyReadinessAssessment) -> String {
        if readiness.status == .needsAttention {
            return "All intensity—focus on recovery"
        }
        
        switch phase {
        case .foundation:
            return "All hard efforts—building base first"
        case .baseLightStimulus:
            return "Multiple quality sessions—one is enough"
        case .build:
            return "Back-to-back hard days"
        case .sharpen:
            return "Volume—less is more this week"
        case .taperTest:
            return "Training stress—trust what you've built"
        }
    }
    
    private func generateCoachVerdict(
        phase: CoachingPhase,
        readiness: WeeklyReadinessAssessment,
        progressionResult: ProgressionGateResult,
        volume: WeeklyVolumeTarget
    ) -> String {
        if readiness.status == .needsAttention {
            return "Your body is asking for more recovery. Honor that—adaptation happens during rest, not during workouts. Easy running this week sets you up for stronger weeks ahead."
        }
        
        if readiness.status == .excellent && volume.distanceProgress > 0.7 {
            return "Excellent week in progress. Your consistency is building real fitness—the kind that compounds over time. Keep the easy days genuinely easy."
        }
        
        switch phase {
        case .foundation:
            if progressionResult.gatesPassed >= 1 {
                return "Your aerobic foundation is taking shape. The patience you're showing now is an investment—in 4-6 weeks, today's easy pace will feel noticeably easier."
            }
            return "Focus on relaxed running where you can hold a conversation. Every easy minute builds the cardiovascular efficiency that makes future speed possible."
            
        case .baseLightStimulus:
            if progressionResult.gatesPassed >= 2 {
                return "Progression gates opening—your body is ready for its first quality session this week. One short tempo effort, surrounded by easy running."
            }
            return "Continue building base. When HR efficiency improves, we'll unlock quality work."
            
        case .build:
            return "Your aerobic base supports harder work now. Two quality sessions this week—but the easy runs in between are just as important. That's where adaptation happens."
            
        case .sharpen:
            return "Fitness is built. Now we sharpen it. Shorter, faster efforts with full recovery. You should feel fresh and fast going into next week."
            
        case .taperTest:
            return "Trust your training. The work is done—now we let your body absorb it. Light running, lots of rest, and a clear mind for your goal attempt."
        }
    }
    
    private func generateEncouragement(
        phase: CoachingPhase,
        weekNumber: Int,
        readiness: WeeklyReadinessAssessment
    ) -> String {
        if readiness.status == .excellent {
            return "You're doing this exactly right. 💪"
        }
        
        switch phase {
        case .foundation:
            return "The aerobic base you're building now is the foundation everything else is built on. This is the most important work."
        case .baseLightStimulus:
            return "Patience is paying off. Your body is adapting week by week."
        case .build:
            return "You've earned this phase. Your base supports what we're doing now."
        case .sharpen:
            return "Almost there. Sharp and ready."
        case .taperTest:
            return "You've done the work. Time to show what you've built."
        }
    }
    
    private func generateNextWeekPreview(
        currentWeek: Int,
        phase: CoachingPhase,
        progressionResult: ProgressionGateResult
    ) -> String {
        let nextWeek = currentWeek + 1
        let nextPhase = CoachingPhase.fromWeek(nextWeek)
        
        if nextPhase != phase {
            return "Next week: \(nextPhase.rawValue) phase begins. \(nextPhase.description)"
        }
        
        switch phase {
        case .foundation:
            return "Next week: Continue building aerobic base with easy running."
        case .baseLightStimulus:
            if progressionResult.gatesPassed >= 2 {
                return "Next week: Another quality session available as fitness improves."
            }
            return "Next week: Working toward progression gates for quality work."
        case .build:
            return "Next week: Similar structure—quality sessions with easy recovery."
        case .sharpen:
            return "Next week: Taper begins—reduced volume, fresh legs."
        case .taperTest:
            return "Goal attempt week!"
        }
    }
}

// MARK: - Goal-Specific Guidance Model

struct GoalSpecificGuidance {
    let goalType: RunningGoalType
    let targetPace: Double // seconds per km
    let easyPaceRange: ClosedRange<Double>
    let tempoPaceRange: ClosedRange<Double>
    let easyHRRange: ClosedRange<Int>
    let tempoHRRange: ClosedRange<Int>
    let intervalHRRange: ClosedRange<Int>
    let adjustedEasyHRRange: ClosedRange<Int>
    let adjustedEasyHRCeiling: Int
    let estimatedWeeksToGoal: Int
    let weeklyMileageRange: ClosedRange<Double>
    let currentAerobicStatus: AerobicBaseStatus
    let primaryFocus: TrainingFocus
    let runWalkRecommended: Bool
    
    var easyPaceDescription: String {
        let minPace = formatPace(easyPaceRange.lowerBound)
        let maxPace = formatPace(easyPaceRange.upperBound)
        return "\(minPace) - \(maxPace) /km"
    }
    
    var tempoPaceDescription: String {
        let minPace = formatPace(tempoPaceRange.lowerBound)
        let maxPace = formatPace(tempoPaceRange.upperBound)
        return "\(minPace) - \(maxPace) /km"
    }
    
    /// User-friendly HR guidance string
    var easyHRGuidanceDescription: String {
        return "Target: \(adjustedEasyHRRange.lowerBound)–\(adjustedEasyHRRange.upperBound) bpm"
    }
    
    /// Behavioral guidance for HR management
    var hrBehaviorGuidance: String {
        return "If HR stays elevated for 60+ seconds, slow down or walk"
    }
    
    private func formatPace(_ secondsPerKm: Double) -> String {
        let minutes = Int(secondsPerKm) / 60
        let seconds = Int(secondsPerKm) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

enum TrainingFocus: String, Codable {
    case aerobicBase = "Foundation Phase"
    case aerobicBaseWithEndurance = "Endurance Building"
    case thresholdDevelopment = "Build Phase"
    case speedAndRacePrep = "Sharpening Phase"
    
    var description: String {
        switch self {
        case .aerobicBase:
            return "Your focus is relaxed, easy running that builds cardiovascular efficiency. This foundation makes all future training effective."
        case .aerobicBaseWithEndurance:
            return "Building on your foundation with gradually longer easy runs. Endurance grows through consistent time on feet at relaxed effort."
        case .thresholdDevelopment:
            return "Your aerobic base supports harder efforts. Tempo runs push your threshold higher while easy days maintain your foundation."
        case .speedAndRacePrep:
            return "Your fitness is ready for race-specific work. Intervals and tempo sharpen what your aerobic base built."
        }
    }
}

// MARK: - Supporting Types

enum PhysiologicalIntensity: String, Codable, CaseIterable {
    case recovery = "Recovery"
    case aerobicBase = "Aerobic Base"
    case aerobicEndurance = "Aerobic Endurance"
    case tempo = "Tempo"
    case threshold = "Threshold"
    case vo2Max = "VO₂ Max"
    case anaerobic = "Anaerobic"
    
    var displayName: String { rawValue }
    
    var rawIntensityLevel: Int {
        switch self {
        case .recovery: return 1
        case .aerobicBase: return 2
        case .aerobicEndurance: return 3
        case .tempo: return 4
        case .threshold: return 5
        case .vo2Max: return 6
        case .anaerobic: return 7
        }
    }
    
    var color: String {
        switch self {
        case .recovery: return "6EE7B7"
        case .aerobicBase: return "34D399"
        case .aerobicEndurance: return "10B981"
        case .tempo: return "FBBF24"
        case .threshold: return "F97316"
        case .vo2Max: return "EF4444"
        case .anaerobic: return "DC2626"
        }
    }
    
    var icon: String {
        switch self {
        case .recovery: return "bed.double.fill"
        case .aerobicBase: return "heart.fill"
        case .aerobicEndurance: return "figure.walk"
        case .tempo: return "speedometer"
        case .threshold: return "flame.fill"
        case .vo2Max: return "lungs.fill"
        case .anaerobic: return "bolt.fill"
        }
    }
}

enum AerobicBaseIssue {
    case highHRAtSlowPace(currentHR: Int, pace: Double, explanation: String)
    case aerobicThresholdExceeded(currentHR: Int, threshold: Int, explanation: String)
    case highCardiacDrift(driftPercent: Double, explanation: String)
    
    var title: String {
        switch self {
        case .highHRAtSlowPace: return "High Heart Rate at Slow Pace"
        case .aerobicThresholdExceeded: return "Above Aerobic Threshold"
        case .highCardiacDrift: return "High Cardiac Drift"
        }
    }
    
    var explanation: String {
        switch self {
        case .highHRAtSlowPace(_, _, let exp): return exp
        case .aerobicThresholdExceeded(_, _, let exp): return exp
        case .highCardiacDrift(_, let exp): return exp
        }
    }
}

struct IntensityMismatch {
    let plannedType: WorkoutClassification
    let actualIntensity: PhysiologicalIntensity
    let hrPercentOfMax: Double
    let explanation: String
    let recommendation: String
}

struct PhysiologicalRunAnalysis: Identifiable {
    let id = UUID()
    let runId: UUID
    let runDate: Date
    let avgHeartRate: Int
    let hrPercentOfMax: Double
    let actualPhysiologicalIntensity: PhysiologicalIntensity
    let plannedWorkoutType: WorkoutClassification?
    let aerobicBaseIssues: [AerobicBaseIssue]
    let cardiacDriftPercent: Double
    let hasHighCardiacDrift: Bool
    let needsRunWalkStrategy: Bool
    let intensityMismatch: IntensityMismatch?
    let physiologicalFeedback: PhysiologicalFeedback
    let actionableSteps: [ActionableStep]
    let trainingBenefit: ActualTrainingBenefit
}

struct PhysiologicalFeedback {
    let title: String
    let body: String
    let tone: FeedbackTone
    let goalContext: String
    let keyInsight: String
}

enum FeedbackTone {
    case encouraging
    case educational
    case neutral
    case cautionary
}

struct ActionableStep: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let description: String
    let priority: ActionPriority
    
    enum ActionPriority {
        case high, medium, low
        
        var color: String {
            switch self {
            case .high: return "EF4444"
            case .medium: return "F59E0B"
            case .low: return "10B981"
            }
        }
    }
}

struct ActualTrainingBenefit {
    let primary: BenefitType
    let description: String
    let adaptationOptimal: Bool
    
    enum BenefitType: String {
        case recovery = "Recovery"
        case aerobicDevelopment = "Aerobic Development"
        case aerobicEndurance = "Aerobic Endurance"
        case lactateThreshold = "Lactate Threshold"
        case vo2MaxDevelopment = "VO₂ Max Development"
        case anaerobicCapacity = "Anaerobic Capacity"
        case stressWithoutAdaptation = "Training Stress"
    }
}

enum AerobicBaseStatus: String {
    case unknown = "Learning"
    case needsDevelopment = "Building"
    case developing = "Progressing"
    case adequate = "Solid"
    case strong = "Strong"
    
    var color: String {
        switch self {
        case .unknown: return "6B7280"
        case .needsDevelopment: return "F59E0B"  // Changed from red to amber - not a failure state
        case .developing: return "3B82F6"        // Blue - actively progressing
        case .adequate: return "10B981"
        case .strong: return "34D399"
        }
    }
    
    var description: String {
        switch self {
        case .unknown: return "A few more runs will help me understand your fitness"
        case .needsDevelopment: return "Your current focus is building aerobic efficiency through easy running"
        case .developing: return "Your aerobic system is responding—heart rate patterns are improving"
        case .adequate: return "Your aerobic foundation supports quality training"
        case .strong: return "Strong aerobic base—your fitness supports varied training"
        }
    }
}

enum ProgressionGateStatus: String {
    case buildingBase = "Foundation Phase"
    case readyForTempo = "Build Phase"
    case readyForSpeedWork = "Sharpening Phase"
}

struct ProgressionGateEvaluation {
    let hrEfficiencyGatePassed: Bool
    let recoveryHRGatePassed: Bool
    let cardiacDriftGatePassed: Bool
    let zone2CapabilityGatePassed: Bool
    let overallReadiness: ProgressionGateStatus
    let recommendation: String
    let weeksInCurrentPhase: Int
    
    var gatesPassed: Int {
        [hrEfficiencyGatePassed, recoveryHRGatePassed, cardiacDriftGatePassed, zone2CapabilityGatePassed].filter { $0 }.count
    }
}

enum TrainingReadiness: String {
    case unknown = "Unknown"
    case fullyReady = "Fully Ready"
    case ready = "Ready"
    case moderate = "Moderate"
    case fatigued = "Fatigued"
    case needsRest = "Needs Rest"
}

struct TrainingLoadAssessment {
    let status: TrainingLoadStatus
    let safetyScore: Double
    let riskFactors: [TrainingRiskFactor]
    let recommendation: String
}

enum TrainingLoadStatus: String {
    case optimal = "Optimal"
    case elevated = "Elevated"
    case high = "High"
    case critical = "Critical"
    
    var color: String {
        switch self {
        case .optimal: return "10B981"
        case .elevated: return "FBBF24"
        case .high: return "F97316"
        case .critical: return "EF4444"
        }
    }
    
    var icon: String {
        switch self {
        case .optimal: return "checkmark.circle.fill"
        case .elevated: return "exclamationmark.circle.fill"
        case .high: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }
}

struct TrainingRiskFactor: Identifiable {
    let id = UUID()
    let factor: String
    let description: String
    let severity: RiskSeverity
    
    enum RiskSeverity {
        case info, caution, warning, critical
        
        var color: String {
            switch self {
            case .info: return "3B82F6"
            case .caution: return "FBBF24"
            case .warning: return "F97316"
            case .critical: return "EF4444"
            }
        }
    }
}

// MARK: - Data-Driven Coaching Models

/// Output from the main coaching function
struct CoachingOutput {
    let verdict: String
    let whatHappened: [String]
    let whyItMatters: String
    let nextRunPrescription: NextRunPrescriptionOutput
    let upcomingRuns: [UpcomingRun]  // Next 3 runs preview
    let phase: TrainingPhaseType
    let phaseDescription: String
    let confidence: Double // 0-1 based on data sufficiency
    let estimatedHRMax: Int
    let estimatedAeT: Int
    let easyHRBand: ClosedRange<Int>
}

/// Next run prescription with ACTUAL HR targets from user data
struct NextRunPrescriptionOutput {
    let workoutType: RecommendedWorkoutType
    let distance: Double
    let duration: Int
    let hrBand: ClosedRange<Int>
    let runWalkInstruction: String?
    let rationale: String
    let userTypicalDistance: Double
    let userTypicalHR: Int
    
    var formattedDistance: String {
        String(format: "%.1f km", distance)
    }
    
    var formattedDuration: String {
        "\(duration) min"
    }
    
    var formattedHRBand: String {
        "\(hrBand.lowerBound)–\(hrBand.upperBound) bpm"
    }
}

/// Training phase based on physiological progression
enum TrainingPhaseType: String {
    case base = "Base"
    case build = "Build"
    case sharpen = "Sharpen"
    case race = "Race"
    case recovery = "Recovery"
    
    var description: String {
        switch self {
        case .base: return "Building aerobic foundation"
        case .build: return "Adding quality while maintaining base"
        case .sharpen: return "Race-specific preparation"
        case .race: return "Race week"
        case .recovery: return "Active recovery"
        }
    }
}

/// Recommended workout type
enum RecommendedWorkoutType: String {
    case recovery = "Recovery Walk/Jog"  // Walking/very slow jog
    case easyRecovery = "Easy Recovery"
    case easyBase = "Easy Run"           // Actual running
    case aerobicEndurance = "Aerobic Endurance"
    case tempo = "Tempo Run"
    case intervals = "Intervals"
    case longRun = "Long Run"
    
    var icon: String {
        switch self {
        case .recovery: return "figure.walk"
        case .easyRecovery: return "heart.circle"
        case .easyBase: return "figure.run"
        case .aerobicEndurance: return "wind"
        case .tempo: return "flame"
        case .intervals: return "bolt.fill"
        case .longRun: return "clock"
        }
    }
    
    var isWalkingPace: Bool {
        switch self {
        case .recovery, .easyRecovery: return true
        default: return false
        }
    }
}

/// Upcoming run for the week preview
struct UpcomingRun: Identifiable {
    let id = UUID()
    let dayOffset: Int           // 0 = today, 1 = tomorrow, etc.
    let workoutType: RecommendedWorkoutType
    let distance: Double
    let duration: Int
    let hrBand: ClosedRange<Int>
    let rationale: String
    
    /// The actual date for this run
    var runDate: Date {
        Calendar.current.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date()
    }
    
    /// Returns the weekday name (e.g., "Monday", "Tuesday")
    var dayLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter.string(from: runDate)
    }
    
    /// Returns a short label (e.g., "Mon 15")
    var shortDayLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d"
        return formatter.string(from: runDate)
    }
    
    /// Check if this run is for today
    var isToday: Bool {
        Calendar.current.isDateInToday(runDate)
    }
    
    /// Check if this run is for tomorrow
    var isTomorrow: Bool {
        Calendar.current.isDateInTomorrow(runDate)
    }
    
    var formattedDistance: String {
        String(format: "%.1f km", distance)
    }
    
    var formattedDuration: String {
        "\(duration) min"
    }
    
    var formattedHRBand: String {
        "\(hrBand.lowerBound)–\(hrBand.upperBound) bpm"
    }
    
    var effortLabel: String {
        workoutType.isWalkingPace ? "Walk/Jog" : "Run"
    }
}

/// Data-driven run classification
struct DataDrivenRunClassification {
    let category: RunEffortCategory
    let percentAboveAeT: Double
    let percentAboveThreshold: Double
    let hrDrift: Double
    let confidence: Double
}

/// Run effort category
enum RunEffortCategory: String {
    case easy = "Easy"
    case moderate = "Moderate"
    case hard = "Hard"
    case interval = "Interval"
    
    var color: String {
        switch self {
        case .easy: return "10B981"
        case .moderate: return "F59E0B"
        case .hard: return "EF4444"
        case .interval: return "8B5CF6"
        }
    }
}

/// Readiness assessment
struct ReadinessAssessment {
    let status: ReadinessStatus
    let mustBeEasy: Bool
    let reasons: [String]
}

enum ReadinessStatus: String {
    case readyForQuality = "Ready for Quality"
    case needsEasy = "Needs Easy"
}

/// Progression gate evaluation result
struct ProgressionGateResult {
    let phase: TrainingPhaseType
    let hrEfficiencyImproving: Bool
    let driftControlled: Bool
    let recoveryStrong: Bool
    let gatesPassed: Int
    let unlockMessage: String
    let confidence: Double
}

/// Analysis of a specific run
struct RunAnalysisOutput {
    let classification: DataDrivenRunClassification
    let drift: Double
    let avgHR: Int
    let percentAboveAeT: Double
}

// MARK: - Weekly Coaching Plan Models

/// Week-by-week coaching output for the "Your Progress" card
struct WeeklyCoachingPlan: Identifiable {
    let id = UUID()
    let weekNumber: Int
    let totalWeeks: Int
    let phase: CoachingPhase
    let weeklyFocus: String
    let whatWePush: String
    let whatWeHoldBack: String
    let confidenceLevel: ConfidenceLevel
    let progressionGates: [ProgressionGate]
    let weeklyReadiness: WeeklyReadinessAssessment
    let coachVerdict: String
    let encouragement: String
    let nextWeekPreview: String?
    let physiologicalInsights: [PhysiologicalInsight]
    let weeklyVolume: WeeklyVolumeTarget
    let runsThisWeek: Int
    let runsCompleted: Int
    let qualitySessionsAllowed: Int
    
    var progressPercentage: Double {
        guard totalWeeks > 0 else { return 0 }
        return Double(weekNumber) / Double(totalWeeks) * 100
    }
    
    var daysIntoWeek: Int {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: Date())
        // Convert to Monday-start (1 = Monday, 7 = Sunday)
        return weekday == 1 ? 7 : weekday - 1
    }
}

/// Coaching phase in 8-week structure
enum CoachingPhase: String, CaseIterable {
    case foundation = "Foundation"      // Week 1-2
    case baseLightStimulus = "Base + Light Stimulus"  // Week 3-4
    case build = "Build"                // Week 5-6
    case sharpen = "Sharpen"            // Week 7
    case taperTest = "Taper & Test"     // Week 8
    
    var weekRange: ClosedRange<Int> {
        switch self {
        case .foundation: return 1...2
        case .baseLightStimulus: return 3...4
        case .build: return 5...6
        case .sharpen: return 7...7
        case .taperTest: return 8...8
        }
    }
    
    var color: String {
        switch self {
        case .foundation: return "34D399"      // Emerald
        case .baseLightStimulus: return "3B82F6"  // Blue
        case .build: return "F59E0B"          // Amber
        case .sharpen: return "EC4899"        // Pink
        case .taperTest: return "8B5CF6"      // Purple
        }
    }
    
    var icon: String {
        switch self {
        case .foundation: return "leaf.fill"
        case .baseLightStimulus: return "flame"
        case .build: return "chart.line.uptrend.xyaxis"
        case .sharpen: return "bolt.fill"
        case .taperTest: return "flag.checkered"
        }
    }
    
    var description: String {
        switch self {
        case .foundation:
            return "Building your aerobic base with HR control. All runs easy."
        case .baseLightStimulus:
            return "Introducing 1 short quality session per week. High % easy running."
        case .build:
            return "1-2 quality sessions per week. Goal pace in controlled doses."
        case .sharpen:
            return "Shorter, faster work. Volume slightly reduced. Confidence building."
        case .taperTest:
            return "Reduced volume. Goal attempt or benchmark run."
        }
    }
    
    var qualitySessions: Int {
        switch self {
        case .foundation: return 0
        case .baseLightStimulus: return 1
        case .build: return 2
        case .sharpen: return 1
        case .taperTest: return 1
        }
    }
    
    static func fromWeek(_ week: Int) -> CoachingPhase {
        for phase in CoachingPhase.allCases {
            if phase.weekRange.contains(week) {
                return phase
            }
        }
        return .foundation
    }
}

/// Confidence level based on data sufficiency
enum ConfidenceLevel: String {
    case low = "Low"
    case medium = "Medium"
    case high = "High"
    
    var color: String {
        switch self {
        case .low: return "F59E0B"
        case .medium: return "3B82F6"
        case .high: return "10B981"
        }
    }
    
    var icon: String {
        switch self {
        case .low: return "chart.bar.fill"
        case .medium: return "chart.bar.fill"
        case .high: return "checkmark.seal.fill"
        }
    }
    
    var explanation: String {
        switch self {
        case .low: return "Need more runs to personalize coaching"
        case .medium: return "Building understanding of your patterns"
        case .high: return "Well-calibrated to your physiology"
        }
    }
}

/// Individual progression gate
struct ProgressionGate: Identifiable {
    let id = UUID()
    let name: String
    let description: String
    let isPassed: Bool
    let progressValue: Double  // 0-1
    let metric: String?
    let icon: String
    
    var color: String {
        if isPassed { return "10B981" }
        if progressValue > 0.5 { return "F59E0B" }
        return "6B7280"
    }
}

/// Weekly readiness assessment
struct WeeklyReadinessAssessment {
    let status: WeeklyReadinessStatus
    let hrEfficiencyTrend: TrendDirection
    let driftTrend: TrendDirection
    let recoveryQuality: RecoveryQuality
    let volumeCompliance: Double  // 0-1
    let explanation: String
    let actionItems: [String]
}

enum WeeklyReadinessStatus: String {
    case excellent = "Excellent"
    case good = "Good"
    case moderate = "Moderate"
    case needsAttention = "Needs Attention"
    case recoveryFocus = "Recovery Focus"
    
    var color: String {
        switch self {
        case .excellent: return "10B981"
        case .good: return "34D399"
        case .moderate: return "F59E0B"
        case .needsAttention: return "F97316"
        case .recoveryFocus: return "8B5CF6"
        }
    }
    
    var icon: String {
        switch self {
        case .excellent: return "star.fill"
        case .good: return "checkmark.circle.fill"
        case .moderate: return "minus.circle.fill"
        case .needsAttention: return "exclamationmark.triangle.fill"
        case .recoveryFocus: return "bed.double.fill"
        }
    }
}

enum TrendDirection: String {
    case improving = "Improving"
    case stable = "Stable"
    case declining = "Declining"
    case unknown = "Unknown"
    
    var icon: String {
        switch self {
        case .improving: return "arrow.up.right"
        case .stable: return "arrow.forward"
        case .declining: return "arrow.down.right"
        case .unknown: return "questionmark"
        }
    }
    
    var color: String {
        switch self {
        case .improving: return "10B981"
        case .stable: return "3B82F6"
        case .declining: return "F59E0B"
        case .unknown: return "6B7280"
        }
    }
}

enum RecoveryQuality: String {
    case excellent = "Excellent"
    case good = "Good"
    case fair = "Fair"
    case poor = "Poor"
    
    var color: String {
        switch self {
        case .excellent: return "10B981"
        case .good: return "34D399"
        case .fair: return "F59E0B"
        case .poor: return "EF4444"
        }
    }
}

/// Physiological insight for the week
struct PhysiologicalInsight: Identifiable {
    let id = UUID()
    let title: String
    let value: String
    let trend: TrendDirection
    let explanation: String
    let icon: String
}

/// Weekly volume target
struct WeeklyVolumeTarget {
    let targetDistance: Double      // km
    let completedDistance: Double   // km
    let targetDuration: Int         // minutes
    let completedDuration: Int      // minutes
    let easyPercentage: Double      // Target % of easy running (should be 80%+)
    let actualEasyPercentage: Double
    
    var distanceProgress: Double {
        guard targetDistance > 0 else { return 0 }
        return min(1.0, completedDistance / targetDistance)
    }
    
    var durationProgress: Double {
        guard targetDuration > 0 else { return 0 }
        return min(1.0, Double(completedDuration) / Double(targetDuration))
    }
    
    var isEasyEnough: Bool {
        actualEasyPercentage >= 75  // Allow some flexibility
    }
}

// Note: RunningFitnessLevel is defined in AdvancedRunningService.swift
