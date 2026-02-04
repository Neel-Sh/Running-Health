//
//  DashboardViewModel.swift
//  HealthAI
//
//  Architecture fix: Caches expensive calculations and moves heavy work off main thread
//  to prevent Thread 1 crashes and improve performance.
//

import SwiftUI
import CoreData
import Combine

/// ViewModel for SmartDashboardView that caches expensive calculations
/// and performs heavy computations on background threads.
@MainActor
final class DashboardViewModel: ObservableObject {
    
    // MARK: - Published Properties (Cached Values)
    
    // Health Scores - updated only when data changes
    @Published private(set) var overallHealthScore: Int = 0
    @Published private(set) var activityScore: Int = 0
    @Published private(set) var sleepScore: Int = 0
    @Published private(set) var heartScore: Int = 0
    @Published private(set) var recoveryScore: Int = 0
    
    // Wellness Metrics - expensive calculations now cached
    @Published private(set) var dailyBatteryLevel: Int = 50
    @Published private(set) var stressLevel: Int = 25
    
    // Weekly Data - cached to avoid repeated filtering
    @Published private(set) var last7DaysMetrics: [HealthMetrics] = []
    @Published private(set) var averageWeeklySteps: Int = 0
    @Published private(set) var averageWeeklySleep: Double = 0
    @Published private(set) var averageWeeklyHR: Int = 0
    
    // History arrays for sparklines - cached
    @Published private(set) var heartRateHistory: [Double] = []
    @Published private(set) var hrvHistory: [Double] = []
    @Published private(set) var sleepHistory: [Double] = []
    @Published private(set) var stepsHistory: [Double] = []
    @Published private(set) var recoveryHistory: [Double] = []
    @Published private(set) var bloodOxygenHistory: [Double] = []
    @Published private(set) var respiratoryHistory: [Double] = []
    @Published private(set) var vo2History: [Double] = []
    @Published private(set) var totalCaloriesHistory: [Double] = []
    
    // Trends - cached
    @Published private(set) var heartRateTrend: Double = 0
    @Published private(set) var hrvTrend: Double = 0
    @Published private(set) var stepsTrend: (direction: String, percent: Int) = ("", 0)
    @Published private(set) var sleepTrend: (direction: String, percent: Int) = ("", 0)
    @Published private(set) var hrTrend: (direction: String, percent: Int) = ("", 0)
    
    // Heart Rate Day History (for sparklines)
    @Published private(set) var heartRateDayHistory: [Double] = []
    @Published private(set) var latestHeartRateReading: Int? = nil
    
    // Hourly timeline data - cached
    @Published private(set) var hourlyBatteryTimeline: [(hour: Int, level: Int, label: String)] = []
    @Published private(set) var hourlyStressTimeline: [(hour: Int, level: Int, label: String)] = []

    // Sleep Analytics - Whoop-style metrics
    @Published private(set) var sleepDebtTotal: Double = 0
    @Published private(set) var sleepConsistencyScore: Double = 0
    @Published private(set) var personalizedSleepNeed: Double = 8.0
    @Published private(set) var sleepPerformanceScore: Int = 0
    @Published private(set) var sleepInsights: [SleepInsight] = []

    // Loading states
    @Published private(set) var isCalculating: Bool = false
    @Published private(set) var hasLoadedInitialData: Bool = false
    
    // MARK: - Dependencies
    
    private var viewContext: NSManagedObjectContext?
    private var cancellables = Set<AnyCancellable>()
    private var updateTask: Task<Void, Never>?
    
    // MARK: - Initialization
    
    init() {
        // Will be configured later with context
    }
    
    func configure(with context: NSManagedObjectContext) {
        self.viewContext = context
        // NOTE: Removed automatic Core Data observer - it was causing infinite refresh loops
        // and Thread 1 crashes. Updates now happen only via explicit refresh() calls.
    }
    
    // MARK: - Public Methods
    
    /// Recalculate all cached values from fresh data
    func refresh(
        todaysMetrics: HealthMetrics?,
        allMetrics: [HealthMetrics],
        heartRateReadings: [HeartRateReading],
        stepGoal: Int,
        calorieGoal: Double
    ) {
        // Cancel any pending update
        updateTask?.cancel()
        
        // Perform calculations on background thread
        updateTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }
            
            // Check for cancellation
            guard !Task.isCancelled else { return }
            
            // Perform all heavy calculations
            let results = await self.calculateAll(
                todaysMetrics: todaysMetrics,
                allMetrics: allMetrics,
                heartRateReadings: heartRateReadings,
                stepGoal: stepGoal,
                calorieGoal: calorieGoal
            )
            
            // Check for cancellation before updating UI
            guard !Task.isCancelled else { return }
            
            // Update UI on main thread
            await MainActor.run {
                self.applyResults(results)
                self.hasLoadedInitialData = true
            }
        }
    }
    
    /// Async version that waits for calculations to complete
    func refreshAndWait(
        todaysMetrics: HealthMetrics?,
        allMetrics: [HealthMetrics],
        heartRateReadings: [HeartRateReading],
        stepGoal: Int,
        calorieGoal: Double
    ) async {
        // Cancel any pending update
        updateTask?.cancel()
        
        // Perform all heavy calculations
        let results = await calculateAll(
            todaysMetrics: todaysMetrics,
            allMetrics: allMetrics,
            heartRateReadings: heartRateReadings,
            stepGoal: stepGoal,
            calorieGoal: calorieGoal
        )
        
        // Update UI on main thread
        applyResults(results)
        hasLoadedInitialData = true
    }
    
    /// Light refresh for frequently changing data (e.g., heart rate)
    func refreshLightMetrics(
        heartRateReadings: [HeartRateReading],
        todaysMetrics: HealthMetrics?
    ) {
        // Update heart rate data immediately (cheap operation)
        let sortedReadings = heartRateReadings
            .filter { Calendar.current.isDateInToday($0.timestamp) }
            .sorted { $0.timestamp < $1.timestamp }
        
        self.heartRateDayHistory = sortedReadings.map { Double($0.heartRate) }
        self.latestHeartRateReading = sortedReadings.last.map { Int($0.heartRate) }
    }
    
    // MARK: - Private Calculation Methods
    
    private struct CalculationResults {
        var overallHealthScore: Int = 0
        var activityScore: Int = 0
        var sleepScore: Int = 0
        var heartScore: Int = 0
        var recoveryScore: Int = 0
        var dailyBatteryLevel: Int = 50
        var stressLevel: Int = 25
        var last7DaysMetrics: [HealthMetrics] = []
        var averageWeeklySteps: Int = 0
        var averageWeeklySleep: Double = 0
        var averageWeeklyHR: Int = 0
        var heartRateHistory: [Double] = []
        var hrvHistory: [Double] = []
        var sleepHistory: [Double] = []
        var stepsHistory: [Double] = []
        var recoveryHistory: [Double] = []
        var bloodOxygenHistory: [Double] = []
        var respiratoryHistory: [Double] = []
        var vo2History: [Double] = []
        var totalCaloriesHistory: [Double] = []
        var heartRateTrend: Double = 0
        var hrvTrend: Double = 0
        var stepsTrend: (direction: String, percent: Int) = ("", 0)
        var sleepTrend: (direction: String, percent: Int) = ("", 0)
        var hrTrend: (direction: String, percent: Int) = ("", 0)
        var heartRateDayHistory: [Double] = []
        var latestHeartRateReading: Int? = nil
        var hourlyBatteryTimeline: [(hour: Int, level: Int, label: String)] = []
        var hourlyStressTimeline: [(hour: Int, level: Int, label: String)] = []

        // Sleep Analytics
        var sleepDebtTotal: Double = 0
        var sleepConsistencyScore: Double = 0
        var personalizedSleepNeed: Double = 8.0
        var sleepPerformanceScore: Int = 0
        var sleepInsights: [SleepInsight] = []
    }
    
    private func calculateAll(
        todaysMetrics: HealthMetrics?,
        allMetrics: [HealthMetrics],
        heartRateReadings: [HeartRateReading],
        stepGoal: Int,
        calorieGoal: Double
    ) async -> CalculationResults {
        var results = CalculationResults()
        let now = Date()
        let calendar = Calendar.current
        
        // 1. Calculate individual scores
        results.activityScore = calculateActivityScore(metrics: todaysMetrics, stepGoal: stepGoal)
        results.sleepScore = calculateSleepScore(metrics: todaysMetrics)
        results.heartScore = calculateHeartScore(metrics: todaysMetrics)
        results.recoveryScore = calculateRecoveryScore(metrics: todaysMetrics)
        
        // 2. Calculate overall score
        let weights = [0.25, 0.30, 0.25, 0.20]
        let scores = [Double(results.activityScore), Double(results.sleepScore), Double(results.heartScore), Double(results.recoveryScore)]
        results.overallHealthScore = Int(zip(weights, scores).map { $0 * $1 }.reduce(0, +))
        
        // 3. Calculate stress level (expensive - uses WellnessScoring)
        results.stressLevel = WellnessScoring.stressScore(
            current: todaysMetrics,
            allMetrics: allMetrics,
            heartRateReadings: heartRateReadings,
            now: now
        )
        
        // 4. Calculate battery level (expensive - uses WellnessScoring)
        results.dailyBatteryLevel = WellnessScoring.batteryScore(
            current: todaysMetrics,
            allMetrics: allMetrics,
            now: now,
            stressScore: results.stressLevel
        )
        
        // 5. Get last 7 days metrics (expensive filtering)
        let today = calendar.startOfDay(for: now)
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: today) {
            results.last7DaysMetrics = allMetrics.filter {
                let date = calendar.startOfDay(for: $0.date)
                return date >= weekAgo && date <= today
            }
        }
        
        // 6. Calculate weekly averages
        let last7 = results.last7DaysMetrics
        if !last7.isEmpty {
            results.averageWeeklySteps = last7.reduce(0) { $0 + Int($1.stepCount) } / last7.count
            results.averageWeeklySleep = last7.reduce(0.0) { $0 + $1.sleepHours } / Double(last7.count)
            let hrMetrics = last7.filter { $0.restingHeartRate > 0 }
            results.averageWeeklyHR = hrMetrics.isEmpty ? 0 : hrMetrics.reduce(0) { $0 + Int($1.restingHeartRate) } / hrMetrics.count
        }
        
        // 7. Calculate history arrays (for sparklines)
        results.heartRateHistory = getHistory(from: allMetrics, keyPath: \.restingHeartRate, days: 7)
        results.hrvHistory = getHistory(from: allMetrics, keyPath: \.hrv, days: 7)
        results.sleepHistory = getHistory(from: allMetrics, keyPath: \.sleepHours, days: 7)
        results.stepsHistory = getHistory(from: allMetrics, keyPath: \.stepCount, days: 7)
        results.recoveryHistory = getHistory(from: allMetrics, keyPath: \.recoveryScore, days: 7)
        results.bloodOxygenHistory = getHistory(from: allMetrics, keyPath: \.bloodOxygen, days: 7)
        results.respiratoryHistory = getHistory(from: allMetrics, keyPath: \.respiratoryRate, days: 7)
        results.vo2History = getHistory(from: allMetrics, keyPath: \.vo2Max, days: 30)
        results.totalCaloriesHistory = getHistory(from: allMetrics, keyPath: \.totalCalories, days: 7)
        
        // 8. Calculate trends
        results.heartRateTrend = calculateTrend(results.heartRateHistory)
        results.hrvTrend = calculateTrend(results.hrvHistory)
        results.stepsTrend = calculateDirectionalTrend(last7, keyPath: \.stepCount)
        results.sleepTrend = calculateDirectionalTrend(last7, keyPath: \.sleepHours)
        results.hrTrend = calculateDirectionalTrend(last7, keyPath: \.restingHeartRate, invertDirection: true)
        
        // 9. Heart rate day history
        let sortedReadings = heartRateReadings
            .filter { calendar.isDateInToday($0.timestamp) }
            .sorted { $0.timestamp < $1.timestamp }
        results.heartRateDayHistory = sortedReadings.map { Double($0.heartRate) }
        results.latestHeartRateReading = sortedReadings.last.map { Int($0.heartRate) }
        
        // 10. Hourly timelines (expensive)
        results.hourlyBatteryTimeline = WellnessScoring.hourlyBatteryTimeline(
            now: now,
            current: todaysMetrics,
            allMetrics: allMetrics,
            overallStress: results.stressLevel
        )
        
        results.hourlyStressTimeline = WellnessScoring.hourlyStressTimeline(
            now: now,
            current: todaysMetrics,
            allMetrics: allMetrics,
            heartRateReadings: heartRateReadings,
            overallStress: results.stressLevel
        )

        // 11. Sleep Analytics (Whoop-style)
        let sleepEngine = SleepCoachingEngine.shared
        let metricsWithSleep = allMetrics.filter { $0.sleepHours > 0 }

        results.sleepDebtTotal = sleepEngine.calculateSleepDebt(from: metricsWithSleep)
        results.sleepConsistencyScore = sleepEngine.calculateConsistencyScore(from: metricsWithSleep)

        // Calculate activity strain for personalized sleep need
        let activityStrain = sleepEngine.calculateActivityStrain(
            activeCalories: todaysMetrics?.activeCalories ?? 0,
            activeMinutes: Int(todaysMetrics?.activeMinutes ?? 0),
            workoutCount: Int(todaysMetrics?.workoutCount ?? 0)
        )
        results.personalizedSleepNeed = sleepEngine.calculatePersonalizedSleepNeed(
            baselineNeed: 8.0,
            activityStrain: activityStrain
        )

        // Sleep performance score
        if let today = todaysMetrics, today.sleepHours > 0 {
            results.sleepPerformanceScore = sleepEngine.calculateSleepPerformanceScore(
                sleepHours: today.sleepHours,
                sleepNeed: results.personalizedSleepNeed,
                deepSleepPercent: today.deepSleepPercent,
                remSleepPercent: today.remSleepPercent,
                sleepEfficiency: today.sleepEfficiency,
                consistencyScore: results.sleepConsistencyScore
            )
        }

        // Generate insights
        results.sleepInsights = sleepEngine.generateInsights(
            todayMetrics: todaysMetrics,
            weekHistory: Array(metricsWithSleep.prefix(7)),
            sleepDebt: results.sleepDebtTotal,
            consistencyScore: results.sleepConsistencyScore
        )

        return results
    }
    
    private func applyResults(_ results: CalculationResults) {
        self.overallHealthScore = results.overallHealthScore
        self.activityScore = results.activityScore
        self.sleepScore = results.sleepScore
        self.heartScore = results.heartScore
        self.recoveryScore = results.recoveryScore
        self.dailyBatteryLevel = results.dailyBatteryLevel
        self.stressLevel = results.stressLevel
        self.last7DaysMetrics = results.last7DaysMetrics
        self.averageWeeklySteps = results.averageWeeklySteps
        self.averageWeeklySleep = results.averageWeeklySleep
        self.averageWeeklyHR = results.averageWeeklyHR
        self.heartRateHistory = results.heartRateHistory
        self.hrvHistory = results.hrvHistory
        self.sleepHistory = results.sleepHistory
        self.stepsHistory = results.stepsHistory
        self.recoveryHistory = results.recoveryHistory
        self.bloodOxygenHistory = results.bloodOxygenHistory
        self.respiratoryHistory = results.respiratoryHistory
        self.vo2History = results.vo2History
        self.totalCaloriesHistory = results.totalCaloriesHistory
        self.heartRateTrend = results.heartRateTrend
        self.hrvTrend = results.hrvTrend
        self.stepsTrend = results.stepsTrend
        self.sleepTrend = results.sleepTrend
        self.hrTrend = results.hrTrend
        self.heartRateDayHistory = results.heartRateDayHistory
        self.latestHeartRateReading = results.latestHeartRateReading
        self.hourlyBatteryTimeline = results.hourlyBatteryTimeline
        self.hourlyStressTimeline = results.hourlyStressTimeline

        // Sleep Analytics
        self.sleepDebtTotal = results.sleepDebtTotal
        self.sleepConsistencyScore = results.sleepConsistencyScore
        self.personalizedSleepNeed = results.personalizedSleepNeed
        self.sleepPerformanceScore = results.sleepPerformanceScore
        self.sleepInsights = results.sleepInsights

        // Sync calculated scores to CoupleHealthKitService so Partner tab shows correct values
        CoupleHealthKitService.shared.setMyCalculatedScores(
            overallHealthScore: results.overallHealthScore,
            bodyBattery: results.dailyBatteryLevel,
            stress: results.stressLevel,
            activityScore: results.activityScore,
            sleepScore: results.sleepScore,
            heartScore: results.heartScore
        )
    }
    
    // MARK: - Score Calculations
    
    private func calculateActivityScore(metrics: HealthMetrics?, stepGoal: Int) -> Int {
        let steps = Int(metrics?.stepCount ?? 0)
        let activeMin = Int(metrics?.activeMinutes ?? 0)
        let stepScore = min(Double(steps) / Double(stepGoal) * 50, 50)
        let activeScore = min(Double(activeMin) / 30.0 * 50, 50)
        return Int(stepScore + activeScore)
    }
    
    private func calculateSleepScore(metrics: HealthMetrics?) -> Int {
        // Comprehensive sleep score based on sleep science research
        // Factors: Duration, Sleep Stages, Efficiency, Onset Latency, Circadian Alignment, Physiological Markers
        guard let m = metrics, m.sleepHours > 0 else { return 0 }
        
        var score = 0.0
        let totalSleep = m.sleepHours
        let deepSleep = m.deepSleepHours
        let remSleep = m.remSleepHours
        let lightSleep = max(0, totalSleep - deepSleep - remSleep)
        
        // ═══════════════════════════════════════════════════════════════════
        // 1. DURATION SCORE (24 points max) - Optimal: 7-9 hours for adults
        // ═══════════════════════════════════════════════════════════════════
        let durationScore: Double
        switch totalSleep {
        case 7.0...9.0:
            durationScore = 24.0  // Optimal range
        case 6.5..<7.0, 9.0..<9.5:
            durationScore = 21.0  // Slightly outside optimal
        case 6.0..<6.5, 9.5..<10.0:
            durationScore = 17.0  // Acceptable
        case 5.5..<6.0, 10.0..<10.5:
            durationScore = 13.0  // Below ideal
        case 5.0..<5.5, 10.5..<11.0:
            durationScore = 9.0   // Poor
        case 4.0..<5.0:
            durationScore = 5.0   // Very poor
        default:
            durationScore = 2.0   // Critical (< 4 or > 11 hours)
        }
        score += durationScore
        
        // ═══════════════════════════════════════════════════════════════════
        // 2. DEEP SLEEP SCORE (21 points max) - Optimal: 15-23% of total sleep
        // Critical for physical recovery, immune function, HGH release
        // ═══════════════════════════════════════════════════════════════════
        let deepPercent = (deepSleep / totalSleep) * 100
        let deepScore: Double
        switch deepPercent {
        case 15.0...23.0:
            deepScore = 21.0  // Optimal range
        case 13.0..<15.0, 23.0..<26.0:
            deepScore = 18.0  // Good
        case 10.0..<13.0, 26.0..<30.0:
            deepScore = 14.0  // Acceptable
        case 7.0..<10.0, 30.0..<35.0:
            deepScore = 9.0   // Below ideal
        case 5.0..<7.0:
            deepScore = 5.0   // Poor
        case 0.0..<5.0:
            deepScore = 2.0   // Very poor (almost no deep sleep)
        default:
            deepScore = 6.0   // Too much deep (unusual)
        }
        score += deepScore
        
        // ═══════════════════════════════════════════════════════════════════
        // 3. REM SLEEP SCORE (19 points max) - Optimal: 20-25% of total sleep
        // Critical for cognitive function, emotional regulation, memory
        // ═══════════════════════════════════════════════════════════════════
        let remPercent = (remSleep / totalSleep) * 100
        let remScore: Double
        switch remPercent {
        case 20.0...25.0:
            remScore = 19.0  // Optimal range
        case 17.0..<20.0, 25.0..<28.0:
            remScore = 16.0  // Good
        case 14.0..<17.0, 28.0..<32.0:
            remScore = 12.0  // Acceptable
        case 10.0..<14.0, 32.0..<36.0:
            remScore = 8.0   // Below ideal
        case 5.0..<10.0:
            remScore = 4.0   // Poor
        case 0.0..<5.0:
            remScore = 1.0   // Very poor (almost no REM)
        default:
            remScore = 5.0   // Too much REM (unusual)
        }
        score += remScore
        
        // ═══════════════════════════════════════════════════════════════════
        // 4. LIGHT/CORE SLEEP BALANCE (10 points max) - Optimal: 45-55%
        // Helps with memory consolidation and brain restoration
        // ═══════════════════════════════════════════════════════════════════
        let lightPercent = (lightSleep / totalSleep) * 100
        let lightScore: Double
        switch lightPercent {
        case 45.0...55.0:
            lightScore = 10.0  // Optimal range
        case 40.0..<45.0, 55.0..<60.0:
            lightScore = 8.0   // Good
        case 35.0..<40.0, 60.0..<65.0:
            lightScore = 6.0   // Acceptable
        case 30.0..<35.0, 65.0..<70.0:
            lightScore = 4.0   // Below ideal
        case 25.0..<30.0:
            lightScore = 2.0   // Poor
        default:
            lightScore = lightPercent > 70.0 ? 3.0 : 1.0
        }
        score += lightScore
        
        // ═══════════════════════════════════════════════════════════════════
        // 5. SLEEP EFFICIENCY (9 points max) - Time asleep vs time in bed
        // Optimal: < 10% of sleep session spent awake
        // ═══════════════════════════════════════════════════════════════════
        let sessionDuration = m.sleepSessionDuration
        let awakeTime = m.awakeTime
        let efficiencyScore: Double
        if sessionDuration > 0 && awakeTime >= 0 {
            let awakePercent = (awakeTime / sessionDuration) * 100
            switch awakePercent {
            case 0.0...5.0:
                efficiencyScore = 9.0   // Excellent
            case 5.0..<10.0:
                efficiencyScore = 7.0   // Good
            case 10.0..<15.0:
                efficiencyScore = 5.5   // Acceptable
            case 15.0..<20.0:
                efficiencyScore = 3.5   // Below ideal
            case 20.0..<30.0:
                efficiencyScore = 2.0   // Poor
            default:
                efficiencyScore = 0.5   // Very fragmented
            }
        } else {
            efficiencyScore = 5.5  // No data, neutral score
        }
        score += efficiencyScore
        
        // ═══════════════════════════════════════════════════════════════════
        // 6. SLEEP ONSET LATENCY (7 points max) - Time to fall asleep
        // Optimal: 10-20 minutes (too fast may indicate sleep debt)
        // ═══════════════════════════════════════════════════════════════════
        let latency = m.sleepOnsetLatency  // in minutes
        let latencyScore: Double
        if latency > 0 {
            switch latency {
            case 10.0...20.0:
                latencyScore = 7.0   // Optimal - healthy sleep onset
            case 5.0..<10.0:
                latencyScore = 5.5   // Slightly fast (mild sleep pressure)
            case 20.0..<30.0:
                latencyScore = 5.0   // Slightly slow
            case 2.0..<5.0:
                latencyScore = 4.0   // Too fast (possible sleep deprivation)
            case 30.0..<45.0:
                latencyScore = 3.5   // Difficulty falling asleep
            case 0.0..<2.0:
                latencyScore = 2.5   // Instant sleep (severe sleep debt)
            case 45.0..<60.0:
                latencyScore = 2.0   // Significant difficulty
            default:
                latencyScore = 1.0   // Insomnia symptoms (>60 min)
            }
        } else {
            latencyScore = 4.5  // No data, neutral score
        }
        score += latencyScore
        
        // ═══════════════════════════════════════════════════════════════════
        // 7. CIRCADIAN ALIGNMENT (7 points max) - Bedtime timing
        // Optimal: 9 PM - 11 PM for most adults (aligned with melatonin)
        // ═══════════════════════════════════════════════════════════════════
        let bedtimeHour = Int(m.bedtimeHour)
        let bedtimeMinute = Int(m.bedtimeMinute)
        let circadianScore: Double
        if bedtimeHour > 0 || bedtimeMinute > 0 {
            // Convert to decimal hour for easier comparison
            let bedtimeDecimal = Double(bedtimeHour) + Double(bedtimeMinute) / 60.0
            // Adjust for after-midnight bedtimes (e.g., 1 AM = 25.0)
            let adjustedBedtime = bedtimeHour < 6 ? bedtimeDecimal + 24.0 : bedtimeDecimal
            
            switch adjustedBedtime {
            case 21.0...23.0:       // 9 PM - 11 PM
                circadianScore = 7.0
            case 22.0...23.5:       // 10 PM - 11:30 PM
                circadianScore = 7.0
            case 20.5..<21.0, 23.0..<23.5:  // 8:30-9 PM or 11-11:30 PM
                circadianScore = 6.0
            case 20.0..<20.5, 23.5..<24.0:  // 8-8:30 PM or 11:30 PM-12 AM
                circadianScore = 5.0
            case 19.0..<20.0, 24.0..<25.0:  // 7-8 PM or 12-1 AM
                circadianScore = 4.0
            case 25.0..<26.0:       // 1-2 AM
                circadianScore = 2.5
            case 26.0..<27.0:       // 2-3 AM
                circadianScore = 1.5
            default:
                circadianScore = 1.0  // Very early or very late
            }
        } else {
            circadianScore = 4.5  // No data, neutral score
        }
        score += circadianScore
        
        // ═══════════════════════════════════════════════════════════════════
        // 8. RESPIRATORY RATE (4 points max) - Breathing quality during sleep
        // Optimal: 12-16 breaths/min during sleep
        // ═══════════════════════════════════════════════════════════════════
        let respRate = m.respiratoryRate
        let respScore: Double
        if respRate > 0 {
            switch respRate {
            case 12.0...16.0:
                respScore = 4.0   // Optimal
            case 10.0..<12.0, 16.0..<18.0:
                respScore = 3.0   // Good
            case 8.0..<10.0, 18.0..<20.0:
                respScore = 2.0   // Slightly off
            case 20.0..<22.0:
                respScore = 1.0   // Elevated (stress/illness)
            default:
                respScore = 0.5   // Abnormal
            }
        } else {
            respScore = 2.5  // No data, neutral score
        }
        score += respScore
        
        // ═══════════════════════════════════════════════════════════════════
        // TOTAL: 24 + 21 + 19 + 10 + 9 + 7 + 7 + 4 = 101 (with rounding buffer)
        // ═══════════════════════════════════════════════════════════════════
        
        return Int(max(0, min(100, score)))
    }
    
    private func calculateHeartScore(metrics: HealthMetrics?) -> Int {
        let hr = Int(metrics?.restingHeartRate ?? 0)
        let hrv = Int(metrics?.hrv ?? 0)
        guard hr > 0 || hrv > 0 else { return 50 }
        
        var score = 50.0
        if hr > 0 {
            if hr <= 60 { score += 25 }
            else if hr <= 70 { score += 20 }
            else if hr <= 80 { score += 10 }
        }
        if hrv > 0 {
            if hrv >= 50 { score += 25 }
            else if hrv >= 30 { score += 15 }
            else { score += 5 }
        }
        return min(Int(score), 100)
    }
    
    private func calculateRecoveryScore(metrics: HealthMetrics?) -> Int {
        let recovery = metrics?.recoveryScore ?? 0
        if recovery > 0 { return Int(recovery) }
        let hrvPart = min(Double(metrics?.hrv ?? 0) / 50.0 * 50, 50)
        let sleepPart = min((metrics?.sleepHours ?? 0) / 8.0 * 50, 50)
        return Int(hrvPart + sleepPart)
    }
    
    // MARK: - History & Trend Helpers
    
    private func getHistory<T: BinaryInteger>(from metrics: [HealthMetrics], keyPath: KeyPath<HealthMetrics, T>, days: Int) -> [Double] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        
        var result: [Double] = []
        for dayOffset in (0..<days).reversed() {
            guard let targetDate = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
            if let metric = metrics.first(where: { calendar.isDate($0.date, inSameDayAs: targetDate) }) {
                let value = Double(metric[keyPath: keyPath])
                if value > 0 { result.append(value) }
            }
        }
        return result
    }
    
    private func getHistory(from metrics: [HealthMetrics], keyPath: KeyPath<HealthMetrics, Double>, days: Int) -> [Double] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        
        var result: [Double] = []
        for dayOffset in (0..<days).reversed() {
            guard let targetDate = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
            if let metric = metrics.first(where: { calendar.isDate($0.date, inSameDayAs: targetDate) }) {
                let value = metric[keyPath: keyPath]
                if value > 0 { result.append(value) }
            }
        }
        return result
    }
    
    private func calculateTrend(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let recent = values.suffix(3).reduce(0, +) / Double(min(3, values.count))
        let older = values.prefix(3).reduce(0, +) / Double(min(3, values.count))
        guard older > 0 else { return 0 }
        return ((recent - older) / older) * 100
    }
    
    private func calculateDirectionalTrend<T: BinaryInteger>(_ metrics: [HealthMetrics], keyPath: KeyPath<HealthMetrics, T>, invertDirection: Bool = false) -> (direction: String, percent: Int) {
        guard metrics.count >= 2 else { return ("", 0) }
        let recent = metrics.prefix(3).map { Double($0[keyPath: keyPath]) }.reduce(0, +) / Double(min(3, metrics.count))
        let older = metrics.suffix(3).map { Double($0[keyPath: keyPath]) }.reduce(0, +) / Double(min(3, metrics.count))
        guard older > 0 else { return ("up", 0) }
        let change = Int(((recent - older) / older) * 100)
        let direction = invertDirection ? (change <= 0 ? "up" : "down") : (change >= 0 ? "up" : "down")
        return (direction, abs(change))
    }
    
    private func calculateDirectionalTrend(_ metrics: [HealthMetrics], keyPath: KeyPath<HealthMetrics, Double>, invertDirection: Bool = false) -> (direction: String, percent: Int) {
        guard metrics.count >= 2 else { return ("", 0) }
        let recent = metrics.prefix(3).map { $0[keyPath: keyPath] }.reduce(0, +) / Double(min(3, metrics.count))
        let older = metrics.suffix(3).map { $0[keyPath: keyPath] }.reduce(0, +) / Double(min(3, metrics.count))
        guard older > 0 else { return ("up", 0) }
        let change = Int(((recent - older) / older) * 100)
        let direction = invertDirection ? (change <= 0 ? "up" : "down") : (change >= 0 ? "up" : "down")
        return (direction, abs(change))
    }
    
    // MARK: - Cleanup
    
    func cleanup() {
        updateTask?.cancel()
        updateTask = nil
        cancellables.removeAll()
    }
    
    deinit {
        updateTask?.cancel()
    }
}

// MARK: - WellnessScoring (Shared utility - moved from view)
// Note: WellnessScoring is already defined in SmartDashboardView.swift as fileprivate
// We'll make it internal so the ViewModel can access it

/// Shared wellness scoring algorithms for battery and stress calculations
enum WellnessScoring {
    struct Baseline {
        var restingHR: Double?
        var hrv: Double?
        var sleepHours: Double?
    }
    
    static func clamp<T: Comparable>(_ value: T, _ minValue: T, _ maxValue: T) -> T {
        min(maxValue, max(minValue, value))
    }
    
    static func median(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let mid = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[mid - 1] + sorted[mid]) / 2
        } else {
            return sorted[mid]
        }
    }
    
    static func baseline(from allMetrics: [HealthMetrics], now: Date) -> Baseline {
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -21, to: startOfToday) ?? startOfToday
        
        let history = allMetrics.filter { $0.date >= start && $0.date < startOfToday }
        
        let rhrVals = history.map { Double($0.restingHeartRate) }.filter { $0 > 0 }
        let hrvVals = history.map { $0.hrv }.filter { $0 > 0 }
        let sleepVals = history.map { $0.sleepHours }.filter { $0 > 0 }
        
        return Baseline(
            restingHR: median(rhrVals) ?? (rhrVals.isEmpty ? nil : (rhrVals.reduce(0, +) / Double(rhrVals.count))),
            hrv: median(hrvVals) ?? (hrvVals.isEmpty ? nil : (hrvVals.reduce(0, +) / Double(hrvVals.count))),
            sleepHours: median(sleepVals) ?? (sleepVals.isEmpty ? nil : (sleepVals.reduce(0, +) / Double(sleepVals.count)))
        )
    }
    
    static func stressScore(
        current: HealthMetrics?,
        allMetrics: [HealthMetrics],
        heartRateReadings: [HeartRateReading],
        now: Date
    ) -> Int {
        let base = baseline(from: allMetrics, now: now)
        
        let hrv = current?.hrv ?? 0
        let rhr = Double(current?.restingHeartRate ?? 0)
        let sleepHours = current?.sleepHours ?? 0
        let sleepQuality = Int(current?.sleepQuality ?? 0)
        
        var stress = 25.0
        
        let typicalSleep = base.sleepHours ?? 7.5
        let effectiveSleep = sleepHours > 0 ? sleepHours : typicalSleep
        let sleepDebt = clamp(typicalSleep - effectiveSleep, 0.0, 4.0)
        stress += sleepDebt * 4.5
        
        if sleepQuality > 0 {
            let qualityNorm = clamp((Double(sleepQuality) - 6.0) / 4.0, -1.0, 1.0)
            stress += (-qualityNorm) * 6.0
        }
        
        if hrv > 0 {
            if let baselineHRV = base.hrv, baselineHRV > 0 {
                let ratio = hrv / baselineHRV
                if ratio < 0.65 { stress += 30 }
                else if ratio < 0.80 { stress += 18 }
                else if ratio < 0.95 { stress += 8 }
                else if ratio > 1.15 { stress -= 8 }
            } else {
                if hrv < 25 { stress += 22 }
                else if hrv < 40 { stress += 14 }
                else if hrv < 55 { stress += 6 }
                else if hrv > 70 { stress -= 6 }
            }
        }
        
        if rhr > 0 {
            if let baselineRHR = base.restingHR, baselineRHR > 0 {
                let delta = rhr - baselineRHR
                if delta > 12 { stress += 15 }
                else if delta > 6 { stress += 9 }
                else if delta < -12 { stress -= 9 }
                else if delta < -6 { stress -= 6 }
            } else {
                if rhr > 80 { stress += 12 }
                else if rhr > 72 { stress += 7 }
                else if rhr < 58 { stress -= 6 }
            }
        }
        
        let hrNow = Double(heartRateReadings.first?.heartRate ?? 0)
        if hrNow > 0 {
            let ref = (rhr > 0 ? rhr : (base.restingHR ?? 65))
            if hrNow > ref + 25 { stress += 6 }
            else if hrNow > ref + 15 { stress += 3 }
        }
        
        let reported = Double(current?.stressLevel ?? 0)
        if reported > 0 {
            let reportedPct = clamp(reported * 10.0, 0.0, 100.0)
            stress = (0.70 * stress) + (0.30 * reportedPct)
        }
        
        return Int(round(clamp(stress, 0.0, 100.0)))
    }
    
    static func batteryScore(
        current: HealthMetrics?,
        allMetrics: [HealthMetrics],
        now: Date,
        stressScore: Int
    ) -> Int {
        let base = baseline(from: allMetrics, now: now)
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        
        let sleepHours = current?.sleepHours ?? 0
        let sleepQuality = Int(current?.sleepQuality ?? 0)
        let timeInBed = current?.timeInBed ?? 0
        let hrv = current?.hrv ?? 0
        let rhr = Double(current?.restingHeartRate ?? 0)
        
        let activeCalories = current?.activeCalories ?? 0
        let steps = Double(current?.stepCount ?? 0)
        let activeMinutes = Double(current?.activeMinutes ?? 0)
        
        let typicalSleep = base.sleepHours ?? 7.5
        let effectiveSleep = sleepHours > 0 ? sleepHours : typicalSleep
        let sleepFactor = clamp(effectiveSleep / 8.0, 0.0, 1.1)
        var charge = 25.0 + (70.0 * clamp(sleepFactor, 0.0, 1.0))
        
        if sleepQuality > 0 {
            let q = clamp((Double(sleepQuality) - 6.0) / 4.0, -1.0, 1.0)
            charge += q * 8.0
        }
        
        if timeInBed > 0, effectiveSleep > 0 {
            let efficiency = clamp(effectiveSleep / timeInBed, 0.6, 0.95)
            let effAdj = ((efficiency - 0.775) / 0.175) * 4.0
            charge += clamp(effAdj, -4.0, 4.0)
        }
        
        var recoveryAdj = 0.0
        if hrv > 0 {
            if let baselineHRV = base.hrv, baselineHRV > 0 {
                let ratio = hrv / baselineHRV
                if ratio > 1.15 { recoveryAdj += 8 }
                else if ratio > 1.00 { recoveryAdj += 4 }
                else if ratio < 0.70 { recoveryAdj -= 12 }
                else if ratio < 0.85 { recoveryAdj -= 6 }
            } else {
                if hrv > 70 { recoveryAdj += 6 }
                else if hrv < 30 { recoveryAdj -= 10 }
            }
        }
        
        if rhr > 0 {
            if let baselineRHR = base.restingHR, baselineRHR > 0 {
                let delta = rhr - baselineRHR
                if delta > 10 { recoveryAdj -= 8 }
                else if delta > 6 { recoveryAdj -= 5 }
                else if delta < -10 { recoveryAdj += 6 }
                else if delta < -6 { recoveryAdj += 4 }
            } else {
                if rhr > 75 { recoveryAdj -= 5 }
                else if rhr < 58 { recoveryAdj += 4 }
            }
        }
        
        charge += recoveryAdj
        charge = clamp(charge, 20.0, 100.0)
        
        let wakeHour = 7
        let hoursAwake = max(0, hour - wakeHour)
        let stressMultiplier = 0.85 + (Double(stressScore) / 250.0)
        let baseDrainPerHour = 3.2
        let timeDrain = Double(hoursAwake) * baseDrainPerHour * stressMultiplier
        
        let activityDrain = (activeCalories / 45.0) + (steps / 2800.0) + (activeMinutes / 18.0)
        
        var battery = charge - timeDrain - activityDrain
        
        let reportedEnergy = Double(current?.energyLevel ?? 0)
        if reportedEnergy > 0 {
            let reportedPct = clamp(reportedEnergy * 10.0, 0.0, 100.0)
            battery = (0.70 * battery) + (0.30 * reportedPct)
        }
        
        return Int(round(clamp(battery, 0.0, 100.0)))
    }
    
    static func hourlyStressTimeline(
        now: Date,
        current: HealthMetrics?,
        allMetrics: [HealthMetrics],
        heartRateReadings: [HeartRateReading],
        overallStress: Int
    ) -> [(hour: Int, level: Int, label: String)] {
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: now)
        let currentHour = cal.component(.hour, from: now)
        
        let base = baseline(from: allMetrics, now: now)
        let rhr = Double(current?.restingHeartRate ?? 0)
        let refRHR = (rhr > 0 ? rhr : (base.restingHR ?? 65))
        
        let todaysReadings = heartRateReadings.filter { $0.timestamp >= startOfDay && $0.timestamp <= now }
        let grouped = Dictionary(grouping: todaysReadings) { cal.component(.hour, from: $0.timestamp) }
        
        var data: [(hour: Int, level: Int, label: String)] = []
        // Guard against invalid range when currentHour < 6 (before 6 AM)
        let startHour = 6
        let endHour = max(startHour, min(currentHour, 23))
        guard endHour >= startHour else { return data }
        for hour in startHour...endHour {
            let readings = grouped[hour] ?? []
            let avgHR = readings.isEmpty ? refRHR : (readings.map { Double($0.heartRate) }.reduce(0, +) / Double(readings.count))
            
            let arousal = clamp((avgHR - (refRHR + 5.0)) / 45.0, 0.0, 1.0)
            
            var circadian = 0.0
            if hour >= 6 && hour <= 9 { circadian += 4 }
            if hour >= 14 && hour <= 16 { circadian += 3 }
            if hour >= 19 { circadian -= Double(hour - 18) * 1.5 }
            
            let baseLevel = Double(overallStress) * 0.65
            let level = clamp(baseLevel + (arousal * 35.0) + circadian, 5.0, 100.0)
            
            let label: String
            switch Int(level.rounded()) {
            case 0...25: label = "Calm"
            case 26...50: label = "Relaxed"
            case 51...70: label = "Moderate"
            case 71...85: label = "Elevated"
            default: label = "High"
            }
            
            data.append((hour: hour, level: Int(level.rounded()), label: label))
        }
        return data
    }
    
    static func hourlyBatteryTimeline(
        now: Date,
        current: HealthMetrics?,
        allMetrics: [HealthMetrics],
        overallStress: Int
    ) -> [(hour: Int, level: Int, label: String)] {
        let cal = Calendar.current
        let currentHour = cal.component(.hour, from: now)
        
        let sleepHours = current?.sleepHours ?? 0
        let activeCalories = current?.activeCalories ?? 0
        let steps = Double(current?.stepCount ?? 0)
        let activeMinutes = Double(current?.activeMinutes ?? 0)
        
        let wakeRef = cal.date(bySettingHour: 7, minute: 0, second: 0, of: now) ?? now
        let startCharge = Double(batteryScore(current: current, allMetrics: allMetrics, now: wakeRef, stressScore: overallStress))
        
        var data: [(hour: Int, level: Int, label: String)] = []
        let startHour = 6
        let endHour = max(startHour, min(currentHour, 23))
        for hour in startHour...endHour {
            let hoursAwake = max(0, hour - 7)
            let stressMultiplier = 0.85 + (Double(overallStress) / 250.0)
            let baseDrainPerHour = 3.2
            let timeDrain = Double(hoursAwake) * baseDrainPerHour * stressMultiplier
            
            let dayProgress = clamp(Double(hour - 6) / 16.0, 0.0, 1.0)
            let activityDrain = (activeCalories * dayProgress / 45.0) + (steps * dayProgress / 2800.0) + (activeMinutes * dayProgress / 18.0)
            
            let dip = (hour >= 14 && hour <= 16) ? 4.0 : 0.0
            
            var level = startCharge - timeDrain - activityDrain - dip
            
            if sleepHours > 0, sleepHours < 6 {
                level = min(level, 82.0)
            }
            
            level = clamp(level, 0.0, 100.0)
            
            let label: String
            switch Int(level.rounded()) {
            case 80...100: label = "Peak"
            case 60...79: label = "Good"
            case 40...59: label = "Moderate"
            case 20...39: label = "Low"
            default: label = "Critical"
            }
            
            data.append((hour: hour, level: Int(level.rounded()), label: label))
        }
        return data
    }
}

