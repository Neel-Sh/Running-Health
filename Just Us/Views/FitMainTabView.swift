//
//  FitMainTabView.swift
//  Just Us
//
//  Main tab navigation for the fitness couples app
//

import SwiftUI
import FirebaseAuth

enum FitTab: Int, CaseIterable {
    case health = 0
    case nutrition = 1
    case partner = 2
    case running = 3
    case photos = 4
    case profile = 5
    
    var title: String {
        switch self {
        case .health: return "My Health"
        case .nutrition: return "Nutrition"
        case .partner: return "Partner"
        case .running: return "Running"
        case .photos: return "Photos"
        case .profile: return "Profile"
        }
    }
    
    var icon: String {
        switch self {
        case .health: return "heart.fill"
        case .nutrition: return "fork.knife"
        case .partner: return "person.2.fill"
        case .running: return "figure.run"
        case .photos: return "camera.fill"
        case .profile: return "person.fill"
        }
    }
    
    var selectedIcon: String {
        switch self {
        case .health: return "heart.fill"
        case .nutrition: return "fork.knife"
        case .partner: return "person.2.fill"
        case .running: return "figure.run"
        case .photos: return "camera.fill"
        case .profile: return "person.fill"
        }
    }
}

struct FitMainTabView: View {
    @State private var selectedTab: FitTab = .health
    @State private var showingWorkoutSheet = false
    
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var healthKitService: HealthKitService
    @Environment(\.managedObjectContext) private var viewContext
    
    // Services
    // Use @ObservedObject for singletons to avoid SwiftUI lifetime edge cases (EXC_BAD_ACCESS)
    @ObservedObject private var fitnessCoupleService = FitnessCoupleService.shared
    @ObservedObject private var coupleHealthService = CoupleHealthKitService.shared
    @ObservedObject private var analyticsService = AnalyticsService.shared
    
    /// Check if user actually has a connected partner (not just skipped pairing)
    private var hasConnectedPartner: Bool {
        guard let partnerUID = appState.partnerUID, !partnerUID.isEmpty else {
            return false
        }
        return true
    }
    
    init() {
        // Customize tab bar appearance
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Color.appBackground)
        
        // Normal state
        appearance.stackedLayoutAppearance.normal.iconColor = UIColor(Color.appTertiary)
        appearance.stackedLayoutAppearance.normal.titleTextAttributes = [
            .foregroundColor: UIColor(Color.appTertiary),
            .font: UIFont.systemFont(ofSize: 10, weight: .medium)
        ]
        
        // Selected state
        appearance.stackedLayoutAppearance.selected.iconColor = UIColor(Color.appAccent)
        appearance.stackedLayoutAppearance.selected.titleTextAttributes = [
            .foregroundColor: UIColor(Color.appAccent),
            .font: UIFont.systemFont(ofSize: 10, weight: .semibold)
        ]
        
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
    
    var body: some View {
        TabView(selection: $selectedTab) {
            // MARK: - My Health Tab (SmartDashboard)
            SmartDashboardView()
                .environmentObject(healthKitService)
                .environmentObject(fitnessCoupleService)
                .environmentObject(coupleHealthService)
                .environmentObject(appState)
                .tabItem {
                    Label(FitTab.health.title, systemImage: FitTab.health.icon)
                }
                .tag(FitTab.health)

            // MARK: - Nutrition Tab
            NutritionView()
                .tabItem {
                    Label(FitTab.nutrition.title, systemImage: FitTab.nutrition.icon)
                }
                .tag(FitTab.nutrition)
            
            // MARK: - Partner Health Tab (Premium Feature)
            // Only show if user has an actual connected partner (not just skipped pairing)
            if hasConnectedPartner {
                PartnerHealthTabView()
                    .environmentObject(healthKitService)
                    .environmentObject(fitnessCoupleService)
                    .environmentObject(coupleHealthService)
                    .environmentObject(appState)
                .tabItem {
                    Label(FitTab.partner.title, systemImage: FitTab.partner.icon)
                }
                .tag(FitTab.partner)
            }
            
            // MARK: - Running Tab
            RunningView()
                .environmentObject(healthKitService)
                .environmentObject(fitnessCoupleService)
                .environmentObject(appState)
            .tabItem {
                Label(FitTab.running.title, systemImage: FitTab.running.icon)
            }
            .tag(FitTab.running)
            
            // MARK: - Photos Tab
            RunPhotoFeedView()
                .environmentObject(fitnessCoupleService)
                .environmentObject(appState)
            .tabItem {
                Label(FitTab.photos.title, systemImage: FitTab.photos.icon)
            }
            .tag(FitTab.photos)
            
            // MARK: - Profile Tab
            ProfileView()
                .environmentObject(fitnessCoupleService)
                .environmentObject(healthKitService)
                .environmentObject(appState)
                .environmentObject(authVM)
                .tabItem {
                    Label(FitTab.profile.title, systemImage: FitTab.profile.icon)
                }
                .tag(FitTab.profile)
        }
        .tint(Color.appAccent)
        .onAppear {
            configureServices()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showRunPhotos)) { _ in
            selectedTab = .photos
        }
        .onReceive(NotificationCenter.default.publisher(for: .showPartnerWorkout)) { _ in
            selectedTab = .partner
        }
        .onReceive(NotificationCenter.default.publisher(for: .showWorkoutSummary)) { _ in
            selectedTab = .running
        }
    }
    
    // MARK: - Service Configuration
    
    private func configureServices() {
        // Configure FitnessCoupleService with partner UID from AppState
        if let partnerUID = appState.partnerUID,
           let userId = Auth.auth().currentUser?.uid {
            
            // Create a couple ID (sorted UIDs to be consistent)
            let coupleId = [userId, partnerUID].sorted().joined(separator: "_")
            
            fitnessCoupleService.configure(coupleId: coupleId, partnerUID: partnerUID)
            CoupleHealthKitService.shared.configure(partnerUID: partnerUID)
            RunPhotoService.shared.configure(coupleId: coupleId, partnerUID: partnerUID)
        }
        
        // Request HealthKit authorization and sync data
        Task {
            await healthKitService.requestAuthorization()
            await fitnessCoupleService.requestHealthKitAuthorization()
            await fitnessCoupleService.syncAllData()
            
            // Upload comprehensive health data to Firebase for partner to see
            await CoupleHealthKitService.shared.syncAndUploadMyHealthData()
        }
    }
}

// MARK: - Preview

#Preview {
    FitMainTabView()
        .environmentObject(AppState())
        .environmentObject(AuthViewModel())
        .environmentObject(HealthKitService(context: PersistenceController.preview.container.viewContext))
        .environment(\.managedObjectContext, PersistenceController.preview.container.viewContext)
}
