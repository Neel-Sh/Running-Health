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

    // WHOOP-style strain score (0.0 - 21.0)
    @Published private(set) var strainScore: Double = 0.0

    // Health Age - biological age estimation
    @Published private(set) var healthAge: Double = 0
    @Published private(set) var cardiovascularAge: Double = 0
    @Published private(set) var paceOfAging: Double = 1.0
    @Published private(set) var healthAgeDelta: Double = 0
    @Published private(set) var bodyCompAgeDelta: Double = 0
    @Published private(set) var sleepRecoveryAgeDelta: Double = 0
    @Published private(set) var activityAgeDelta: Double = 0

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
        var strainScore: Double = 0.0

        // Health Age
        var healthAge: Double = 0
        var cardiovascularAge: Double = 0
        var paceOfAging: Double = 1.0
        var healthAgeDelta: Double = 0
        var bodyCompAgeDelta: Double = 0
        var sleepRecoveryAgeDelta: Double = 0
        var activityAgeDelta: Double = 0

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
        results.strainScore = calculateStrainScore(metrics: todaysMetrics, heartRateReadings: heartRateReadings)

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

        results.sleepDebtTotal = sleepEngine.calculateSleepDebt(from: metricsWithSleep).total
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
            let bHRV = sleepEngine.baselineHRVValue(today: today, history: allMetrics)
            let bRHR = sleepEngine.baselineRHRValue(today: today, history: allMetrics)

            results.sleepPerformanceScore = sleepEngine.calculateSleepPerformanceScore(
                sleepHours: today.sleepHours,
                sleepNeed: results.personalizedSleepNeed,
                deepSleepPercent: today.deepSleepPercent,
                remSleepPercent: today.remSleepPercent,
                sleepEfficiency: today.sleepEfficiency,
                consistencyScore: results.sleepConsistencyScore,
                sleepLatency: today.sleepOnsetLatency,
                bedtimeHour: Int(today.bedtimeHour),
                bedtimeMinute: Int(today.bedtimeMinute),
                overnightHRV: today.overnightHRVAvg > 0 ? today.overnightHRVAvg : today.hrv,
                baselineHRV: bHRV,
                restingHR: Double(today.restingHeartRate),
                baselineRHR: bRHR
            )
        }

        // Generate insights
        results.sleepInsights = sleepEngine.generateInsights(
            todayMetrics: todaysMetrics,
            weekHistory: Array(metricsWithSleep.prefix(7)),
            sleepDebt: results.sleepDebtTotal,
            consistencyScore: results.sleepConsistencyScore
        )

        // 12. Health Age calculation
        let chronoAge = await MainActor.run { UserProfileManager.shared.age }
        if let chronoAge = chronoAge, chronoAge > 0 {
            results.cardiovascularAge = calculateCardiovascularAge(chronologicalAge: chronoAge, metrics: todaysMetrics, allMetrics: allMetrics)
            results.bodyCompAgeDelta = calculateBodyCompositionDelta(metrics: todaysMetrics)
            results.sleepRecoveryAgeDelta = calculateSleepRecoveryDelta(metrics: todaysMetrics)
            results.activityAgeDelta = calculateActivityDelta(metrics: todaysMetrics)

            let rawHealthAge = results.cardiovascularAge + results.bodyCompAgeDelta + results.sleepRecoveryAgeDelta + results.activityAgeDelta
            results.healthAge = max(Double(chronoAge) - 15, min(Double(chronoAge) + 15, rawHealthAge))
            results.healthAgeDelta = results.healthAge - Double(chronoAge)
            results.paceOfAging = calculatePaceOfAging(chronologicalAge: chronoAge, allMetrics: allMetrics)
        }

        return results
    }
    
    private func applyResults(_ results: CalculationResults) {
        self.overallHealthScore = results.overallHealthScore
        self.activityScore = results.activityScore
        self.sleepScore = results.sleepScore
        self.heartScore = results.heartScore
        self.recoveryScore = results.recoveryScore
        self.strainScore = results.strainScore
        self.healthAge = results.healthAge
        self.cardiovascularAge = results.cardiovascularAge
        self.paceOfAging = results.paceOfAging
        self.healthAgeDelta = results.healthAgeDelta
        self.bodyCompAgeDelta = results.bodyCompAgeDelta
        self.sleepRecoveryAgeDelta = results.sleepRecoveryAgeDelta
        self.activityAgeDelta = results.activityAgeDelta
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
        // Calculate sleep score directly from metrics data for the overall health score
        // Cannot rely on SleepCoachingEngine.shared since it may not be refreshed yet
        guard let m = metrics, m.sleepHours > 0 else { return 0 }

        var score: Double = 0
        let sleepNeed = m.personalizedSleepNeed > 0 ? m.personalizedSleepNeed : 8.0

        // Duration component (40 points)
        let durationRatio = m.sleepHours / sleepNeed
        if durationRatio >= 1.0 { score += 40 }
        else if durationRatio >= 0.9 { score += 35 }
        else if durationRatio >= 0.8 { score += 28 }
        else if durationRatio >= 0.7 { score += 20 }
        else { score += max(0, durationRatio * 30) }

        // Deep sleep component (20 points) - optimal 15-25%
        let deepPercent = m.deepSleepPercent
        if deepPercent >= 15 && deepPercent <= 25 { score += 20 }
        else if deepPercent >= 13 && deepPercent <= 28 { score += 15 }
        else { score += max(0, 10 - abs(20.0 - deepPercent)) }

        // REM sleep component (20 points) - optimal 20-25%
        let remPercent = m.remSleepPercent
        if remPercent >= 20 && remPercent <= 25 { score += 20 }
        else if remPercent >= 18 && remPercent <= 28 { score += 15 }
        else { score += max(0, 10 - abs(22.5 - remPercent)) }

        // Efficiency component (10 points)
        let efficiency = m.sleepEfficiency
        if efficiency >= 90 { score += 10 }
        else if efficiency >= 85 { score += 8 }
        else if efficiency >= 80 { score += 6 }
        else { score += max(0, efficiency / 15) }

        // Sleep quality component (10 points) - from HealthKit quality score
        let quality = Double(m.sleepQuality)
        if quality > 0 { score += quality }

        return min(100, max(0, Int(score)))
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
    
    // MARK: - Health Age Calculations

    private func calculateCardiovascularAge(chronologicalAge: Int, metrics: HealthMetrics?, allMetrics: [HealthMetrics]) -> Double {
        guard let m = metrics else { return Double(chronologicalAge) }
        var delta: Double = 0

        // VO2 Max (up to ±8 years) — strongest longevity predictor
        let vo2 = m.vo2Max
        if vo2 > 0 {
            let expectedVO2 = max(25, 50.0 - Double(max(0, chronologicalAge - 25)) * 0.4)
            let ratio = vo2 / expectedVO2
            if ratio >= 1.3      { delta -= 8 }
            else if ratio >= 1.15 { delta -= 5 }
            else if ratio >= 1.0  { delta -= 2 }
            else if ratio >= 0.85 { delta += 2 }
            else if ratio >= 0.70 { delta += 5 }
            else                  { delta += 8 }
        }

        // Resting Heart Rate (up to ±4 years)
        let rhr = Double(m.restingHeartRate)
        if rhr > 0 {
            if rhr < 55      { delta -= 4 }
            else if rhr < 62 { delta -= 2 }
            else if rhr < 72 { delta += 0 }
            else if rhr < 82 { delta += 2 }
            else              { delta += 4 }
        }

        // HRV — use 7-day average for stability (up to ±4 years)
        let hrvValues = allMetrics.prefix(7).map { $0.hrv }.filter { $0 > 0 }
        let avgHRV = hrvValues.isEmpty ? m.hrv : hrvValues.reduce(0, +) / Double(hrvValues.count)
        if avgHRV > 0 {
            let expectedHRV = max(20, 70.0 - Double(max(0, chronologicalAge - 20)) * 1.0)
            let ratio = avgHRV / expectedHRV
            if ratio >= 1.4      { delta -= 4 }
            else if ratio >= 1.1 { delta -= 2 }
            else if ratio >= 0.9 { delta += 0 }
            else if ratio >= 0.7 { delta += 2 }
            else                  { delta += 4 }
        }

        // Blood Oxygen (up to ±2 years)
        let spo2 = m.bloodOxygen
        if spo2 > 0 {
            if spo2 >= 98      { delta -= 1 }
            else if spo2 >= 96 { delta += 0 }
            else if spo2 >= 94 { delta += 1 }
            else                { delta += 2 }
        }

        return Double(chronologicalAge) + delta
    }

    private func calculateBodyCompositionDelta(metrics: HealthMetrics?) -> Double {
        guard let m = metrics else { return 0 }
        var delta: Double = 0

        // BMI (up to ±3 years)
        let bmi = m.bodyMassIndex
        if bmi > 0 {
            if bmi >= 18.5 && bmi < 25      { delta -= 1 }
            else if bmi >= 25 && bmi < 30    { delta += 1 }
            else if bmi >= 30                 { delta += 3 }
            else                              { delta += 1 } // underweight
        }

        // Body Fat % (up to ±2 years)
        let bf = m.bodyFatPercentage
        if bf > 0 {
            if bf < 15      { delta -= 2 } // athletic
            else if bf < 20 { delta -= 1 } // fit
            else if bf < 25 { delta += 0 } // average
            else if bf < 30 { delta += 1 } // above average
            else             { delta += 2 } // high
        }

        return delta
    }

    private func calculateSleepRecoveryDelta(metrics: HealthMetrics?) -> Double {
        guard let m = metrics else { return 0 }
        var delta: Double = 0

        // Sleep duration (up to ±3 years)
        let hours = m.sleepHours
        if hours > 0 {
            if hours < 6      { delta += 3 }
            else if hours < 7 { delta += 1 }
            else if hours <= 9 { delta -= 1 }
            else               { delta += 1 } // oversleeping
        }

        // Sleep efficiency (up to ±1 year)
        let eff = m.sleepEfficiency
        if eff > 0 {
            if eff > 90      { delta -= 1 }
            else if eff > 85 { delta += 0 }
            else              { delta += 1 }
        }

        // Deep sleep % (up to ±1 year)
        let deep = m.deepSleepPercent
        if deep > 0 {
            if deep > 20      { delta -= 1 }
            else if deep > 15 { delta += 0 }
            else               { delta += 1 }
        }

        // Recovery score (up to ±2 years)
        let recovery = m.recoveryScore
        if recovery > 0 {
            if recovery > 80      { delta -= 2 }
            else if recovery > 60 { delta += 0 }
            else                   { delta += 2 }
        }

        return delta
    }

    private func calculateActivityDelta(metrics: HealthMetrics?) -> Double {
        guard let m = metrics else { return 0 }
        var delta: Double = 0

        // Active minutes (up to ±2 years)
        let activeMin = Double(m.activeMinutes)
        if activeMin > 60      { delta -= 2 }
        else if activeMin > 30 { delta -= 1 }
        else if activeMin > 15 { delta += 0 }
        else                    { delta += 2 }

        // Steps (up to ±1 year)
        let steps = Double(m.stepCount)
        if steps > 10000      { delta -= 1 }
        else if steps > 7000  { delta += 0 }
        else                   { delta += 1 }

        return delta
    }

    private func calculatePaceOfAging(chronologicalAge: Int, allMetrics: [HealthMetrics]) -> Double {
        // Compare recent 7-day health deltas vs older 14-21 day deltas
        let chrono = Double(chronologicalAge)
        guard allMetrics.count >= 7 else { return 1.0 }

        func avgDelta(for slice: ArraySlice<HealthMetrics>) -> Double {
            let deltas = slice.compactMap { m -> Double? in
                guard m.sleepHours > 0 || m.restingHeartRate > 0 else { return nil }
                // Simplified per-day delta using key metrics
                var d: Double = 0
                let rhr = Double(m.restingHeartRate)
                if rhr > 0 {
                    if rhr < 62 { d -= 1 } else if rhr > 75 { d += 1 }
                }
                let hrv = m.hrv
                if hrv > 0 {
                    let expected = max(20, 70.0 - Double(max(0, chronologicalAge - 20)))
                    if hrv > expected * 1.1 { d -= 1 } else if hrv < expected * 0.8 { d += 1 }
                }
                if m.sleepHours > 0 {
                    if m.sleepHours >= 7 && m.sleepHours <= 9 { d -= 0.5 } else if m.sleepHours < 6 { d += 1 }
                }
                return d
            }
            guard !deltas.isEmpty else { return 0 }
            return deltas.reduce(0, +) / Double(deltas.count)
        }

        let recent = avgDelta(for: allMetrics.prefix(7))
        let older = allMetrics.count >= 14
            ? avgDelta(for: allMetrics[min(7, allMetrics.count)..<min(14, allMetrics.count)])
            : recent

        let trendShift = (recent - older) / 5.0
        return max(0.7, min(1.3, 1.0 + trendShift))
    }

    /// WHOOP-style strain: 0–21 scale based on cardiovascular load.
    /// Uses active calories, active minutes, workout count, steps, and heart rate elevation.
    private func calculateStrainScore(metrics: HealthMetrics?, heartRateReadings: [HeartRateReading]) -> Double {
        guard let m = metrics else { return 0 }

        let activeCal = m.activeCalories
        let activeMin = Double(m.activeMinutes)
        let workoutCount = Double(m.workoutCount)
        let steps = Double(m.stepCount)
        let rhr = Double(m.restingHeartRate)

        // Calorie component (0-7): 500+ active cal = max
        let calComponent = min(activeCal / 500.0, 1.0) * 7.0

        // Active minutes component (0-5): 60+ min = max
        let minComponent = min(activeMin / 60.0, 1.0) * 5.0

        // Workout intensity component (0-4): each workout adds up to 2, cap at 4
        let workoutComponent = min(workoutCount * 2.0, 4.0)

        // Steps component (0-2): 10k+ steps = max
        let stepsComponent = min(steps / 10000.0, 1.0) * 2.0

        // Heart rate elevation component (0-3): measures how much HR was elevated today
        var hrComponent = 0.0
        if rhr > 0 {
            let todaysReadings = heartRateReadings.filter { Calendar.current.isDateInToday($0.timestamp) }
            if !todaysReadings.isEmpty {
                let avgHR = todaysReadings.map { Double($0.heartRate) }.reduce(0, +) / Double(todaysReadings.count)
                let elevationRatio = max(0, (avgHR - rhr) / rhr)
                hrComponent = min(elevationRatio / 0.4, 1.0) * 3.0
            }
        }

        let raw = calComponent + minComponent + workoutComponent + stepsComponent + hrComponent
        // WHOOP uses a logarithmic-ish curve; low activity floors at ~0, high activity approaches 21
        let strain = min(21.0, max(0.0, raw))
        return (strain * 10).rounded() / 10 // round to 1 decimal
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

