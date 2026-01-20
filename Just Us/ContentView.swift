//
//  ContentView.swift
//  Just Us
//
//  A fitness health app for couples - synced health tracking
//

import SwiftUI
import FirebaseFirestore
import CoreData

struct ContentView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var appState: AppState
    @State private var isLoading = true
    @State private var partnerUID: String = ""
    @State private var hasCheckedInitialAuth = false

    var body: some View {
        Group {
            if !hasCheckedInitialAuth || authVM.isAuthenticating {
                LoadingView()
            } else if authVM.user == nil {
                LoginView()
            } else if isLoading {
                LoadingView()
            } else if !appState.isPaired {
                PairingView()
            } else {
                // Show the app - all features are free
                FitMainTabView()
                    .environment(\.managedObjectContext, PersistenceController.shared.container.viewContext)
                    .environmentObject(appState)
                    .environmentObject(authVM)
                    .onAppear {
                        // Store partner UID for the fitness service
                        // This preserves existing pairings from the old app
                        appState.partnerUID = partnerUID
                        
                        // Request notification permission after UI is visible
                        // This ensures the popup will show properly
                        Task {
                            // Small delay to ensure UI is fully visible
                            try? await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
                            await NotificationManager.shared.requestPermissionIfNeeded()
                            
                            // Initialize InsightNotificationService smartly (once per day, not every app open)
                            if NotificationManager.shared.hasPermission {
                                await InsightNotificationService.shared.initializeIfNeeded()
                            }
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: authVM.user?.uid)
        .animation(.easeInOut(duration: 0.3), value: appState.isPaired)
        .onChange(of: authVM.user) { user in
            if user != nil {
                fetchPairingStatus()
            } else {
                // Only reset on explicit sign out, not on app update
                appState.clearPairingData()
                isLoading = false
                partnerUID = ""
            }
        }
        .onAppear {
            authVM.checkAuthPersistenceStatus()
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                hasCheckedInitialAuth = true
                fetchPairingStatus()
            }
        }
    }

    /// Fetches the existing pairing status from Firestore
    /// This reads the same 'partnerUID' field used in the old app, ensuring continuity
    private func fetchPairingStatus() {
        guard let uid = authVM.user?.uid else {
            isLoading = false
            appState.isPaired = false
            return
        }
        
        let db = Firestore.firestore()
        
        // Read from existing 'users' collection - same as before
        // Existing users will have their partnerUID preserved
        db.collection("users").document(uid).getDocument { doc, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("Error fetching user data: \(error)")
                    self.handlePairingError(error)
                    return
                }
                
                // Check for existing partnerUID - backward compatible
                if let foundPartnerUID = doc?.get("partnerUID") as? String, !foundPartnerUID.isEmpty {
                    partnerUID = foundPartnerUID
                    appState.partnerUID = foundPartnerUID
                    appState.isPaired = true
                    print("✅ Existing pairing found with partner: \(foundPartnerUID)")
                } else {
                    partnerUID = ""
                    appState.isPaired = false
                }
                isLoading = false
            }
        }
    }
    
    private func handlePairingError(_ error: Error) {
        // On error, don't unpair - just stop loading
        // This prevents accidental unpairing due to network issues
        isLoading = false
        // Only set isPaired to false if we're sure there's no partner
        // Network errors should not unpair users
    }
}

// MARK: - Premium Loading View

struct LoadingView: View {
    @State private var isAnimating = false
    @State private var ringProgress: Double = 0
    @State private var showContent = false
    
    var body: some View {
        ZStack {
            // Background
            Color.appBackground
                .ignoresSafeArea()
            
            // Subtle gradient overlay
            RadialGradient(
                colors: [
                    Color.appAccent.opacity(0.08),
                    Color.clear
                ],
                center: .center,
                startRadius: 0,
                endRadius: 300
            )
            .ignoresSafeArea()
            
            VStack(spacing: FitSpacing.xxl) {
                // Animated logo
                ZStack {
                    // Pulsing outer ring
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .stroke(
                                Color.appAccent.opacity(0.1 - Double(index) * 0.03),
                                lineWidth: 2
                            )
                            .frame(
                                width: 100 + CGFloat(index * 30),
                                height: 100 + CGFloat(index * 30)
                            )
                            .scaleEffect(isAnimating ? 1.1 : 0.9)
                            .opacity(isAnimating ? 0.3 : 0.8)
                            .animation(
                                .easeInOut(duration: 1.5)
                                .delay(Double(index) * 0.2)
                                .repeatForever(autoreverses: true),
                                value: isAnimating
                            )
                    }
                    
                    // Progress ring
                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(
                            Color.appAccent,
                            style: StrokeStyle(lineWidth: 4, lineCap: .round)
                        )
                        .frame(width: 90, height: 90)
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Color.appAccent.opacity(0.5), radius: 8)
                    
                    // Inner circle with icon
                    Circle()
                        .fill(Color.appCardBackground)
                        .frame(width: 80, height: 80)
                        .shadow(color: Color.black.opacity(0.2), radius: 10)
                    
                    // Two runners
                    HStack(spacing: -6) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(.userColor)
                        
                        Image(systemName: "figure.run")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundColor(.partnerColor)
                    }
                    .scaleEffect(isAnimating ? 1.05 : 0.95)
                    .animation(
                        .easeInOut(duration: 0.8)
                        .repeatForever(autoreverses: true),
                        value: isAnimating
                    )
                }
                .opacity(showContent ? 1 : 0)
                .scaleEffect(showContent ? 1 : 0.8)
                
                // Text content
                VStack(spacing: FitSpacing.sm) {
                    Text("Shared Stride")
                        .font(FitTypography.displayMedium)
                        .foregroundColor(.appPrimary)
                    
                    Text("Run together. Grow together.")
                        .font(FitTypography.bodyMedium)
                        .foregroundColor(.appSecondary)
                }
                .opacity(showContent ? 1 : 0)
                .offset(y: showContent ? 0 : 20)
                
                // Loading indicator
                HStack(spacing: FitSpacing.sm) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(Color.appAccent)
                            .frame(width: 8, height: 8)
                            .scaleEffect(isAnimating ? 1 : 0.5)
                            .opacity(isAnimating ? 1 : 0.3)
                            .animation(
                                .easeInOut(duration: 0.6)
                                .delay(Double(index) * 0.15)
                                .repeatForever(autoreverses: true),
                                value: isAnimating
                            )
                    }
                }
                .padding(.top, FitSpacing.md)
                .opacity(showContent ? 1 : 0)
            }
        }
        .onAppear {
            // Staggered animations
            withAnimation(.easeOut(duration: 0.6)) {
                showContent = true
            }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                isAnimating = true
            }
            
            // Ring progress animation
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                ringProgress = 0.75
            }
        }
    }
}

// Note: partnerUID is now defined as a @Published property in AppState.swift
// with automatic UserDefaults persistence

// MARK: - Preview

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(AuthViewModel())
            .environmentObject(AppState())
    }
}
