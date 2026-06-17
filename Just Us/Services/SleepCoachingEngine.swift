import Foundation
import CoreData
import SwiftUI

// MARK: - Sleep Insight Model

struct SleepInsight: Identifiable {
    let id = UUID()
    let type: InsightType
    let title: String
    let message: String
    let priority: Int

    enum InsightType {
        case success, info, warning, tip

        var icon: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .info: return "info.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .tip: return "lightbulb.fill"
            }
        }

        var color: Color {
            switch self {
            case .success: return .green
            case .info: return .blue
            case .warning: return .orange
            case .tip: return .yellow
            }
        }
    }
}

// MARK: - Overnight HRV Analysis

struct OvernightHRVAnalysis {
    var overnightAvg: Double = 0
    var baselineRatio: Double = 0
    var trend: HRVTrend = .normal
    var interpretation: String = ""
    var deepSleepCorrelation: Correlation = .neutral

    enum HRVTrend: String {
        case elevated, normal, slightlyLow, low
    }

    enum Correlation {
        case positive, neutral, negative
    }
}

// MARK: - Sleep Stress Analysis

struct SleepStressAnalysis {
    var score: Int = 0 // 0-100 (lower = less stress = better)
    var level: StressLevel = .low
    var hrvComponent: Double = 0
    var rhrComponent: Double = 0
    var respiratoryComponent: Double = 0
    var temperatureComponent: Double = 0
    var disturbanceComponent: Double = 0
    var sleepArchitectureComponent: Double = 0  // NEW: sleep stage balance
    var recoveryIndexComponent: Double = 0      // NEW: recovery quality indicator
    var interpretation: String = ""
    var detailedBreakdown: String = ""          // NEW: detailed explanation

    enum StressLevel: String {
        case low = "Low"
        case moderate = "Moderate"
        case high = "High"
        case elevated = "Elevated"

        var color: Color {
            switch self {
            case .low: return Color(hex: "10B981")
            case .moderate: return Color(hex: "F59E0B")
            case .high: return Color(hex: "EF4444")
            case .elevated: return Color(hex: "DC2626")
            }
        }

        var icon: String {
            switch self {
            case .low: return "checkmark.shield.fill"
            case .moderate: return "shield.lefthalf.filled"
            case .high: return "exclamationmark.shield.fill"
            case .elevated: return "xmark.shield.fill"
            }
        }
    }

    static func levelFrom(score: Int) -> StressLevel {
        switch score {
        case 0..<25: return .low
        case 25..<50: return .moderate
        case 50..<75: return .high
        default: return .elevated
        }
    }
}

// MARK: - Recovery Color (Whoop-style green/yellow/red)

enum SleepRecoveryColor {
    case green, yellow, red

    var color: Color {
        switch self {
        case .green: return Color(hex: "10B981")
        case .yellow: return Color(hex: "F59E0B")
        case .red: return Color(hex: "EF4444")
        }
    }

    var label: String {
        switch self {
        case .green: return "Optimal"
        case .yellow: return "Adequate"
        case .red: return "Poor"
        }
    }

    static func from(score: Int) -> SleepRecoveryColor {
        switch score {
        case 85...100: return .green
        case 55..<85: return .yellow
        default: return .red
        }
    }
}

// MARK: - Sleep Coaching Engine

/// Single source of truth for all sleep analytics — Whoop-inspired methodology
@MainActor
class SleepCoachingEngine: ObservableObject {
    static let shared = SleepCoachingEngine()

    // MARK: - Published State
    @Published private(set) var sleepDebtTotal: Double = 0
    @Published private(set) var weeklySleepDebt: Double = 0
    @Published private(set) var sleepConsistencyScore: Double = 0
    @Published private(set) var personalizedSleepNeed: Double = 8.0
    @Published private(set) var sleepNeededTonight: Double = 8.0
    @Published private(set) var sleepPerformanceScore: Int = 0
    @Published private(set) var currentInsights: [SleepInsight] = []
    @Published private(set) var recommendedBedtimeString: String = ""
    @Published private(set) var restorativeSleepPercent: Double = 0
    @Published private(set) var sleepStressAnalysis: SleepStressAnalysis = SleepStressAnalysis()
    @Published private(set) var sleepDebtHistory: [Double] = []

    private init() {}

    // MARK: - Recovery Color

    var recoveryColor: SleepRecoveryColor {
        SleepRecoveryColor.from(score: sleepPerformanceScore)
    }

    var performanceLabel: String {
        switch sleepPerformanceScore {
        case 85...100: return "Exceptional"
        case 70..<85: return "Great"
        case 55..<70: return "Good"
        case 40..<55: return "Fair"
        default: return "Needs Improvement"
        }
    }

    var performanceColor: Color {
        recoveryColor.color
    }

    // MARK: - Sleep Debt Calculation (Rolling 14-day, Whoop-style)
    //
    // How it works:
    // - Track the running debt over the last 14 days
    // - Each day: debt += (need - actual). If you sleep MORE than needed,
    //   the surplus reduces debt at 50% rate (you can't fully "bank" sleep)
    // - Debt naturally decays by ~5% per day (body partially adapts)
    // - Capped at 0 (no negative debt) and maxes out around 20h
    // - This matches Whoop's approach: recent nights matter most,
    //   sleeping extra helps but doesn't erase debt instantly

    func calculateSleepDebt(from metrics: [HealthMetrics]) -> (total: Double, history: [Double]) {
        let sortedMetrics = metrics.sorted { $0.date < $1.date }
        let last14Days = Array(sortedMetrics.suffix(14))
        guard !last14Days.isEmpty else { return (0, []) }

        var runningDebt: Double = 0
        var debtHistory: [Double] = []

        for metric in last14Days {
            let need = metric.personalizedSleepNeed > 0 ? metric.personalizedSleepNeed : 8.0
            let actual = metric.sleepHours
            let difference = need - actual

            if difference > 0 {
                // Underslept: add full deficit
                runningDebt += difference
            } else {
                // Overslept: surplus reduces debt at 50% recovery rate
                let surplus = abs(difference)
                runningDebt -= surplus * 0.5
            }

            // Natural adaptation: debt decays ~5% per day
            runningDebt *= 0.95

            // Floor at 0, cap at 20h
            runningDebt = min(max(runningDebt, 0), 20.0)
            debtHistory.append(runningDebt)
        }

        return (runningDebt, debtHistory)
    }

    func calculateWeeklySleepDebt(from metrics: [HealthMetrics]) -> Double {
        let sortedMetrics = metrics.sorted { $0.date < $1.date }
        let last7Days = Array(sortedMetrics.suffix(7))
        guard !last7Days.isEmpty else { return 0 }

        var runningDebt: Double = 0
        for metric in last7Days {
            let need = metric.personalizedSleepNeed > 0 ? metric.personalizedSleepNeed : 8.0
            let actual = metric.sleepHours
            let difference = need - actual

            if difference > 0 {
                runningDebt += difference
            } else {
                runningDebt -= abs(difference) * 0.5
            }
            runningDebt *= 0.95
            runningDebt = max(runningDebt, 0)
        }
        return runningDebt
    }

    /// Calculate how much sleep is needed tonight to recover
    func calculateSleepNeededTonight(baseNeed: Double, currentDebt: Double) -> Double {
        var needed = baseNeed
        // Add recovery time based on debt level
        if currentDebt > 5 {
            needed += 1.0 // Add 1h for high debt
        } else if currentDebt > 2 {
            needed += 0.5 // Add 30min for moderate debt
        } else if currentDebt > 0.5 {
            needed += 0.25 // Add 15min for mild debt
        }
        return min(needed, 10.0)
    }

    // MARK: - Sleep Consistency Scoring

    func calculateConsistencyScore(from metrics: [HealthMetrics]) -> Double {
        let sortedMetrics = metrics.sorted { $0.date > $1.date }
        let last14Days = Array(sortedMetrics.prefix(14))
        guard last14Days.count >= 3 else { return 50.0 }

        let bedtimes = last14Days.compactMap { metric -> Double? in
            let hour = Double(metric.bedtimeHour)
            let minute = Double(metric.bedtimeMinute)
            guard hour > 0 || minute > 0 else { return nil }
            var minutes = hour * 60 + minute
            // Normalize: hours before noon are next-day (add 24h)
            if hour < 12 { minutes += 24 * 60 }
            return minutes
        }

        let wakeTimes = last14Days.compactMap { metric -> Double? in
            let hour = Double(metric.wakeHour)
            let minute = Double(metric.wakeMinute)
            guard hour > 0 || minute > 0 else { return nil }
            return hour * 60 + minute
        }

        guard bedtimes.count >= 3 || wakeTimes.count >= 3 else {
            // Fallback: use sleep duration consistency instead
            let durations = last14Days.map(\.sleepHours).filter { $0 > 0 }
            guard durations.count >= 3 else { return 50.0 }
            let avgDuration = durations.reduce(0, +) / Double(durations.count)
            let variance = durations.map { pow($0 - avgDuration, 2) }.reduce(0, +) / Double(durations.count)
            let stdDev = sqrt(variance) // in hours
            // 0h std dev = 100, 1h std dev = 60, 2h std dev = 20
            return max(0, min(100, 100 - (stdDev * 40)))
        }

        var score: Double = 100

        // Bedtime consistency (0-50 points deducted)
        if bedtimes.count >= 3 {
            let avgBedtime = bedtimes.reduce(0, +) / Double(bedtimes.count)
            let bedtimeVariance = bedtimes.map { pow($0 - avgBedtime, 2) }.reduce(0, +) / Double(bedtimes.count)
            let bedtimeStdDev = sqrt(bedtimeVariance) // in minutes
            // 0 min = perfect, 30 min = -15pts, 60 min = -30pts, 90+ min = -50pts
            let bedtimePenalty = min(50, (bedtimeStdDev / 90.0) * 50.0)
            score -= bedtimePenalty
        }

        // Wake time consistency (0-50 points deducted)
        if wakeTimes.count >= 3 {
            let avgWakeTime = wakeTimes.reduce(0, +) / Double(wakeTimes.count)
            let wakeVariance = wakeTimes.map { pow($0 - avgWakeTime, 2) }.reduce(0, +) / Double(wakeTimes.count)
            let wakeStdDev = sqrt(wakeVariance) // in minutes
            let wakePenalty = min(50, (wakeStdDev / 90.0) * 50.0)
            score -= wakePenalty
        }

        return max(0, min(100, score))
    }

    func getBedtimeDeviation(from metrics: [HealthMetrics]) -> Double {
        let sortedMetrics = metrics.sorted { $0.date > $1.date }
        let last14Days = Array(sortedMetrics.prefix(14))

        let bedtimes = last14Days.compactMap { metric -> Double? in
            let hour = Double(metric.bedtimeHour)
            let minute = Double(metric.bedtimeMinute)
            guard hour > 0 || minute > 0 else { return nil }
            var minutes = hour * 60 + minute
            if hour < 12 { minutes += 24 * 60 }
            return minutes
        }

        guard bedtimes.count >= 3 else { return 0 }

        let avg = bedtimes.reduce(0, +) / Double(bedtimes.count)
        let variance = bedtimes.map { pow($0 - avg, 2) }.reduce(0, +) / Double(bedtimes.count)
        return sqrt(variance)
    }

    // MARK: - Personalized Sleep Need

    func calculatePersonalizedSleepNeed(
        baselineNeed: Double = 8.0,
        activityStrain: Double,
        age: Int = 30
    ) -> Double {
        var need = baselineNeed

        if activityStrain > 80 {
            need += 1.0
        } else if activityStrain > 60 {
            need += 0.5
        } else if activityStrain > 40 {
            need += 0.25
        }

        if age < 18 {
            need += 1.0
        } else if age > 65 {
            need -= 0.5
        }

        return min(max(need, 6.0), 10.0)
    }

    func calculateActivityStrain(
        activeCalories: Double,
        activeMinutes: Int,
        workoutCount: Int
    ) -> Double {
        var strain: Double = 0
        strain += min((activeCalories / 800.0) * 40, 40)
        strain += min((Double(activeMinutes) / 120.0) * 40, 40)
        strain += min(Double(workoutCount) * 10, 20)
        return min(strain, 100)
    }

    // MARK: - Restorative Sleep

    /// Calculate restorative sleep (Deep + REM) as percentage of total
    /// Whoop considers 40-50% optimal
    func calculateRestorativeSleep(today: HealthMetrics?) -> Double {
        guard let today, today.sleepHours > 0 else { return 0 }
        return today.restorativeSleepPercent
    }

    // MARK: - Recommended Bedtime

    /// Calculate tonight's recommended bedtime based on sleep need, debt, and wake patterns
    func calculateRecommendedBedtime(from metrics: [HealthMetrics], sleepNeed: Double, sleepDebt: Double) -> String {
        let sortedMetrics = metrics.sorted { $0.date > $1.date }
        let recentWithWake = sortedMetrics.prefix(7).filter { $0.wakeHour > 0 || $0.wakeMinute > 0 }

        // Calculate average wake time
        var avgWakeMinutes: Double
        if !recentWithWake.isEmpty {
            avgWakeMinutes = recentWithWake.reduce(0.0) { sum, m in
                sum + Double(m.wakeHour) * 60.0 + Double(m.wakeMinute)
            } / Double(recentWithWake.count)
        } else {
            avgWakeMinutes = 7 * 60 // Default 7:00 AM
        }

        // Calculate needed sleep time in minutes
        var neededMinutes = sleepNeed * 60.0
        // Add 15 min buffer for sleep latency
        neededMinutes += 15
        // If significant sleep debt, add extra time
        if sleepDebt > 5 {
            neededMinutes += 30
        } else if sleepDebt > 2 {
            neededMinutes += 15
        }

        // Calculate bedtime
        var bedtimeMinutes = avgWakeMinutes - neededMinutes
        if bedtimeMinutes < 0 {
            bedtimeMinutes += 24 * 60
        }

        let hour = Int(bedtimeMinutes) / 60
        let minute = Int(bedtimeMinutes) % 60
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        guard let date = Calendar.current.date(from: components) else { return "10:00 PM" }
        return formatter.string(from: date)
    }

    // MARK: - Overnight HRV Analysis

    func analyzeOvernightHRV(
        overnightHRV: Double,
        baselineHRV: Double,
        sleepStages: (deep: Double, rem: Double, light: Double)
    ) -> OvernightHRVAnalysis {
        var analysis = OvernightHRVAnalysis()
        analysis.overnightAvg = overnightHRV

        guard baselineHRV > 0 else {
            analysis.interpretation = "Insufficient baseline data"
            return analysis
        }

        let ratio = overnightHRV / baselineHRV
        analysis.baselineRatio = ratio

        if ratio > 1.1 {
            analysis.trend = .elevated
            analysis.interpretation = "Your HRV was elevated overnight, indicating good recovery."
        } else if ratio > 0.9 {
            analysis.trend = .normal
            analysis.interpretation = "Your overnight HRV was within normal range."
        } else if ratio > 0.75 {
            analysis.trend = .slightlyLow
            analysis.interpretation = "Your HRV was slightly below baseline. Consider prioritizing rest."
        } else {
            analysis.trend = .low
            analysis.interpretation = "Your overnight HRV was significantly low. Your body may be under stress."
        }

        if sleepStages.deep > 1.5 && ratio > 0.95 {
            analysis.deepSleepCorrelation = .positive
        } else if sleepStages.deep < 1.0 && ratio < 0.85 {
            analysis.deepSleepCorrelation = .negative
        } else {
            analysis.deepSleepCorrelation = .neutral
        }

        return analysis
    }

    // MARK: - Sleep Stress Score (Whoop 5.0-inspired, 0-100, lower = better)
    //
    // Comprehensive physiological stress measurement during sleep:
    // - HRV deviation from baseline (25pts): Lower HRV = more stress
    // - RHR elevation above baseline (20pts): Higher RHR = more stress
    // - Respiratory rate abnormality (12pts): Outside 12-16 = stress
    // - Wrist temperature deviation (10pts): Elevated temp = stress
    // - Sleep disturbances (13pts): More awake time/wakeups = stress
    // - Sleep architecture quality (10pts): Poor stage balance = stress
    // - Recovery index (10pts): Combined recovery signal

    func calculateSleepStress(
        today: HealthMetrics?,
        history: [HealthMetrics]
    ) -> SleepStressAnalysis {
        guard let today, today.sleepHours > 0 else { return SleepStressAnalysis() }

        var analysis = SleepStressAnalysis()
        var detailParts: [String] = []

        // --- HRV Component (25 pts) ---
        let todayHRV = resolvedTodayValue(
            primary: (today.overnightHRVAvg > 0 ? today.overnightHRVAvg : today.hrv),
            today: today,
            history: history
        ) { m in
            m.overnightHRVAvg > 0 ? m.overnightHRVAvg : m.hrv
        }
        let baselineHRV = baselineValue(today: today, history: history) { m in
            m.overnightHRVAvg > 0 ? m.overnightHRVAvg : m.hrv
        }
        if baselineHRV > 0 && todayHRV > 0 {
            let ratio = todayHRV / baselineHRV
            if ratio >= 1.1 { analysis.hrvComponent = 0 }
            else if ratio >= 0.95 { analysis.hrvComponent = 4 }
            else if ratio >= 0.85 { analysis.hrvComponent = 10 }
            else if ratio >= 0.75 { analysis.hrvComponent = 18 }
            else { analysis.hrvComponent = 25 }
            let percentChange = (ratio - 1.0) * 100
            detailParts.append("HRV \(percentChange >= 0 ? "+" : "")\(String(format: "%.0f", percentChange))% vs baseline")
        } else if todayHRV > 0 {
            if todayHRV >= 50 { analysis.hrvComponent = 4 }
            else if todayHRV >= 30 { analysis.hrvComponent = 12 }
            else { analysis.hrvComponent = 22 }
            detailParts.append("HRV \(Int(todayHRV)) ms (no baseline)")
        }

        // --- RHR Component (20 pts) ---
        let todayRHR = resolvedTodayValue(
            primary: Double(today.restingHeartRate),
            today: today,
            history: history
        ) { Double($0.restingHeartRate) }
        let baselineRHR = baselineValue(today: today, history: history) { Double($0.restingHeartRate) }
        if baselineRHR > 0 && todayRHR > 0 {
            let elevation = todayRHR - baselineRHR
            if elevation <= -2 { analysis.rhrComponent = 0 }
            else if elevation <= 2 { analysis.rhrComponent = 4 }
            else if elevation <= 5 { analysis.rhrComponent = 10 }
            else if elevation <= 10 { analysis.rhrComponent = 16 }
            else { analysis.rhrComponent = 20 }
            detailParts.append("RHR \(elevation >= 0 ? "+" : "")\(String(format: "%.0f", elevation)) bpm vs baseline")
        } else if todayRHR > 0 {
            if todayRHR <= 55 { analysis.rhrComponent = 0 }
            else if todayRHR <= 65 { analysis.rhrComponent = 6 }
            else if todayRHR <= 75 { analysis.rhrComponent = 12 }
            else { analysis.rhrComponent = 18 }
        }

        // --- Respiratory Rate Component (12 pts) ---
        let respRate = resolvedTodayValue(
            primary: today.respiratoryRate,
            today: today,
            history: history
        ) { $0.respiratoryRate }
        if respRate > 0 {
            if respRate >= 12 && respRate <= 16 { analysis.respiratoryComponent = 0 }
            else if respRate >= 10 && respRate <= 18 { analysis.respiratoryComponent = 4 }
            else if respRate >= 8 && respRate <= 20 { analysis.respiratoryComponent = 8 }
            else { analysis.respiratoryComponent = 12 }
        }

        // --- Temperature Component (10 pts) ---
        let wristTemp = today.wristTemperature
        if wristTemp != 0 {
            let absTemp = abs(wristTemp)
            if absTemp <= 0.3 { analysis.temperatureComponent = 0 }
            else if absTemp <= 0.7 { analysis.temperatureComponent = 3 }
            else if absTemp <= 1.2 { analysis.temperatureComponent = 7 }
            else { analysis.temperatureComponent = 10 }
        }

        // --- Disturbance Component (13 pts) ---
        let awakeMinutes = today.awakeTime * 60
        let wakeups = today.estimatedWakeups
        if awakeMinutes > 0 || wakeups > 0 {
            var distScore: Double = 0
            if awakeMinutes <= 10 { distScore += 0 }
            else if awakeMinutes <= 20 { distScore += 3 }
            else if awakeMinutes <= 30 { distScore += 5 }
            else if awakeMinutes <= 45 { distScore += 7 }
            else { distScore += 8 }
            if wakeups <= 1 { distScore += 0 }
            else if wakeups <= 2 { distScore += 1 }
            else if wakeups <= 3 { distScore += 3 }
            else { distScore += 5 }
            analysis.disturbanceComponent = distScore
        }

        // --- Sleep Architecture Component (10 pts) - NEW ---
        // Evaluates whether sleep stage proportions indicate stress
        let deepPercent = today.deepSleepPercent
        let remPercent = today.remSleepPercent
        if today.sleepHours > 0 {
            var archScore: Double = 0
            // Low deep sleep indicates physical stress / cortisol disruption
            if deepPercent < 10 { archScore += 5 }
            else if deepPercent < 13 { archScore += 3 }
            else if deepPercent < 15 { archScore += 1 }
            // Low REM indicates cognitive/emotional stress
            if remPercent < 15 { archScore += 5 }
            else if remPercent < 18 { archScore += 3 }
            else if remPercent < 20 { archScore += 1 }
            analysis.sleepArchitectureComponent = min(10, archScore)
        }

        // --- Recovery Index Component (10 pts) - NEW ---
        // Composite signal: how well your body recovered during sleep
        if today.sleepHours > 0 {
            var recoveryStress: Double = 0
            // Sleep efficiency below 85% suggests restlessness
            let efficiency = today.sleepEfficiency
            if efficiency < 75 { recoveryStress += 4 }
            else if efficiency < 80 { recoveryStress += 3 }
            else if efficiency < 85 { recoveryStress += 1.5 }
            // Sleep latency > 30 min indicates trouble relaxing
            let latency = today.sleepOnsetLatency
            if latency > 45 { recoveryStress += 3 }
            else if latency > 30 { recoveryStress += 2 }
            else if latency > 20 { recoveryStress += 1 }
            // Short sleep relative to need
            let need = today.personalizedSleepNeed > 0 ? today.personalizedSleepNeed : 8.0
            let durationRatio = today.sleepHours / need
            if durationRatio < 0.7 { recoveryStress += 3 }
            else if durationRatio < 0.8 { recoveryStress += 2 }
            else if durationRatio < 0.9 { recoveryStress += 1 }
            analysis.recoveryIndexComponent = min(10, recoveryStress)
        }

        // --- Final Score ---
        let rawScore = analysis.hrvComponent + analysis.rhrComponent +
                       analysis.respiratoryComponent + analysis.temperatureComponent +
                       analysis.disturbanceComponent + analysis.sleepArchitectureComponent +
                       analysis.recoveryIndexComponent
        analysis.score = min(100, max(0, Int(rawScore)))
        analysis.level = SleepStressAnalysis.levelFrom(score: analysis.score)

        // Generate interpretation
        switch analysis.level {
        case .low:
            analysis.interpretation = "Your body was relaxed during sleep. Low physiological stress indicates excellent recovery."
        case .moderate:
            analysis.interpretation = "Moderate stress detected overnight. Consider limiting stimulants and optimizing your sleep environment."
        case .high:
            analysis.interpretation = "Elevated stress markers during sleep. Your body may be fighting illness, overtraining, or under significant strain."
        case .elevated:
            analysis.interpretation = "High physiological stress overnight. Prioritize a rest day and active recovery protocols."
        }

        // Build detailed breakdown
        analysis.detailedBreakdown = detailParts.joined(separator: " | ")

        return analysis
    }

    // MARK: - Sleep Performance Score (THE single score: 0-100)
    //
    // Comprehensive sleep score inspired by Whoop 5.0 methodology:
    // - Duration vs Need: 28pts (did you get enough sleep?)
    // - Deep Sleep Quality: 15pts (physical recovery)
    // - REM Sleep Quality: 15pts (cognitive/emotional recovery)
    // - Sleep Efficiency: 10pts (time actually sleeping vs in bed)
    // - Consistency: 8pts (regular schedule = better circadian rhythm)
    // - Circadian Alignment: 6pts (sleeping at the right time)
    // - Sleep Latency: 5pts (falling asleep efficiently)
    // - Restorative Balance: 5pts (deep+REM combined)
    // - Physiological Recovery: 8pts (HRV/RHR signals during sleep)

    func calculateSleepPerformanceScore(
        sleepHours: Double,
        sleepNeed: Double,
        deepSleepPercent: Double,
        remSleepPercent: Double,
        sleepEfficiency: Double,
        consistencyScore: Double,
        sleepLatency: Double = 0,
        bedtimeHour: Int = 0,
        bedtimeMinute: Int = 0,
        overnightHRV: Double = 0,
        baselineHRV: Double = 0,
        restingHR: Double = 0,
        baselineRHR: Double = 0
    ) -> Int {
        guard sleepNeed > 0 else { return 0 }
        var score: Double = 0

        // 1. Duration vs Need (28 points) — continuous scaling
        let durationRatio = sleepHours / sleepNeed
        if durationRatio >= 1.0 {
            // Met or exceeded need — slight bonus for over-sleeping up to 110%
            let overBonus = min(durationRatio - 1.0, 0.1) * 20 // up to 2 bonus pts
            score += 28 + overBonus
        } else {
            // Continuous penalty: 90% = 24pts, 80% = 20pts, 70% = 15pts, etc.
            score += max(0, durationRatio * 28)
        }

        // 2. Deep Sleep Quality (15 points) — optimal 15-25%
        if deepSleepPercent >= 15 && deepSleepPercent <= 25 {
            score += 15
        } else if deepSleepPercent >= 13 && deepSleepPercent <= 28 {
            score += 12
        } else if deepSleepPercent >= 10 && deepSleepPercent <= 32 {
            score += 8
        } else if deepSleepPercent > 0 {
            let distance = min(abs(deepSleepPercent - 20), 20)
            score += max(0, 15 - distance)
        }

        // 3. REM Sleep Quality (15 points) — optimal 20-25%
        if remSleepPercent >= 20 && remSleepPercent <= 25 {
            score += 15
        } else if remSleepPercent >= 18 && remSleepPercent <= 28 {
            score += 12
        } else if remSleepPercent >= 14 && remSleepPercent <= 32 {
            score += 8
        } else if remSleepPercent > 0 {
            let distance = min(abs(remSleepPercent - 22.5), 22.5)
            score += max(0, 15 - distance)
        }

        // 4. Sleep Efficiency (10 points) — continuous scaling
        if sleepEfficiency >= 95 { score += 10 }
        else if sleepEfficiency >= 90 { score += 9 }
        else if sleepEfficiency >= 85 { score += 7.5 }
        else if sleepEfficiency >= 80 { score += 6 }
        else if sleepEfficiency >= 75 { score += 4 }
        else { score += max(0, sleepEfficiency / 20) }

        // 5. Consistency (8 points)
        score += (consistencyScore / 100.0) * 8

        // 6. Circadian Alignment (6 points) — optimal bedtime 9-11 PM
        if bedtimeHour > 0 || bedtimeMinute > 0 {
            let bedDecimal = Double(bedtimeHour) + Double(bedtimeMinute) / 60.0
            let adjustedBedtime = bedtimeHour < 6 ? bedDecimal + 24.0 : bedDecimal
            if adjustedBedtime >= 21.0 && adjustedBedtime <= 23.0 { score += 6 }
            else if adjustedBedtime >= 20.5 && adjustedBedtime <= 23.5 { score += 5 }
            else if adjustedBedtime >= 20.0 && adjustedBedtime <= 24.0 { score += 4 }
            else if adjustedBedtime >= 19.0 && adjustedBedtime <= 25.0 { score += 2.5 }
            else { score += 1 }
        } else {
            score += 3 // neutral if no bedtime data
        }

        // 7. Sleep Latency (5 points) — optimal 10-20 min
        if sleepLatency > 0 {
            if sleepLatency >= 10 && sleepLatency <= 20 { score += 5 }
            else if sleepLatency >= 5 && sleepLatency <= 30 { score += 4 }
            else if sleepLatency >= 2 && sleepLatency <= 45 { score += 2.5 }
            else { score += 1 }
        } else {
            score += 2.5 // neutral if no latency data
        }

        // 8. Restorative Balance (5 points) — deep+REM should be 35-50%
        let restorativePercent = deepSleepPercent + remSleepPercent
        if restorativePercent >= 35 && restorativePercent <= 50 { score += 5 }
        else if restorativePercent >= 30 && restorativePercent <= 55 { score += 3.5 }
        else if restorativePercent >= 25 { score += 2 }
        else { score += max(0, restorativePercent / 10) }

        // 9. Physiological Recovery (8 points) — HRV/RHR signals
        var physioScore: Double = 0
        if baselineHRV > 0 && overnightHRV > 0 {
            let hrvRatio = overnightHRV / baselineHRV
            if hrvRatio >= 1.05 { physioScore += 4 }
            else if hrvRatio >= 0.95 { physioScore += 3 }
            else if hrvRatio >= 0.85 { physioScore += 2 }
            else if hrvRatio >= 0.75 { physioScore += 1 }
        } else {
            physioScore += 2 // neutral
        }
        if baselineRHR > 0 && restingHR > 0 {
            let rhrDiff = restingHR - baselineRHR
            if rhrDiff <= -2 { physioScore += 4 }       // Below baseline = well recovered
            else if rhrDiff <= 2 { physioScore += 3 }    // Normal range
            else if rhrDiff <= 5 { physioScore += 1.5 }  // Slightly elevated
            else { physioScore += 0.5 }                   // Elevated
        } else {
            physioScore += 2 // neutral
        }
        score += min(8, physioScore)

        return min(100, max(0, Int(score)))
    }

    // MARK: - Sleep Efficiency Score (0-10) — used by biometrics section

    func calculateSleepEfficiencyScore(today: HealthMetrics?, history: [HealthMetrics]) -> Int {
        guard let today else { return 0 }

        var score: Double = 0

        let efficiency = today.sleepEfficiency
        let efficiencyPoints: Double
        switch efficiency {
        case 90...: efficiencyPoints = 4.0
        case 85..<90: efficiencyPoints = 3.0
        case 80..<85: efficiencyPoints = 2.0
        case 75..<80: efficiencyPoints = 1.0
        default: efficiencyPoints = max(0.3, efficiency / 100 * 4.0)
        }
        score += efficiencyPoints

        let deepPercent = today.sleepHours > 0 ? (today.deepSleepHours / today.sleepHours) * 100 : 0
        let remPercent = today.sleepHours > 0 ? (today.remSleepHours / today.sleepHours) * 100 : 0
        score += stageScore(percent: deepPercent, idealLow: 15, idealHigh: 25, maxPoints: 1.5)
        score += stageScore(percent: remPercent, idealLow: 20, idealHigh: 25, maxPoints: 1.5)

        let baselineHRV = baselineValue(today: today, history: history) { m in
            let overnight = m.overnightHRVAvg
            return overnight > 0 ? overnight : m.hrv
        }
        let todayHRV = today.overnightHRVAvg > 0 ? today.overnightHRVAvg : today.hrv
        if baselineHRV > 0, todayHRV > 0 {
            let ratio = todayHRV / baselineHRV
            if ratio >= 1.05 { score += 2.0 }
            else if ratio >= 0.95 { score += 1.5 }
            else if ratio >= 0.85 { score += 1.0 }
            else if ratio >= 0.75 { score += 0.5 }
        } else if todayHRV > 0 {
            score += 1.0
        }

        let baselineRHR = baselineValue(today: today, history: history) { Double($0.restingHeartRate) }
        let todayRHR = Double(today.restingHeartRate)
        if baselineRHR > 0, todayRHR > 0 {
            if todayRHR <= baselineRHR + 1 { score += 1.0 }
            else if todayRHR <= baselineRHR + 5 { score += 0.5 }
        } else if todayRHR > 0 {
            if todayRHR <= 60 { score += 1.0 }
            else if todayRHR <= 70 { score += 0.7 }
            else if todayRHR <= 80 { score += 0.4 }
        }

        if today.sleepOnsetLatency > 30 { score -= 0.5 }
        if today.awakeTime > 0.75 { score -= 0.5 }

        return max(0, min(10, Int(score.rounded())))
    }

    // MARK: - 30-Day Averages for Comparison

    func thirtyDayAverages(from metrics: [HealthMetrics]) -> (deep: Double, rem: Double, light: Double, total: Double, efficiency: Double) {
        let sorted = metrics.sorted { $0.date > $1.date }
        let last30 = sorted.prefix(30).filter { $0.sleepHours > 0 }
        guard !last30.isEmpty else { return (0, 0, 0, 0, 0) }

        let count = Double(last30.count)
        let avgDeep = last30.reduce(0.0) { $0 + $1.deepSleepPercent } / count
        let avgREM = last30.reduce(0.0) { $0 + $1.remSleepPercent } / count
        let avgLight = last30.reduce(0.0) { $0 + $1.lightSleepPercent } / count
        let avgTotal = last30.reduce(0.0) { $0 + $1.sleepHours } / count
        let avgEfficiency = last30.reduce(0.0) { $0 + $1.sleepEfficiency } / count

        return (avgDeep, avgREM, avgLight, avgTotal, avgEfficiency)
    }

    // MARK: - Public Baseline Helpers (for external callers)

    func baselineHRVValue(today: HealthMetrics, history: [HealthMetrics]) -> Double {
        baselineValue(today: today, history: history) { m in
            m.overnightHRVAvg > 0 ? m.overnightHRVAvg : m.hrv
        }
    }

    func baselineRHRValue(today: HealthMetrics, history: [HealthMetrics]) -> Double {
        baselineValue(today: today, history: history) { Double($0.restingHeartRate) }
    }

    // MARK: - Private Helpers

    private func stageScore(percent: Double, idealLow: Double, idealHigh: Double, maxPoints: Double) -> Double {
        guard percent > 0 else { return 0 }
        if percent >= idealLow && percent <= idealHigh {
            return maxPoints
        }
        let idealMid = (idealLow + idealHigh) / 2
        let distance = abs(percent - idealMid)
        let penalty = min(maxPoints, (distance / idealMid) * maxPoints)
        return max(0, maxPoints - penalty)
    }

    private func resolvedTodayValue(
        primary: Double,
        today: HealthMetrics,
        history: [HealthMetrics],
        extractor: (HealthMetrics) -> Double
    ) -> Double {
        guard primary <= 0 else { return primary }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: today.date)

        let nearbyValues = history
            .filter { metric in
                let metricStart = calendar.startOfDay(for: metric.date)
                let dayDiff = abs(calendar.dateComponents([.day], from: todayStart, to: metricStart).day ?? Int.max)
                return dayDiff <= 1
            }
            .sorted { lhs, rhs in
                abs(lhs.date.timeIntervalSince(today.date)) < abs(rhs.date.timeIntervalSince(today.date))
            }
            .map(extractor)
            .filter { $0 > 0 }

        if let nearby = nearbyValues.first {
            return nearby
        }

        return history
            .sorted { $0.date > $1.date }
            .map(extractor)
            .first(where: { $0 > 0 }) ?? 0
    }

    private func baselineValue(
        today: HealthMetrics,
        history: [HealthMetrics],
        value: (HealthMetrics) -> Double
    ) -> Double {
        let samples = history
            .filter { metrics in
            !Calendar.current.isDate(metrics.date, inSameDayAs: today.date)
            }
            .sorted { $0.date > $1.date }
        let values = samples.map(value).filter { $0 > 0 }
        let recentValues = Array(values.prefix(7))
        guard !recentValues.isEmpty else { return 0 }
        return recentValues.reduce(0, +) / Double(recentValues.count)
    }

    // MARK: - Insight Generation

    func generateInsights(
        todayMetrics: HealthMetrics?,
        weekHistory: [HealthMetrics],
        sleepDebt: Double,
        consistencyScore: Double
    ) -> [SleepInsight] {
        var insights: [SleepInsight] = []

        guard let today = todayMetrics else {
            return [SleepInsight(
                type: .info,
                title: "No Sleep Data",
                message: "We don't have sleep data yet. Make sure your Apple Watch tracks your sleep.",
                priority: 1
            )]
        }

        // Sleep debt insight
        if sleepDebt > 10 {
            insights.append(SleepInsight(
                type: .warning,
                title: "High Sleep Debt",
                message: "You've accumulated \(String(format: "%.1f", sleepDebt))h of sleep debt. Go to bed 30-60 min earlier this week.",
                priority: 1
            ))
        } else if sleepDebt > 5 {
            insights.append(SleepInsight(
                type: .info,
                title: "Moderate Sleep Debt",
                message: "Your sleep debt is \(String(format: "%.1f", sleepDebt))h. An extra 15-30 min of sleep daily can help.",
                priority: 2
            ))
        }

        // Consistency insight
        if consistencyScore < 60 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Improve Consistency",
                message: "Your bedtime varies significantly. A consistent schedule can improve sleep quality by up to 40 min of REM.",
                priority: 2
            ))
        } else if consistencyScore >= 85 {
            insights.append(SleepInsight(
                type: .success,
                title: "Excellent Consistency",
                message: "Your schedule is very consistent — this supports better recovery and daytime energy.",
                priority: 5
            ))
        }

        // Deep sleep insight
        let deepPercent = today.deepSleepPercent
        if deepPercent < 13 && today.sleepHours > 0 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Low Deep Sleep",
                message: "Deep sleep was \(String(format: "%.0f", deepPercent))%. Avoid alcohol and heavy meals 3h before bed.",
                priority: 3
            ))
        } else if deepPercent >= 18 {
            insights.append(SleepInsight(
                type: .success,
                title: "Great Deep Sleep",
                message: "\(String(format: "%.0f", deepPercent))% deep sleep — excellent for physical recovery and immune function.",
                priority: 5
            ))
        }

        // REM insight
        let remPercent = today.remSleepPercent
        if remPercent < 18 && today.sleepHours > 0 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Low REM Sleep",
                message: "REM was \(String(format: "%.0f", remPercent))%. Consistent wake times and limiting alcohol can boost REM.",
                priority: 3
            ))
        }

        // Restorative sleep
        let restorative = today.restorativeSleepPercent
        if restorative >= 40 && restorative <= 50 {
            insights.append(SleepInsight(
                type: .success,
                title: "Optimal Restorative Sleep",
                message: "\(String(format: "%.0f", restorative))% of your sleep was restorative (Deep + REM). Right in the sweet spot.",
                priority: 5
            ))
        } else if restorative < 30 && today.sleepHours > 0 {
            insights.append(SleepInsight(
                type: .warning,
                title: "Low Restorative Sleep",
                message: "Only \(String(format: "%.0f", restorative))% restorative sleep. Aim for 40-50% (Deep + REM combined).",
                priority: 2
            ))
        }

        // Duration insight
        let need = today.personalizedSleepNeed > 0 ? today.personalizedSleepNeed : personalizedSleepNeed
        if today.sleepHours < need * 0.85 {
            let deficit = need - today.sleepHours
            insights.append(SleepInsight(
                type: .warning,
                title: "Short Sleep",
                message: "You got \(String(format: "%.1f", today.sleepHours))h but needed \(String(format: "%.1f", need))h — \(String(format: "%.1f", deficit))h short.",
                priority: 2
            ))
        }

        // Positive reinforcement
        if today.sleepHours >= 7 && today.sleepHours <= 9 && deepPercent >= 15 && remPercent >= 18 {
            insights.append(SleepInsight(
                type: .success,
                title: "Great Sleep Last Night",
                message: "You hit your targets with balanced stages. Keep it up!",
                priority: 4
            ))
        }

        // Sleep efficiency insight
        if today.sleepEfficiency < 85 && today.sleepHours > 0 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Improve Efficiency",
                message: "\(String(format: "%.0f", 100 - today.sleepEfficiency))% of time in bed was spent awake. Go to bed only when sleepy.",
                priority: 3
            ))
        }

        return insights.sorted { $0.priority < $1.priority }
    }

    // MARK: - Refresh All Analytics

    func refreshAnalytics(with metrics: [HealthMetrics], todaysMetrics: HealthMetrics?) {
        let metricsWithSleep = metrics.filter { $0.sleepHours > 0 }

        // Sleep debt (fixed rolling 14-day calculation)
        let debtResult = calculateSleepDebt(from: metricsWithSleep)
        sleepDebtTotal = debtResult.total
        sleepDebtHistory = debtResult.history
        weeklySleepDebt = calculateWeeklySleepDebt(from: metricsWithSleep)

        sleepConsistencyScore = calculateConsistencyScore(from: metricsWithSleep)

        if let today = todaysMetrics {
            let strain = calculateActivityStrain(
                activeCalories: today.activeCalories,
                activeMinutes: Int(today.activeMinutes),
                workoutCount: Int(today.workoutCount)
            )
            personalizedSleepNeed = calculatePersonalizedSleepNeed(
                baselineNeed: 8.0,
                activityStrain: strain
            )

            sleepNeededTonight = calculateSleepNeededTonight(
                baseNeed: personalizedSleepNeed,
                currentDebt: sleepDebtTotal
            )

            let bHRV = baselineValue(today: today, history: metrics) { m in
                m.overnightHRVAvg > 0 ? m.overnightHRVAvg : m.hrv
            }
            let bRHR = baselineValue(today: today, history: metrics) { Double($0.restingHeartRate) }

            sleepPerformanceScore = calculateSleepPerformanceScore(
                sleepHours: today.sleepHours,
                sleepNeed: personalizedSleepNeed,
                deepSleepPercent: today.deepSleepPercent,
                remSleepPercent: today.remSleepPercent,
                sleepEfficiency: today.sleepEfficiency,
                consistencyScore: sleepConsistencyScore,
                sleepLatency: today.sleepOnsetLatency,
                bedtimeHour: Int(today.bedtimeHour),
                bedtimeMinute: Int(today.bedtimeMinute),
                overnightHRV: today.overnightHRVAvg > 0 ? today.overnightHRVAvg : today.hrv,
                baselineHRV: bHRV,
                restingHR: Double(today.restingHeartRate),
                baselineRHR: bRHR
            )

            restorativeSleepPercent = calculateRestorativeSleep(today: today)

            // Sleep stress analysis
            sleepStressAnalysis = calculateSleepStress(
                today: today,
                history: metrics
            )
        }

        recommendedBedtimeString = calculateRecommendedBedtime(
            from: metricsWithSleep,
            sleepNeed: sleepNeededTonight,
            sleepDebt: sleepDebtTotal
        )

        currentInsights = generateInsights(
            todayMetrics: todaysMetrics,
            weekHistory: Array(metricsWithSleep.prefix(7)),
            sleepDebt: sleepDebtTotal,
            consistencyScore: sleepConsistencyScore
        )
    }
}
