//
//  SettingsView.swift
//  Shared Pace
//
//  Premium Settings View with modern dark theme
//

import SwiftUI
import PhotosUI
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage
import UserNotifications

// MARK: - View Model

@MainActor
final class SettingsVM: ObservableObject {
    @Published var avatarImage: UIImage?
    @Published var pushEnabled: Bool = UserDefaults.standard.bool(forKey: "pushEnabled") {
        didSet { UserDefaults.standard.set(pushEnabled, forKey: "pushEnabled") }
    }
    @Published var selectedItem: PhotosPickerItem?
    @Published var isUploading = false
    @Published var isLoadingAvatar = false
    
    init() {
        loadCurrentAvatar()
    }
    
    func loadCurrentAvatar() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        
        isLoadingAvatar = true
        let db = Firestore.firestore()
        
        db.collection("users").document(uid).getDocument { [weak self] snap, error in
            Task { @MainActor in
                self?.isLoadingAvatar = false
                
                if let error = error {
                    print("❌ Error loading user data: \(error)")
                    return
                }
                
                guard let data = snap?.data(),
                      let urlString = data["avatarURL"] as? String,
                      !urlString.isEmpty,
                      let url = URL(string: urlString) else {
                    return
                }
                
                do {
                    let image = try await self?.loadImageAsync(from: url)
                    self?.avatarImage = image
                } catch {
                    print("❌ Failed to load avatar: \(error)")
                }
            }
        }
    }
    
    func handlePickerResult() {
        guard let item = selectedItem else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let ui = UIImage(data: data) {
                avatarImage = ui
                try? await uploadAvatar(ui)
            }
        }
    }
    
    private func uploadAvatar(_ img: UIImage) async throws {
        guard let uid = Auth.auth().currentUser?.uid,
              let jpeg = img.jpegData(compressionQuality: 0.8) else { return }
        isUploading = true
        let ref = Storage.storage().reference()
            .child("avatars")
            .child("\(uid).jpg")
        _ = try await ref.putDataAsync(jpeg, metadata: nil)
        let url = try await ref.downloadURL()
        try await Firestore.firestore().collection("users")
            .document(uid)
            .updateData(["avatarURL": url.absoluteString])
        isUploading = false
    }
    
    private func loadImageAsync(from url: URL) async throws -> UIImage? {
        let (data, response) = try await URLSession.shared.data(from: url)
        
        if let httpResponse = response as? HTTPURLResponse {
            guard 200...299 ~= httpResponse.statusCode else {
                throw URLError(.badServerResponse)
            }
        }
        
        guard !data.isEmpty else {
            throw URLError(.cannotDecodeContentData)
        }
        
        guard let image = UIImage(data: data) else {
            throw URLError(.cannotDecodeContentData)
        }
        
        return image
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var fitnessService: FitnessCoupleService
    @EnvironmentObject var appState: AppState
    @StateObject private var vm = SettingsVM()
    @Environment(\.dismiss) private var dismiss
    
    @State private var showDeleteConfirmation = false
    @State private var isDeleting = false
    
    @AppStorage("runNotifications") private var runNotifications = true
    @AppStorage("challengeNotifications") private var challengeNotifications = true
    @AppStorage("shareHealthData") private var shareHealthData = true
    
    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            
            ScrollView(showsIndicators: false) {
                VStack(spacing: FitSpacing.lg) {
                    // Profile Section
                    profileSection
                    
                    // Subscription
                    subscriptionSection
                    
                    // Health & Fitness
                    healthSection
                    
                    // Notifications
                    notificationsSection
                    
                    // Account
                    accountSection
                    
                    // App Info
                    appInfoSection
                    
                    Spacer().frame(height: FitSpacing.xxl)
                }
                .padding(.horizontal, FitSpacing.lg)
                .padding(.top, FitSpacing.md)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .overlay {
            if vm.isUploading {
                uploadingOverlay
            }
        }
        .onChange(of: vm.selectedItem) { _ in
            vm.handlePickerResult()
        }
        .onAppear {
            if vm.avatarImage == nil && !vm.isLoadingAvatar {
                vm.loadCurrentAvatar()
            }
        }
    }
    
    // MARK: - Subscription Section
    
    private var subscriptionSection: some View {
        VStack(spacing: FitSpacing.md) {
            sectionHeader("Subscription")
            
            VStack(spacing: 0) {
                // Subscriptions removed — keep a simple informational row.
                HStack {
                    settingsIconCircle(icon: "checkmark.seal.fill", color: .appAccent)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("All features unlocked")
                            .font(FitTypography.bodyMedium)
                            .foregroundColor(.appPrimary)
                        
                        Text("No subscriptions. No paywalls.")
                            .font(FitTypography.labelSmall)
                            .foregroundColor(.appSecondary)
                    }
                    
                    Spacer()
                }
                .padding(FitSpacing.md)
            }
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        }
    }
    
    // MARK: - Profile Section
    
    private var profileSection: some View {
        VStack(spacing: FitSpacing.md) {
            sectionHeader("Profile")
            
            HStack(spacing: FitSpacing.lg) {
                PhotosPicker(selection: $vm.selectedItem, matching: .images) {
                    ZStack(alignment: .bottomTrailing) {
                        if vm.isLoadingAvatar {
                            Circle()
                                .fill(Color.appCardBackground)
                                .frame(width: 80, height: 80)
                                .overlay {
                                    ProgressView()
                                        .tint(.appAccent)
                                }
                        } else if let img = vm.avatarImage {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 80, height: 80)
                                .clipShape(Circle())
                        } else {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.appAccent.opacity(0.2), Color.appAccent.opacity(0.05)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 80, height: 80)
                                .overlay {
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 28))
                                        .foregroundColor(.appAccent)
                                }
                        }
                        
                        // Camera badge
                        Circle()
                            .fill(Color.appAccent)
                            .frame(width: 28, height: 28)
                            .overlay {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Color(hex: "#0A0A0F"))
                            }
                            .offset(x: 4, y: 4)
                    }
                }
                .buttonStyle(ScaleButtonStyle())
                
                VStack(alignment: .leading, spacing: FitSpacing.xxs) {
                    Text(authVM.user?.email?.components(separatedBy: "@").first ?? "Runner")
                        .font(FitTypography.headlineMedium)
                        .foregroundColor(.appPrimary)
                    
                    Text("Tap photo to change")
                        .font(FitTypography.labelSmall)
                        .foregroundColor(.appTertiary)
                }
                
                Spacer()
            }
            .padding(FitSpacing.lg)
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        }
    }
    
    // MARK: - Health Section
    
    private var healthSection: some View {
        VStack(spacing: FitSpacing.md) {
            sectionHeader("Health & Fitness")
            
            VStack(spacing: 0) {
                // Apple Health connection
                if fitnessService.authorizationStatus != .sharingAuthorized {
                    Button {
                        Task {
                            await fitnessService.requestHealthKitAuthorization()
                        }
                    } label: {
                        settingsRow(
                            icon: "heart.fill",
                            iconColor: .fitnessRed,
                            title: "Connect Apple Health",
                            showChevron: true
                        )
                    }
                } else {
                    HStack {
                        settingsIconCircle(icon: "heart.fill", color: .fitnessRed)
                        
                        Text("Apple Health")
                            .font(FitTypography.bodyMedium)
                            .foregroundColor(.appPrimary)
                        
                        Spacer()
                        
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.fitnessGreen)
                                .frame(width: 8, height: 8)
                            Text("Connected")
                                .font(FitTypography.labelSmall)
                                .foregroundColor(.fitnessGreen)
                        }
                    }
                    .padding(FitSpacing.md)
                    
                    Divider().background(Color.appMuted)
                    
                    Toggle(isOn: $shareHealthData) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Share Fitness Data")
                                .font(FitTypography.bodyMedium)
                                .foregroundColor(.appPrimary)
                            Text("Let your partner see your activity")
                                .font(FitTypography.labelSmall)
                                .foregroundColor(.appTertiary)
                        }
                    }
                    .tint(.appAccent)
                    .padding(FitSpacing.md)
                }
                
                Divider().background(Color.appMuted)
                
                // Stats rows
                statsRow(label: "Weekly Distance", value: String(format: "%.1f km", fitnessService.myFitnessData.weeklyDistanceKm))
                
                Divider().background(Color.appMuted)
                
                statsRow(label: "This Week's Runs", value: "\(fitnessService.myFitnessData.weeklyRunCount)")
                
                Divider().background(Color.appMuted)
                
                statsRow(label: "Best Pace", value: fitnessService.myFitnessData.formattedPace + " /km")
            }
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        }
    }
    
    // MARK: - Notifications Section
    
    private var notificationsSection: some View {
        VStack(spacing: FitSpacing.md) {
            sectionHeader("Notifications")
            
            VStack(spacing: 0) {
                Toggle(isOn: $vm.pushEnabled) {
                    HStack(spacing: FitSpacing.sm) {
                        settingsIconCircle(icon: "bell.fill", color: .fitnessPurple)
                        
                        Text("Push Notifications")
                            .font(FitTypography.bodyMedium)
                            .foregroundColor(.appPrimary)
                    }
                }
                .tint(.appAccent)
                .padding(FitSpacing.md)
                
                Divider().background(Color.appMuted)
                
                Toggle(isOn: $runNotifications) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Run Notifications")
                            .font(FitTypography.bodyMedium)
                            .foregroundColor(.appPrimary)
                        Text("When your partner starts a run")
                            .font(FitTypography.labelSmall)
                            .foregroundColor(.appTertiary)
                    }
                }
                .tint(.appAccent)
                .padding(FitSpacing.md)
                
                Divider().background(Color.appMuted)
                
                Toggle(isOn: $challengeNotifications) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Challenge Updates")
                            .font(FitTypography.bodyMedium)
                            .foregroundColor(.appPrimary)
                        Text("Progress on couple challenges")
                            .font(FitTypography.labelSmall)
                            .foregroundColor(.appTertiary)
                    }
                }
                .tint(.appAccent)
                .padding(FitSpacing.md)
                
                if !NotificationManager.shared.hasPermission {
                    Divider().background(Color.appMuted)
                    
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack {
                            Text("Enable in System Settings")
                                .font(FitTypography.bodySmall)
                                .foregroundColor(.appSecondary)
                            
                            Spacer()
                            
                            Image(systemName: "arrow.up.forward")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.appAccent)
                        }
                        .padding(FitSpacing.md)
                    }
                }
            }
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        }
    }
    
    // MARK: - Account Section
    
    private var accountSection: some View {
        VStack(spacing: FitSpacing.md) {
            sectionHeader("Account")
            
            VStack(spacing: 0) {
                Button {
                    authVM.signOut()
                } label: {
                    settingsRow(
                        icon: "rectangle.portrait.and.arrow.right",
                        iconColor: .appSecondary,
                        title: "Sign Out",
                        showChevron: false
                    )
                }
                
                Divider().background(Color.appMuted)
                
                Button {
                    showDeleteConfirmation = true
                } label: {
                    HStack {
                        if isDeleting {
                            ProgressView()
                                .tint(.fitnessRed)
                                .scaleEffect(0.8)
                            Text("Deleting...")
                                .font(FitTypography.bodyMedium)
                                .foregroundColor(.fitnessRed)
                        } else {
                            settingsIconCircle(icon: "trash.fill", color: .fitnessRed)
                            
                            Text("Delete Account")
                                .font(FitTypography.bodyMedium)
                                .foregroundColor(.fitnessRed)
                        }
                        
                        Spacer()
                    }
                    .padding(FitSpacing.md)
                }
                .disabled(isDeleting)
            }
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        }
        .alert("Delete Account", isPresented: $showDeleteConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                deleteAccount()
            }
        } message: {
            Text("This will permanently delete your account and all associated data. This action cannot be undone.")
        }
    }
    
    // MARK: - App Info
    
    private var appInfoSection: some View {
        VStack(spacing: FitSpacing.sm) {
            Text("Shared Stride v1.0")
                .font(FitTypography.labelSmall)
                .foregroundColor(.appTertiary)
            
            Text("Made with ❤️ for couples who run")
                .font(FitTypography.labelSmall)
                .foregroundColor(.appMuted)
        }
        .padding(.top, FitSpacing.lg)
    }
    
    // MARK: - Helper Views
    
    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(FitTypography.labelMedium)
                .foregroundColor(.appSecondary)
                .textCase(.uppercase)
                .tracking(0.5)
            
            Spacer()
        }
    }
    
    private func settingsIconCircle(icon: String, color: Color) -> some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.15))
                .frame(width: 36, height: 36)
            
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
        }
    }
    
    private func settingsRow(icon: String, iconColor: Color, title: String, showChevron: Bool) -> some View {
        HStack {
            settingsIconCircle(icon: icon, color: iconColor)
            
            Text(title)
                .font(FitTypography.bodyMedium)
                .foregroundColor(.appPrimary)
            
            Spacer()
            
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.appTertiary)
            }
        }
        .padding(FitSpacing.md)
    }
    
    private func statsRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(FitTypography.bodyMedium)
                .foregroundColor(.appSecondary)
            
            Spacer()
            
            Text(value)
                .font(FitTypography.monoSmall)
                .foregroundColor(.appPrimary)
        }
        .padding(FitSpacing.md)
    }
    
    // MARK: - Uploading Overlay
    
    private var uploadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
            
            VStack(spacing: FitSpacing.lg) {
                FitLoadingView(message: "Updating profile...", showMessage: true)
            }
            .padding(FitSpacing.xxl)
            .background(Color.appCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        }
    }
    
    // MARK: - Actions
    
    private func deleteAccount() {
        isDeleting = true
        Task {
            await authVM.deleteAccount()
            await MainActor.run {
                isDeleting = false
            }
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        SettingsView()
            .environmentObject(AuthViewModel())
            .environmentObject(FitnessCoupleService.shared)
            .environmentObject(AppState())
    }
}
