//
//  NotificationManager.swift
//  Just Us
//
//  Handles push notifications and FCM token management
//

import Foundation
import UserNotifications
import FirebaseMessaging
import FirebaseFirestore
import FirebaseAuth

@MainActor
class NotificationManager: NSObject, ObservableObject {
    static let shared = NotificationManager()
    
    @Published var fcmToken: String?
    @Published var isAuthorized = false
    @Published var hasPermission = false
    @Published var pendingNotifications: [UNNotification] = []
    
    private let db = Firestore.firestore()
    
    private override init() {
        super.init()
    }
    
    // MARK: - Configuration
    
    func configure() {
        print("🔔 Configuring NotificationManager...")
        
        UNUserNotificationCenter.current().delegate = self
        Messaging.messaging().delegate = self
        
        // Check current status but don't auto-request - let UI trigger this
        checkCurrentAuthorizationStatus()
    }
    
    private func checkCurrentAuthorizationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.isAuthorized = settings.authorizationStatus == .authorized
                self?.hasPermission = settings.authorizationStatus == .authorized
                print("🔔 Current notification status: \(settings.authorizationStatus.rawValue)")
            }
        }
    }
    
    /// Call this to show the notification permission popup
    /// Should be called after the UI is visible (e.g., after login/onboarding)
    func requestPermissionIfNeeded() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        
        if settings.authorizationStatus == .notDetermined {
            print("🔔 Notification permission not determined, requesting...")
            await requestAuthorization()
        } else if settings.authorizationStatus == .authorized {
            print("🔔 Notifications already authorized")
            await MainActor.run {
                self.isAuthorized = true
                self.hasPermission = true
            }
            await registerForRemoteNotifications()
        } else {
            print("🔔 Notifications denied or restricted")
        }
    }
    
    // MARK: - Authorization
    
    func requestAuthorization() async {
        print("🔔 Requesting notification authorization...")
        
        do {
            let options: UNAuthorizationOptions = [.alert, .badge, .sound]
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: options)
            
            await MainActor.run {
                self.isAuthorized = granted
                self.hasPermission = granted
                print("🔔 Notification authorization: \(granted ? "granted" : "denied")")
            }
            
            if granted {
                await registerForRemoteNotifications()
            }
        } catch {
            print("❌ Notification authorization error: \(error.localizedDescription)")
        }
    }
    
    private func registerForRemoteNotifications() async {
        await MainActor.run {
            UIApplication.shared.registerForRemoteNotifications()
        }
        print("📱 Registered for remote notifications")
    }
    
    // MARK: - APNs Token Handling
    
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        // Pass token to Firebase Messaging
        Messaging.messaging().apnsToken = deviceToken
        
        let tokenString = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        print("📱 APNs token: \(tokenString.prefix(20))...")
    }
    
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("❌ Failed to register for remote notifications: \(error.localizedDescription)")
    }
    
    // MARK: - FCM Token Management
    
    func saveFCMToken(_ token: String) {
        guard let userId = Auth.auth().currentUser?.uid else {
            print("⚠️ Cannot save FCM token - no authenticated user")
            return
        }
        
        print("💾 Saving FCM token for user: \(userId)")
        
        db.collection("users").document(userId).setData([
            "fcmToken": token,
            "fcmTokenUpdatedAt": FieldValue.serverTimestamp()
        ], merge: true) { error in
            if let error = error {
                print("❌ Error saving FCM token: \(error.localizedDescription)")
            } else {
                print("✅ FCM token saved successfully")
            }
        }
    }
    
    func forceSaveFCMToken() {
        if let token = fcmToken {
            saveFCMToken(token)
        } else {
            // Request new token
            Messaging.messaging().token { [weak self] token, error in
                if let token = token {
                    self?.fcmToken = token
                    self?.saveFCMToken(token)
                }
            }
        }
    }
    
    func removeFCMToken() {
        guard let userId = Auth.auth().currentUser?.uid else { return }
        
        db.collection("users").document(userId).updateData([
            "fcmToken": FieldValue.delete()
        ]) { error in
            if let error = error {
                print("❌ Error removing FCM token: \(error.localizedDescription)")
            } else {
                print("✅ FCM token removed")
            }
        }
    }
    
    // MARK: - Local Notifications
    
    func scheduleLocalNotification(
        title: String,
        body: String,
        identifier: String = UUID().uuidString,
        timeInterval: TimeInterval = 0.1
    ) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(timeInterval, 0.1), repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("❌ Error scheduling notification: \(error.localizedDescription)")
            } else {
                print("✅ Local notification scheduled: \(title)")
            }
        }
    }
    
    // MARK: - Partner Notifications
    
    func notifyPartner(
        partnerUID: String,
        title: String,
        body: String,
        type: NotificationType
    ) {
        // Get partner's FCM token
        db.collection("users").document(partnerUID).getDocument { [weak self] snapshot, error in
            guard let token = snapshot?.data()?["fcmToken"] as? String else {
                print("⚠️ Partner has no FCM token")
                return
            }
            
            // Store notification in Firestore for cloud function to process
            self?.db.collection("notifications").addDocument(data: [
                "recipientId": partnerUID,
                "recipientToken": token,
                "title": title,
                "body": body,
                "type": type.rawValue,
                "senderId": Auth.auth().currentUser?.uid ?? "",
                "timestamp": FieldValue.serverTimestamp(),
                "processed": false
            ])
        }
    }
    
    func sendWorkoutStartNotification(partnerUID: String, workoutType: String) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "🏃 Partner is Active!",
            body: "\(userName) just started a \(workoutType). Send them encouragement!",
            type: .workoutStart
        )
    }
    
    func sendWorkoutCompleteNotification(partnerUID: String, distance: Double, duration: TimeInterval) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        let formattedDistance = String(format: "%.1f km", distance / 1000)
        let formattedDuration = formatDuration(duration)
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "🎉 Workout Complete!",
            body: "\(userName) finished: \(formattedDistance) in \(formattedDuration)",
            type: .workoutComplete
        )
    }
    
    func sendEncouragementNotification(partnerUID: String, message: String, emoji: String) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "\(emoji) \(userName)",
            body: message,
            type: .encouragement
        )
    }
    
    func sendMilestoneNotification(partnerUID: String, milestone: String) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "🏆 New Milestone!",
            body: "\(userName) achieved: \(milestone)",
            type: .milestone
        )
    }
    
    // MARK: - Couple Running Notifications
    
    func sendRunStartNotification(partnerUID: String, partnerName: String) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "🏃 \(userName) is Running!",
            body: "Your partner just started a run. Send some encouragement!",
            type: .runStart
        )
    }
    
    func sendRunCompleteNotification(partnerUID: String, distance: Double, duration: TimeInterval, pace: Double) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        let formattedDistance = String(format: "%.1f km", distance)
        let formattedPace = formatPace(pace)
        let formattedDuration = formatDuration(duration)
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "🎉 \(userName) Finished a Run!",
            body: "\(formattedDistance) in \(formattedDuration) (\(formattedPace)/km). Give them a cheer!",
            type: .runComplete
        )
    }
    
    func sendPartnerPRNotification(partnerUID: String, distance: String, time: String) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "🏆 New PR Alert!",
            body: "\(userName) just set a new \(distance) personal record: \(time)!",
            type: .partnerPR
        )
    }
    
    // MARK: - Couple Health Notifications
    
    func sendCoupleSyncNotification(partnerUID: String, syncPercentage: Int, status: String) {
        notifyPartner(
            partnerUID: partnerUID,
            title: "💕 Couple Sync Update",
            body: "You two are \(syncPercentage)% in sync today! \(status)",
            type: .coupleSync
        )
    }
    
    func sendPartnerHealthUpdateNotification(partnerUID: String, metric: String, value: String, trend: String) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "📊 \(userName)'s Health Update",
            body: "\(metric): \(value) \(trend)",
            type: .partnerHealthUpdate
        )
    }
    
    func sendCoupleSleepSyncNotification(partnerUID: String, bothSleptWell: Bool, yourSleep: Double, partnerSleep: Double) {
        let title: String
        let body: String
        
        if bothSleptWell {
            title = "😴 Great Sleep Sync!"
            body = "You both got great sleep last night! You: \(String(format: "%.1f", yourSleep))h, Partner: \(String(format: "%.1f", partnerSleep))h"
        } else {
            title = "💤 Sleep Check-In"
            body = "Time to sync up on sleep! You: \(String(format: "%.1f", yourSleep))h, Partner: \(String(format: "%.1f", partnerSleep))h"
        }
        
        notifyPartner(partnerUID: partnerUID, title: title, body: body, type: .coupleSleepSync)
    }
    
    func sendCoupleRecoveryNotification(partnerUID: String, bothRecovered: Bool, yourRecovery: Int, partnerRecovery: Int) {
        let title: String
        let body: String
        
        if bothRecovered {
            title = "🟢 Both Recovered!"
            body = "Great day for a workout together! You: \(yourRecovery)%, Partner: \(partnerRecovery)% recovery"
        } else {
            title = "🟡 Recovery Check"
            body = "Recovery scores: You \(yourRecovery)%, Partner \(partnerRecovery)%. Plan accordingly!"
        }
        
        notifyPartner(partnerUID: partnerUID, title: title, body: body, type: .coupleRecovery)
    }
    
    func sendPartnerActiveNotification(partnerUID: String, activity: String, duration: Int) {
        guard let userName = Auth.auth().currentUser?.displayName ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first else { return }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "🏃‍♂️ \(userName) is Active!",
            body: "\(activity) for \(duration) minutes. Join in or send encouragement!",
            type: .partnerActive
        )
    }
    
    // MARK: - Couple Challenge Notifications
    
    func sendChallengeProgressNotification(partnerUID: String, challengeName: String, progress: Int, target: Int) {
        let percentage = Int((Double(progress) / Double(target)) * 100)
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "📈 Challenge Progress!",
            body: "\(challengeName): \(percentage)% complete (\(progress)/\(target)). Keep pushing!",
            type: .challengeProgress
        )
    }
    
    func sendChallengeCompleteNotification(partnerUID: String, challengeName: String) {
        notifyPartner(
            partnerUID: partnerUID,
            title: "🏆 Challenge Complete!",
            body: "You both crushed \(challengeName)! Time to celebrate! 🎉",
            type: .challengeComplete
        )
    }
    
    func sendCoupleGoalProgressNotification(partnerUID: String, goalName: String, yourContribution: String, partnerContribution: String, remaining: String) {
        notifyPartner(
            partnerUID: partnerUID,
            title: "🎯 Goal Progress",
            body: "\(goalName): You \(yourContribution), Partner \(partnerContribution). \(remaining) to go!",
            type: .coupleGoalProgress
        )
    }
    
    func sendCoupleGoalCompleteNotification(partnerUID: String, goalName: String) {
        notifyPartner(
            partnerUID: partnerUID,
            title: "🌟 Goal Achieved!",
            body: "Amazing teamwork! You both completed \(goalName)!",
            type: .coupleGoalComplete
        )
    }
    
    // MARK: - Couple Milestone Notifications
    
    func sendCoupleMilestoneNotification(partnerUID: String, milestone: String, value: String) {
        notifyPartner(
            partnerUID: partnerUID,
            title: "💕 Couple Milestone!",
            body: "\(milestone): \(value) together! Keep up the amazing teamwork!",
            type: .coupleMilestone
        )
    }
    
    func sendCoupleAchievementNotification(partnerUID: String, achievement: String, description: String) {
        notifyPartner(
            partnerUID: partnerUID,
            title: "🏅 New Couple Achievement!",
            body: "\(achievement) - \(description)",
            type: .coupleAchievement
        )
    }
    
    // MARK: - Streak Notifications
    
    func sendCoupleStreakNotification(partnerUID: String, streakDays: Int) {
        let emoji = streakDays >= 7 ? "🔥" : "⚡️"
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "\(emoji) \(streakDays)-Day Couple Streak!",
            body: "You've both been active for \(streakDays) days in a row! Don't break the chain!",
            type: .coupleStreak
        )
    }
    
    func sendStreakAtRiskNotification(partnerUID: String, currentStreak: Int) {
        notifyPartner(
            partnerUID: partnerUID,
            title: "⏰ Streak at Risk!",
            body: "Your \(currentStreak)-day couple streak needs activity today. Get moving together!",
            type: .streakReminder
        )
    }
    
    // MARK: - Photos
    
    func sendRunPhotoNotification(partnerUID: String, caption: String?) {
        guard let userName = Auth.auth().currentUser?.displayName
                ?? Auth.auth().currentUser?.email?.components(separatedBy: "@").first
        else { return }
        
        let body: String
        if let caption = caption, !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body = "\(userName) shared a run photo: “\(caption)”"
        } else {
            body = "\(userName) shared a new run photo."
        }
        
        notifyPartner(
            partnerUID: partnerUID,
            title: "📸 New Run Photo",
            body: body,
            type: .runPhoto
        )
    }
    
    // MARK: - Activity Comparison Notifications
    
    func sendActivityComparisonNotification(partnerUID: String, yourSteps: Int, partnerSteps: Int) {
        let leadingEmoji: String
        let message: String
        
        if yourSteps > partnerSteps {
            leadingEmoji = "🏆"
            message = "You're in the lead with \(yourSteps.formatted()) steps! Partner: \(partnerSteps.formatted())"
        } else if partnerSteps > yourSteps {
            leadingEmoji = "🏃"
            message = "Your partner is ahead! They: \(partnerSteps.formatted()), You: \(yourSteps.formatted()) steps"
        } else {
            leadingEmoji = "🤝"
            message = "Perfect sync! You both have \(yourSteps.formatted()) steps!"
        }
        
        scheduleLocalNotification(
            title: "\(leadingEmoji) Steps Update",
            body: message,
            identifier: "daily_steps_comparison"
        )
    }
    
    // MARK: - Helpers
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = Int(seconds) % 3600 / 60
        let secs = Int(seconds) % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
    
    private func formatPace(_ secondsPerKm: Double) -> String {
        guard secondsPerKm > 0 else { return "--:--" }
        let minutes = Int(secondsPerKm) / 60
        let seconds = Int(secondsPerKm) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Notification Types

enum NotificationType: String {
    // Workout
    case workoutStart = "workout_start"
    case workoutComplete = "workout_complete"
    
    // Running
    case runStart = "run_start"
    case runComplete = "run_complete"
    case runMilestone = "run_milestone"
    case partnerPR = "partner_pr"
    
    // Couple Health
    case coupleSync = "couple_sync"
    case partnerHealthUpdate = "partner_health_update"
    case coupleSleepSync = "couple_sleep_sync"
    case coupleRecovery = "couple_recovery"
    case partnerActive = "partner_active"
    
    // Challenges & Goals
    case challengeProgress = "challenge_progress"
    case challengeComplete = "challenge_complete"
    case coupleGoalProgress = "couple_goal_progress"
    case coupleGoalComplete = "couple_goal_complete"
    
    // Encouragement & Social
    case encouragement = "encouragement"
    case partnerCheer = "partner_cheer"
    case runPhoto = "run_photo"
    
    // Milestones & Achievements
    case milestone = "milestone"
    case coupleMilestone = "couple_milestone"
    case achievement = "achievement"
    case coupleAchievement = "couple_achievement"
    
    // Streaks
    case streakReminder = "streak_reminder"
    case coupleStreak = "couple_streak"
    
    // Health Alerts
    case sicknessAlert = "sickness_alert"
    
    // General
    case challenge = "challenge"
    case reminder = "reminder"
    case general = "general"
}

// MARK: - UNUserNotificationCenterDelegate

extension NotificationManager: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Show notification even when app is in foreground
        completionHandler([.banner, .sound, .badge])
    }
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let categoryIdentifier = response.notification.request.content.categoryIdentifier
        let actionIdentifier = response.actionIdentifier
        
        // Check if this is an insight notification (uses InsightCategory)
        if isInsightCategory(categoryIdentifier) {
            Task { @MainActor in
                // Handle insight-specific actions
                switch actionIdentifier {
                case "SNOOZE":
                    await InsightNotificationService.shared.snoozeNotification(
                        identifier: response.notification.request.identifier,
                        content: response.notification.request.content
                    )
                case UNNotificationDefaultActionIdentifier:
                    // User tapped the notification itself
                    InsightNotificationService.shared.handleInsightCategoryTap(category: categoryIdentifier)
                default:
                    // Handle action buttons (VIEW_DETAILS, LOG_WORKOUT, etc.)
                    InsightNotificationService.shared.handleInsightAction(actionIdentifier, categoryIdentifier: categoryIdentifier)
                }
            }
            completionHandler()
            return
        }
        
        // Handle standard notification tap
        if let type = userInfo["type"] as? String {
            handleNotificationTap(type: type, userInfo: userInfo)
        }
        
        completionHandler()
    }
    
    private func handleNotificationTap(type: String, userInfo: [AnyHashable: Any]) {
        print("📱 Notification tapped - type: \(type)")
        
        // Check if this is an insight notification (uses InsightCategory)
        if isInsightCategory(type) {
            Task { @MainActor in
                InsightNotificationService.shared.handleInsightCategoryTap(category: type)
            }
            return
        }
        
        switch type {
        // Workouts
        case NotificationType.workoutStart.rawValue:
            NotificationCenter.default.post(name: .showPartnerWorkout, object: nil)
            
        case NotificationType.workoutComplete.rawValue:
            NotificationCenter.default.post(name: .showWorkoutSummary, object: nil)
            
        // Running
        case NotificationType.runStart.rawValue:
            NotificationCenter.default.post(name: .showPartnerRun, object: nil)
            
        case NotificationType.runComplete.rawValue:
            NotificationCenter.default.post(name: .showRunSummary, object: userInfo)
            
        case NotificationType.partnerPR.rawValue:
            NotificationCenter.default.post(name: .showPartnerPR, object: userInfo)
            
        // Couple Health
        case NotificationType.coupleSync.rawValue,
             NotificationType.partnerHealthUpdate.rawValue,
             NotificationType.coupleSleepSync.rawValue:
            NotificationCenter.default.post(name: .showCoupleSync, object: userInfo)
            
        case NotificationType.coupleRecovery.rawValue:
            NotificationCenter.default.post(name: .showCoupleRecovery, object: userInfo)
            
        case NotificationType.partnerActive.rawValue:
            NotificationCenter.default.post(name: .showPartnerHealth, object: userInfo)
            
        // Challenges & Goals
        case NotificationType.challengeProgress.rawValue,
             NotificationType.challengeComplete.rawValue:
            NotificationCenter.default.post(name: .showChallengeProgress, object: userInfo)
            
        case NotificationType.coupleGoalProgress.rawValue,
             NotificationType.coupleGoalComplete.rawValue:
            NotificationCenter.default.post(name: .showCoupleGoal, object: userInfo)
            
        // Encouragement
        case NotificationType.encouragement.rawValue,
             NotificationType.partnerCheer.rawValue:
            NotificationCenter.default.post(name: .showEncouragement, object: userInfo)
            
        case NotificationType.runPhoto.rawValue:
            NotificationCenter.default.post(name: .showRunPhotos, object: userInfo)
            
        // Milestones & Achievements
        case NotificationType.milestone.rawValue,
             NotificationType.runMilestone.rawValue:
            NotificationCenter.default.post(name: .showMilestone, object: userInfo)
            
        case NotificationType.coupleMilestone.rawValue:
            NotificationCenter.default.post(name: .showCoupleMilestone, object: userInfo)
            
        case NotificationType.coupleAchievement.rawValue,
             NotificationType.achievement.rawValue:
            NotificationCenter.default.post(name: .showCoupleAchievement, object: userInfo)
            
        // Streaks
        case NotificationType.streakReminder.rawValue,
             NotificationType.coupleStreak.rawValue:
            NotificationCenter.default.post(name: .showChallengeProgress, object: userInfo)
            
        default:
            break
        }
    }
    
    /// Check if the notification type is an InsightCategory (from InsightNotificationService)
    private func isInsightCategory(_ type: String) -> Bool {
        // InsightCategory uses uppercase format like "HEART_HEALTH", "COUPLE_SYNC", etc.
        let insightCategories = [
            "HEART_HEALTH", "RECOVERY", "SLEEP", "ACTIVITY", "WORKOUT", "RUNNING",
            "STREAK", "MILESTONE", "WARNING", "MORNING_BRIEF", "EVENING_SUMMARY",
            "COUPLE_SYNC", "COUPLE_HEALTH", "COUPLE_SLEEP", "COUPLE_RECOVERY",
            "COUPLE_ACTIVITY", "COUPLE_RUNNING", "COUPLE_CHALLENGE", "COUPLE_GOAL",
            "COUPLE_STREAK", "COUPLE_MILESTONE", "PARTNER_UPDATE"
        ]
        return insightCategories.contains(type)
    }
}

// MARK: - MessagingDelegate

extension NotificationManager: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }
        
        print("🔥 FCM token received: \(token.prefix(20))...")
        
        self.fcmToken = token
        saveFCMToken(token)
        
        // Post notification for any listeners
        NotificationCenter.default.post(
            name: .fcmTokenRefreshed,
            object: nil,
            userInfo: ["token": token]
        )
    }
}

// MARK: - Notification Names

extension Notification.Name {
    // Token
    static let fcmTokenRefreshed = Notification.Name("fcmTokenRefreshed")
    
    // Workouts
    static let showPartnerWorkout = Notification.Name("showPartnerWorkout")
    static let showWorkoutSummary = Notification.Name("showWorkoutSummary")
    
    // Running
    static let showPartnerRun = Notification.Name("showPartnerRun")
    static let showRunSummary = Notification.Name("showRunSummary")
    static let showPartnerPR = Notification.Name("showPartnerPR")
    
    // Couple Health
    static let showCoupleSync = Notification.Name("showCoupleSync")
    static let showPartnerHealth = Notification.Name("showPartnerHealth")
    static let showCoupleRecovery = Notification.Name("showCoupleRecovery")
    
    // Challenges & Goals
    static let showChallengeProgress = Notification.Name("showChallengeProgress")
    static let showChallengeComplete = Notification.Name("showChallengeComplete")
    static let showCoupleGoal = Notification.Name("showCoupleGoal")
    
    // Encouragement
    static let showEncouragement = Notification.Name("showEncouragement")
    static let showPartnerCheer = Notification.Name("showPartnerCheer")
    
    // Milestones
    static let showMilestone = Notification.Name("showMilestone")
    static let showCoupleMilestone = Notification.Name("showCoupleMilestone")
    static let showCoupleAchievement = Notification.Name("showCoupleAchievement")
    static let showRunPhotos = Notification.Name("showRunPhotos")
}

