import Foundation
import UserNotifications
import SwiftUI
import CoreData

// MARK: - Health Insight Types

/// Categories of insights the app can generate
enum InsightCategory: String, CaseIterable {
    // Personal Health
    case heartHealth = "HEART_HEALTH"
    case recovery = "RECOVERY"
    case sleep = "SLEEP"
    case activity = "ACTIVITY"
    case workout = "WORKOUT"
    case running = "RUNNING"
    case streak = "STREAK"
    case milestone = "MILESTONE"
    case warning = "WARNING"
    case sicknessAlert = "SICKNESS_ALERT"
    case morning = "MORNING_BRIEF"
    case evening = "EVENING_SUMMARY"
    
    // Couple Health
    case coupleSync = "COUPLE_SYNC"
    case coupleHealth = "COUPLE_HEALTH"
    case coupleSleep = "COUPLE_SLEEP"
    case coupleRecovery = "COUPLE_RECOVERY"
    case coupleActivity = "COUPLE_ACTIVITY"
    case coupleRunning = "COUPLE_RUNNING"
    case coupleChallenge = "COUPLE_CHALLENGE"
    case coupleGoal = "COUPLE_GOAL"
    case coupleStreak = "COUPLE_STREAK"
    case coupleMilestone = "COUPLE_MILESTONE"
    case partnerUpdate = "PARTNER_UPDATE"
}

/// Priority levels for insights
enum InsightPriority: Int, Comparable {
    case low = 1
    case medium = 2
    case high = 3
    case urgent = 4
    
    static func < (lhs: InsightPriority, rhs: InsightPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// A generated health insight ready for notification
struct HealthNotificationInsight: Identifiable {
    let id = UUID()
    let category: InsightCategory
    let priority: InsightPriority
    let title: String
    let body: String
    let emoji: String
    let actionable: Bool
    let data: [String: Any]?
    let generatedAt: Date
    
    init(
        category: InsightCategory,
        priority: InsightPriority,
        title: String,
        body: String,
        emoji: String = "💡",
        actionable: Bool = true,
        data: [String: Any]? = nil
    ) {
        self.category = category
        self.priority = priority
        self.title = title
        self.body = body
        self.emoji = emoji
        self.actionable = actionable
        self.data = data
        self.generatedAt = Date()
    }
}

// MARK: - Insight Notification Service

@MainActor
final class InsightNotificationService: ObservableObject {
    
    // MARK: - Singleton
    static let shared = InsightNotificationService(context: PersistenceController.shared.container.viewContext)
    
    // MARK: - Published Properties
    @Published var pendingInsights: [HealthNotificationInsight] = []
    @Published var notificationsEnabled = false
    @Published var lastAnalysisDate: Date?
    @Published var todaysInsightsCount = 0
    
    // MARK: - Private Properties
    private let viewContext: NSManagedObjectContext
    private var userDefaults = UserDefaults.standard
    
    // Thresholds for alerts
    private let highHRThreshold: Int16 = 100
    private let lowHRThreshold: Int16 = 45
    private let lowHRVThreshold: Double = 20
    private let highHRVThreshold: Double = 80
    private let lowBloodOxygenThreshold: Double = 94
    private let lowRecoveryThreshold: Double = 40
    private let goodRecoveryThreshold: Double = 70
    private let excellentRecoveryThreshold: Double = 85
    private let optimalSleepMin: Double = 7.0
    private let optimalSleepMax: Double = 9.0
    
    // Keys for UserDefaults
    private let lastMorningBriefKey = "lastMorningBriefDate"
    private let lastMorningBriefSentKey = "lastMorningBriefSentDate" // Track when we actually sent it
    private let lastEveningSummaryKey = "lastEveningSummaryDate"
    private let streakCountKey = "workoutStreakCount"
    private let lastWorkoutDateKey = "lastWorkoutDate"
    private let weeklyMileageKey = "weeklyMileageTotal"
    private let personalBestPaceKey = "personalBestPace"
    private let personalBestDistanceKey = "personalBestDistance"
    
    // Smart notification dedupe + throttling
    private let sentInsightCacheKey = "sentInsightCacheV1" // [fingerprint: timeIntervalSince1970]
    private let lastAnalysisRunKey = "lastInsightAnalysisRun"
    private let lastScheduleRunKey = "lastInsightScheduleRun"
    private let analysisThrottleSeconds: TimeInterval = 60 * 60 // 1 hour (was 15 min - too aggressive)
    private let scheduleThrottleSeconds: TimeInterval = 60 * 60 * 12 // 12 hours - only reschedule twice per day
    private var hasInitializedThisSession = false
    
    // MARK: - Initialization
    private init(context: NSManagedObjectContext) {
        self.viewContext = context
        // Register categories but let NotificationManager handle the delegate
        registerCategories()
        // Sync notification status from NotificationManager
        syncNotificationStatus()
    }
    
    /// Allow re-initialization with a different context if needed (for testing/previews)
    static func createInstance(context: NSManagedObjectContext) -> InsightNotificationService {
        return InsightNotificationService(context: context)
    }
    
    // MARK: - Smart Initialization
    
    /// Initialize notifications smartly - only schedules once per 12 hours, analyzes once per hour
    /// Call this on app launch instead of directly calling scheduleIntelligentNotifications/analyzeAndNotify
    func initializeIfNeeded() async {
        // Only run once per app session
        guard !hasInitializedThisSession else {
            print("🔔 InsightNotificationService: Already initialized this session, skipping")
            return
        }
        hasInitializedThisSession = true
        
        // Refresh notification status
        refreshNotificationStatus()

        // Clean up undesired notifications that might have been scheduled/delivered by older builds.
        await cleanupUndesiredWorkoutTimeNotifications()
        
        // Only reschedule notifications if it's been more than 12 hours
        if shouldRescheduleNotifications() {
            await scheduleIntelligentNotifications()
            userDefaults.set(Date(), forKey: lastScheduleRunKey)
        } else {
            print("📅 Notifications already scheduled recently, skipping reschedule")
        }
        
        // Check if we should send morning briefing (wake-time aware)
        await checkAndSendMorningBriefing()
        
        // Only run analysis if it's been more than 1 hour (for background insight generation)
        // This won't send notifications due to cooldown, just refreshes the insight list
        if shouldRunAnalysis() {
            await analyzeAndNotify()
        } else {
            print("🔍 Analysis ran recently, just refreshing insights quietly")
            // Just refresh the insight list without sending notifications
            let refreshed = await getCurrentInsights()
            self.pendingInsights = Array(refreshed.prefix(8))
            self.lastAnalysisDate = Date()
            self.todaysInsightsCount = pendingInsights.count
        }
    }
    
    private func shouldRescheduleNotifications() -> Bool {
        guard let lastRun = userDefaults.object(forKey: lastScheduleRunKey) as? Date else {
            return true // Never scheduled before
        }
        let elapsed = Date().timeIntervalSince(lastRun)
        return elapsed >= scheduleThrottleSeconds
    }
    
    private func shouldRunAnalysis() -> Bool {
        guard let lastRun = userDefaults.object(forKey: lastAnalysisRunKey) as? Date else {
            return true // Never analyzed before
        }
        let elapsed = Date().timeIntervalSince(lastRun)
        return elapsed >= analysisThrottleSeconds
    }
    
    // MARK: - Authorization
    
    /// Request notification authorization via NotificationManager (the single source of truth)
    func requestAuthorization() async {
        await NotificationManager.shared.requestPermissionIfNeeded()
        syncNotificationStatus()
        
        if notificationsEnabled {
            print("🔔 Notification permission granted - scheduling insight notifications")
            await scheduleIntelligentNotifications()
        } else {
            print("🔕 Notification permission not granted")
        }
    }
    
    /// Sync notification status from system settings
    private func syncNotificationStatus() {
        // Check directly from UNUserNotificationCenter for accuracy
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.notificationsEnabled = settings.authorizationStatus == .authorized
            }
        }
    }
    
    /// Refresh notification status (call after app becomes active)
    func refreshNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.notificationsEnabled = settings.authorizationStatus == .authorized
            }
        }
    }
    
    private func registerCategories() {
        let center = UNUserNotificationCenter.current()
        
        // Create action buttons for different notification types
        let viewDetails = UNNotificationAction(identifier: "VIEW_DETAILS", title: "View Details", options: .foreground)
        let dismiss = UNNotificationAction(identifier: "DISMISS", title: "Dismiss", options: .destructive)
        let logWorkout = UNNotificationAction(identifier: "LOG_WORKOUT", title: "Log Workout", options: .foreground)
        let snooze = UNNotificationAction(identifier: "SNOOZE", title: "Remind Later", options: [])
        let sendCheer = UNNotificationAction(identifier: "SEND_CHEER", title: "Send Cheer 🎉", options: .foreground)
        let viewPartner = UNNotificationAction(identifier: "VIEW_PARTNER", title: "View Partner", options: .foreground)
        let viewChallenge = UNNotificationAction(identifier: "VIEW_CHALLENGE", title: "View Challenge", options: .foreground)
        
        // Create categories with actions
        let categories: [UNNotificationCategory] = InsightCategory.allCases.map { category in
            var actions: [UNNotificationAction] = [viewDetails, dismiss]
            
            switch category {
            // Workout/Activity categories - offer quick workout logging
            case .workout, .activity:
                actions = [logWorkout, snooze, dismiss]
                
            // Couple running/activity - offer cheer + view
            case .coupleRunning, .coupleActivity, .partnerUpdate:
                actions = [sendCheer, viewPartner, dismiss]
                
            // Couple challenges/goals - view challenge
            case .coupleChallenge, .coupleGoal:
                actions = [viewChallenge, sendCheer, dismiss]
                
            // Couple sync/health - view partner stats
            case .coupleSync, .coupleHealth, .coupleSleep, .coupleRecovery:
                actions = [viewPartner, viewDetails, dismiss]
                
            // Couple milestones/streaks - celebrate with cheer
            case .coupleMilestone, .coupleStreak:
                actions = [sendCheer, viewDetails, dismiss]
                
            default:
                actions = [viewDetails, dismiss]
            }
            
            return UNNotificationCategory(
                identifier: category.rawValue,
                actions: actions,
                intentIdentifiers: [],
                options: .customDismissAction
            )
        }
        
        center.setNotificationCategories(Set(categories))
    }
    
    // MARK: - Main Analysis & Notification Scheduling
    
    /// Analyze all health data and generate intelligent insights
    func analyzeAndNotify() async {
        // Double-check throttle (in case called directly)
        if let last = userDefaults.object(forKey: lastAnalysisRunKey) as? Date {
            let elapsed = Date().timeIntervalSince(last)
            if elapsed < analysisThrottleSeconds {
                // Just refresh insights quietly without notifications
                let refreshed = await getCurrentInsights()
                await MainActor.run {
                    self.pendingInsights = Array(refreshed.prefix(8))
                    self.lastAnalysisDate = Date()
                    self.todaysInsightsCount = self.pendingInsights.count
                }
                return
            }
        }
        userDefaults.set(Date(), forKey: lastAnalysisRunKey)
        
        print("🔍 Running health analysis...")
        
        var allInsights: [HealthNotificationInsight] = []
        
        // Gather personal insights from all sources
        async let heartInsights = analyzeHeartHealth()
        async let sleepInsights = analyzeSleep()
        async let recoveryInsights = analyzeRecovery()
        async let activityInsights = analyzeActivity()
        async let workoutInsights = analyzeWorkouts()
        async let runningInsights = analyzeRunning()
        async let streakInsights = checkStreaksAndMilestones()
        async let sicknessInsights = analyzeSicknessIndicators()
        
        // Gather couple insights
        async let coupleSyncInsights = analyzeCoupleSync()
        async let coupleHealthInsights = analyzeCoupleHealth()
        async let coupleRunningInsights = analyzeCoupleRunning()
        async let coupleChallengeInsights = analyzeCoupleChallenges()
        async let coupleStreakInsights = analyzeCoupleStreaks()
        
        let (heart, sleep, recovery, activity, workout, running, streaks) = await (
            heartInsights, sleepInsights, recoveryInsights, activityInsights,
            workoutInsights, runningInsights, streakInsights
        )
        
        let sickness = await sicknessInsights
        
        let (coupleSync, coupleHealth, coupleRunning, coupleChallenges, coupleStreaks) = await (
            coupleSyncInsights, coupleHealthInsights, coupleRunningInsights,
            coupleChallengeInsights, coupleStreakInsights
        )
        
        // Add personal insights
        allInsights.append(contentsOf: heart)
        allInsights.append(contentsOf: sleep)
        allInsights.append(contentsOf: recovery)
        allInsights.append(contentsOf: activity)
        allInsights.append(contentsOf: workout)
        allInsights.append(contentsOf: running)
        allInsights.append(contentsOf: streaks)
        allInsights.append(contentsOf: sickness)
        
        // Add couple insights
        allInsights.append(contentsOf: coupleSync)
        allInsights.append(contentsOf: coupleHealth)
        allInsights.append(contentsOf: coupleRunning)
        allInsights.append(contentsOf: coupleChallenges)
        allInsights.append(contentsOf: coupleStreaks)
        
        // Sort by priority and filter to most relevant (increased to 8 for couple insights)
        let prioritizedInsights = allInsights
            .sorted { $0.priority > $1.priority }
            .prefix(8) // Max 8 insights per analysis
        
        await MainActor.run {
            self.pendingInsights = Array(prioritizedInsights)
            self.lastAnalysisDate = Date()
            self.todaysInsightsCount = prioritizedInsights.count
        }
        
        // Send high-priority notifications (smart: dedupe + cooldown)
        var sentCount = 0
        for insight in prioritizedInsights where insight.priority >= .high {
            let wasSent = await sendNotificationIfAllowed(for: insight)
            if wasSent { sentCount += 1 }
        }
        
        if sentCount > 0 {
            print("✅ Analysis complete: \(prioritizedInsights.count) insights, \(sentCount) notifications sent")
        } else {
            print("✅ Analysis complete: \(prioritizedInsights.count) insights (all within cooldown)")
        }
    }
    
    /// Schedule intelligent daily notifications
    /// Note: Only removes insight-specific notifications, not all pending notifications
    func scheduleIntelligentNotifications() async {
        print("📅 Scheduling daily insight notifications...")
        
        // Refresh notification status first
        refreshNotificationStatus()
        
        let center = UNUserNotificationCenter.current()
        
        // Only remove OUR insight-specific notifications, not ALL notifications
        // This prevents wiping push notifications from NotificationManager
        let insightIdentifiers = [
            "morning_briefing",
            "evening_summary"
        ]
        center.removePendingNotificationRequests(withIdentifiers: insightIdentifiers)
        
        // Morning briefing is now wake-time aware - triggered by checkAndSendMorningBriefing()
        // instead of a fixed calendar time. Call that method when app becomes active.
        
        // Schedule evening summary (8:30 PM) - data-driven based on day's activity and couple stats
        await scheduleEveningSummary(hour: 20, minute: 30)
        
        print("📅 Daily notifications scheduled ✓")
    }
    
    // MARK: - Heart Health Analysis
    
    private func analyzeHeartHealth() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        request.fetchLimit = 7
        
        do {
            let metrics = try viewContext.fetch(request)
            guard let today = metrics.first else { return insights }
            
            let yesterday = metrics.count > 1 ? metrics[1] : nil
            let weekAgo = metrics.last
            
            // Resting Heart Rate Analysis
            if today.restingHeartRate > 0 {
                let rhr = today.restingHeartRate
                
                if rhr > highHRThreshold {
                    insights.append(HealthNotificationInsight(
                        category: .heartHealth,
                        priority: .high,
                        title: "Elevated Resting Heart Rate",
                        body: "Your resting HR is \(rhr) bpm, higher than usual. This could indicate stress, dehydration, or insufficient recovery. Consider taking it easy today.",
                        emoji: "❤️‍🔥"
                    ))
                } else if rhr < lowHRThreshold {
                    insights.append(HealthNotificationInsight(
                        category: .heartHealth,
                        priority: .medium,
                        title: "Excellent Cardiac Fitness",
                        body: "Your resting HR of \(rhr) bpm indicates strong cardiovascular health. Great job maintaining your fitness!",
                        emoji: "💪"
                    ))
                }
                
                // Trend analysis
                if let yesterdayRHR = yesterday?.restingHeartRate, yesterdayRHR > 0 {
                    let change = Int(rhr) - Int(yesterdayRHR)
                    if change > 10 {
                        insights.append(HealthNotificationInsight(
                            category: .heartHealth,
                            priority: .high,
                            title: "Heart Rate Spike Detected",
                            body: "Your resting HR jumped \(change) bpm from yesterday. Monitor how you feel and consider extra rest if needed.",
                            emoji: "📈"
                        ))
                    }
                }
            }
            
            // HRV Analysis
            if today.hrv > 0 {
                let hrv = today.hrv
                
                if hrv < lowHRVThreshold {
                    insights.append(HealthNotificationInsight(
                        category: .heartHealth,
                        priority: .high,
                        title: "Low HRV Detected",
                        body: "Your HRV is \(Int(hrv))ms, suggesting your body may be under stress. Prioritize recovery, hydration, and quality sleep tonight.",
                        emoji: "⚠️"
                    ))
                } else if hrv > highHRVThreshold {
                    insights.append(HealthNotificationInsight(
                        category: .heartHealth,
                        priority: .low,
                        title: "Excellent HRV!",
                        body: "Your HRV of \(Int(hrv))ms indicates great autonomic balance. You're primed for a challenging workout today!",
                        emoji: "🎯"
                    ))
                }
                
                // Weekly trend
                if let weekAgoHRV = weekAgo?.hrv, weekAgoHRV > 0 {
                    let weeklyChange = hrv - weekAgoHRV
                    let percentChange = (weeklyChange / weekAgoHRV) * 100
                    
                    if percentChange > 15 {
                        insights.append(HealthNotificationInsight(
                            category: .heartHealth,
                            priority: .medium,
                            title: "HRV Improving",
                            body: "Your HRV is up \(String(format: "%.0f", percentChange))% this week! Your training and recovery are paying off.",
                            emoji: "📈"
                        ))
                    } else if percentChange < -15 {
                        insights.append(HealthNotificationInsight(
                            category: .heartHealth,
                            priority: .medium,
                            title: "HRV Trending Down",
                            body: "Your HRV dropped \(String(format: "%.0f", abs(percentChange)))% this week. Consider adding more rest days or reducing training intensity.",
                            emoji: "📉"
                        ))
                    }
                }
            }
            
            // Blood Oxygen
            if today.bloodOxygen > 0 && today.bloodOxygen < lowBloodOxygenThreshold {
                insights.append(HealthNotificationInsight(
                    category: .warning,
                    priority: .urgent,
                    title: "Low Blood Oxygen Alert",
                    body: "Your blood oxygen is \(String(format: "%.1f", today.bloodOxygen))%. If you feel unwell, consult a healthcare provider.",
                    emoji: "🫁"
                ))
            }
            
        } catch {
            print("❌ Error analyzing heart health: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Sickness Detection Analysis
    
    /// Analyzes multiple biometric signals to detect early signs of illness.
    /// Looks at elevated resting heart rate, low HRV, elevated wrist temperature,
    /// increased respiratory rate, and low blood oxygen to build a sickness risk score.
    private func analyzeSicknessIndicators() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        request.fetchLimit = 7
        
        do {
            let metrics = try viewContext.fetch(request)
            guard let today = metrics.first else { return insights }
            
            // Calculate 7-day baselines for comparison
            let recentMetrics = Array(metrics.prefix(7))
            let baselineRHR: Double = {
                let values = recentMetrics.compactMap { $0.restingHeartRate > 0 ? Double($0.restingHeartRate) : nil }
                guard values.count >= 3 else { return 0 }
                // Use median of non-today values to establish baseline
                let baselineValues = Array(values.dropFirst())
                return baselineValues.sorted()[baselineValues.count / 2]
            }()
            let baselineHRV: Double = {
                let values = recentMetrics.compactMap { $0.hrv > 0 ? $0.hrv : nil }
                guard values.count >= 3 else { return 0 }
                let baselineValues = Array(values.dropFirst())
                return baselineValues.sorted()[baselineValues.count / 2]
            }()
            let baselineRespRate: Double = {
                let values = recentMetrics.compactMap { $0.respiratoryRate > 0 ? $0.respiratoryRate : nil }
                guard values.count >= 3 else { return 0 }
                let baselineValues = Array(values.dropFirst())
                return baselineValues.sorted()[baselineValues.count / 2]
            }()
            
            // Build sickness risk score (0-100)
            var riskScore: Double = 0
            var signals: [String] = []
            
            // Signal 1: Elevated resting heart rate vs baseline (up to 25 points)
            if today.restingHeartRate > 0 && baselineRHR > 0 {
                let rhrElevation = Double(today.restingHeartRate) - baselineRHR
                if rhrElevation > 5 {
                    let points = min(25, rhrElevation * 2.5)
                    riskScore += points
                    signals.append("resting HR up \(Int(rhrElevation)) bpm")
                }
            }
            
            // Signal 2: Suppressed HRV vs baseline (up to 25 points)
            if today.hrv > 0 && baselineHRV > 0 {
                let hrvDrop = baselineHRV - today.hrv
                let hrvDropPercent = (hrvDrop / baselineHRV) * 100
                if hrvDropPercent > 15 {
                    let points = min(25, hrvDropPercent * 0.8)
                    riskScore += points
                    signals.append("HRV down \(Int(hrvDropPercent))%")
                }
            }
            
            // Signal 3: Elevated wrist temperature (up to 25 points)
            if today.wristTemperature != 0 {
                let tempDeviation = today.wristTemperature
                if tempDeviation > 0.5 {
                    let points = min(25, tempDeviation * 15)
                    riskScore += points
                    signals.append(String(format: "temp %+.1f\u{00B0}C", tempDeviation))
                }
            }
            
            // Signal 4: Elevated respiratory rate (up to 15 points)
            if today.respiratoryRate > 0 && baselineRespRate > 0 {
                let respElevation = today.respiratoryRate - baselineRespRate
                if respElevation > 1.5 {
                    let points = min(15, respElevation * 5)
                    riskScore += points
                    signals.append(String(format: "breathing up %.1f br/min", respElevation))
                }
            }
            
            // Signal 5: Low blood oxygen (up to 10 points)
            if today.bloodOxygen > 0 && today.bloodOxygen < 96 {
                let drop = 96 - today.bloodOxygen
                let points = min(10, drop * 3)
                riskScore += points
                signals.append(String(format: "SpO2 %.0f%%", today.bloodOxygen))
            }
            
            // Generate insight based on risk score
            let clampedScore = min(100, riskScore)
            
            if clampedScore >= 60 {
                // High risk - likely getting sick
                let signalList = signals.prefix(3).joined(separator: ", ")
                insights.append(HealthNotificationInsight(
                    category: .sicknessAlert,
                    priority: .urgent,
                    title: "Possible Illness Detected",
                    body: "Multiple biometric signals suggest you may be getting sick (\(signalList)). Prioritize rest, hydration, and sleep. Consider consulting a healthcare provider if symptoms develop.",
                    emoji: "🤒",
                    data: ["riskScore": clampedScore]
                ))
            } else if clampedScore >= 35 {
                // Moderate risk - early warning
                let signalList = signals.prefix(2).joined(separator: ", ")
                insights.append(HealthNotificationInsight(
                    category: .sicknessAlert,
                    priority: .high,
                    title: "Early Illness Warning",
                    body: "Your body is showing early signs of stress that could indicate oncoming illness (\(signalList)). Take it easy today, stay hydrated, and get extra sleep tonight.",
                    emoji: "🌡️",
                    data: ["riskScore": clampedScore]
                ))
            }
            
        } catch {
            print("❌ Error analyzing sickness indicators: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Sleep Analysis
    
    private func analyzeSleep() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        request.fetchLimit = 7
        
        do {
            let metrics = try viewContext.fetch(request)
            guard let lastNight = metrics.first, lastNight.sleepHours > 0 else { return insights }
            
            let sleepHours = lastNight.sleepHours
            let sleepQuality = lastNight.sleepQuality
            let deepSleep = lastNight.deepSleepHours
            let remSleep = lastNight.remSleepHours
            
            // Calculate weekly average
            let weekSleepHours = metrics.map { $0.sleepHours }.filter { $0 > 0 }
            let avgSleep = weekSleepHours.isEmpty ? 0 : weekSleepHours.reduce(0, +) / Double(weekSleepHours.count)
            
            // Duration analysis
            if sleepHours < 5 {
                insights.append(HealthNotificationInsight(
                    category: .sleep,
                    priority: .high,
                    title: "Critical Sleep Deficit",
                    body: "You only got \(String(format: "%.1f", sleepHours)) hours of sleep. This significantly impacts recovery and performance. Prioritize rest tonight!",
                    emoji: "😴"
                ))
            } else if sleepHours < optimalSleepMin {
                insights.append(HealthNotificationInsight(
                    category: .sleep,
                    priority: .medium,
                    title: "Below Optimal Sleep",
                    body: "You got \(String(format: "%.1f", sleepHours)) hours last night. Try for 7-9 hours to maximize recovery.",
                    emoji: "🌙"
                ))
            } else if sleepHours >= optimalSleepMin && sleepHours <= optimalSleepMax {
                if sleepQuality >= 8 {
                    insights.append(HealthNotificationInsight(
                        category: .sleep,
                        priority: .low,
                        title: "Excellent Sleep!",
                        body: "Great job! You got \(String(format: "%.1f", sleepHours)) hours of quality sleep (score: \(sleepQuality)/10). You're well-rested for today!",
                        emoji: "⭐"
                    ))
                }
            } else if sleepHours > 10 {
                insights.append(HealthNotificationInsight(
                    category: .sleep,
                    priority: .medium,
                    title: "Oversleeping Detected",
                    body: "You slept \(String(format: "%.1f", sleepHours)) hours. Excessive sleep can indicate overtraining or illness. Listen to your body.",
                    emoji: "🛏️"
                ))
            }
            
            // Deep sleep analysis
            if sleepHours > 0 && deepSleep > 0 {
                let deepSleepPercent = (deepSleep / sleepHours) * 100
                if deepSleepPercent < 10 {
                    insights.append(HealthNotificationInsight(
                        category: .sleep,
                        priority: .medium,
                        title: "Low Deep Sleep",
                        body: "Only \(String(format: "%.0f", deepSleepPercent))% deep sleep last night. Try avoiding alcohol and screens before bed to improve this.",
                        emoji: "💤"
                    ))
                } else if deepSleepPercent > 20 {
                    insights.append(HealthNotificationInsight(
                        category: .sleep,
                        priority: .low,
                        title: "Great Deep Sleep",
                        body: "\(String(format: "%.0f", deepSleepPercent))% deep sleep! This is excellent for physical recovery and muscle repair.",
                        emoji: "🏆"
                    ))
                }
            }
            
            // Weekly trend
            // Sleep debt notification removed per product request.
            
        } catch {
            print("❌ Error analyzing sleep: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Recovery Analysis
    
    private func analyzeRecovery() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        request.fetchLimit = 3
        
        do {
            let metrics = try viewContext.fetch(request)
            guard let today = metrics.first, today.recoveryScore > 0 else { return insights }
            
            let recovery = today.recoveryScore
            
            if recovery < lowRecoveryThreshold {
                insights.append(HealthNotificationInsight(
                    category: .recovery,
                    priority: .high,
                    title: "Poor Recovery - Rest Day Recommended",
                    body: "Your recovery score is \(Int(recovery))%. Your body needs rest. Consider yoga, stretching, or a light walk instead of intense training.",
                    emoji: "🔴"
                ))
            } else if recovery < goodRecoveryThreshold {
                insights.append(HealthNotificationInsight(
                    category: .recovery,
                    priority: .medium,
                    title: "Moderate Recovery",
                    body: "Recovery at \(Int(recovery))%. A moderate workout is fine, but avoid all-out efforts today.",
                    emoji: "🟡"
                ))
            } else if recovery >= excellentRecoveryThreshold {
                insights.append(HealthNotificationInsight(
                    category: .recovery,
                    priority: .medium,
                    title: "Peak Recovery - Go Hard! 🚀",
                    body: "Your recovery is at \(Int(recovery))%! Your body is primed for a challenging workout. Make the most of this green day!",
                    emoji: "🟢"
                ))
            }
            
            // Recovery trend
            if metrics.count >= 3 {
                let trend = metrics.prefix(3).map { $0.recoveryScore }
                let isImproving = trend[0] > trend[1] && trend[1] > trend[2]
                let isDeclining = trend[0] < trend[1] && trend[1] < trend[2]
                
                if isImproving {
                    insights.append(HealthNotificationInsight(
                        category: .recovery,
                        priority: .low,
                        title: "Recovery Trending Up",
                        body: "Your recovery has been improving for 3 days! Keep up the good habits.",
                        emoji: "📈"
                    ))
                }
                // DISABLED: Recovery declining notification removed per user request
                // else if isDeclining { ... }
            }
            
        } catch {
            print("❌ Error analyzing recovery: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Activity Analysis
    
    private func analyzeActivity() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        request.fetchLimit = 7
        
        do {
            let metrics = try viewContext.fetch(request)
            guard let today = metrics.first else { return insights }
            
            let steps = Int(today.stepCount)
            let activeMinutes = Int(today.activeMinutes)
            let calories = Int(today.activeCalories)
            
            // Calculate weekly averages
            let weekSteps = metrics.map { Int($0.stepCount) }
            let avgSteps = weekSteps.isEmpty ? 0 : weekSteps.reduce(0, +) / weekSteps.count
            
            // Step analysis
            if steps > 0 {
                if steps < 3000 && Calendar.current.component(.hour, from: Date()) > 14 {
                    insights.append(HealthNotificationInsight(
                        category: .activity,
                        priority: .medium,
                        title: "Low Activity Alert",
                        body: "Only \(steps.formatted()) steps so far today. A short walk could boost your energy and mood!",
                        emoji: "🚶"
                    ))
                }
            }
            
            // Active minutes
            if activeMinutes > 0 {
                if activeMinutes >= 30 {
                    insights.append(HealthNotificationInsight(
                        category: .activity,
                        priority: .low,
                        title: "Exercise Goal Met!",
                        body: "You've logged \(activeMinutes) active minutes today, exceeding the WHO daily recommendation!",
                        emoji: "✅"
                    ))
                }
            }
            
            // Weekly comparison
            if avgSteps > 0 && steps > 0 {
                let percentOfAvg = Double(steps) / Double(avgSteps) * 100
                if percentOfAvg > 130 {
                    insights.append(HealthNotificationInsight(
                        category: .activity,
                        priority: .low,
                        title: "Above Average Activity",
                        body: "You're \(Int(percentOfAvg - 100))% more active than your weekly average. Great job staying on the move!",
                        emoji: "🔥"
                    ))
                }
            }
            
        } catch {
            print("❌ Error analyzing activity: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Workout Analysis
    
    private func analyzeWorkouts() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<WorkoutLog> = WorkoutLog.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)]
        request.fetchLimit = 30
        
        do {
            let workouts = try viewContext.fetch(request)
            guard !workouts.isEmpty else {
                insights.append(HealthNotificationInsight(
                    category: .workout,
                    priority: .medium,
                    title: "No Recent Workouts",
                    body: "Haven't logged a workout yet? Even a short session can boost your mood and energy!",
                    emoji: "💪"
                ))
                return insights
            }
            
            // Analyze recent workout
            if let lastWorkout = workouts.first {
                let daysSinceWorkout = Calendar.current.dateComponents([.day], from: lastWorkout.timestamp, to: Date()).day ?? 0
                
                if daysSinceWorkout == 0 {
                    // Post-workout recovery insight
                    let duration = lastWorkout.duration / 60
                    let calories = Int(lastWorkout.calories)
                    
                    insights.append(HealthNotificationInsight(
                        category: .workout,
                        priority: .medium,
                        title: "Great Workout! 💪",
                        body: "You crushed a \(Int(duration))-minute \(lastWorkout.workoutType) burning \(calories) calories. Focus on recovery and hydration now!",
                        emoji: "🏋️"
                    ))
                }
            }
            
            // Weekly workout volume
            let calendar = Calendar.current
            let weekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
            let weekWorkouts = workouts.filter { $0.timestamp >= weekAgo }
            let weeklyDuration = weekWorkouts.reduce(0) { $0 + $1.duration } / 60
            let weeklyCalories = weekWorkouts.reduce(0) { $0 + $1.calories }
            
            if weekWorkouts.count >= 5 {
                insights.append(HealthNotificationInsight(
                    category: .workout,
                    priority: .low,
                    title: "Consistent Training! 🌟",
                    body: "5+ workouts this week totaling \(Int(weeklyDuration)) minutes and \(Int(weeklyCalories)) calories. Your consistency is paying off!",
                    emoji: "🎯"
                ))
            }
            
            // Workout variety
            let workoutTypes = Set(weekWorkouts.map { $0.workoutType })
            if workoutTypes.count >= 3 {
                insights.append(HealthNotificationInsight(
                    category: .workout,
                    priority: .low,
                    title: "Great Variety!",
                    body: "You've done \(workoutTypes.count) different workout types this week. Cross-training reduces injury risk!",
                    emoji: "🔄"
                ))
            }
            
        } catch {
            print("❌ Error analyzing workouts: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Running Analysis
    
    private func analyzeRunning() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<WorkoutLog> = WorkoutLog.fetchRequest()
        request.predicate = NSPredicate(format: "workoutType == %@", "run")
        request.sortDescriptors = [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)]
        request.fetchLimit = 20
        
        do {
            let runs = try viewContext.fetch(request)
            guard runs.count >= 2 else { return insights }
            
            // Calculate weekly mileage
            let calendar = Calendar.current
            let weekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
            let weekRuns = runs.filter { $0.timestamp >= weekAgo }
            let weeklyMileage = weekRuns.reduce(0) { $0 + $1.distance }
            
            // Compare to last week
            let twoWeeksAgo = calendar.date(byAdding: .day, value: -14, to: Date()) ?? Date()
            let lastWeekRuns = runs.filter { $0.timestamp >= twoWeeksAgo && $0.timestamp < weekAgo }
            let lastWeekMileage = lastWeekRuns.reduce(0) { $0 + $1.distance }
            
            // DISABLED: Mileage increase warnings removed per user request
            // if weeklyMileage > 0 && lastWeekMileage > 0 { ... }
            
            // Pace analysis
            if let latestRun = runs.first, latestRun.pace > 0 && latestRun.distance > 1 {
                let pace = latestRun.pace
                let paceMin = Int(pace) / 60
                let paceSec = Int(pace) % 60
                
                // Find similar distance runs for comparison
                let similarRuns = runs.filter { abs($0.distance - latestRun.distance) < 0.5 && $0.id != latestRun.id }
                if let bestSimilar = similarRuns.min(by: { $0.pace < $1.pace }) {
                    if latestRun.pace < bestSimilar.pace {
                        insights.append(HealthNotificationInsight(
                            category: .running,
                            priority: .medium,
                            title: "New Personal Best Pace! 🏆",
                            body: "Your \(String(format: "%.1f", latestRun.distance))km run at \(paceMin):\(String(format: "%02d", paceSec))/km is your fastest at this distance!",
                            emoji: "🚀"
                        ))
                    }
                }
            }
            
            // Distance milestone
            let totalDistance = runs.reduce(0) { $0 + $1.distance }
            let milestones = [100.0, 250.0, 500.0, 1000.0]
            for milestone in milestones {
                let previousTotal = totalDistance - (runs.first?.distance ?? 0)
                if previousTotal < milestone && totalDistance >= milestone {
                    insights.append(HealthNotificationInsight(
                        category: .milestone,
                        priority: .medium,
                        title: "Running Milestone! 🏅",
                        body: "You've run over \(Int(milestone))km total! Keep up the incredible work!",
                        emoji: "🎉"
                    ))
                    break
                }
            }
            
        } catch {
            print("❌ Error analyzing running: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Streaks & Milestones
    
    private func checkStreaksAndMilestones() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let request: NSFetchRequest<WorkoutLog> = WorkoutLog.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)]
        request.fetchLimit = 60
        
        do {
            let workouts = try viewContext.fetch(request)
            
            // Calculate workout streak
            var streak = 0
            var checkDate = Calendar.current.startOfDay(for: Date())
            let calendar = Calendar.current
            
            while streak < 60 {
                let hasWorkout = workouts.contains { calendar.isDate($0.timestamp, inSameDayAs: checkDate) }
                if hasWorkout {
                    streak += 1
                    checkDate = calendar.date(byAdding: .day, value: -1, to: checkDate) ?? checkDate
                } else {
                    break
                }
            }
            
            // Streak milestones
            let streakMilestones = [3, 7, 14, 21, 30, 60, 100]
            if streakMilestones.contains(streak) {
                insights.append(HealthNotificationInsight(
                    category: .streak,
                    priority: streak >= 14 ? .high : .medium,
                    title: "\(streak)-Day Streak! 🔥",
                    body: "You've worked out \(streak) days in a row! Your dedication is inspiring. Keep the momentum going!",
                    emoji: "🔥"
                ))
            }
            
            // Streak at risk
            if streak > 3 {
                let lastWorkout = workouts.first
                let hoursSinceWorkout = lastWorkout.map { Calendar.current.dateComponents([.hour], from: $0.timestamp, to: Date()).hour ?? 0 } ?? 99
                
                if hoursSinceWorkout > 20 && hoursSinceWorkout < 28 {
                    insights.append(HealthNotificationInsight(
                        category: .streak,
                        priority: .high,
                        title: "Streak at Risk! ⏰",
                        body: "Your \(streak)-day streak ends soon! A quick workout will keep it alive.",
                        emoji: "🏃"
                    ))
                }
            }
            
            // Total workout milestones
            let totalWorkouts = workouts.count
            let workoutMilestones = [10, 25, 50, 100, 250, 500, 1000]
            for milestone in workoutMilestones {
                if totalWorkouts == milestone {
                    insights.append(HealthNotificationInsight(
                        category: .milestone,
                        priority: .medium,
                        title: "\(milestone) Workouts! 🎊",
                        body: "You've completed \(milestone) workouts total! That's incredible dedication to your fitness journey!",
                        emoji: "🏆"
                    ))
                    break
                }
            }
            
        } catch {
            print("❌ Error checking streaks: \(error)")
        }
        
        return insights
    }
    
    // MARK: - Couple Sync Analysis
    
    private func analyzeCoupleSync() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let coupleService = CoupleHealthKitService.shared
        let myHealth = coupleService.myHealth
        let partnerHealth = coupleService.partnerHealth
        
        // Check if partner data is available
        guard coupleService.partnerHealthData != nil else { return insights }
        
        // Calculate sync percentage
        var syncScore = 0.0
        var factors = 0.0
        
        // Steps sync
        if myHealth.steps > 0 && partnerHealth.steps > 0 {
            let maxSteps = Double(max(myHealth.steps, partnerHealth.steps))
            let stepsDiff = abs(Double(myHealth.steps - partnerHealth.steps)) / maxSteps
            syncScore += max(0, 1 - stepsDiff)
            factors += 1
        }
        
        // Sleep sync
        if myHealth.sleepHours > 0 && partnerHealth.sleepHours > 0 {
            let sleepDiff = abs(myHealth.sleepHours - partnerHealth.sleepHours)
            syncScore += max(0, 1 - (sleepDiff / 3)) // Within 3 hours
            factors += 1
        }
        
        // Recovery sync
        if myHealth.recoveryScore > 0 && partnerHealth.recoveryScore > 0 {
            let recoveryDiff = abs(myHealth.recoveryScore - partnerHealth.recoveryScore) / 100
            syncScore += max(0, 1 - recoveryDiff)
            factors += 1
        }
        
        if factors > 0 {
            let syncPercentage = (syncScore / factors) * 100
            
            if syncPercentage >= 80 {
                insights.append(HealthNotificationInsight(
                    category: .coupleSync,
                    priority: .medium,
                    title: "Perfect Sync! 💕",
                    body: "You two are \(Int(syncPercentage))% in sync today! Your health habits are aligned beautifully.",
                    emoji: "💕"
                ))
            } else if syncPercentage >= 60 {
                insights.append(HealthNotificationInsight(
                    category: .coupleSync,
                    priority: .low,
                    title: "Good Sync! 👍",
                    body: "You're \(Int(syncPercentage))% in sync with your partner. Keep up the great teamwork!",
                    emoji: "👍"
                ))
            } else if syncPercentage < 40 {
                insights.append(HealthNotificationInsight(
                    category: .coupleSync,
                    priority: .medium,
                    title: "Time to Sync Up! 🤝",
                    body: "Your sync is at \(Int(syncPercentage))%. Plan an activity together to boost your connection!",
                    emoji: "🤝"
                ))
            }
        }
        
        return insights
    }
    
    // MARK: - Couple Health Analysis
    
    private func analyzeCoupleHealth() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let coupleService = CoupleHealthKitService.shared
        let myHealth = coupleService.myHealth
        let partnerHealth = coupleService.partnerHealth
        
        guard coupleService.partnerHealthData != nil else { return insights }
        
        // Sleep comparison
        if myHealth.sleepHours > 0 && partnerHealth.sleepHours > 0 {
            let bothSleptWell = myHealth.sleepHours >= 7 && partnerHealth.sleepHours >= 7
            let bothUnderslept = myHealth.sleepHours < 6 && partnerHealth.sleepHours < 6
            
            if bothSleptWell {
                insights.append(HealthNotificationInsight(
                    category: .coupleSleep,
                    priority: .low,
                    title: "Great Sleep Duo! 😴✨",
                    body: "You both got great sleep! You: \(String(format: "%.1f", myHealth.sleepHours))h, Partner: \(String(format: "%.1f", partnerHealth.sleepHours))h",
                    emoji: "😴"
                ))
            } else if bothUnderslept {
                insights.append(HealthNotificationInsight(
                    category: .coupleSleep,
                    priority: .high,
                    title: "Sleep Check-In Needed! 💤",
                    body: "You both need more rest! You: \(String(format: "%.1f", myHealth.sleepHours))h, Partner: \(String(format: "%.1f", partnerHealth.sleepHours))h. Prioritize sleep tonight!",
                    emoji: "💤"
                ))
            }
        }
        
        // Recovery comparison
        if myHealth.recoveryScore > 0 && partnerHealth.recoveryScore > 0 {
            let bothRecovered = myHealth.recoveryScore >= 70 && partnerHealth.recoveryScore >= 70
            let bothTired = myHealth.recoveryScore < 50 && partnerHealth.recoveryScore < 50
            
            if bothRecovered {
                insights.append(HealthNotificationInsight(
                    category: .coupleRecovery,
                    priority: .medium,
                    title: "Both Recovered! 🟢💪",
                    body: "Great day for a workout together! You: \(Int(myHealth.recoveryScore))%, Partner: \(Int(partnerHealth.recoveryScore))% recovery.",
                    emoji: "💪"
                ))
            } else if bothTired {
                insights.append(HealthNotificationInsight(
                    category: .coupleRecovery,
                    priority: .medium,
                    title: "Rest Day Together? 🧘",
                    body: "Both of you could use some rest. You: \(Int(myHealth.recoveryScore))%, Partner: \(Int(partnerHealth.recoveryScore))%. How about a relaxing evening?",
                    emoji: "🧘"
                ))
            }
        }
        
        // Heart health comparison
        if myHealth.restingHeartRate > 0 && partnerHealth.restingHeartRate > 0 {
            let avgRHR = (myHealth.restingHeartRate + partnerHealth.restingHeartRate) / 2
            if avgRHR < 65 {
                insights.append(HealthNotificationInsight(
                    category: .coupleHealth,
                    priority: .low,
                    title: "Healthy Hearts! ❤️",
                    body: "Your combined cardiac fitness is excellent! Avg resting HR: \(avgRHR) bpm",
                    emoji: "❤️"
                ))
            }
        }
        
        // Activity comparison
        if myHealth.steps > 0 && partnerHealth.steps > 0 {
            let combinedSteps = myHealth.steps + partnerHealth.steps
            if combinedSteps < 8000 && Calendar.current.component(.hour, from: Date()) > 15 {
                insights.append(HealthNotificationInsight(
                    category: .coupleActivity,
                    priority: .medium,
                    title: "Time for a Walk Together! 🚶‍♂️🚶‍♀️",
                    body: "Combined steps: \(combinedSteps.formatted()). A walk together would boost both your energy!",
                    emoji: "🚶"
                ))
            }
        }
        
        return insights
    }
    
    // MARK: - Couple Running Analysis
    
    private func analyzeCoupleRunning() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let fitnessService = FitnessCoupleService.shared
        let myFitness = fitnessService.myFitnessData
        let partnerFitness = fitnessService.partnerFitnessData
        
        // Weekly running comparison
        let combinedWeeklyDistance = myFitness.weeklyDistanceKm + partnerFitness.weeklyDistanceKm
        let combinedWeeklyRuns = myFitness.weeklyRunCount + partnerFitness.weeklyRunCount
        
        if combinedWeeklyDistance >= 30 {
            insights.append(HealthNotificationInsight(
                category: .coupleRunning,
                priority: .medium,
                title: "Amazing Running Week! 🏃‍♂️🏃‍♀️",
                body: "\(String(format: "%.1f", combinedWeeklyDistance))km combined this week! You: \(String(format: "%.1f", myFitness.weeklyDistanceKm))km, Partner: \(String(format: "%.1f", partnerFitness.weeklyDistanceKm))km",
                emoji: "🏃"
            ))
        } else if combinedWeeklyRuns >= 6 {
            insights.append(HealthNotificationInsight(
                category: .coupleRunning,
                priority: .low,
                title: "Consistent Runners! 🌟",
                body: "\(combinedWeeklyRuns) runs together this week! Keep the momentum going!",
                emoji: "🌟"
            ))
        }
        
        // Partner is currently running
        if partnerFitness.isRunning {
            insights.append(HealthNotificationInsight(
                category: .coupleRunning,
                priority: .high,
                title: "\(fitnessService.partnerName) is Running! 🏃",
                body: "Your partner is out on a run right now. Send them some encouragement!",
                emoji: "🏃",
                actionable: true
            ))
        }
        
        // Compare best paces (friendly competition)
        if myFitness.bestPaceSecondsPerKm > 0 && partnerFitness.bestPaceSecondsPerKm > 0 {
            let myPace = myFitness.bestPaceSecondsPerKm
            let partnerPace = partnerFitness.bestPaceSecondsPerKm
            
            if abs(myPace - partnerPace) < 30 { // Within 30 seconds/km
                insights.append(HealthNotificationInsight(
                    category: .coupleRunning,
                    priority: .low,
                    title: "Pace Twins! ⚡️",
                    body: "Your best paces are nearly identical! Perfect for running together.",
                    emoji: "⚡️"
                ))
            }
        }
        
        // Last run dates
        if let myLastRun = myFitness.lastRunDate, let partnerLastRun = partnerFitness.lastRunDate {
            let calendar = Calendar.current
            let myDaysSince = calendar.dateComponents([.day], from: myLastRun, to: Date()).day ?? 0
            let partnerDaysSince = calendar.dateComponents([.day], from: partnerLastRun, to: Date()).day ?? 0
            
            if myDaysSince >= 3 && partnerDaysSince >= 3 {
                insights.append(HealthNotificationInsight(
                    category: .coupleRunning,
                    priority: .medium,
                    title: "Time for a Couple Run! 👫",
                    body: "Neither of you has run in \(max(myDaysSince, partnerDaysSince)) days. Plan a run together!",
                    emoji: "👫"
                ))
            }
        }
        
        return insights
    }
    
    // MARK: - Couple Challenges Analysis
    // DISABLED: Challenge notifications removed per user request
    private func analyzeCoupleChallenges() async -> [HealthNotificationInsight] {
        // Challenge notifications disabled
        return []
    }
    
    // MARK: - Couple Streaks Analysis
    
    private func analyzeCoupleStreaks() async -> [HealthNotificationInsight] {
        var insights: [HealthNotificationInsight] = []
        
        let fitnessService = FitnessCoupleService.shared
        let myFitness = fitnessService.myFitnessData
        let partnerFitness = fitnessService.partnerFitnessData
        
        // Both have active streaks
        if myFitness.currentStreak > 0 && partnerFitness.currentStreak > 0 {
            let combinedStreak = min(myFitness.currentStreak, partnerFitness.currentStreak)
            
            if combinedStreak >= 7 {
                insights.append(HealthNotificationInsight(
                    category: .coupleStreak,
                    priority: .medium,
                    title: "🔥 \(combinedStreak)-Day Couple Streak!",
                    body: "You've both been active for \(combinedStreak) days straight! Incredible commitment!",
                    emoji: "🔥"
                ))
            } else if combinedStreak >= 3 {
                insights.append(HealthNotificationInsight(
                    category: .coupleStreak,
                    priority: .low,
                    title: "⚡️ Streak Building!",
                    body: "\(combinedStreak)-day couple streak! Keep motivating each other!",
                    emoji: "⚡️"
                ))
            }
        }
        
        // One partner breaking streak
        if myFitness.currentStreak > 5 && partnerFitness.currentStreak == 0 {
            insights.append(HealthNotificationInsight(
                category: .coupleStreak,
                priority: .medium,
                title: "Help Your Partner! 🤝",
                body: "Your partner could use some motivation to get back on track. Invite them for a workout!",
                emoji: "🤝"
            ))
        }
        
        return insights
    }
    
    // MARK: - Morning Briefing (Wake-Time Aware)
    
    /// Check if user has woken up and send morning briefing if appropriate
    /// Call this when the app becomes active or during background refresh
    func checkAndSendMorningBriefing() async {
        let calendar = Calendar.current
        let now = Date()
        let hour = calendar.component(.hour, from: now)
        
        // Only send between 5 AM and 12 PM (morning window)
        guard hour >= 5 && hour < 12 else {
            print("🌅 Outside morning window (5 AM - 12 PM), skipping morning briefing")
            return
        }
        
        // Check if we've already sent today
        if let lastSent = userDefaults.object(forKey: lastMorningBriefSentKey) as? Date {
            if calendar.isDateInToday(lastSent) {
                print("🌅 Morning briefing already sent today")
                return
            }
        }
        
        // Fetch wake time from HealthKit sleep data
        let sleepData = await CoupleHealthKitService.shared.fetchLastNightSleep()
        
        // Check if we have a valid wake time
        guard let wakeTime = sleepData.endTime else {
            print("🌅 No wake time data available yet")
            return
        }
        
        // Ensure wake time is today and we've been awake for at least 5 minutes
        let minutesSinceWake = now.timeIntervalSince(wakeTime) / 60
        guard calendar.isDateInToday(wakeTime) && minutesSinceWake >= 5 else {
            print("🌅 User hasn't woken up yet or just woke up, waiting...")
            return
        }
        
        // Don't send if they woke up more than 3 hours ago (missed the window)
        guard minutesSinceWake <= 180 else {
            print("🌅 Woke up too long ago (\(Int(minutesSinceWake)) min), skipping morning briefing")
            // Still mark as "sent" to not retry today
            userDefaults.set(now, forKey: lastMorningBriefSentKey)
            return
        }
        
        // All conditions met - send the morning briefing!
        print("🌅 User woke up at \(wakeTime.formatted(date: .omitted, time: .shortened)), sending morning briefing...")
        
        let content = await generateMorningBriefingContent(wakeTime: wakeTime, sleepHours: sleepData.hours)
        
        let request = UNNotificationRequest(
            identifier: "morning_briefing",
            content: content,
            trigger: nil // Deliver immediately
        )
        
        do {
            try await UNUserNotificationCenter.current().add(request)
            userDefaults.set(now, forKey: lastMorningBriefSentKey)
            print("✅ Morning briefing sent!")
        } catch {
            print("❌ Error sending morning briefing: \(error)")
        }
    }
    
    private func generateMorningBriefingContent(wakeTime: Date? = nil, sleepHours: Double = 0) async -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = InsightCategory.morning.rawValue
        content.sound = .default
        
        // Fetch latest health data
        let request: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        request.fetchLimit = 1
        
        // Get couple health data
        let coupleService = CoupleHealthKitService.shared
        let partnerHealth = coupleService.partnerHealth
        let partnerName = FitnessCoupleService.shared.partnerName
        let hasPartnerData = coupleService.partnerHealthData != nil
        
        // Format wake time for greeting
        var greeting = "Good Morning!"
        if let wake = wakeTime {
            let hour = Calendar.current.component(.hour, from: wake)
            if hour < 6 {
                greeting = "Early riser! 🌅"
            } else if hour >= 9 {
                greeting = "Rise and shine! ☀️"
            } else {
                greeting = "Good Morning!"
            }
        }
        
        do {
            let metrics = try viewContext.fetch(request)
            if let latest = metrics.first {
                // Use the passed sleepHours if available (more accurate from HealthKit query)
                let sleep = sleepHours > 0 ? sleepHours : latest.sleepHours
                let recovery = latest.recoveryScore
                
                content.title = "☀️ \(greeting)"
                
                var bodyParts: [String] = []
                
                // Your sleep stats
                if sleep > 0 {
                    let sleepEmoji = sleep >= 7 ? "✅" : (sleep >= 6 ? "😴" : "⚠️")
                    bodyParts.append("\(sleepEmoji) You slept \(String(format: "%.1f", sleep))h")
                }
                
                // Partner's sleep
                if hasPartnerData && partnerHealth.sleepHours > 0 {
                    let partnerSleepEmoji = partnerHealth.sleepHours >= 7 ? "✅" : "😴"
                    bodyParts.append("\(partnerSleepEmoji) \(partnerName): \(String(format: "%.1f", partnerHealth.sleepHours))h")
                }
                
                // Recovery comparison
                if recovery > 0 && hasPartnerData && partnerHealth.recoveryScore > 0 {
                    let avgRecovery = (recovery + partnerHealth.recoveryScore) / 2
                    let recoveryEmoji = avgRecovery >= 70 ? "🟢" : (avgRecovery >= 50 ? "🟡" : "🔴")
                    bodyParts.append("\(recoveryEmoji) Couple recovery: \(Int(avgRecovery))%")
                } else if recovery > 0 {
                    let recoveryEmoji = recovery >= 70 ? "🟢" : (recovery >= 50 ? "🟡" : "🔴")
                    bodyParts.append("\(recoveryEmoji) \(Int(recovery))% recovery")
                }
                
                // Workout recommendation based on actual data
                let bothRecovered = recovery >= 70 && (partnerHealth.recoveryScore >= 70 || !hasPartnerData)
                let bothTired = recovery < 50 && (partnerHealth.recoveryScore < 50 || !hasPartnerData)
                
                if bothRecovered {
                    bodyParts.append("💪 Great day for a workout together!")
                } else if bothTired {
                    bodyParts.append("🧘 Rest day recommended")
                } else if recovery >= 70 {
                    bodyParts.append("💪 Ready for a workout!")
                } else if recovery > 0 {
                    bodyParts.append("Consider light activity today")
                }
                
                content.body = bodyParts.joined(separator: " • ")
            } else {
                content.title = "☀️ \(greeting)"
                if sleepHours > 0 {
                    let sleepEmoji = sleepHours >= 7 ? "✅" : "😴"
                    content.body = "\(sleepEmoji) You slept \(String(format: "%.1f", sleepHours))h. Have a great day!"
                } else {
                    content.body = hasPartnerData 
                        ? "Check your couple health dashboard for today's readiness!"
                        : "Start your day with a quick health check!"
                }
            }
        } catch {
            content.title = "☀️ \(greeting)"
            if sleepHours > 0 {
                content.body = "You slept \(String(format: "%.1f", sleepHours))h. Check your dashboard for today's readiness!"
            } else {
                content.body = "Check your health dashboard for today's readiness!"
            }
        }
        
        return content
    }
    
    // MARK: - Evening Summary
    
    private func scheduleEveningSummary(hour: Int, minute: Int) async {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        
        let content = await generateEveningSummaryContent()
        
        let request = UNNotificationRequest(
            identifier: "evening_summary",
            content: content,
            trigger: trigger
        )
        
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            print("❌ Error scheduling evening summary: \(error)")
        }
    }
    
    private func generateEveningSummaryContent() async -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = InsightCategory.evening.rawValue
        content.sound = .default
        
        let metricsRequest: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        metricsRequest.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        metricsRequest.fetchLimit = 1
        
        let workoutRequest: NSFetchRequest<WorkoutLog> = WorkoutLog.fetchRequest()
        workoutRequest.predicate = NSPredicate(format: "timestamp >= %@", Calendar.current.startOfDay(for: Date()) as NSDate)
        
        // Get couple data
        let coupleService = CoupleHealthKitService.shared
        let myHealth = coupleService.myHealth
        let partnerHealth = coupleService.partnerHealth
        let hasPartnerData = coupleService.partnerHealthData != nil
        
        do {
            let metrics = try viewContext.fetch(metricsRequest)
            let todayWorkouts = try viewContext.fetch(workoutRequest)
            
            content.title = "🌙 Couple Daily Summary"
            
            var achievements: [String] = []
            
            if let today = metrics.first {
                // Combined active minutes
                let activeMin = Int(today.activeMinutes)
                let partnerActiveMin = partnerHealth.exerciseMinutes
                if hasPartnerData && partnerActiveMin > 0 {
                    let combinedActive = activeMin + partnerActiveMin
                    if combinedActive >= 60 {
                        achievements.append("✅ \(combinedActive)min active together!")
                    }
                } else if activeMin >= 30 {
                    achievements.append("✅ \(activeMin)min active")
                }
            }
            
            // Workouts
            if !todayWorkouts.isEmpty {
                let workoutCount = todayWorkouts.count
                let totalDuration = todayWorkouts.reduce(0) { $0 + $1.duration } / 60
                achievements.append("💪 \(workoutCount) workout\(workoutCount > 1 ? "s" : "") (\(Int(totalDuration))min)")
            }
            
            // Couple sync message
            if hasPartnerData {
                let mySteps = myHealth.steps
                let pSteps = partnerHealth.steps
                if mySteps > 0 && pSteps > 0 {
                    let maxSteps = Double(max(mySteps, pSteps))
                    let syncPercent = Int((1 - abs(Double(mySteps - pSteps)) / maxSteps) * 100)
                    if syncPercent >= 80 {
                        achievements.append("💕 \(syncPercent)% in sync!")
                    }
                }
            }
            
            if achievements.isEmpty {
                content.body = hasPartnerData 
                    ? "Rest day for both? Recovery is key! Get quality sleep tonight! 😴"
                    : "Rest day? That's okay! Recovery is part of progress. Get quality sleep tonight!"
            } else {
                content.body = achievements.joined(separator: " • ")
            }
            
        } catch {
            content.title = "🌙 Daily Summary"
            content.body = "Great job today! Check your couple stats in the app."
        }
        
        return content
    }
    
    
    // MARK: - Send Notification

    @discardableResult
    private func sendNotificationIfAllowed(for insight: HealthNotificationInsight) async -> Bool {
        guard shouldSendNotification(for: insight) else {
            return false
        }
        
        let content = UNMutableNotificationContent()
        content.title = "\(insight.emoji) \(insight.title)"
        content.body = insight.body
        content.categoryIdentifier = insight.category.rawValue
        content.sound = insight.priority >= .high ? .defaultCritical : .default
        
        if insight.priority == .urgent {
            content.interruptionLevel = .critical
        } else if insight.priority == .high {
            content.interruptionLevel = .timeSensitive
        }
        
        // Immediate delivery
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: insight.id.uuidString,
            content: content,
            trigger: trigger
        )
        
        do {
            try await UNUserNotificationCenter.current().add(request)
            markNotificationSent(for: insight)
            print("📤 Sent: \(insight.title)")
            return true
        } catch {
            print("❌ Error sending notification: \(error)")
            return false
        }
    }
    
    // MARK: - Post-Workout Analysis
    
    /// Call this after a workout is completed to generate recovery insights
    func generatePostWorkoutInsights(workout: WorkoutLog) async {
        var insights: [HealthNotificationInsight] = []
        
        let duration = workout.duration / 60
        let calories = Int(workout.calories)
        let avgHR = Int(workout.avgHeartRate)
        let maxHR = Int(workout.maxHeartRate)
        
        // Workout summary
        var summaryParts: [String] = []
        summaryParts.append("\(Int(duration))min \(workout.workoutType)")
        if calories > 0 { summaryParts.append("\(calories) kcal") }
        if avgHR > 0 { summaryParts.append("avg HR \(avgHR)") }
        
        insights.append(HealthNotificationInsight(
            category: .workout,
            priority: .medium,
            title: "Workout Complete! 💪",
            body: summaryParts.joined(separator: " • ") + ". Great effort! Focus on recovery now.",
            emoji: "🎉"
        ))
        
        // Heart rate zone feedback
        if avgHR > 0 {
            let zone: String
            let feedback: String
            
            switch avgHR {
            case 0...100:
                zone = "Recovery Zone"
                feedback = "Light activity - great for active recovery days."
            case 101...120:
                zone = "Fat Burning Zone"
                feedback = "Efficient fat oxidation zone - good for endurance base."
            case 121...140:
                zone = "Aerobic Zone"
                feedback = "Building cardiovascular fitness - ideal training zone!"
            case 141...160:
                zone = "Threshold Zone"
                feedback = "Pushing your limits - excellent for fitness gains!"
            case 161...180:
                zone = "VO2 Max Zone"
                feedback = "High intensity! Great for performance, prioritize recovery."
            default:
                zone = "Max Effort"
                feedback = "All-out effort! Take extra recovery time after this."
            }
            
            insights.append(HealthNotificationInsight(
                category: .workout,
                priority: .low,
                title: "\(zone) Training",
                body: feedback,
                emoji: "❤️"
            ))
        }
        
        // Send the most relevant insight
        if let topInsight = insights.first {
            await sendNotificationIfAllowed(for: topInsight)
        }
    }
    
    // MARK: - Manual Insight Request
    
    /// Get current insights without sending notifications
    func getCurrentInsights() async -> [HealthNotificationInsight] {
        var allInsights: [HealthNotificationInsight] = []
        
        // Personal insights
        async let heartInsights = analyzeHeartHealth()
        async let sleepInsights = analyzeSleep()
        async let recoveryInsights = analyzeRecovery()
        async let activityInsights = analyzeActivity()
        async let workoutInsights = analyzeWorkouts()
        async let runningInsights = analyzeRunning()
        
        // Couple insights
        async let coupleSyncInsights = analyzeCoupleSync()
        async let coupleHealthInsights = analyzeCoupleHealth()
        async let coupleRunningInsights = analyzeCoupleRunning()
        async let coupleChallengeInsights = analyzeCoupleChallenges()
        async let coupleStreakInsights = analyzeCoupleStreaks()
        
        let (heart, sleep, recovery, activity, workout, running) = await (
            heartInsights, sleepInsights, recoveryInsights, activityInsights,
            workoutInsights, runningInsights
        )
        
        let (coupleSync, coupleHealth, coupleRunning, coupleChallenges, coupleStreaks) = await (
            coupleSyncInsights, coupleHealthInsights, coupleRunningInsights,
            coupleChallengeInsights, coupleStreakInsights
        )
        
        // Add personal insights
        allInsights.append(contentsOf: heart)
        allInsights.append(contentsOf: sleep)
        allInsights.append(contentsOf: recovery)
        allInsights.append(contentsOf: activity)
        allInsights.append(contentsOf: workout)
        allInsights.append(contentsOf: running)
        
        // Add couple insights
        allInsights.append(contentsOf: coupleSync)
        allInsights.append(contentsOf: coupleHealth)
        allInsights.append(contentsOf: coupleRunning)
        allInsights.append(contentsOf: coupleChallenges)
        allInsights.append(contentsOf: coupleStreaks)
        
        return allInsights.sorted { $0.priority > $1.priority }
    }
    
    // MARK: - Insight Notification Action Handling
    // Note: Notification tap handling is done by NotificationManager as the single delegate
    // These methods can be called by NotificationManager to handle insight-specific actions
    
    /// Handle insight notification action (called by NotificationManager)
    func handleInsightAction(_ actionIdentifier: String, categoryIdentifier: String) {
        switch actionIdentifier {
        case "VIEW_DETAILS":
            print("📱 User tapped View Details for \(categoryIdentifier)")
            NotificationCenter.default.post(name: .showHealthDetails, object: ["category": categoryIdentifier])
            
        case "LOG_WORKOUT":
            print("📱 User wants to log a workout")
            NotificationCenter.default.post(name: .showWorkoutLogger, object: nil)
            
        case "SEND_CHEER":
            print("📱 User wants to send cheer")
            NotificationCenter.default.post(name: .showSendCheer, object: nil)
            
        case "VIEW_PARTNER":
            print("📱 User wants to view partner")
            NotificationCenter.default.post(name: .showPartnerHealth, object: nil)
            
        case "VIEW_CHALLENGE":
            print("📱 User wants to view challenge")
            NotificationCenter.default.post(name: .showChallenges, object: nil)
            
        default:
            handleInsightCategoryTap(category: categoryIdentifier)
        }
    }
    
    /// Handle tapping an insight notification (navigate to appropriate screen)
    func handleInsightCategoryTap(category: String) {
        switch category {
        case InsightCategory.coupleSync.rawValue,
             InsightCategory.coupleHealth.rawValue,
             InsightCategory.coupleSleep.rawValue,
             InsightCategory.coupleRecovery.rawValue:
            NotificationCenter.default.post(name: .showCoupleHealth, object: nil)
            
        case InsightCategory.coupleRunning.rawValue:
            NotificationCenter.default.post(name: .showCoupleRunning, object: nil)
            
        case InsightCategory.coupleChallenge.rawValue,
             InsightCategory.coupleGoal.rawValue:
            NotificationCenter.default.post(name: .showChallenges, object: nil)
            
        case InsightCategory.coupleStreak.rawValue,
             InsightCategory.coupleMilestone.rawValue:
            NotificationCenter.default.post(name: .showCoupleMilestones, object: nil)
            
        case InsightCategory.partnerUpdate.rawValue:
            NotificationCenter.default.post(name: .showPartnerHealth, object: nil)
            
        default:
            NotificationCenter.default.post(name: .showHealthDashboard, object: nil)
        }
    }
    
    /// Snooze an insight notification (reschedule for 1 hour later)
    func snoozeNotification(identifier: String, content: UNNotificationContent) async {
        let mutableContent = content.mutableCopy() as! UNMutableNotificationContent
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false) // 1 hour
        
        let request = UNNotificationRequest(
            identifier: "snoozed_\(identifier)",
            content: mutableContent,
            trigger: trigger
        )
        
        do {
            try await UNUserNotificationCenter.current().add(request)
            print("✅ Notification snoozed for 1 hour")
        } catch {
            print("❌ Error snoozing notification: \(error)")
        }
    }
    
    // MARK: - Smart Dedupe/Cooldown
    
    private func insightFingerprint(_ insight: HealthNotificationInsight) -> String {
        // Keep it stable: category + normalized title/body
        func normalize(_ s: String) -> String {
            s.lowercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        return "\(insight.category.rawValue)|\(normalize(insight.title))|\(normalize(insight.body))"
    }
    
    private func cooldownSeconds(for priority: InsightPriority) -> TimeInterval {
        switch priority {
        case .urgent: return 60 * 60 * 2   // 2 hours (critical health alerts only)
        case .high: return 60 * 60 * 8     // 8 hours (once per work day)
        case .medium: return 60 * 60 * 24  // 24 hours (once per day)
        case .low: return 60 * 60 * 48     // 48 hours (every other day for tips)
        }
    }
    
    private func shouldSendNotification(for insight: HealthNotificationInsight) -> Bool {
        // Hard-block a specific unwanted template reported by the user:
        // "Workout Time? Evening workout window opening! Your recovery looks good for training."
        // We match loosely to be resilient across minor copy changes.
        if isUndesiredWorkoutTimeNotification(title: insight.title, body: insight.body) {
            return false
        }

        // If user disabled notifications at OS level, don't send.
        guard notificationsEnabled else { return false }
        
        let fp = insightFingerprint(insight)
        let now = Date()
        let cooldown = cooldownSeconds(for: insight.priority)
        
        // Load cache
        let cache = (userDefaults.dictionary(forKey: sentInsightCacheKey) as? [String: TimeInterval]) ?? [:]
        if let ts = cache[fp] {
            let lastSent = Date(timeIntervalSince1970: ts)
            if now.timeIntervalSince(lastSent) < cooldown {
                return false
            }
        }
        
        return true
    }

    // MARK: - Cleanup / Filters (Undesired Notifications)

    private func isUndesiredWorkoutTimeNotification(title: String, body: String) -> Bool {
        let t = title.lowercased()
        let b = body.lowercased()
        
        // Title variants
        if t.contains("workout time") { return true }
        
        // Body variants
        if b.contains("workout window") { return true }
        if b.contains("window opening") { return true }
        if b.contains("recovery looks good") { return true }
        
        return false
    }

    private func cleanupUndesiredWorkoutTimeNotifications() async {
        let center = UNUserNotificationCenter.current()

        // Pending requests
        let pending: [UNNotificationRequest] = await withCheckedContinuation { cont in
            center.getPendingNotificationRequests { cont.resume(returning: $0) }
        }

        let pendingToRemove = pending
            .filter { isUndesiredWorkoutTimeNotification(title: $0.content.title, body: $0.content.body) }
            .map(\.identifier)

        if !pendingToRemove.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: pendingToRemove)
        }

        // Delivered notifications
        let delivered: [UNNotification] = await withCheckedContinuation { cont in
            center.getDeliveredNotifications { cont.resume(returning: $0) }
        }

        let deliveredToRemove = delivered
            .filter { isUndesiredWorkoutTimeNotification(title: $0.request.content.title, body: $0.request.content.body) }
            .map { $0.request.identifier }

        if !deliveredToRemove.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: deliveredToRemove)
        }
    }
    
    private func markNotificationSent(for insight: HealthNotificationInsight) {
        let fp = insightFingerprint(insight)
        var cache = (userDefaults.dictionary(forKey: sentInsightCacheKey) as? [String: TimeInterval]) ?? [:]
        cache[fp] = Date().timeIntervalSince1970
        
        // Prune entries older than 30 days to keep storage bounded
        let cutoff = Date().addingTimeInterval(-(60 * 60 * 24 * 30)).timeIntervalSince1970
        cache = cache.filter { $0.value >= cutoff }
        
        userDefaults.set(cache, forKey: sentInsightCacheKey)
    }
}

// MARK: - Notification Settings Model

struct NotificationSettings: Codable {
    // Daily Briefings
    var morningBriefingEnabled: Bool = true
    var morningBriefingTime: Date = Calendar.current.date(from: DateComponents(hour: 7, minute: 30)) ?? Date()
    
    var eveningSummaryEnabled: Bool = true
    var eveningSummaryTime: Date = Calendar.current.date(from: DateComponents(hour: 20, minute: 30)) ?? Date()
    
    // Personal Notifications
    var workoutRemindersEnabled: Bool = true
    var activityRemindersEnabled: Bool = true
    var healthAlertsEnabled: Bool = true
    var streakRemindersEnabled: Bool = true
    var milestoneNotificationsEnabled: Bool = true
    
    // Couple Notifications
    var coupleSyncNotificationsEnabled: Bool = true
    var partnerActivityNotificationsEnabled: Bool = true
    var partnerRunNotificationsEnabled: Bool = true
    var coupleChallengeNotificationsEnabled: Bool = true
    var coupleGoalNotificationsEnabled: Bool = true
    var coupleMilestoneNotificationsEnabled: Bool = true
    var coupleStreakNotificationsEnabled: Bool = true
    var partnerHealthUpdatesEnabled: Bool = true
    
    // Quiet Hours
    var quietHoursEnabled: Bool = false
    var quietHoursStart: Date = Calendar.current.date(from: DateComponents(hour: 22, minute: 0)) ?? Date()
    var quietHoursEnd: Date = Calendar.current.date(from: DateComponents(hour: 7, minute: 0)) ?? Date()
}

// MARK: - Notification Names for Insight Actions

extension Notification.Name {
    // Health Dashboard
    static let showHealthDetails = Notification.Name("showHealthDetails")
    static let showHealthDashboard = Notification.Name("showHealthDashboard")
    static let showWorkoutLogger = Notification.Name("showWorkoutLogger")
    
    // Couple Actions
    static let showSendCheer = Notification.Name("showSendCheer")
    static let showCoupleHealth = Notification.Name("showCoupleHealth")
    static let showCoupleRunning = Notification.Name("showCoupleRunning")
    static let showChallenges = Notification.Name("showChallenges")
    static let showCoupleMilestones = Notification.Name("showCoupleMilestones")
}
