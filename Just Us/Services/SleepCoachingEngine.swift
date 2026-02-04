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

// MARK: - Sleep Coaching Engine

/// Advanced sleep analysis engine inspired by Whoop methodology
@MainActor
class SleepCoachingEngine: ObservableObject {
    static let shared = SleepCoachingEngine()

    // MARK: - Published State
    @Published private(set) var sleepDebtTotal: Double = 0
    @Published private(set) var sleepConsistencyScore: Double = 0
    @Published private(set) var personalizedSleepNeed: Double = 8.0
    @Published private(set) var sleepPerformanceScore: Int = 0
    @Published private(set) var currentInsights: [SleepInsight] = []

    private init() {}

    // MARK: - Sleep Debt Calculation

    /// Calculate cumulative sleep debt over 30 days with exponential decay
    /// Older debt matters less - approximately 10% decay per day
    func calculateSleepDebt(from metrics: [HealthMetrics]) -> Double {
        let sortedMetrics = metrics.sorted { $0.date > $1.date }
        let last30Days = Array(sortedMetrics.prefix(30))
        var totalDebt: Double = 0

        for (index, metric) in last30Days.enumerated() {
            let need = metric.personalizedSleepNeed > 0 ? metric.personalizedSleepNeed : 8.0
            let actual = metric.sleepHours
            let dailyDebt = max(0, need - actual)

            // Apply exponential decay factor (older debt matters less)
            let decayFactor = exp(-0.1 * Double(index))
            totalDebt += dailyDebt * decayFactor
        }

        return totalDebt
    }

    /// Calculate rolling 7-day sleep debt (more immediate measure)
    func calculateWeeklySleepDebt(from metrics: [HealthMetrics]) -> Double {
        let sortedMetrics = metrics.sorted { $0.date > $1.date }
        let last7Days = Array(sortedMetrics.prefix(7))

        return last7Days.reduce(0) { total, metric in
            let need = metric.personalizedSleepNeed > 0 ? metric.personalizedSleepNeed : 8.0
            return total + max(0, need - metric.sleepHours)
        }
    }

    // MARK: - Sleep Consistency Scoring

    /// Calculate consistency based on bedtime/wake time regularity
    /// Score 0-100 where higher = more consistent
    func calculateConsistencyScore(from metrics: [HealthMetrics]) -> Double {
        let sortedMetrics = metrics.sorted { $0.date > $1.date }
        let last14Days = Array(sortedMetrics.prefix(14))
        guard last14Days.count >= 7 else { return 50.0 }

        // Calculate bedtimes in minutes from midnight (handling overnight)
        let bedtimes = last14Days.compactMap { metric -> Double? in
            let hour = Double(metric.bedtimeHour)
            let minute = Double(metric.bedtimeMinute)
            guard hour > 0 || minute > 0 else { return nil }
            // Normalize to minutes from midnight (handle crossing midnight)
            var minutes = hour * 60 + minute
            if hour < 12 { minutes += 24 * 60 } // After midnight, add 24 hours
            return minutes
        }

        let wakeTimes = last14Days.compactMap { metric -> Double? in
            let hour = Double(metric.wakeHour)
            let minute = Double(metric.wakeMinute)
            guard hour > 0 || minute > 0 else { return nil }
            return hour * 60 + minute
        }

        guard bedtimes.count >= 5, wakeTimes.count >= 5 else { return 50.0 }

        // Calculate average and standard deviation
        let avgBedtime = bedtimes.reduce(0, +) / Double(bedtimes.count)
        let avgWakeTime = wakeTimes.reduce(0, +) / Double(wakeTimes.count)

        let bedtimeVariance = bedtimes.map { pow($0 - avgBedtime, 2) }.reduce(0, +) / Double(bedtimes.count)
        let wakeVariance = wakeTimes.map { pow($0 - avgWakeTime, 2) }.reduce(0, +) / Double(wakeTimes.count)

        let bedtimeStdDev = sqrt(bedtimeVariance)
        let wakeStdDev = sqrt(wakeVariance)

        // Score: Lower deviation = higher score
        // Perfect consistency (0 min deviation) = 100
        // 30 min deviation = ~85
        // 60 min deviation = ~70
        // 120 min deviation = ~40
        let avgDeviation = (bedtimeStdDev + wakeStdDev) / 2
        let score = max(0, min(100, 100 - (avgDeviation / 2)))

        return score
    }

    /// Get average bedtime deviation in minutes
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

    /// Calculate personalized sleep need based on activity strain and age
    func calculatePersonalizedSleepNeed(
        baselineNeed: Double = 8.0,
        activityStrain: Double,
        age: Int = 30
    ) -> Double {
        var need = baselineNeed

        // Adjust for activity strain (0-100 scale)
        // High strain days need more sleep for recovery
        if activityStrain > 80 {
            need += 1.0  // +1 hour for very high strain
        } else if activityStrain > 60 {
            need += 0.5  // +30 min for high strain
        } else if activityStrain > 40 {
            need += 0.25 // +15 min for moderate strain
        }

        // Age adjustment
        if age < 18 {
            need += 1.0  // Teens need more
        } else if age > 65 {
            need -= 0.5  // Older adults may need slightly less
        }

        return min(max(need, 6.0), 10.0) // Clamp between 6-10 hours
    }

    /// Calculate activity strain from workout data
    func calculateActivityStrain(
        activeCalories: Double,
        activeMinutes: Int,
        workoutCount: Int
    ) -> Double {
        // Simple strain calculation based on activity metrics
        var strain: Double = 0

        // Active calories contribution (typical range 200-800 kcal)
        strain += min((activeCalories / 800.0) * 40, 40)

        // Active minutes contribution (typical range 30-120 min)
        strain += min((Double(activeMinutes) / 120.0) * 40, 40)

        // Workout count contribution
        strain += min(Double(workoutCount) * 10, 20)

        return min(strain, 100)
    }

    // MARK: - Overnight HRV Analysis

    /// Correlate overnight HRV with sleep quality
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

        // Determine trend and interpretation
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

        // Correlate with deep sleep
        if sleepStages.deep > 1.5 && ratio > 0.95 {
            analysis.deepSleepCorrelation = .positive
        } else if sleepStages.deep < 1.0 && ratio < 0.85 {
            analysis.deepSleepCorrelation = .negative
        } else {
            analysis.deepSleepCorrelation = .neutral
        }

        return analysis
    }

    // MARK: - Sleep Performance Score

    /// Calculate overall sleep performance score (0-100)
    func calculateSleepPerformanceScore(
        sleepHours: Double,
        sleepNeed: Double,
        deepSleepPercent: Double,
        remSleepPercent: Double,
        sleepEfficiency: Double,
        consistencyScore: Double
    ) -> Int {
        var score: Double = 0

        // Duration component (40 points)
        let durationRatio = sleepHours / sleepNeed
        if durationRatio >= 1.0 {
            score += 40
        } else if durationRatio >= 0.9 {
            score += 35
        } else if durationRatio >= 0.8 {
            score += 28
        } else if durationRatio >= 0.7 {
            score += 20
        } else {
            score += max(0, durationRatio * 30)
        }

        // Deep sleep component (20 points) - optimal 15-20%
        if deepSleepPercent >= 15 && deepSleepPercent <= 25 {
            score += 20
        } else if deepSleepPercent >= 13 || deepSleepPercent <= 28 {
            score += 15
        } else {
            score += max(0, 10 - abs(17.5 - deepSleepPercent))
        }

        // REM sleep component (20 points) - optimal 20-25%
        if remSleepPercent >= 20 && remSleepPercent <= 25 {
            score += 20
        } else if remSleepPercent >= 18 || remSleepPercent <= 28 {
            score += 15
        } else {
            score += max(0, 10 - abs(22.5 - remSleepPercent))
        }

        // Efficiency component (10 points) - optimal >90%
        if sleepEfficiency >= 90 {
            score += 10
        } else if sleepEfficiency >= 85 {
            score += 8
        } else if sleepEfficiency >= 80 {
            score += 6
        } else {
            score += max(0, sleepEfficiency / 15)
        }

        // Consistency component (10 points)
        score += consistencyScore / 10

        return min(100, max(0, Int(score)))
    }

    // MARK: - Sleep Efficiency Score (0-10)

    /// Efficiency score blending sleep efficiency, stages, and heart recovery (0-10).
    func calculateSleepEfficiencyScore(today: HealthMetrics?, history: [HealthMetrics]) -> Int {
        guard let today else { return 0 }

        var score: Double = 0

        // 1) Efficiency ratio (0-4)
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

        // 2) Sleep stages balance (0-3)
        let deepPercent = today.sleepHours > 0 ? (today.deepSleepHours / today.sleepHours) * 100 : 0
        let remPercent = today.sleepHours > 0 ? (today.remSleepHours / today.sleepHours) * 100 : 0
        score += stageScore(percent: deepPercent, idealLow: 15, idealHigh: 25, maxPoints: 1.5)
        score += stageScore(percent: remPercent, idealLow: 20, idealHigh: 25, maxPoints: 1.5)

        // 3) Heart recovery (0-2)
        let baselineHRV = baselineValue(
            today: today,
            history: history,
            value: { metrics in
                let overnight = metrics.overnightHRVAvg
                return overnight > 0 ? overnight : metrics.hrv
            }
        )
        let todayHRV = today.overnightHRVAvg > 0 ? today.overnightHRVAvg : today.hrv
        if baselineHRV > 0, todayHRV > 0 {
            let ratio = todayHRV / baselineHRV
            if ratio >= 1.05 {
                score += 2.0
            } else if ratio >= 0.95 {
                score += 1.5
            } else if ratio >= 0.85 {
                score += 1.0
            } else if ratio >= 0.75 {
                score += 0.5
            }
        } else if todayHRV > 0 {
            score += 1.0
        }

        // 4) Resting heart rate signal (0-1)
        let baselineRHR = baselineValue(
            today: today,
            history: history,
            value: { Double($0.restingHeartRate) }
        )
        let todayRHR = Double(today.restingHeartRate)
        if baselineRHR > 0, todayRHR > 0 {
            if todayRHR <= baselineRHR + 1 {
                score += 1.0
            } else if todayRHR <= baselineRHR + 5 {
                score += 0.5
            }
        } else if todayRHR > 0 {
            if todayRHR <= 60 {
                score += 1.0
            } else if todayRHR <= 70 {
                score += 0.7
            } else if todayRHR <= 80 {
                score += 0.4
            }
        }

        // 5) Penalties for fragmentation
        if today.sleepOnsetLatency > 30 {
            score -= 0.5
        }
        if today.awakeTime > 0.75 { // >45 min awake
            score -= 0.5
        }

        return max(0, min(10, Int(score.rounded())))
    }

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

    private func baselineValue(
        today: HealthMetrics,
        history: [HealthMetrics],
        value: (HealthMetrics) -> Double
    ) -> Double {
        let samples = history.filter { metrics in
            !Calendar.current.isDate(metrics.date, inSameDayAs: today.date)
        }
        let recent = Array(samples.prefix(7))
        let values = recent.map(value).filter { $0 > 0 }
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    // MARK: - Insight Generation

    /// Generate contextual sleep insights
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
                message: "You've accumulated \(String(format: "%.1f", sleepDebt)) hours of sleep debt. Consider going to bed 30-60 minutes earlier this week.",
                priority: 1
            ))
        } else if sleepDebt > 5 {
            insights.append(SleepInsight(
                type: .info,
                title: "Moderate Sleep Debt",
                message: "Your sleep debt is \(String(format: "%.1f", sleepDebt)) hours. An extra 15-30 minutes of sleep daily can help.",
                priority: 2
            ))
        }

        // Consistency insight
        if consistencyScore < 60 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Improve Sleep Consistency",
                message: "Your bedtime varies significantly. Try setting a consistent bedtime alarm to improve sleep quality.",
                priority: 2
            ))
        } else if consistencyScore >= 85 {
            insights.append(SleepInsight(
                type: .success,
                title: "Excellent Consistency",
                message: "Your sleep schedule is very consistent. This supports better sleep quality and daytime energy.",
                priority: 5
            ))
        }

        // Deep sleep insight
        let deepPercent = today.sleepHours > 0 ? (today.deepSleepHours / today.sleepHours) * 100 : 0
        if deepPercent < 13 && today.sleepHours > 0 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Low Deep Sleep",
                message: "Your deep sleep was \(String(format: "%.0f", deepPercent))%. Avoid alcohol and late meals to improve deep sleep.",
                priority: 3
            ))
        } else if deepPercent >= 18 {
            insights.append(SleepInsight(
                type: .success,
                title: "Great Deep Sleep",
                message: "You got \(String(format: "%.0f", deepPercent))% deep sleep - excellent for physical recovery!",
                priority: 5
            ))
        }

        // REM insight
        let remPercent = today.sleepHours > 0 ? (today.remSleepHours / today.sleepHours) * 100 : 0
        if remPercent < 18 && today.sleepHours > 0 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Low REM Sleep",
                message: "REM sleep was \(String(format: "%.0f", remPercent))%. Maintain a consistent wake time and limit alcohol to improve REM cycles.",
                priority: 3
            ))
        }

        // Duration insight
        let need = today.personalizedSleepNeed > 0 ? today.personalizedSleepNeed : 8.0
        if today.sleepHours < need * 0.85 {
            let deficit = need - today.sleepHours
            insights.append(SleepInsight(
                type: .warning,
                title: "Short Sleep Duration",
                message: "You got \(String(format: "%.1f", today.sleepHours)) hours but needed \(String(format: "%.1f", need)). You're \(String(format: "%.1f", deficit)) hours short.",
                priority: 2
            ))
        }

        // Positive reinforcement
        if today.sleepHours >= 7 && today.sleepHours <= 9 && deepPercent >= 15 && remPercent >= 18 {
            insights.append(SleepInsight(
                type: .success,
                title: "Great Sleep Last Night",
                message: "You hit your sleep targets with balanced sleep stages. Keep it up!",
                priority: 4
            ))
        }

        // Sleep efficiency insight
        if today.sleepEfficiency < 85 && today.sleepHours > 0 {
            insights.append(SleepInsight(
                type: .tip,
                title: "Sleep Efficiency",
                message: "You spent \(String(format: "%.0f", 100 - today.sleepEfficiency))% of your time in bed awake. Try going to bed only when sleepy.",
                priority: 3
            ))
        }

        return insights.sorted { $0.priority < $1.priority }
    }

    // MARK: - Refresh All Analytics

    /// Update all sleep analytics for a user
    func refreshAnalytics(with metrics: [HealthMetrics], todaysMetrics: HealthMetrics?) {
        sleepDebtTotal = calculateSleepDebt(from: metrics)
        sleepConsistencyScore = calculateConsistencyScore(from: metrics)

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

            sleepPerformanceScore = calculateSleepPerformanceScore(
                sleepHours: today.sleepHours,
                sleepNeed: personalizedSleepNeed,
                deepSleepPercent: today.deepSleepPercent,
                remSleepPercent: today.remSleepPercent,
                sleepEfficiency: today.sleepEfficiency,
                consistencyScore: sleepConsistencyScore
            )
        }

        currentInsights = generateInsights(
            todayMetrics: todaysMetrics,
            weekHistory: Array(metrics.prefix(7)),
            sleepDebt: sleepDebtTotal,
            consistencyScore: sleepConsistencyScore
        )
    }
}
