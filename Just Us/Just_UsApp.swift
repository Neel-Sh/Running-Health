//
//  SharedPaceApp.swift
//  Shared Pace
//

import SwiftUI
import Firebase
import FirebaseAuth
import FirebaseFirestore
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        print("🚀 App launched")
        return true
    }
    
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        print("📱 APNs registration successful")
        NotificationManager.shared.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
    }
    
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("❌ APNs registration failed: \(error)")
        NotificationManager.shared.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
    }
}

@main
struct Just_UsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    let persistenceController = PersistenceController.shared

    // Shared view‑models
    @StateObject private var authVM: AuthViewModel
    @StateObject private var appState: AppState
    @StateObject private var healthKitService: HealthKitService

    init() {
        // Configure Firebase first
        FirebaseApp.configure()

        // Configure Firestore cache early (before any Firestore instance is created elsewhere).
        // This avoids rare but fatal LevelDB write assertions like:
        // "Failed to commit transaction ... IO error ... Operation not permitted"
        Self.configureFirestore()

        // Create view models after Firebase/Firestore configuration.
        _authVM = StateObject(wrappedValue: AuthViewModel())
        _appState = StateObject(wrappedValue: AppState())
        _healthKitService = StateObject(wrappedValue: HealthKitService(context: PersistenceController.shared.container.viewContext))
        
        // Configure Firebase Auth for better persistence
        configureFirebaseAuth()
        
        // Configure notifications
        NotificationManager.shared.configure()
    }

    private static func configureFirestore() {
        let db = Firestore.firestore()
        var settings = db.settings

        // Use memory-only cache to avoid on-disk LevelDB write failures on some devices/environments.
        // If you want offline persistence later, we can revisit and re-enable a persistent cache safely.
        settings.cacheSettings = MemoryCacheSettings()

        db.settings = settings
    }
    
    private func configureFirebaseAuth() {
        // Firebase Auth persistence is enabled by default, but let's add some debugging
        print("🔐 Configuring Firebase Auth for optimal persistence")
        
        // Check if auth is working properly
        if let currentUser = Auth.auth().currentUser {
            print("✅ Found existing authenticated user: \(currentUser.uid)")
        } else {
            print("ℹ️ No existing authenticated user found")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
                .environmentObject(authVM)
                .environmentObject(appState)
                .environmentObject(healthKitService)
        }
    }
}
