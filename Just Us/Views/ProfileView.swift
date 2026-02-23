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
                VStack(spacing: 32) {
                    profileHeader
                    
                    // Show partner card if partnered, or connect button if not
                    if hasPartner {
                        partnerCard
                    } else {
                        connectPartnerCard
                    }
                        
                    goalsOverview
                    
                    trainingPreferences
                        
                    settingsSection
                        
                    legalSection
                        
                    accountSection
                        
                    footer
                    }
                    .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 100)
                }
            .background(backgroundColor.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Settings")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(textPrimary)
                }
            }
            .sheet(isPresented: $showingEditProfile) {
                EditProfileView(userName: $userName)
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
    
    // MARK: - Profile Header
    
    private var profileHeader: some View {
        VStack(spacing: 20) {
                // Avatar
            Button { showingEditProfile = true } label: {
                ZStack {
                    Circle()
                        .fill(accentGradient)
                        .frame(width: 88, height: 88)
                    
                    Text(avatarInitial)
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    
                    // Edit indicator
                    Circle()
                        .fill(cardBackground)
                        .frame(width: 28, height: 28)
                        .overlay(
                    Image(systemName: "pencil")
                                .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accentColor)
                        )
                        .offset(x: 32, y: 32)
                }
            }
            .buttonStyle(ScaleButtonStyle())
            
            VStack(spacing: 6) {
                Text(userName.isEmpty ? "Your Name" : userName)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(textPrimary)
                
                // Username
                if !fitnessService.myUsername.isEmpty && fitnessService.myUsername != "You" {
                    Text("@\(fitnessService.myUsername)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(accentColor)
                }
                
                // Quick stats
                HStack(spacing: 16) {
                    if let weight = userProfile.weight {
                        statChip("\(Int(weight)) kg", icon: "scalemass")
                    }
                    if let height = userProfile.height {
                        statChip("\(Int(height)) cm", icon: "ruler")
                    }
                    if let age = userProfile.age {
                        statChip("\(age) yrs", icon: "calendar")
                    }
                }
            }
            
            // Health sync status
            syncStatusButton
        }
        .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
    
    private var avatarInitial: String {
        userName.isEmpty ? "?" : String(userName.prefix(1)).uppercased()
    }
    
    private func statChip(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
                    Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(textTertiary)
            
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(textSecondary)
        }
    }
    
    private var syncStatusButton: some View {
            Button {
            Task { await syncHealthData() }
            } label: {
            HStack(spacing: 8) {
                Group {
                    switch syncStatus {
                    case .idle:
                        Image(systemName: healthKitService.authorizationStatus == .sharingAuthorized ? "checkmark.circle.fill" : "heart.fill")
                            .foregroundColor(healthKitService.authorizationStatus == .sharingAuthorized ? successColor : accentColor)
                    case .syncing:
                        ProgressView()
                            .scaleEffect(0.8)
                            .tint(accentColor)
                    case .success:
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(successColor)
                    case .failed:
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundColor(dangerColor)
                    }
                }
                .font(.system(size: 14))
                
                Text(syncStatusText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(surfaceSecondary)
            )
        }
        .disabled(syncStatus == .syncing)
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
    
    // MARK: - Connect Partner Card (for users who skipped pairing)
    
    private var connectPartnerCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                // Icon
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.partnerColor.opacity(0.3), Color.partnerColor.opacity(0.15)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 48, height: 48)
                    
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.partnerColor)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("Connect Your Partner")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(textPrimary)
                    
                    Text("Share your running journey together")
                        .font(.system(size: 13))
                        .foregroundColor(textTertiary)
                }
                
                Spacer()
            }
            
            // Connect button
            Button {
                showingConnectPartner = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Connect Partner")
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(
                        colors: [Color.partnerColor, Color.partnerColor.opacity(0.8)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sheet(isPresented: $showingConnectPartner) {
            ConnectPartnerSheet()
                .environmentObject(authVM)
                .environmentObject(appState)
        }
    }
    
    // MARK: - Partner Card
    
    private var partnerCard: some View {
        let partnerName = fitnessService.partnerUsername.isEmpty ? "Partner" : fitnessService.partnerUsername
        
        return VStack(spacing: 16) {
            HStack(spacing: 16) {
                // Avatars stacked
                ZStack {
                        Circle()
                            .fill(Color.userColor.opacity(0.2))
                            .frame(width: 44, height: 44)
                            .overlay(
                            Text(avatarInitial)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.userColor)
                            )
                        
                        Circle()
                            .fill(Color.partnerColor.opacity(0.2))
                            .frame(width: 44, height: 44)
                            .overlay(
                                Text(String(partnerName.prefix(1)).uppercased())
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.partnerColor)
                            )
                        .offset(x: 24)
                    }
                .frame(width: 68)
                    
                    VStack(alignment: .leading, spacing: 4) {
                    Text("Paired with \(partnerName)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textPrimary)
                        
                        HStack(spacing: 6) {
                            Circle()
                                .fill(successColor)
                                .frame(width: 6, height: 6)
                        Text("Sync active")
                            .font(.system(size: 12, weight: .medium))
                                .foregroundColor(successColor)
                        }
                    }
                    
                    Spacer()
                
                    Button {
                    showingUnpairConfirm = true
                    } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(textTertiary)
                        .frame(width: 32, height: 32)
                        .background(surfaceSecondary)
                        .clipShape(Circle())
                }
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    
    // MARK: - Subscription Card
    
    private var subscriptionCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                // Icon
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.2), accentColor.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 48, height: 48)
                    
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(accentColor)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("All Features Unlocked")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(textPrimary)
                    }
                    
                    Text("No subscriptions. No paywalls.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(textSecondary)
                }
                
                Spacer()
            }
            
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    
    private func pricingPill(_ price: String, period: String, highlight: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(price)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(highlight ? accentColor : textPrimary)
            Text("per \(period)")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(highlight ? accentColor.opacity(0.1) : surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(highlight ? accentColor.opacity(0.3) : Color.clear, lineWidth: 1)
        )
    }
    
    // MARK: - Goals Overview
    
    private var goalsOverview: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Daily Goals")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(textTertiary)
                    .textCase(.uppercase)
                    .tracking(0.5)
                
                Spacer()
                
                Button { showingEditProfile = true } label: {
                    Text("Edit")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(accentColor)
                }
            }
            .padding(.horizontal, 4)
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                goalTile(icon: "figure.walk", label: "Steps", value: userProfile.dailyStepGoal.formatted(), color: successColor)
                goalTile(icon: "flame.fill", label: "Calories", value: "\(Int(userProfile.dailyCalorieGoal))", color: .fitnessOrange)
                goalTile(icon: "moon.zzz.fill", label: "Sleep", value: String(format: "%.0fh", userProfile.sleepGoalHours), color: .fitnessPurple)
                goalTile(icon: "heart.fill", label: "Max HR", value: "\(userProfile.maxHeartRate)", color: dangerColor)
            }
        }
    }
    
    // MARK: - Training Preferences
    
    private var trainingPreferences: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Training")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)
                .padding(.horizontal, 4)
            
            // Weekly Run Frequency
            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(accentColor.opacity(0.15))
                                .frame(width: 40, height: 40)
                            
                            Image(systemName: "figure.run")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(accentColor)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Runs per Week")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(textPrimary)
                            
                            Text("How often you want to run")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundColor(textTertiary)
                        }
                    }
                    
                    Spacer()
                    
                    Picker("", selection: Binding(
                        get: { userProfile.weeklyRunFrequency },
                        set: { userProfile.setWeeklyRunFrequency($0) }
                    )) {
                        ForEach(3...7, id: \.self) { days in
                            Text("\(days)x")
                                .tag(days)
                        }
                    }
                    .pickerStyle(.menu)
                    .accentColor(accentColor)
                }
                .padding(16)
                .background(cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                
                // Description of current setting
                HStack {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                        .foregroundColor(textTertiary)
                    
                    Text(runFrequencyDescription)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(textTertiary)
                }
                .padding(.horizontal, 4)
                .padding(.top, 8)
            }
        }
    }
    
    private var runFrequencyDescription: String {
        switch userProfile.weeklyRunFrequency {
        case 7: return "Running every day—make most runs easy!"
        case 6: return "6 days a week with 1 rest day"
        case 5: return "5 days a week—great balance"
        case 4: return "4 days a week—every other day style"
        case 3: return "3 days a week—solid for beginners"
        default: return "Customize your training frequency"
        }
    }
    
    private func goalTile(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.15))
                    .frame(width: 40, height: 40)
                
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
            }
            
            VStack(alignment: .leading, spacing: 2) {
            Text(value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(textPrimary)
            
            Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(textTertiary)
            }
            
            Spacer()
        }
        .padding(14)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    
    // MARK: - Settings Section
    
    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Preferences")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)
                .padding(.horizontal, 4)
            
            VStack(spacing: 2) {
                settingsToggle(
                    icon: "heart.fill",
                    iconColor: .fitnessRed,
                    title: "HealthKit",
                    subtitle: healthKitEnabled ? "Syncing your health data" : "Health data disabled",
                    isOn: $healthKitEnabled,
                    isFirst: true
                )
                .onChange(of: healthKitEnabled) { newValue in
                    if newValue {
                        Task { await syncHealthData() }
                    }
                }
                
                settingsToggle(
                    icon: "bell.fill",
                    iconColor: .fitnessOrange,
                    title: "Notifications",
                    isOn: $notificationsEnabled
                )
                
                settingsToggle(
                    icon: "waveform",
                    iconColor: .fitnessPurple,
                    title: "Haptic Feedback",
                    isOn: $hapticFeedback
                )
                
                settingsToggle(
                    icon: "ruler",
                    iconColor: .fitnessBlue,
                    title: "Metric Units",
                    subtitle: useMetricUnits ? "kg, cm, km" : "lb, ft, mi",
                    isOn: $useMetricUnits,
                    isLast: true
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
    
    private func settingsToggle(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String? = nil,
        isOn: Binding<Bool>,
        isFirst: Bool = false,
        isLast: Bool = false
    ) -> some View {
        HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconColor.opacity(0.15))
                        .frame(width: 36, height: 36)
                    
                    Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(iconColor)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(textPrimary)
                    
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(textTertiary)
                }
                }
                
                Spacer()
                
                Toggle("", isOn: isOn)
                    .labelsHidden()
                    .tint(accentColor)
            }
            .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(cardBackground)
    }
    
    // MARK: - Legal Section
    
    private var legalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Legal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)
                .padding(.horizontal, 4)
            
            VStack(spacing: 2) {
                settingsButton(
                    icon: "doc.text.fill",
                    iconColor: .fitnessBlue,
                    title: "Privacy Policy",
                    isFirst: true,
                    isLast: true
                ) {
                    UIApplication.shared.open(LegalLinks.privacyPolicy)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
    
    // MARK: - Account Section
    
    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Account")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)
                .padding(.horizontal, 4)
            
            VStack(spacing: 2) {
                settingsButton(
                    icon: "arrow.clockwise",
                    iconColor: .fitnessBlue,
                    title: "Sync Health Data",
                    isFirst: true
                ) {
                    Task { await syncHealthData() }
                }
                
                settingsButton(
                    icon: "rectangle.portrait.and.arrow.right",
                    iconColor: textSecondary,
                    title: "Sign Out"
                ) {
                    showingSignOutAlert = true
                }
                
                settingsButton(
                    icon: "trash",
                    iconColor: dangerColor,
                    title: "Clear All Data"
                ) {
                    showingClearDataAlert = true
                }
                
                Button {
                    showingDeleteAccountAlert = true
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(dangerColor.opacity(0.15))
                                .frame(width: 36, height: 36)
                            
                            if isDeleting {
                                ProgressView()
                                    .scaleEffect(0.8)
                                    .tint(dangerColor)
                            } else {
                                Image(systemName: "person.crop.circle.badge.minus")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(dangerColor)
                            }
                        }
                        
                        Text(isDeleting ? "Deleting..." : "Delete Account")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(dangerColor)
                        
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(cardBackground)
                }
                .buttonStyle(.plain)
                .disabled(isDeleting)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
    
    private func settingsButton(
        icon: String,
        iconColor: Color,
        title: String,
        isFirst: Bool = false,
        isLast: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(iconColor.opacity(0.15))
                        .frame(width: 36, height: 36)
                    
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(iconColor)
                }
                
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(iconColor == dangerColor ? dangerColor : textPrimary)
                
                Spacer()
                
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(textTertiary)
                    }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(cardBackground)
                }
                .buttonStyle(.plain)
            }
            
    // MARK: - Footer
    
    private var footer: some View {
            VStack(spacing: 8) {
            Text("Shared Stride v1.0")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(textTertiary)
            
            Text("Made with ❤️ for couples")
                .font(.system(size: 12))
                .foregroundColor(textMuted)
        }
        .padding(.top, 16)
    }
    
    // MARK: - Colors
    
    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")
    }
    
    private var cardBackground: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
    }
    
    private var surfaceSecondary: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04)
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
    
    private var textMuted: Color {
        colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB")
    }
    
    private var accentColor: Color { Color(hex: "6366F1") }
    private var successColor: Color { Color(hex: "10B981") }
    private var dangerColor: Color { Color(hex: "EF4444") }
    
    private var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accentColor, accentColor.opacity(0.7)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    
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
        guard !partnerUsername.isEmpty else {
            statusMessage = "Please enter a username"
            return
        }
        
        Haptics.impact(.medium)
        isPairing = true
        statusMessage = ""
        
        let db = Firestore.firestore()
        
        // Search for partner by username
        db.collection("users").whereField("username", isEqualTo: partnerUsername)
            .getDocuments { snapshot, error in
                if let error = error {
                    isPairing = false
                    statusMessage = "Error: \(error.localizedDescription)"
                    Haptics.error()
                    return
                }
                
                guard let doc = snapshot?.documents.first else {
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
                
                // Update my document
                db.collection("users").document(myUID).setData([
                    "partnerUsername": partnerUsername,
                    "partnerUID": partnerUID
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
                        
                        // Update app state
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                            appState.partnerUID = partnerUID
                            UserDefaults.standard.set(false, forKey: "skippedPairing")
                            dismiss()
                        }
                    }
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
