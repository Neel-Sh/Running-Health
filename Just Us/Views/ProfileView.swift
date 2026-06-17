//
//  ProfileView.swift
//  Just Us
//
//  Clean, modern profile & settings page
//

import SwiftUI
import CoreData
import HealthKit
import FirebaseFirestore

struct ProfileView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var healthKitService: HealthKitService
    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var appState: AppState
    
    @ObservedObject private var fitnessService = FitnessCoupleService.shared
    @ObservedObject private var userProfile = UserProfileManager.shared
    
    @AppStorage("userName") private var userName = ""
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("hapticFeedback") private var hapticFeedback = true
    @AppStorage("useMetricUnits") private var useMetricUnits = true
    @AppStorage("healthKitEnabled") private var healthKitEnabled = true
    
    @State private var showingEditProfile = false
    @State private var showingUnpairConfirm = false
    @State private var showingClearDataAlert = false
    @State private var showingDeleteAccountAlert = false
    @State private var showingSignOutAlert = false
    @State private var showingConnectPartner = false
    @State private var showingNotifications = false
    @State private var isDeleting = false
    @State private var syncStatus: SyncStatus = .idle
    
    /// Check if user actually has a partner connected (not just skipped pairing)
    private var hasPartner: Bool {
        if let partnerUID = appState.partnerUID, !partnerUID.isEmpty {
            return true
        }
        return false
    }
    
    private enum SyncStatus {
        case idle, syncing, success, failed
    }
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    profileSummary
                    healthSection
                    partnerSection
                    goalsSection
                    trainingSection
                    preferencesSection
                    legalSection
                    accountSection
                    footer
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 96)
            }
            .background(backgroundColor.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showingEditProfile) {
                EditProfileView(userName: $userName)
            }
            .sheet(isPresented: $showingNotifications) {
                InsightsView()
            }
            .sheet(isPresented: $showingConnectPartner) {
                ConnectPartnerSheet()
                    .environmentObject(authVM)
                    .environmentObject(appState)
            }
            .alert("Clear All Data", isPresented: $showingClearDataAlert) {
                Button("Clear", role: .destructive) { clearAllData() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This will delete all your health data from the app. This cannot be undone.")
            }
            .alert("Disconnect Partner", isPresented: $showingUnpairConfirm) {
                Button("Disconnect", role: .destructive) { unpairPartner() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("You can reconnect later using a new pairing code.")
            }
            .alert("Sign Out", isPresented: $showingSignOutAlert) {
                Button("Sign Out", role: .destructive) { authVM.signOut() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Are you sure you want to sign out?")
            }
            .alert("Delete Account", isPresented: $showingDeleteAccountAlert) {
                Button("Delete", role: .destructive) { deleteAccount() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("This will permanently delete your account and all data. This action cannot be undone.")
            }
        }
    }
    
    // MARK: - Profile Summary
    
    private var profileSummary: some View {
        Button {
            showingEditProfile = true
        } label: {
            HStack(spacing: 16) {
                avatarView
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(userName.isEmpty ? "Your Name" : userName)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundColor(textPrimary)
                        .lineLimit(1)
                    
                    Text(profileSubtitle)
                        .font(.system(size: 14))
                        .foregroundColor(textSecondary)
                        .lineLimit(2)
                }
                
                Spacer(minLength: 12)
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(disclosureColor)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(groupBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
    
    private var avatarView: some View {
        ZStack(alignment: .bottomTrailing) {
            Circle()
                .fill(Color.appAccent)
                .frame(width: 64, height: 64)
                .overlay {
                    Text(avatarInitial)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                }
            
            Circle()
                .fill(groupBackground)
                .frame(width: 22, height: 22)
                .overlay {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(accentColor)
                }
        }
    }
    
    private var avatarInitial: String {
        userName.isEmpty ? "?" : String(userName.prefix(1)).uppercased()
    }
    
    private var profileSubtitle: String {
        var parts: [String] = []
        
        if !fitnessService.myUsername.isEmpty && fitnessService.myUsername != "You" {
            parts.append("@\(fitnessService.myUsername)")
        }
        if let age = userProfile.age {
            parts.append("\(age) years")
        }
        if let height = userProfile.height, let weight = userProfile.weight {
            parts.append("\(Int(height)) cm, \(Int(weight)) kg")
        }
        
        return parts.isEmpty ? "Tap to complete your profile" : parts.joined(separator: " | ")
    }
    
    private var syncStatusText: String {
        switch syncStatus {
        case .idle:
            return healthKitService.authorizationStatus == .sharingAuthorized ? "Health Connected" : "Connect Health"
        case .syncing: return "Syncing..."
        case .success: return "Synced"
        case .failed: return "Sync Failed"
        }
    }
    
    // MARK: - Health
    
    private var healthSection: some View {
        settingsSection("Apple Health") {
            settingsActionRow(
                icon: healthIconName,
                iconColor: healthIconColor,
                title: syncStatusText,
                subtitle: healthStatusSubtitle,
                value: healthStatusValue,
                showChevron: syncStatus != .syncing
            ) {
                Task { await syncHealthData() }
            }
            .disabled(syncStatus == .syncing)
        }
    }
    
    private var healthIconName: String {
        switch syncStatus {
        case .idle:
            return healthKitService.authorizationStatus == .sharingAuthorized ? "heart.fill" : "heart"
        case .syncing:
            return "arrow.triangle.2.circlepath"
        case .success:
            return "checkmark"
        case .failed:
            return "exclamationmark"
        }
    }
    
    private var healthIconColor: Color {
        switch syncStatus {
        case .idle:
            return healthKitService.authorizationStatus == .sharingAuthorized ? successColor : .fitnessRed
        case .syncing:
            return accentColor
        case .success:
            return successColor
        case .failed:
            return dangerColor
        }
    }
    
    private var healthStatusSubtitle: String {
        switch syncStatus {
        case .idle:
            return healthKitService.authorizationStatus == .sharingAuthorized ? "Last sync uses Apple Health permissions" : "Tap to request access and sync"
        case .syncing:
            return "Updating profile and health metrics"
        case .success:
            return "Your health data is up to date"
        case .failed:
            return "Check Health permissions and try again"
        }
    }
    
    private var healthStatusValue: String? {
        syncStatus == .syncing ? "Syncing" : nil
    }
    
    // MARK: - Partner
    
    private var partnerSection: some View {
        settingsSection("Partner") {
            if hasPartner {
                partnerStatusRow
                insetDivider
                settingsActionRow(
                    icon: "person.crop.circle.badge.xmark",
                    iconColor: dangerColor,
                    title: "Disconnect Partner",
                    titleColor: dangerColor,
                    showChevron: false
                ) {
                    showingUnpairConfirm = true
                }
            } else {
                settingsActionRow(
                    icon: "person.2.fill",
                    iconColor: .partnerColor,
                    title: "Connect Partner",
                    subtitle: "Share your running journey together"
                ) {
                    showingConnectPartner = true
                }
            }
        }
    }
    
    private var partnerStatusRow: some View {
        let partnerName = fitnessService.partnerUsername.isEmpty ? "Partner" : fitnessService.partnerUsername
        
        return HStack(spacing: 12) {
            iconSquare("person.2.fill", color: .partnerColor)
            
            VStack(alignment: .leading, spacing: 3) {
                Text("Paired with \(partnerName)")
                    .font(.system(size: 16))
                    .foregroundColor(textPrimary)
                    .lineLimit(1)
                
                HStack(spacing: 6) {
                    Circle()
                        .fill(successColor)
                        .frame(width: 7, height: 7)
                    Text("Sync active")
                        .font(.system(size: 13))
                        .foregroundColor(textSecondary)
                }
            }
            
            Spacer()
        }
        .settingsRowPadding()
    }
    
    // MARK: - Goals
    
    private var goalsSection: some View {
        settingsSection("Daily Goals") {
            settingsActionRow(
                icon: "figure.walk",
                iconColor: successColor,
                title: "Steps",
                value: userProfile.dailyStepGoal.formatted()
            ) {
                showingEditProfile = true
            }
            
            insetDivider
            
            settingsActionRow(
                icon: "flame.fill",
                iconColor: .fitnessOrange,
                title: "Calories",
                value: "\(Int(userProfile.dailyCalorieGoal))"
            ) {
                showingEditProfile = true
            }
            
            insetDivider
            
            settingsActionRow(
                icon: "moon.zzz.fill",
                iconColor: .fitnessPurple,
                title: "Sleep",
                value: String(format: "%.0fh", userProfile.sleepGoalHours)
            ) {
                showingEditProfile = true
            }
            
            insetDivider
            
            settingsActionRow(
                icon: "heart.fill",
                iconColor: dangerColor,
                title: "Max Heart Rate",
                value: "\(userProfile.maxHeartRate)"
            ) {
                showingEditProfile = true
            }
        }
    }
    
    // MARK: - Training
    
    private var trainingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            settingsSection("Training") {
                HStack(spacing: 12) {
                    iconSquare("figure.run", color: accentColor)
                    
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Runs per Week")
                            .font(.system(size: 16))
                            .foregroundColor(textPrimary)
                        
                        Text("How often you want to run")
                            .font(.system(size: 13))
                            .foregroundColor(textSecondary)
                    }
                    
                    Spacer()
                    
                    Picker("", selection: Binding(
                        get: { userProfile.weeklyRunFrequency },
                        set: { userProfile.setWeeklyRunFrequency($0) }
                    )) {
                        ForEach(3...7, id: \.self) { days in
                            Text("\(days)x").tag(days)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(accentColor)
                }
                .settingsRowPadding()
            }
            
            Text(runFrequencyDescription)
                .font(.system(size: 13))
                .foregroundColor(textSecondary)
                .padding(.horizontal, 16)
        }
    }
    
    private var runFrequencyDescription: String {
        switch userProfile.weeklyRunFrequency {
        case 7: return "Running every day - make most runs easy."
        case 6: return "6 days a week with 1 rest day"
        case 5: return "5 days a week - a strong balance of training and recovery."
        case 4: return "4 days a week - good for steady progress."
        case 3: return "3 days a week - solid for beginners."
        default: return "Customize your training frequency"
        }
    }
    
    // MARK: - Preferences
    
    private var preferencesSection: some View {
        settingsSection("Preferences") {
            settingsToggle(
                icon: "heart.fill",
                iconColor: .fitnessRed,
                title: "HealthKit",
                subtitle: healthKitEnabled ? "Syncing your health data" : "Health data disabled",
                isOn: $healthKitEnabled
            )
            .onChange(of: healthKitEnabled) { newValue in
                if newValue {
                    Task { await syncHealthData() }
                }
            }
            
            insetDivider
            
            settingsToggle(
                icon: "bell.fill",
                iconColor: .fitnessOrange,
                title: "Notifications",
                isOn: $notificationsEnabled
            )
            
            insetDivider
            
            settingsActionRow(
                icon: "bell.badge.fill",
                iconColor: .fitnessOrange,
                title: "View Notifications",
                subtitle: "Health insights and alerts"
            ) {
                showingNotifications = true
            }
            
            insetDivider
            
            settingsToggle(
                icon: "waveform",
                iconColor: .fitnessPurple,
                title: "Haptic Feedback",
                isOn: $hapticFeedback
            )
            
            insetDivider
            
            settingsToggle(
                icon: "ruler",
                iconColor: .fitnessBlue,
                title: "Metric Units",
                subtitle: useMetricUnits ? "kg, cm, km" : "lb, ft, mi",
                isOn: $useMetricUnits
            )
        }
    }
    
    private func settingsToggle(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String? = nil,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            iconSquare(icon, color: iconColor)
            
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundColor(textPrimary)
                
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(textSecondary)
                }
            }
            
            Spacer()
            
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(accentColor)
        }
        .settingsRowPadding()
    }
    
    // MARK: - Legal Section
    
    private var legalSection: some View {
        settingsSection("Legal") {
            settingsActionRow(
                icon: "doc.text.fill",
                iconColor: .fitnessBlue,
                title: "Privacy Policy"
            ) {
                UIApplication.shared.open(LegalLinks.privacyPolicy)
            }
        }
    }
    
    // MARK: - Account Section
    
    private var accountSection: some View {
        settingsSection("Account") {
            settingsActionRow(
                icon: "arrow.clockwise",
                iconColor: .fitnessBlue,
                title: "Sync Health Data"
            ) {
                Task { await syncHealthData() }
            }
            
            insetDivider
            
            settingsActionRow(
                icon: "rectangle.portrait.and.arrow.right",
                iconColor: textSecondary,
                title: "Sign Out",
                showChevron: false
            ) {
                showingSignOutAlert = true
            }
            
            insetDivider
            
            settingsActionRow(
                icon: "trash",
                iconColor: dangerColor,
                title: "Clear All Data",
                titleColor: dangerColor,
                showChevron: false
            ) {
                showingClearDataAlert = true
            }
            
            insetDivider
            
            settingsActionRow(
                icon: isDeleting ? "hourglass" : "person.crop.circle.badge.minus",
                iconColor: dangerColor,
                title: isDeleting ? "Deleting..." : "Delete Account",
                titleColor: dangerColor,
                showChevron: false
            ) {
                showingDeleteAccountAlert = true
            }
            .disabled(isDeleting)
        }
    }
    
    private func settingsActionRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String? = nil,
        value: String? = nil,
        titleColor: Color? = nil,
        showChevron: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                iconSquare(icon, color: iconColor)
                
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 16))
                        .foregroundColor(titleColor ?? textPrimary)
                        .lineLimit(1)
                    
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundColor(textSecondary)
                            .lineLimit(2)
                    }
                }
                
                Spacer()
                
                if let value = value {
                    Text(value)
                        .font(.system(size: 15))
                        .foregroundColor(textSecondary)
                        .lineLimit(1)
                }
                
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(disclosureColor)
                }
            }
            .settingsRowPadding()
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Settings Helpers
    
    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title)
            
            VStack(spacing: 0) {
                content()
            }
            .background(groupBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
    
    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 13, weight: .regular))
            .foregroundColor(textSecondary)
            .padding(.horizontal, 16)
    }
    
    private func iconSquare(_ systemName: String, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(color)
            .frame(width: 30, height: 30)
            .overlay {
                Image(systemName: systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
            }
    }
    
    private var insetDivider: some View {
        Divider()
            .background(separatorColor)
            .padding(.leading, 58)
    }
    
    // MARK: - Footer
    
    private var footer: some View {
        VStack(spacing: 6) {
            Text("Shared Stride v1.0")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(textSecondary)
            
            Text("Made for couples who run")
                .font(.system(size: 12))
                .foregroundColor(textMuted)
        }
        .padding(.top, 4)
    }
    
    // MARK: - Colors
    
    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "000000") : Color(hex: "F2F2F7")
    }
    
    private var groupBackground: Color {
        colorScheme == .dark ? Color(hex: "1C1C1E") : Color.white
    }
    
    private var separatorColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }
    
    private var textPrimary: Color {
        colorScheme == .dark ? .white : Color(hex: "1C1C1E")
    }
    
    private var textSecondary: Color {
        colorScheme == .dark ? Color.white.opacity(0.62) : Color(hex: "6E6E73")
    }
    
    private var disclosureColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.28) : Color(hex: "C7C7CC")
    }
    
    private var textMuted: Color {
        colorScheme == .dark ? .white.opacity(0.28) : Color(hex: "AEAEB2")
    }
    
    private var accentColor: Color { Color.appAccent }
    private var successColor: Color { Color(hex: "10B981") }
    private var dangerColor: Color { Color(hex: "EF4444") }
    
    // MARK: - Actions
    
    private func syncHealthData() async {
        await MainActor.run { syncStatus = .syncing }
        
        do {
            if healthKitService.authorizationStatus != .sharingAuthorized {
                await healthKitService.requestAuthorization()
            }
            
        await UserProfileManager.shared.syncFromHealthKit()
        await healthKitService.syncHealthMetrics()
            
            await MainActor.run { syncStatus = .success }
        
        try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run { syncStatus = .idle }
        } catch {
            await MainActor.run { syncStatus = .failed }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run { syncStatus = .idle }
        }
    }
    
    private func unpairPartner() {
        appState.clearPairingData()
    }
    
    private func clearAllData() {
        let context = PersistenceController.shared.container.viewContext
        let entityNames = ["HealthMetrics", "WorkoutLog", "HeartRateReading", "Goal", "Achievement", "NutritionEntry", "SupplementEntry"]
        
        for entityName in entityNames {
            let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: entityName)
            let deleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
            try? context.execute(deleteRequest)
        }
        
        try? context.save()
    }
    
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

private extension View {
    func settingsRowPadding() -> some View {
        self
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 54)
    }
}

// MARK: - Edit Profile View

struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var userProfile = UserProfileManager.shared
    
    @Binding var userName: String
    
    @State private var localWeight: Double
    @State private var localHeight: Double
    @State private var localAge: Int
    @State private var localSteps: Int
    @State private var localCalories: Double
    @State private var localSleep: Double
    @State private var isLoading = false
    
    init(userName: Binding<String>) {
        self._userName = userName
        let profile = UserProfileManager.shared
        _localWeight = State(initialValue: profile.weight ?? 70.0)
        _localHeight = State(initialValue: profile.height ?? 175.0)
        _localAge = State(initialValue: profile.age ?? 25)
        _localSteps = State(initialValue: profile.dailyStepGoal)
        _localCalories = State(initialValue: profile.dailyCalorieGoal)
        _localSleep = State(initialValue: profile.sleepGoalHours)
    }
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 32) {
                    // Name Section
                    VStack(alignment: .leading, spacing: 12) {
                        sectionLabel("Name")
                        
                        TextField("Your name", text: $userName)
                            .font(.system(size: 17))
                                .padding(16)
                            .background(cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        
                        // Body Metrics
                    VStack(alignment: .leading, spacing: 12) {
                            HStack {
                            sectionLabel("Body Metrics")
                                Spacer()
                                Button {
                                Task { await syncFromHealth() }
                                } label: {
                                    HStack(spacing: 4) {
                                    if isLoading {
                                        ProgressView().scaleEffect(0.7)
                                        }
                                        Image(systemName: "heart.fill")
                                            .font(.system(size: 10))
                                    Text("Sync")
                                        .font(.system(size: 12, weight: .medium))
                                    }
                                .foregroundColor(Color(hex: "EF4444"))
                                }
                            .disabled(isLoading)
                            }
                            
                        VStack(spacing: 0) {
                                metricRow(label: "Weight", value: $localWeight, unit: "kg", range: 30...200)
                            Divider().padding(.leading, 16)
                                metricRow(label: "Height", value: $localHeight, unit: "cm", range: 100...250)
                            Divider().padding(.leading, 16)
                            ageRow
                        }
                        .background(cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    
                    // Goals
                    VStack(alignment: .leading, spacing: 12) {
                        sectionLabel("Daily Goals")
                        
                        VStack(spacing: 16) {
                            goalSlider(icon: "figure.walk", label: "Steps", value: Binding(get: { Double(localSteps) }, set: { localSteps = Int($0) }), range: 5000...25000, step: 1000, format: { Int($0).formatted() }, color: Color(hex: "10B981"))
                            
                            goalSlider(icon: "flame.fill", label: "Calories", value: $localCalories, range: 200...1500, step: 50, format: { "\(Int($0)) kcal" }, color: Color(hex: "F59E0B"))
                            
                            goalSlider(icon: "moon.zzz.fill", label: "Sleep", value: $localSleep, range: 5...10, step: 0.5, format: { String(format: "%.0fh", $0) }, color: Color(hex: "8B5CF6"))
                            }
                        }
                    }
                    .padding(20)
                }
            .background(backgroundColor.ignoresSafeArea())
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveChanges()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(Color(hex: "6366F1"))
                }
            }
        }
    }
    
    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(textTertiary)
            .textCase(.uppercase)
            .tracking(0.5)
    }
    
    private func metricRow(label: String, value: Binding<Double>, unit: String, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(textPrimary)
            
            Spacer()
            
            HStack(spacing: 12) {
                Button {
                    if value.wrappedValue > range.lowerBound { value.wrappedValue -= 1 }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: "6366F1"))
                        .frame(width: 32, height: 32)
                        .background(Color(hex: "6366F1").opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                
                Text("\(Int(value.wrappedValue)) \(unit)")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(textPrimary)
                    .frame(minWidth: 70)
                
                Button {
                    if value.wrappedValue < range.upperBound { value.wrappedValue += 1 }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(hex: "6366F1"))
                        .frame(width: 32, height: 32)
                        .background(Color(hex: "6366F1").opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .padding(16)
    }
    
    private var ageRow: some View {
            HStack {
            Text("Age")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(textPrimary)
                
                Spacer()
                
            Stepper("\(localAge) years", value: $localAge, in: 13...100)
                .font(.system(size: 15, weight: .semibold))
        }
        .padding(16)
    }
    
    private func goalSlider(icon: String, label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: (Double) -> String, color: Color) -> some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
                
                Text(label)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(textPrimary)
                
                Spacer()
                
                Text(format(value.wrappedValue))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(color)
            }
            
            Slider(value: value, in: range, step: step)
                .tint(color)
        }
        .padding(16)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    
    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")
    }
    
    private var cardBackground: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
    }
    
    private var textPrimary: Color {
        colorScheme == .dark ? .white : Color(hex: "1A1A1A")
    }
    
    private var textSecondary: Color {
        colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B")
    }
    
    private var textTertiary: Color {
        colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF")
    }
    
    private func syncFromHealth() async {
        await MainActor.run { isLoading = true }
        await UserProfileManager.shared.syncFromHealthKit()
        await MainActor.run {
            localWeight = userProfile.weight ?? localWeight
            localHeight = userProfile.height ?? localHeight
            localAge = userProfile.age ?? localAge
            isLoading = false
        }
    }
    
    private func saveChanges() {
        userProfile.setManualWeight(localWeight)
        userProfile.setManualHeight(localHeight)
        userProfile.setManualAge(localAge)
        userProfile.setDailyStepGoal(localSteps)
        userProfile.setDailyCalorieGoal(localCalories)
        userProfile.setSleepGoal(localSleep)
    }
}

// MARK: - Connect Partner Sheet

struct ConnectPartnerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var appState: AppState
    
    @State private var partnerUsername = ""
    @State private var myUsername = ""
    @State private var isLoadingMyUsername = false
    @State private var showCopiedToast = false
    @State private var statusMessage = ""
    @State private var isPairing = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundColor.ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        // Icon
                        ZStack {
                            Circle()
                                .fill(Color.partnerColor.opacity(0.15))
                                .frame(width: 80, height: 80)
                            
                            HStack(spacing: -8) {
                                Image(systemName: "figure.run")
                                    .font(.system(size: 28, weight: .medium))
                                    .foregroundColor(.userColor)
                                
                                Image(systemName: "figure.run")
                                    .font(.system(size: 28, weight: .medium))
                                    .foregroundColor(.partnerColor)
                            }
                        }
                        .padding(.top, 24)
                        
                        // Title
                        VStack(spacing: 8) {
                            Text("Connect Your Partner")
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .foregroundColor(textPrimary)
                            
                            Text("Enter their username to start running together")
                                .font(.system(size: 15))
                                .foregroundColor(textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        
                        // My Username Section
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your username")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(textTertiary)
                            
                            HStack {
                                if isLoadingMyUsername {
                                    Text("Loading...")
                                        .font(.system(size: 15))
                                        .foregroundColor(textSecondary)
                                } else if myUsername.isEmpty {
                                    Text("Not set")
                                        .font(.system(size: 15))
                                        .foregroundColor(textSecondary)
                                } else {
                                    Text(myUsername)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(textPrimary)
                                }
                                
                                Spacer()
                                
                                Button {
                                    copyUsername()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 12, weight: .semibold))
                                        Text("Copy")
                                            .font(.system(size: 13, weight: .semibold))
                                    }
                                    .foregroundColor(accentColor)
                                }
                                .disabled(myUsername.isEmpty)
                            }
                            .padding(16)
                            .background(cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        
                        // Partner Username Input
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Partner's username")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(textTertiary)
                            
                            TextField("Enter username", text: $partnerUsername)
                                .font(.system(size: 15))
                                .autocapitalization(.none)
                                .autocorrectionDisabled()
                                .padding(16)
                                .background(cardBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        
                        // Connect Button
                        Button {
                            pairWithPartner()
                        } label: {
                            HStack(spacing: 8) {
                                if isPairing {
                                    ProgressView()
                                        .tint(.white)
                                        .scaleEffect(0.9)
                                } else {
                                    Image(systemName: "link")
                                        .font(.system(size: 14, weight: .semibold))
                                    Text("Connect")
                                        .font(.system(size: 15, weight: .bold))
                                }
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(partnerUsername.isEmpty ? Color.partnerColor.opacity(0.5) : Color.partnerColor)
                            )
                        }
                        .disabled(isPairing || partnerUsername.isEmpty)
                        
                        // Status Message
                        if !statusMessage.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: statusMessage.contains("connected") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 14))
                                Text(statusMessage)
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .foregroundColor(statusMessage.contains("connected") ? .fitnessGreen : .fitnessRed)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill((statusMessage.contains("connected") ? Color.fitnessGreen : Color.fitnessRed).opacity(0.1))
                            )
                        }
                        
                        Spacer()
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Connect Partner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(textSecondary)
                }
            }
            .onAppear {
                loadMyUsername()
            }
            .overlay(alignment: .bottom) {
                if showCopiedToast {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                        Text("Username copied")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundColor(.fitnessGreen)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(cardBackground)
                            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                    )
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }
    
    // MARK: - Colors
    
    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")
    }
    
    private var cardBackground: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
    }
    
    private var textPrimary: Color {
        colorScheme == .dark ? .white : Color(hex: "1A1A1A")
    }
    
    private var textSecondary: Color {
        colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563")
    }
    
    private var textTertiary: Color {
        colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF")
    }
    
    private var accentColor: Color { Color(hex: "6366F1") }
    
    // MARK: - Actions
    
    private func loadMyUsername() {
        guard let myUID = authVM.user?.uid else { return }
        isLoadingMyUsername = true
        
        Firestore.firestore().collection("users").document(myUID).getDocument { doc, _ in
            DispatchQueue.main.async {
                self.myUsername = doc?.data()?["username"] as? String ?? ""
                self.isLoadingMyUsername = false
            }
        }
    }
    
    private func copyUsername() {
        guard !myUsername.isEmpty else { return }
        UIPasteboard.general.string = myUsername
        Haptics.success()
        
        withAnimation(.spring(response: 0.35)) {
            showCopiedToast = true
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation {
                showCopiedToast = false
            }
        }
    }
    
    private func pairWithPartner() {
        guard let myUID = authVM.user?.uid else { return }
        let trimmed = partnerUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "Please enter a username"
            return
        }

        Haptics.impact(.medium)
        isPairing = true
        statusMessage = ""

        let db = Firestore.firestore()

        // Search for partner by username (case-insensitive with fallback)
        findPartnerByUsername(trimmed, in: db) { result in
            switch result {
            case .failure(let error):
                isPairing = false
                statusMessage = "Error: \(error.localizedDescription)"
                Haptics.error()

            case .success(let doc):
                guard let doc = doc else {
                    isPairing = false
                    statusMessage = "No user found with that username."
                    Haptics.warning()
                    return
                }

                let partnerUID = doc.documentID

                if partnerUID == myUID {
                    isPairing = false
                    statusMessage = "You can't pair with yourself!"
                    Haptics.warning()
                    return
                }

                // Update my document (also write usernameLower for future searches)
                db.collection("users").document(myUID).setData([
                    "partnerUsername": trimmed,
                    "partnerUID": partnerUID,
                    "usernameLower": myUsername.lowercased()
                ], merge: true)

                // Update partner's document
                db.collection("users").document(partnerUID).setData([
                    "partnerUsername": myUsername,
                    "partnerUID": myUID
                ], merge: true) { err in
                    isPairing = false

                    if let e = err {
                        statusMessage = "Error: \(e.localizedDescription)"
                        Haptics.error()
                    } else {
                        Haptics.success()
                        statusMessage = "You're now connected! 🏃‍♂️🏃‍♀️"

                        // Update app state and configure services
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                            appState.partnerUID = partnerUID
                            UserDefaults.standard.set(false, forKey: "skippedPairing")

                            // Configure couple services so data starts syncing immediately
                            let coupleId = [myUID, partnerUID].sorted().joined(separator: "_")
                            FitnessCoupleService.shared.configure(coupleId: coupleId, partnerUID: partnerUID)
                            CoupleHealthKitService.shared.configure(partnerUID: partnerUID)
                            RunPhotoService.shared.configure(coupleId: coupleId, partnerUID: partnerUID)

                            Task {
                                await FitnessCoupleService.shared.syncAllData()
                                await CoupleHealthKitService.shared.syncAndUploadMyHealthData()
                            }

                            dismiss()
                        }
                    }
                }
            }
        }
    }

    /// Searches for a partner by username: tries case-insensitive `usernameLower` first, then falls back to exact `username`.
    private func findPartnerByUsername(_ username: String, in db: Firestore, completion: @escaping (Result<QueryDocumentSnapshot?, Error>) -> Void) {
        db.collection("users").whereField("usernameLower", isEqualTo: username.lowercased())
            .getDocuments { snapshot, error in
                if let error = error {
                    completion(.failure(error))
                    return
                }
                if let doc = snapshot?.documents.first {
                    completion(.success(doc))
                    return
                }
                // Fallback: try exact match on original username field
                db.collection("users").whereField("username", isEqualTo: username)
                    .getDocuments { snapshot2, error2 in
                        if let error2 = error2 {
                            completion(.failure(error2))
                            return
                        }
                        completion(.success(snapshot2?.documents.first))
                    }
            }
    }
}

#Preview {
    ProfileView()
        .environment(\.managedObjectContext, PersistenceController.preview.container.viewContext)
        .environmentObject(HealthKitService(context: PersistenceController.preview.container.viewContext))
        .environmentObject(AuthViewModel())
        .environmentObject(AppState())
}
