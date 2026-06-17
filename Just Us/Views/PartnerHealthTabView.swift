//
//  PartnerHealthTabView.swift
//  Just Us
//
//  Dedicated tab for viewing your partner's health data
//

import SwiftUI
import CoreData
import UIKit

@MainActor
struct PartnerHealthTabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var healthKitService: HealthKitService
    @EnvironmentObject var fitnessService: FitnessCoupleService
    @EnvironmentObject var coupleHealthService: CoupleHealthKitService
    @EnvironmentObject var appState: AppState
    @AppStorage("userName") private var userName = ""
    
    @State private var isLoading = false
    @State private var selectedSection = 0
    @State private var animateOnAppear = false
    @State private var showingBatteryDetail = false
    @State private var showingStressDetail = false
    
    // Detail sheet states for enhanced sections
    @State private var showingActivityDetail = false
    @State private var showingSleepDetail = false
    @State private var showingVitalsDetail = false
    @State private var showingHeartRateDetail = false
    @State private var showingHRVDetail = false
    
    private var partnerName: String {
        fitnessService.partnerUsername.isEmpty ? "Partner" : fitnessService.partnerUsername
    }
    
    private var myDisplayName: String {
        userName.isEmpty ? "You" : userName
    }
    
    // Real partner data from CoupleHealthKitService
    private var partnerHealth: HealthScore {
        coupleHealthService.partnerHealth
    }
    
    private var myHealth: HealthScore {
        coupleHealthService.myHealth
    }
    
    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")
    }
    
    private var cardBg: Color {
        colorScheme == .dark ? Color(hex: "141419") : Color.white
    }
    
    // Dynamic partner color based on gender
    // Male = Blue, Female = Pink (default)
    private var partnerAccentColor: Color {
        if partnerHealth.isMale {
            return Color(hex: "3B82F6") // Blue for male
        } else {
            return Color(hex: "EC4899") // Pink for female (default)
        }
    }
    
    // Lighter variant for gradients
    private var partnerAccentColorLight: Color {
        if partnerHealth.isMale {
            return Color(hex: "60A5FA") // Light blue for male
        } else {
            return Color(hex: "FF6B9D") // Light pink for female
        }
    }
    
    // MARK: - Data Availability Checks
    
    private var isHealthKitAuthorized: Bool {
        healthKitService.authorizationStatus == .sharingAuthorized
    }
    
    private var hasPartnerData: Bool {
        // Check if partner has synced any meaningful data
        let health = partnerHealth
        return health.steps > 0 || health.sleepHours > 0 || health.restingHeartRate > 0 || health.activeCalories > 0
    }

    private var partnerHasSynced: Bool {
        // Consider synced if we have a Firestore document for the partner (even if all values are 0 early in the day)
        // OR if we've successfully fetched data and have non-zero metrics
        coupleHealthService.lastSyncTime != nil && (coupleHealthService.partnerHealthData != nil || hasPartnerData)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                // Background gradient
                backgroundView
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: FitSpacing.lg) {
                        // Page title header - matches other tabs
                        pageHeader
                            .opacity(animateOnAppear ? 1 : 0)
                            .offset(y: animateOnAppear ? 0 : 20)
                        
                        // Main content area - extracted to reduce type complexity
                        mainContentArea
                    }
                    .padding(.horizontal, FitSpacing.lg)
                    .padding(.top, FitSpacing.md)
                    .padding(.bottom, 120)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await refreshData()
            }
            .task {
                await initialLoad()
            }
            .onAppear {
                withAnimation(.easeOut(duration: 0.6).delay(0.1)) {
                    animateOnAppear = true
                }
            }
            .sheet(isPresented: $showingBatteryDetail) {
                PartnerBatteryDetailSheet(
                    partnerName: partnerName,
                    batteryLevel: partnerHealth.effectiveBodyBattery,  // Use same value as card
                    partnerHealth: partnerHealth
                )
            }
            .sheet(isPresented: $showingStressDetail) {
                PartnerStressDetailSheet(
                    partnerName: partnerName,
                    stressLevel: partnerHealth.effectiveStress,
                    partnerHealth: partnerHealth
                )
            }
        }
    }
    
    // MARK: - Main Content Area
    // Extracted to reduce body complexity and prevent type system stack overflow
    
    @ViewBuilder
    private var mainContentArea: some View {
        // Check for HealthKit authorization first
        if !isHealthKitAuthorized {
            healthKitNotConnectedView
                .opacity(animateOnAppear ? 1 : 0)
                .offset(y: animateOnAppear ? 0 : 20)
        } else if !partnerHasSynced {
            // Partner hasn't synced yet
            partnerNotSyncedView
                .opacity(animateOnAppear ? 1 : 0)
                .offset(y: animateOnAppear ? 0 : 20)
        } else {
            // Normal content when everything is connected
            connectedContentArea
        }
    }
    
    @ViewBuilder
    private var connectedContentArea: some View {
        // Health sync overview
        healthSyncCard
            .opacity(animateOnAppear ? 1 : 0)
            .offset(y: animateOnAppear ? 0 : 20)
        
        // Category tabs
        categoryPicker
            .opacity(animateOnAppear ? 1 : 0)
            .offset(y: animateOnAppear ? 0 : 15)
        
        // Content based on selected section
        sectionContent
            .opacity(animateOnAppear ? 1 : 0)
            .offset(y: animateOnAppear ? 0 : 10)
        
        // Live activity indicator
        if fitnessService.partnerFitnessData.isRunning {
            liveRunCard
                .transition(.scale.combined(with: .opacity))
        }
    }
    
    // MARK: - Background
    
    private var backgroundView: some View {
        ZStack {
            backgroundColor.ignoresSafeArea()

            // Subtle dual-tone gradient at top
            VStack {
                ZStack {
                    // Primary accent glow
                    RadialGradient(
                        colors: [
                            partnerAccentColor.opacity(colorScheme == .dark ? 0.12 : 0.08),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: 350
                    )

                    // Secondary warm glow
                    RadialGradient(
                        colors: [
                            partnerAccentColorLight.opacity(colorScheme == .dark ? 0.06 : 0.04),
                            Color.clear
                        ],
                        center: .topTrailing,
                        startRadius: 20,
                        endRadius: 300
                    )
                }
                .frame(height: 320)
                .ignoresSafeArea()

                Spacer()
            }
        }
    }
    
    // MARK: - Top Header (Compact sync status)
    
    // MARK: - Page Header (matches other tabs)
    
    private var pageHeader: some View {
        VStack(spacing: FitSpacing.lg) {
            // Top row: name + avatar
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(partnerName)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                    HStack(spacing: 8) {
                        // Sync status
                        syncStatusPill

                        // Running status (only show if partner is running)
                        if fitnessService.partnerFitnessData.isRunning {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(Color.fitnessGreen)
                                    .frame(width: 6, height: 6)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.fitnessGreen.opacity(0.4), lineWidth: 2)
                                            .frame(width: 12, height: 12)
                                    )
                                Text("Running")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.fitnessGreen)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(Color.fitnessGreen.opacity(0.12))
                            )
                        }
                    }
                }

                Spacer()

                // Partner avatar with ring
                ZStack {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [partnerAccentColor, partnerAccentColorLight],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2.5
                        )
                        .frame(width: 52, height: 52)

                    partnerAvatarView(size: 46)
                }
            }

            // Quick glance health overview bar
            if partnerHasSynced {
                quickGlanceBar
            }
        }
    }

    // MARK: - Quick Glance Health Bar

    private var quickGlanceBar: some View {
        let score = partnerHealth.effectiveHealthScore
        let battery = partnerHealth.effectiveBodyBattery
        let stress = partnerHealth.effectiveStress

        return HStack(spacing: 0) {
            quickGlanceItem(
                icon: "heart.fill",
                value: "\(score)",
                label: "Health",
                color: scoreColor(score)
            )

            quickGlanceDivider

            quickGlanceItem(
                icon: "bolt.fill",
                value: "\(battery)%",
                label: "Energy",
                color: batteryColor(battery)
            )

            quickGlanceDivider

            quickGlanceItem(
                icon: "brain.head.profile",
                value: stressLabelForPercent(stress),
                label: "\(stress)%",
                color: stressColorForPercent(stress)
            )

            quickGlanceDivider

            quickGlanceItem(
                icon: "moon.fill",
                value: formatSleepHours(partnerHealth.sleepHours),
                label: "Sleep",
                color: Color.fitnessPurple
            )
        }
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                        .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.2 : 0.04), radius: 8, y: 4)
    }

    private func quickGlanceItem(icon: String, value: String, label: String, color: Color) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.appSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var quickGlanceDivider: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06))
            .frame(width: 1, height: 36)
    }

    private func scoreColor(_ score: Int) -> Color {
        switch score {
        case 80...100: return Color.fitnessGreen
        case 60...79: return Color.fitnessBlue
        case 40...59: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    // MARK: - Empty State Views
    
    private var healthKitNotConnectedView: some View {
        VStack(spacing: 28) {
            Spacer()
                .frame(height: 30)

            // Icon with layered rings
            ZStack {
                Circle()
                    .fill(Color.fitnessOrange.opacity(0.06))
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(Color.fitnessOrange.opacity(0.10))
                    .frame(width: 90, height: 90)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.fitnessOrange.opacity(0.2), Color.fitnessOrange.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 64, height: 64)
                Image(systemName: "applewatch.radiowaves.left.and.right")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(.fitnessOrange)
            }

            VStack(spacing: 10) {
                Text("Connect Apple Health")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Text("Connect Apple Health and wear your Apple Watch to see your partner's health data here.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(.appSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }

            // Steps to connect
            VStack(alignment: .leading, spacing: 14) {
                setupStepRow(number: 1, text: "Open the Settings app")
                setupStepRow(number: 2, text: "Tap Privacy & Security → Health")
                setupStepRow(number: 3, text: "Find Shared Stride and enable all permissions")
                setupStepRow(number: 4, text: "Wear your Apple Watch to sync health data")
            }
            .padding(FitSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F3F4F6"))
                    .overlay(
                        RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                            .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.03), lineWidth: 1)
                    )
            )

            Button {
                Task {
                    await healthKitService.requestAuthorization()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Connect Health")
                        .font(.system(size: 16, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [partnerAccentColor, partnerAccentColorLight],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
                .shadow(color: partnerAccentColor.opacity(0.3), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)

            Spacer()
        }
        .padding(.horizontal, 4)
    }
    
    private var partnerNotSyncedView: some View {
        VStack(spacing: 28) {
            Spacer()
                .frame(height: 30)

            // Icon with layered rings
            ZStack {
                Circle()
                    .fill(partnerAccentColor.opacity(0.05))
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(partnerAccentColor.opacity(0.10))
                    .frame(width: 90, height: 90)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [partnerAccentColor.opacity(0.2), partnerAccentColorLight.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 64, height: 64)
                Image(systemName: "person.2.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundColor(partnerAccentColor)
            }

            VStack(spacing: 10) {
                Text("Waiting for \(partnerName)")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Text("Your partner hasn't synced their health data yet. Ask them to open the app with their Apple Watch on.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(.appSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }

            // What partner needs to do
            VStack(alignment: .leading, spacing: 14) {
                Text("What \(partnerName) needs to do:")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))

                setupStepRow(number: 1, text: "Open Shared Stride on their iPhone")
                setupStepRow(number: 2, text: "Connect Apple Health when prompted")
                setupStepRow(number: 3, text: "Make sure they're wearing an Apple Watch")
                setupStepRow(number: 4, text: "Pull down to refresh their data")
            }
            .padding(FitSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F3F4F6"))
                    .overlay(
                        RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                            .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.03), lineWidth: 1)
                    )
            )

            // Refresh button
            Button {
                Task {
                    await refreshData()
                }
            } label: {
                HStack(spacing: 8) {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    Text("Refresh")
                        .font(.system(size: 16, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [partnerAccentColor, partnerAccentColorLight],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
                .shadow(color: partnerAccentColor.opacity(0.3), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .padding(.top, 4)

            // Hint
            HStack(spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: "FFD60A"))
                Text("Tip: Send them a reminder via text!")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.appSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(Color(hex: "FFD60A").opacity(0.08))
            )

            Spacer()
        }
        .padding(.horizontal, 4)
    }
    
    private func setupStepRow(number: Int, text: String) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [partnerAccentColor.opacity(0.15), partnerAccentColor.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 30, height: 30)

                Text("\(number)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(partnerAccentColor)
            }

            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))

            Spacer()
        }
    }
    
    private func partnerAvatarView(size: CGFloat) -> some View {
        let urlString = fitnessService.partnerAvatarURL
        let initial = String(partnerName.prefix(1)).uppercased()
        
        return Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .empty:
                        avatarPlaceholder(initial: initial, size: size)
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: size, height: size)
                            .clipShape(Circle())
                    case .failure:
                        avatarPlaceholder(initial: initial, size: size)
                    @unknown default:
                        avatarPlaceholder(initial: initial, size: size)
                    }
                }
                .frame(width: size, height: size)
            } else {
                avatarPlaceholder(initial: initial, size: size)
            }
        }
    }
    
    private func avatarPlaceholder(initial: String, size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [partnerAccentColor, partnerAccentColor.opacity(0.7)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
            
            Text(initial)
                .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                .foregroundColor(.white)
        }
    }

    private var syncStatusPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(coupleHealthService.lastSyncTime != nil ? Color.fitnessGreen : Color.fitnessOrange)
                .frame(width: 6, height: 6)
            
            if let lastSync = coupleHealthService.lastSyncTime {
                Text("Synced \(lastSync, style: .relative)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.appSecondary)
            } else {
                Text("Not synced")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.appSecondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
        )
    }
    
    private var activePill: some View {
        HStack(spacing: 4) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 9))
            Text("Active")
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundColor(Color.fitnessGreen)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color.fitnessGreen.opacity(0.12))
        )
    }
    
    // MARK: - Health Sync Card
    
    private var healthSyncCard: some View {
        // Use effective scores which prefer the synced calculated values from DashboardViewModel
        let myScore = myHealth.effectiveHealthScore
        let partnerScore = partnerHealth.effectiveHealthScore
        let syncScore = max(0, 100 - abs(myScore - partnerScore))

        return VStack(spacing: FitSpacing.lg) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(partnerAccentColor.opacity(0.12))
                            .frame(width: 32, height: 32)
                        Image(systemName: "heart.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(partnerAccentColor)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Health Sync")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text("How aligned you both are")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.appSecondary)
                    }
                }
                Spacer()
                // Sync score badge
                Text("\(syncScore)%")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(partnerAccentColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(partnerAccentColor.opacity(0.12))
                    )
            }

            // Score comparison - compact ring style
            HStack(spacing: 0) {
                scoreRing(
                    score: myScore,
                    label: myDisplayName,
                    color: .userColor,
                    size: 72
                )
                .frame(maxWidth: .infinity)

                // Connecting element
                VStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [partnerAccentColor, partnerAccentColorLight],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Text("Sync")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.appTertiary)
                }
                .frame(width: 44)

                scoreRing(
                    score: partnerScore,
                    label: partnerName,
                    color: partnerAccentColor,
                    size: 72
                )
                .frame(maxWidth: .infinity)
            }

            // Sub-scores row
            HStack(spacing: FitSpacing.xs) {
                subScorePill(
                    icon: "figure.run",
                    label: "Activity",
                    myVal: myHealth.effectiveActivityScore,
                    partnerVal: partnerHealth.effectiveActivityScore,
                    color: Color(hex: "FF6B6B")
                )

                subScorePill(
                    icon: "moon.fill",
                    label: "Sleep",
                    myVal: myHealth.effectiveSleepScore,
                    partnerVal: partnerHealth.effectiveSleepScore,
                    color: Color.fitnessPurple
                )

                subScorePill(
                    icon: "heart.fill",
                    label: "Vitals",
                    myVal: myHealth.effectiveHeartScore,
                    partnerVal: partnerHealth.effectiveHeartScore,
                    color: Color.fitnessRed
                )
            }
        }
        .padding(FitSpacing.lg)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [partnerAccentColor.opacity(0.08), Color(hex: "141419")]
                            : [partnerAccentColor.opacity(0.04), Color.white],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [partnerAccentColor.opacity(0.25), partnerAccentColor.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.3 : 0.06), radius: 16, y: 6)
    }
    
    private func scoreRing(score: Int, label: String, color: Color, size: CGFloat) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.12), lineWidth: 8)
                    .frame(width: size, height: size)
                
                Circle()
                    .trim(from: 0, to: CGFloat(score) / 100)
                    .stroke(
                        LinearGradient(
                            colors: [color, color.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(-90))
                
                Text("\(score)")
                    .font(.system(size: size * 0.3, weight: .bold, design: .rounded))
                    .foregroundColor(color)
            }
            
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.appSecondary)
                .lineLimit(1)
        }
    }
    
    private func subScorePill(icon: String, label: String, myVal: Int, partnerVal: Int, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
            
            HStack(spacing: 3) {
                Text("\(myVal)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.userColor)
                Text("·")
                    .font(.system(size: 8))
                    .foregroundColor(.appTertiary)
                Text("\(partnerVal)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(partnerAccentColor)
            }
            
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.appTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }
    
    // MARK: - Category Picker
    
    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryTab(index: 0, icon: "bolt.fill", label: "Energy")
                categoryTab(index: 1, icon: "figure.run", label: "Activity")
                categoryTab(index: 2, icon: "moon.fill", label: "Sleep")
                categoryTab(index: 3, icon: "heart.fill", label: "Vitals")
            }
            .padding(.horizontal, 2)
        }
    }

    private func categoryTab(index: Int, icon: String, label: String) -> some View {
        let isSelected = selectedSection == index

        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                selectedSection = index
            }
            Haptics.selection()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(label)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(isSelected ? .white : (colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B7280")))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Group {
                    if isSelected {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [partnerAccentColor, partnerAccentColorLight],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .shadow(color: partnerAccentColor.opacity(0.3), radius: 8, y: 3)
                    } else {
                        Capsule(style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                    }
                }
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Section Content
    
    // Using AnyView type erasure to prevent Swift type system stack overflow
    // This file is very large (5600+ lines) and the complex view hierarchy
    // causes the type checker to overflow. AnyView breaks the type chain.
    private var sectionContent: some View {
        switch selectedSection {
        case 0: 
            AnyView(energySection)
        case 1: 
            AnyView(activitySection)
        case 2: 
            AnyView(sleepSection)
        case 3: 
            AnyView(vitalsSection)
        default: 
            AnyView(energySection)
        }
    }
    
    // MARK: - Energy Section
    
    /// Check if partner has real health data synced
    private var partnerHasHealthData: Bool {
        // Check if partner has meaningful health data (not all zeros)
        partnerHealth.steps > 0 ||
        partnerHealth.activeCalories > 0 ||
        partnerHealth.sleepHours > 0 ||
        partnerHealth.restingHeartRate > 0 ||
        partnerHealth.hrv > 0
    }
    
    private var energySection: some View {
        // Use effective values which prefer synced calculated scores from partner's DashboardViewModel
        let batteryLevel = partnerHealth.effectiveBodyBattery
        let stressLevelVal = partnerHealth.effectiveStress
        
        return VStack(spacing: FitSpacing.md) {
            // Body Battery Card (tappable)
            Button { showingBatteryDetail = true } label: {
                enhancedBatteryCard(batteryLevel: batteryLevel)
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.98))
            
            // Stress Card (tappable)
            Button { showingStressDetail = true } label: {
                enhancedStressCard(stressLevel: stressLevelVal)
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.98))
            
            // Energy comparison - use effectiveBodyBattery for both for consistency
            comparisonRow(
                title: "Energy Comparison",
                icon: "bolt.fill",
                myValue: myHealth.effectiveBodyBattery,
                partnerValue: batteryLevel,
                unit: "%",
                color: Color.fitnessOrange,
                higherIsBetter: true
            )
        }
    }
    
    // MARK: - No Data Connected Card
    
    private var noDataConnectedCard: some View {
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.fitnessOrange.opacity(0.10))
                    .frame(width: 80, height: 80)
                Image(systemName: "applewatch.slash")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundColor(Color.fitnessOrange)
            }
            
            VStack(spacing: 8) {
                Text("No Health Data Yet")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("\(partnerName) hasn't synced their health data. Make sure they have:")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.appSecondary)
                    .multilineTextAlignment(.center)
            }
            
            VStack(alignment: .leading, spacing: 12) {
                setupCheckRow(icon: "applewatch", text: "Apple Watch connected", isRequired: true)
                setupCheckRow(icon: "heart.text.square.fill", text: "HealthKit permissions enabled", isRequired: true)
                setupCheckRow(icon: "arrow.triangle.2.circlepath", text: "Shared Stride app syncing in background", isRequired: true)
            }
            .padding(.top, 8)
            
            Text("Once \(partnerName) opens the app with HealthKit connected, their data will appear here automatically.")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.appTertiary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .stroke(Color.fitnessOrange.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    private func setupCheckRow(icon: String, text: String, isRequired: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(Color.fitnessOrange)
                .frame(width: 24)
            
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
            
            Spacer()
            
            if isRequired {
                Text("Required")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color.fitnessOrange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.fitnessOrange.opacity(0.12))
                    )
            }
        }
    }
    
    // MARK: - Enhanced Battery Card (Matches My Health UI)
    
    private func enhancedBatteryCard(batteryLevel: Int) -> some View {
        let color = batteryColor(batteryLevel)

        return VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(color.opacity(0.15))
                            .frame(width: 36, height: 36)
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(color)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(partnerName)'s Energy")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text(batteryLabel(batteryLevel))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(color)
                    }
                }
                Spacer()
                HStack(spacing: 4) {
                    Text("Details")
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(color.opacity(0.7))
            }

            // Large value + circular gauge
            HStack(spacing: 20) {
                // Circular progress
                ZStack {
                    Circle()
                        .stroke(color.opacity(0.12), lineWidth: 10)
                        .frame(width: 90, height: 90)
                    Circle()
                        .trim(from: 0, to: CGFloat(batteryLevel) / 100)
                        .stroke(
                            LinearGradient(
                                colors: [color, color.opacity(0.6)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .frame(width: 90, height: 90)
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 0) {
                        Text("\(batteryLevel)")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text("%")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.appSecondary)
                    }
                }

                // Energy factors mini grid
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        energyFactorMini(icon: "moon.fill", label: "Sleep", value: formatSleepHours(partnerHealth.sleepHours), positive: partnerHealth.sleepHours >= 7)
                        energyFactorMini(icon: "waveform.path.ecg", label: "HRV", value: partnerHealth.hrv > 0 ? "\(Int(partnerHealth.hrv))ms" : "--", positive: partnerHealth.hrv >= 50)
                    }
                    HStack(spacing: 8) {
                        energyFactorMini(icon: "flame.fill", label: "Active", value: "\(Int(partnerHealth.activeCalories))", positive: partnerHealth.activeCalories <= 400)
                        energyFactorMini(icon: "brain.head.profile", label: "Stress", value: "\(partnerHealth.effectiveStress)%", positive: partnerHealth.effectiveStress <= 40)
                    }
                }

                Spacer()
            }

            // Quick insight
            HStack(spacing: 8) {
                Image(systemName: energyTipContent(battery: batteryLevel).1)
                    .font(.system(size: 12))
                    .foregroundColor(partnerAccentColor)
                Text(energyTipContent(battery: batteryLevel).0)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    .lineLimit(2)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(partnerAccentColor.opacity(0.06))
            )
        }
        .padding(FitSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .stroke(color.opacity(colorScheme == .dark ? 0.15 : 0.12), lineWidth: 1)
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 14, y: 6)
    }

    private func energyFactorMini(icon: String, label: String, value: String, positive: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(positive ? Color.fitnessGreen : Color.fitnessOrange)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.appTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02))
        )
    }
    
    // MARK: - Enhanced Stress Card (Matches My Health UI)
    
    private func enhancedStressCard(stressLevel: Int) -> some View {
        let stressPercent = stressLevel
        let color = stressColorForPercent(stressPercent)

        return VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(color.opacity(0.15))
                            .frame(width: 36, height: 36)
                        Image(systemName: "brain.head.profile")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(color)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(partnerName)'s Stress")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text(stressLabelForPercent(stressPercent))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(color)
                    }
                }
                Spacer()
                HStack(spacing: 4) {
                    Text("Details")
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(color.opacity(0.7))
            }

            // Stress gauge + value
            HStack(spacing: 20) {
                ZStack {
                    // Background arc
                    Circle()
                        .trim(from: 0.2, to: 0.8)
                        .stroke(color.opacity(0.12), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 90, height: 90)
                        .rotationEffect(.degrees(90))

                    // Progress arc
                    Circle()
                        .trim(from: 0.2, to: 0.2 + (0.6 * CGFloat(stressPercent) / 100))
                        .stroke(
                            AngularGradient(
                                colors: [color.opacity(0.5), color],
                                center: .center,
                                startAngle: .degrees(108),
                                endAngle: .degrees(360)
                            ),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .frame(width: 90, height: 90)
                        .rotationEffect(.degrees(90))

                    VStack(spacing: 2) {
                        Image(systemName: stressIconForPercent(stressPercent))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(color)
                        Text("\(stressPercent)%")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                }

                // Stress zone indicator
                VStack(alignment: .leading, spacing: 6) {
                    stressZoneMini(label: "Calm", range: "0-25%", color: Color(hex: "10B981"), active: stressPercent <= 25)
                    stressZoneMini(label: "Low", range: "26-50%", color: Color(hex: "3B82F6"), active: stressPercent > 25 && stressPercent <= 50)
                    stressZoneMini(label: "Moderate", range: "51-70%", color: Color(hex: "F59E0B"), active: stressPercent > 50 && stressPercent <= 70)
                    stressZoneMini(label: "High", range: "71-100%", color: Color(hex: "EF4444"), active: stressPercent > 70)
                }

                Spacer()
            }

            // Quick insight
            HStack(spacing: 8) {
                Image(systemName: stressTipContentForPercent(stress: stressPercent).1)
                    .font(.system(size: 12))
                    .foregroundColor(partnerAccentColor)
                Text(stressTipContentForPercent(stress: stressPercent).0)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    .lineLimit(2)
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(partnerAccentColor.opacity(0.06))
            )
        }
        .padding(FitSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .stroke(color.opacity(colorScheme == .dark ? 0.15 : 0.12), lineWidth: 1)
                )
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 14, y: 6)
    }

    private func stressZoneMini(label: String, range: String, color: Color, active: Bool) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(active ? color : color.opacity(0.25))
                .frame(width: 4, height: 14)
            Text(label)
                .font(.system(size: 11, weight: active ? .bold : .medium))
                .foregroundColor(active ? color : .appTertiary)
        }
    }
    
    private func stressColorForPercent(_ percent: Int) -> Color {
        switch percent {
        case 0...25: return Color(hex: "10B981")   // Green - calm
        case 26...50: return Color(hex: "3B82F6")  // Blue - low stress
        case 51...70: return Color(hex: "F59E0B")  // Amber - moderate
        case 71...85: return Color(hex: "F97316")  // Orange - elevated
        default: return Color(hex: "EF4444")       // Red - high
        }
    }
    
    private func stressIconForLevel(_ level: Int) -> String {
        switch level {
        case 0...2: return "leaf.fill"
        case 3...5: return "wind"
        case 6...7: return "cloud.fill"
        case 8: return "cloud.bolt.fill"
        default: return "bolt.horizontal.fill"
        }
    }
    
    // 0-100 scale versions
    private func stressIconForPercent(_ percent: Int) -> String {
        switch percent {
        case 0...20: return "leaf.fill"
        case 21...50: return "wind"
        case 51...70: return "cloud.fill"
        case 71...85: return "cloud.bolt.fill"
        default: return "bolt.horizontal.fill"
        }
    }
    
    private func stressLabelForPercent(_ percent: Int) -> String {
        switch percent {
        case 0...20: return "Very Calm"
        case 21...40: return "Relaxed"
        case 41...60: return "Moderate"
        case 61...80: return "Elevated"
        default: return "High Stress"
        }
    }
    
    private func stressTipContentForPercent(stress: Int) -> (String, String) {
        switch stress {
        case 0...30: return ("Perfect time for quality time together! 💕", "heart.fill")
        case 31...50: return ("Ask about their day - they're open to chat", "bubble.left.fill")
        case 51...70: return ("Give them some space or offer a massage", "hand.raised.fill")
        default: return ("Be extra supportive - listen without fixing", "ear.fill")
        }
    }
    
    // MARK: - Activity Section (Enhanced)
    
    private var activitySection: some View {
        VStack(spacing: FitSpacing.md) {
            // Main activity hero card with progress rings
            activityHeroCard
            
            // Activity metrics grid
            activityMetricsCard
            
            // Weekly activity chart
            weeklyActivityChartCard
            
            // Couple steps challenge
            coupleStepsChallenge
            
            // Activity insights card
            activityInsightsCard
        }
    }
    
    // MARK: Activity Hero Card
    private var activityHeroCard: some View {
        Button {
            showingActivityDetail = true
        } label: {
            VStack(spacing: FitSpacing.md) {
                // Header
                HStack {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [Color(hex: "FF6B6B"), Color(hex: "FF8E53")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ))
                                .frame(width: 36, height: 36)
                            Image(systemName: "figure.run")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(partnerName)'s Activity")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            Text("Today's Progress")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.appSecondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Details")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color(hex: "FF6B6B").opacity(0.8))
                }

                // Triple progress rings
                HStack(spacing: 24) {
                    activityProgressRing(
                        value: Double(partnerHealth.steps),
                        goal: 10000,
                        color: Color(hex: "FF3B30"),
                        icon: "figure.walk",
                        label: "Steps",
                        displayValue: partnerHealth.steps.formatted()
                    )
                    activityProgressRing(
                        value: Double(partnerHealth.exerciseMinutes),
                        goal: 30,
                        color: Color(hex: "30D158"),
                        icon: "flame.fill",
                        label: "Exercise",
                        displayValue: "\(partnerHealth.exerciseMinutes)m"
                    )
                    activityProgressRing(
                        value: partnerHealth.activeCalories,
                        goal: 500,
                        color: Color(hex: "5AC8FA"),
                        icon: "bolt.fill",
                        label: "Move",
                        displayValue: "\(Int(partnerHealth.activeCalories))"
                    )
                }
                .padding(.vertical, 8)

                // Quick stats bar
                HStack(spacing: 0) {
                    activityQuickStat(icon: "map.fill", value: String(format: "%.1f", partnerHealth.totalDistance), unit: "km", color: Color.fitnessGreen)
                    quickGlanceDivider
                    activityQuickStat(icon: "flame.fill", value: "\(Int(partnerHealth.activeCalories))", unit: "cal", color: Color(hex: "FF6B6B"))
                    quickGlanceDivider
                    activityQuickStat(icon: "figure.walk", value: partnerHealth.steps.formatted(), unit: "steps", color: Color.fitnessBlue)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02))
                )
            }
            .padding(FitSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                            .stroke(Color(hex: "FF6B6B").opacity(colorScheme == .dark ? 0.15 : 0.12), lineWidth: 1)
                    )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingActivityDetail) {
            PartnerActivityDetailSheet(partnerHealth: partnerHealth, myHealth: myHealth, partnerName: partnerName)
        }
    }
    
    private func activityProgressRing(value: Double, goal: Double, color: Color, icon: String, label: String, displayValue: String) -> some View {
        let progress = min(value / goal, 1.0)
        
        return VStack(spacing: 8) {
            ZStack {
                // Background ring
                Circle()
                    .stroke(color.opacity(0.15), lineWidth: 8)
                    .frame(width: 70, height: 70)
                
                // Progress ring
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        LinearGradient(
                            colors: [color, color.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .frame(width: 70, height: 70)
                    .rotationEffect(.degrees(-90))
                
                // Center content
                VStack(spacing: 0) {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(color)
                    Text(displayValue)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
            }
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.appSecondary)
        }
    }
    
    private func activityQuickStat(icon: String, value: String, unit: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(unit)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.appSecondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: Activity Metrics Card
    private var activityMetricsCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color.fitnessBlue)
                    Text("Activity Breakdown")
                        .font(FitTypography.labelLarge)
                }
                Spacer()
            }
            
            // Progress bars for each metric
            VStack(spacing: 12) {
                activityProgressBar(
                    label: "Steps",
                    value: partnerHealth.steps,
                    goal: 10000,
                    color: Color(hex: "FF3B30"),
                    icon: "figure.walk"
                )
                
                activityProgressBar(
                    label: "Active Calories",
                    value: Int(partnerHealth.activeCalories),
                    goal: 500,
                    color: Color(hex: "FF9500"),
                    icon: "flame.fill"
                )
                
                activityProgressBar(
                    label: "Exercise Minutes",
                    value: partnerHealth.exerciseMinutes,
                    goal: 30,
                    color: Color(hex: "30D158"),
                    icon: "timer"
                )
                
                activityProgressBar(
                    label: "Distance (km)",
                    value: Int(partnerHealth.totalDistance * 10),
                    goal: 50, // 5km goal
                    color: Color(hex: "5AC8FA"),
                    icon: "map.fill",
                    displayValue: String(format: "%.1f", partnerHealth.totalDistance)
                )
            }
        }
        .cardStyle()
    }
    
    private func activityProgressBar(label: String, value: Int, goal: Int, color: Color, icon: String, displayValue: String? = nil) -> some View {
        let progress = min(Double(value) / Double(goal), 1.0)
        let percentage = Int(progress * 100)
        
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(color)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.appSecondary)
                Spacer()
                Text(displayValue ?? value.formatted())
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text("/ \(goal.formatted())")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.appTertiary)
            }
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(color.opacity(0.12))
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            LinearGradient(
                                colors: [color, color.opacity(0.7)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 8)
        }
    }
    
    // MARK: Weekly Activity Chart Card
    private var weeklyActivityChartCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color.fitnessPurple)
                    Text("Weekly Activity")
                        .font(FitTypography.labelLarge)
                }
                Spacer()
                
                // Average indicator
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.fitnessPurple)
                        .frame(width: 6, height: 6)
                    Text("Avg: \(weeklyAverageSteps.formatted())")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.appSecondary)
                }
            }
            
            // Bar chart for weekly steps
            weeklyStepsChart
            
            // Weekly summary
            HStack(spacing: 16) {
                weeklyStatBadge(icon: "flame.fill", value: "\(weeklyTotalCalories)", label: "Total Cal", color: Color(hex: "FF6B6B"))
                weeklyStatBadge(icon: "figure.walk", value: weeklyTotalSteps.formatted(), label: "Total Steps", color: Color.fitnessBlue)
                weeklyStatBadge(icon: "timer", value: "\(weeklyTotalExercise)m", label: "Exercise", color: Color.fitnessGreen)
            }
        }
        .cardStyle()
    }
    
    private var weeklyStepsChart: some View {
        let data = weeklyActivityData
        // Scale to actual data max (with small buffer) so bars are properly visible
        let dataMax = data.map { $0.steps }.max() ?? 1
        let maxSteps = max(dataMax + dataMax / 5, 100) // Add 20% headroom, minimum 100
        
        return GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(data.indices, id: \.self) { index in
                    VStack(spacing: 4) {
                        // Bar
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                data[index].isToday
                                    ? LinearGradient(colors: [partnerAccentColor, partnerAccentColor.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                                    : LinearGradient(colors: [Color.fitnessPurple.opacity(0.6), Color.fitnessPurple.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                            )
                            .frame(
                                width: (geo.size.width - CGFloat(data.count - 1) * 8) / CGFloat(data.count),
                                height: max(geo.size.height * 0.7 * CGFloat(data[index].steps) / CGFloat(maxSteps), 8)
                            )
                        
                        // Day label
                        Text(data[index].day)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(data[index].isToday ? partnerAccentColor : .appSecondary)
                    }
                }
            }
        }
        .frame(height: 100)
    }
    
    private func weeklyStatBadge(icon: String, value: String, label: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.appSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    // Weekly data helpers
    private var weeklyActivityData: [(day: String, steps: Int, calories: Int, exercise: Int, isToday: Bool)] {
        let calendar = Calendar.current
        let today = Date()
        let days = ["S", "M", "T", "W", "T", "F", "S"]
        
        return (0..<7).reversed().map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today)!
            let dayIndex = calendar.component(.weekday, from: date) - 1
            let isToday = daysAgo == 0
            
            // For demo, use partner's current data for today, simulate for past days
            if isToday {
                return (days[dayIndex], partnerHealth.steps, Int(partnerHealth.activeCalories), partnerHealth.exerciseMinutes, true)
            } else {
                // Simulated historical data based on today's values with some variation
                let variation = Double.random(in: 0.6...1.2)
                return (
                    days[dayIndex],
                    Int(Double(partnerHealth.steps) * variation),
                    Int(partnerHealth.activeCalories * variation),
                    Int(Double(partnerHealth.exerciseMinutes) * variation),
                    false
                )
            }
        }
    }
    
    private var weeklyAverageSteps: Int {
        let total = weeklyActivityData.map { $0.steps }.reduce(0, +)
        return total / max(weeklyActivityData.count, 1)
    }
    
    private var weeklyTotalSteps: Int {
        weeklyActivityData.map { $0.steps }.reduce(0, +)
    }
    
    private var weeklyTotalCalories: Int {
        weeklyActivityData.map { $0.calories }.reduce(0, +)
    }
    
    private var weeklyTotalExercise: Int {
        weeklyActivityData.map { $0.exercise }.reduce(0, +)
    }
    
    // MARK: Couple Steps Challenge
    private var coupleStepsChallenge: some View {
        let combinedSteps = myHealth.steps + partnerHealth.steps
        let targetSteps = 20000
        let progress = min(Double(combinedSteps) / Double(targetSteps), 1.0)

        return VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.fitnessGreen.opacity(0.15))
                            .frame(width: 32, height: 32)
                        Image(systemName: "figure.2.arms.open")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.fitnessGreen)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Couple Challenge")
                            .font(FitTypography.labelMedium)
                        Text("20K steps together")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.appSecondary)
                    }
                }
                Spacer()
                
                // Circular progress
                ZStack {
                    Circle()
                        .stroke(Color.fitnessGreen.opacity(0.15), lineWidth: 4)
                        .frame(width: 44, height: 44)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Color.fitnessGreen, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .frame(width: 44, height: 44)
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color.fitnessGreen)
                }
            }
            
            // Both contributors
            HStack(spacing: 12) {
                // You
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.userColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(myDisplayName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.appSecondary)
                        Text(myHealth.steps.formatted())
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                // Divider
                Rectangle()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 1, height: 36)
                
                // Partner
                HStack(spacing: 8) {
                    Circle()
                        .fill(partnerAccentColor)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(partnerName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.appSecondary)
                        Text(partnerHealth.steps.formatted())
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.fitnessGreen.opacity(0.06))
            )
            
            // Combined progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.1))
                    
                    // Your contribution
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.userColor)
                        .frame(width: geo.size.width * min(Double(myHealth.steps) / Double(targetSteps), progress))
                    
                    // Partner's contribution (stacked)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(partnerAccentColor)
                        .frame(width: geo.size.width * progress)
                        .offset(x: geo.size.width * min(Double(myHealth.steps) / Double(targetSteps), progress) - geo.size.width * min(Double(myHealth.steps) / Double(targetSteps), progress))
                }
            }
            .frame(height: 10)
            
            HStack {
                Text("\(combinedSteps.formatted()) / \(targetSteps.formatted()) steps")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                if progress >= 1.0 {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(Color.fitnessGreen)
                        Text("Goal achieved!")
                            .foregroundColor(Color.fitnessGreen)
                    }
                    .font(.system(size: 11, weight: .semibold))
                } else {
                    Text("\((targetSteps - combinedSteps).formatted()) to go")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.appSecondary)
                }
            }
        }
        .cardStyle()
    }
    
    // MARK: Activity Insights Card
    private var activityInsightsCard: some View {
        VStack(spacing: FitSpacing.sm) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: "FFD60A"))
                    Text("Activity Insights")
                        .font(FitTypography.labelMedium)
                }
                Spacer()
            }
            
            VStack(spacing: 8) {
                activityInsightRow(
                    icon: activityInsightContent().1,
                    text: activityInsightContent().0,
                    color: Color(hex: "FF6B6B")
                )
                
                if partnerHealth.steps < myHealth.steps {
                    activityInsightRow(
                        icon: "figure.walk.motion",
                        text: "You're ahead by \((myHealth.steps - partnerHealth.steps).formatted()) steps. Keep it up!",
                        color: Color.fitnessGreen
                    )
                } else if partnerHealth.steps > myHealth.steps {
                    activityInsightRow(
                        icon: "bolt.heart.fill",
                        text: "\(partnerName) is leading by \((partnerHealth.steps - myHealth.steps).formatted()) steps. Time to catch up!",
                        color: partnerAccentColor
                    )
                }
            }
        }
        .cardStyle()
    }
    
    private func activityInsightRow(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 24)
            
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.appSecondary)
                .lineLimit(2)
            
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }
    
    // MARK: - Sleep Section (Enhanced)
    
    private var sleepSection: some View {
        VStack(spacing: FitSpacing.md) {
            // Hero sleep card with stages
            sleepHeroCard
            
            // Sleep stages breakdown
            sleepStagesCard
            
            // Weekly sleep chart
            weeklySleepChartCard
            
            // Sleep sync comparison
            sleepSyncCard
            
            // Sleep insights
            sleepInsightsCard
        }
    }
    
    // MARK: Sleep Hero Card
    private var sleepHeroCard: some View {
        Button {
            showingSleepDetail = true
        } label: {
            VStack(spacing: FitSpacing.md) {
                // Header
                HStack {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [Color.fitnessPurple, Color(hex: "7C3AED")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ))
                                .frame(width: 36, height: 36)
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(partnerName)'s Sleep")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            Text("Last Night")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.appSecondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Details")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color.fitnessPurple.opacity(0.8))
                }
                
                // Main sleep display
                HStack(spacing: 20) {
                    // Large sleep ring
                    ZStack {
                        // Safe division to avoid NaN/infinity when sleepHours is 0
                        let totalSleep = max(partnerHealth.sleepHours, 0.001)
                        let deepRatio = min(partnerHealth.deepSleepHours / totalSleep, 0.3)
                        let remRatio = min((partnerHealth.deepSleepHours + partnerHealth.remSleepHours) / totalSleep, 0.6)
                        let goalProgress = min(partnerHealth.sleepHours / 8.0, 1.0)
                        
                        // Background rings for stages
                        Circle()
                            .stroke(Color.secondary.opacity(0.1), lineWidth: 12)
                            .frame(width: 110, height: 110)
                        
                        // Deep sleep ring (innermost)
                        Circle()
                            .trim(from: 0, to: deepRatio)
                            .stroke(Color.fitnessIndigo, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .frame(width: 110, height: 110)
                            .rotationEffect(.degrees(-90))
                        
                        // REM sleep (middle section)
                        Circle()
                            .trim(from: deepRatio, to: remRatio)
                            .stroke(partnerAccentColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .frame(width: 110, height: 110)
                            .rotationEffect(.degrees(-90))
                        
                        // Light sleep (outer)
                        Circle()
                            .trim(from: remRatio, to: goalProgress)
                            .stroke(Color.fitnessCyan, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .frame(width: 110, height: 110)
                            .rotationEffect(.degrees(-90))
                        
                        // Center content
                        VStack(spacing: 2) {
                            Text(formatSleepHours(partnerHealth.sleepHours))
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            Text("hours")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.appSecondary)
                        }
                    }
                    
                    // Sleep quality & metrics
                    VStack(alignment: .leading, spacing: 10) {
                        // Quality score
                        HStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(sleepQualityColor.opacity(0.15))
                                    .frame(width: 40, height: 40)
                                Text("\(partnerHealth.sleepQuality)")
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                    .foregroundColor(sleepQualityColor)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sleepQualityLabel)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                Text("Sleep Score")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.appSecondary)
                            }
                        }
                        
                        // Efficiency
                        if partnerHealth.sleepEfficiency > 0 {
                            HStack(spacing: 8) {
                                Image(systemName: "percent")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Color.fitnessGreen)
                                Text("\(Int(partnerHealth.sleepEfficiency))% efficiency")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.appSecondary)
                            }
                        }
                        
                        // Goal progress
                        let goalProgress = min(partnerHealth.sleepHours / 8.0, 1.0)
                        HStack(spacing: 8) {
                            Image(systemName: goalProgress >= 1.0 ? "checkmark.circle.fill" : "target")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(goalProgress >= 1.0 ? Color.fitnessGreen : Color.fitnessOrange)
                            Text("\(Int(goalProgress * 100))% of 8h goal")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.appSecondary)
                        }
                    }
                    
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .padding(FitSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                            .stroke(Color.fitnessPurple.opacity(colorScheme == .dark ? 0.15 : 0.12), lineWidth: 1)
                    )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingSleepDetail) {
            PartnerSleepDetailSheet(partnerHealth: partnerHealth, myHealth: myHealth, partnerName: partnerName)
        }
    }
    
    private var sleepQualityColor: Color {
        switch partnerHealth.sleepQuality {
        case 8...10: return Color.fitnessGreen
        case 6...7: return Color.fitnessBlue
        case 4...5: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    private var sleepQualityLabel: String {
        switch partnerHealth.sleepQuality {
        case 9...10: return "Excellent"
        case 7...8: return "Good"
        case 5...6: return "Fair"
        case 3...4: return "Poor"
        default: return "Needs Work"
        }
    }
    
    // MARK: Sleep Stages Card
    private var sleepStagesCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "chart.pie.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color.fitnessIndigo)
                    Text("Sleep Stages")
                        .font(FitTypography.labelLarge)
                }
                Spacer()
                
                // Sleep efficiency badge
                if partnerHealth.sleepEfficiency > 0 {
                    Text("\(Int(partnerHealth.sleepEfficiency))%")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(partnerHealth.sleepEfficiency >= 85 ? Color.fitnessGreen : Color.fitnessOrange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill((partnerHealth.sleepEfficiency >= 85 ? Color.fitnessGreen : Color.fitnessOrange).opacity(0.15))
                        )
                }
            }
            
            // Stacked bar showing sleep stages
            sleepStagesBar
            
            // Stage breakdown
            VStack(spacing: 10) {
                sleepStageRow(
                    label: "Deep Sleep",
                    value: partnerHealth.deepSleepHours,
                    percentage: partnerHealth.sleepHours > 0 ? (partnerHealth.deepSleepHours / partnerHealth.sleepHours) * 100 : 0,
                    color: Color.fitnessIndigo,
                    icon: "zzz",
                    idealRange: "1-2h"
                )
                
                sleepStageRow(
                    label: "REM Sleep",
                    value: partnerHealth.remSleepHours,
                    percentage: partnerHealth.sleepHours > 0 ? (partnerHealth.remSleepHours / partnerHealth.sleepHours) * 100 : 0,
                    color: partnerAccentColor,
                    icon: "brain.head.profile",
                    idealRange: "1.5-2h"
                )
                
                sleepStageRow(
                    label: "Light Sleep",
                    value: partnerHealth.lightSleepHours,
                    percentage: partnerHealth.sleepHours > 0 ? (partnerHealth.lightSleepHours / partnerHealth.sleepHours) * 100 : 0,
                    color: Color.fitnessCyan,
                    icon: "cloud.moon.fill",
                    idealRange: "4-5h"
                )
                
                // Awake time (if any)
                if partnerHealth.awakeMinutes > 0 {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(Color.fitnessOrange)
                            .frame(width: 10, height: 10)
                        
                        Image(systemName: "eye.fill")
                            .font(.system(size: 12))
                            .foregroundColor(Color.fitnessOrange)
                            .frame(width: 20)
                        
                        Text("Awake")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        Spacer()
                        
                        Text(partnerHealth.formattedAwakeTime)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(Color.fitnessOrange)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.fitnessOrange.opacity(0.08))
                    )
                }
            }
        }
        .cardStyle()
    }
    
    private var sleepStagesBar: some View {
        let totalInBed = partnerHealth.sleepHours + (partnerHealth.awakeMinutes / 60)
        let total = max(totalInBed, 0.1)
        let deepPercent = partnerHealth.deepSleepHours / total
        let remPercent = partnerHealth.remSleepHours / total
        let lightPercent = partnerHealth.lightSleepHours / total
        let awakePercent = (partnerHealth.awakeMinutes / 60) / total
        
        return GeometryReader { geo in
            HStack(spacing: 2) {
                if deepPercent > 0 {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.fitnessIndigo)
                        .frame(width: geo.size.width * deepPercent)
                }
                
                if remPercent > 0 {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(partnerAccentColor)
                        .frame(width: geo.size.width * remPercent)
                }
                
                if lightPercent > 0 {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.fitnessCyan)
                        .frame(width: geo.size.width * lightPercent)
                }
                
                if awakePercent > 0 {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.fitnessOrange.opacity(0.7))
                        .frame(width: geo.size.width * awakePercent)
                }
            }
        }
        .frame(height: 16)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
    
    private func sleepStageRow(label: String, value: Double, percentage: Double, color: Color, icon: String, idealRange: String) -> some View {
        HStack(spacing: 12) {
            // Color indicator
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            
            // Label and icon
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(color)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.appSecondary)
            }
            
            Spacer()
            
            // Ideal range
            Text("Ideal: \(idealRange)")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.appTertiary)
            
            // Value
            VStack(alignment: .trailing, spacing: 0) {
                Text(formatSleepHours(value))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text("\(Int(percentage))%")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(color)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }
    
    // MARK: Weekly Sleep Chart Card
    private var weeklySleepChartCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color.fitnessPurple)
                    Text("Weekly Sleep")
                        .font(FitTypography.labelLarge)
                }
                Spacer()
                
                // Average indicator
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.fitnessPurple)
                        .frame(width: 6, height: 6)
                    Text("Avg: \(formatSleepHours(weeklyAverageSleep))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.appSecondary)
                }
            }
            
            // Sleep chart with goal line
            weeklySleepChart
            
            // Weekly stats
            HStack(spacing: 0) {
                sleepWeeklyStatBadge(icon: "moon.fill", value: formatSleepHours(weeklyTotalSleep), label: "Total", color: Color.fitnessPurple)
                sleepWeeklyStatBadge(icon: "star.fill", value: "\(weeklyAverageQuality)/10", label: "Avg Quality", color: Color(hex: "FFD60A"))
                sleepWeeklyStatBadge(icon: "zzz", value: formatSleepHours(weeklyAverageDeep), label: "Avg Deep", color: Color.fitnessIndigo)
            }
        }
        .cardStyle()
    }
    
    private var weeklySleepChart: some View {
        let data = weeklySleepData
        let maxSleep = 10.0 // Max hours for chart
        
        return GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // 8-hour goal line
                Path { path in
                    let y = geo.size.height * (1 - 8.0 / maxSleep)
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
                .stroke(Color.fitnessGreen.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4]))
                
                // Bars
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(data.indices, id: \.self) { index in
                        VStack(spacing: 4) {
                            // Stacked bar for sleep stages
                            VStack(spacing: 0) {
                                // Light sleep (top)
                                let lightSleep = max(data[index].total - data[index].deep - data[index].rem, 0)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.fitnessCyan.opacity(0.6))
                                    .frame(height: max(geo.size.height * 0.75 * lightSleep / maxSleep, 0))
                                
                                // REM (middle)
                                Rectangle()
                                    .fill(partnerAccentColor.opacity(0.7))
                                    .frame(height: geo.size.height * 0.75 * data[index].rem / maxSleep)
                                
                                // Deep (bottom)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.fitnessIndigo)
                                    .frame(height: geo.size.height * 0.75 * data[index].deep / maxSleep)
                            }
                            .frame(width: (geo.size.width - CGFloat(data.count - 1) * 6) / CGFloat(data.count))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            
                            // Day label
                            Text(data[index].day)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(data[index].isToday ? partnerAccentColor : .appSecondary)
                        }
                    }
                }
            }
        }
        .frame(height: 110)
    }
    
    private func sleepWeeklyStatBadge(icon: String, value: String, label: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.appSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    // Weekly sleep data helpers
    private var weeklySleepData: [(day: String, total: Double, deep: Double, rem: Double, quality: Int, isToday: Bool)] {
        let days = ["S", "M", "T", "W", "T", "F", "S"]
        let calendar = Calendar.current
        let today = Date()
        
        return (0..<7).reversed().map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today)!
            let dayIndex = calendar.component(.weekday, from: date) - 1
            let isToday = daysAgo == 0
            
            if isToday {
                return (days[dayIndex], partnerHealth.sleepHours, partnerHealth.deepSleepHours, partnerHealth.remSleepHours, partnerHealth.sleepQuality, true)
            } else {
                let variation = Double.random(in: 0.8...1.2)
                return (
                    days[dayIndex],
                    partnerHealth.sleepHours * variation,
                    partnerHealth.deepSleepHours * variation,
                    partnerHealth.remSleepHours * variation,
                    max(1, min(10, partnerHealth.sleepQuality + Int.random(in: -2...2))),
                    false
                )
            }
        }
    }
    
    private var weeklyAverageSleep: Double {
        let total = weeklySleepData.map { $0.total }.reduce(0, +)
        return total / Double(max(weeklySleepData.count, 1))
    }
    
    private var weeklyTotalSleep: Double {
        weeklySleepData.map { $0.total }.reduce(0, +)
    }
    
    private var weeklyAverageQuality: Int {
        let total = weeklySleepData.map { $0.quality }.reduce(0, +)
        return total / max(weeklySleepData.count, 1)
    }
    
    private var weeklyAverageDeep: Double {
        let total = weeklySleepData.map { $0.deep }.reduce(0, +)
        return total / Double(max(weeklySleepData.count, 1))
    }
    
    // MARK: Sleep Sync Card (Enhanced)
    private var sleepSyncCard: some View {
        let syncScore = calculateSleepSync()

        return VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.fitnessPurple.opacity(0.15))
                            .frame(width: 32, height: 32)
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.fitnessPurple)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sleep Sync")
                            .font(FitTypography.labelMedium)
                        Text("How aligned your sleep is")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.appSecondary)
                    }
                }
                Spacer()
                
                // Sync score badge
                HStack(spacing: 4) {
                    Image(systemName: syncScore >= 70 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                    Text("\(syncScore)%")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                }
                .foregroundColor(syncScore >= 70 ? Color.fitnessGreen : Color.fitnessOrange)
            }
            
            // Comparison bars
            VStack(spacing: 8) {
                sleepComparisonRow(label: myDisplayName, value: myHealth.sleepHours, color: .userColor, isMe: true)
                sleepComparisonRow(label: partnerName, value: partnerHealth.sleepHours, color: partnerAccentColor, isMe: false)
            }
            
            // Sync insight
            HStack(spacing: 10) {
                Image(systemName: sleepSyncIcon())
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color.fitnessPurple)
                
                Text(sleepSyncTip())
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.appSecondary)
                    .lineLimit(2)
                
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.fitnessPurple.opacity(0.06))
            )
        }
        .cardStyle()
    }
    
    private func sleepComparisonRow(label: String, value: Double, color: Color, isMe: Bool) -> some View {
        let progress = min(value / 8.0, 1.0)
        
        return HStack(spacing: 12) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.appSecondary)
                .frame(width: 60, alignment: .leading)
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(color.opacity(0.15))
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(color)
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 8)
            
            Text(formatSleepHours(value))
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .frame(width: 40, alignment: .trailing)
        }
    }
    
    private func sleepSyncIcon() -> String {
        let syncScore = calculateSleepSync()
        switch syncScore {
        case 80...100: return "heart.fill"
        case 60...79: return "moon.stars.fill"
        case 40...59: return "moon.fill"
        default: return "moon.zzz.fill"
        }
    }
    
    // MARK: Sleep Insights Card
    private var sleepInsightsCard: some View {
        VStack(spacing: FitSpacing.sm) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: "FFD60A"))
                    Text("Sleep Insights")
                        .font(FitTypography.labelMedium)
                }
                Spacer()
            }
            
            VStack(spacing: 8) {
                sleepInsightRow(
                    icon: sleepInsightContent().1,
                    text: sleepInsightContent().0,
                    color: Color.fitnessPurple
                )
                
                // Deep sleep insight
                if partnerHealth.deepSleepHours < 1.0 {
                    sleepInsightRow(
                        icon: "exclamationmark.triangle.fill",
                        text: "\(partnerName) had less deep sleep than ideal. Consider earlier bedtimes.",
                        color: Color.fitnessOrange
                    )
                } else if partnerHealth.deepSleepHours >= 1.5 {
                    sleepInsightRow(
                        icon: "star.fill",
                        text: "Great deep sleep! \(partnerName) is recovering well.",
                        color: Color.fitnessGreen
                    )
                }
            }
        }
        .cardStyle()
    }
    
    private func sleepInsightRow(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 24)
            
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.appSecondary)
                .lineLimit(2)
            
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }
    
    // MARK: - Vitals Section (Enhanced)
    
    private var vitalsSection: some View {
        VStack(spacing: FitSpacing.md) {
            // Heart rate hero card
            heartRateHeroCard
            
            // HRV & Recovery card
            hrvRecoveryCard
            
            // Vitals grid (VO2, Blood O2, Respiratory)
            vitalsGridCard
            
            // Weekly vitals trends
            weeklyVitalsTrendsCard
            
            // Vitals comparison
            vitalsComparisonCard
            
            // Heart health tips
            heartHealthCard
        }
    }
    
    // MARK: Heart Rate Hero Card
    private var heartRateHeroCard: some View {
        Button {
            showingHeartRateDetail = true
        } label: {
            VStack(spacing: FitSpacing.md) {
                // Header
                HStack {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [Color.fitnessRed, Color(hex: "FF6B6B")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ))
                                .frame(width: 36, height: 36)
                            Image(systemName: "heart.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Heart Rate")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            Text("\(partnerName)'s cardiovascular health")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.appSecondary)
                        }
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Details")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color.fitnessRed.opacity(0.8))
                }
                
                HStack(spacing: 20) {
                    // Heart rate gauge
                    ZStack {
                        // Background arc
                        Circle()
                            .trim(from: 0.2, to: 0.8)
                            .stroke(Color.secondary.opacity(0.1), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .frame(width: 100, height: 100)
                            .rotationEffect(.degrees(90))
                        
                        // HR zones (gradient arc)
                        Circle()
                            .trim(from: 0.2, to: 0.2 + 0.6 * heartRateZoneProgress)
                            .stroke(
                                AngularGradient(
                                    colors: [Color.fitnessGreen, Color(hex: "FFD60A"), Color.fitnessOrange, Color.fitnessRed],
                                    center: .center,
                                    startAngle: .degrees(162),
                                    endAngle: .degrees(378)
                                ),
                                style: StrokeStyle(lineWidth: 14, lineCap: .round)
                            )
                            .frame(width: 100, height: 100)
                            .rotationEffect(.degrees(90))
                        
                        // Center value
                        VStack(spacing: 0) {
                            Text("\(partnerHealth.restingHeartRate)")
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            Text("bpm")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.appSecondary)
                        }
                    }
                    
                    // HR stats
                    VStack(alignment: .leading, spacing: 10) {
                        hrStatRow(label: "Resting", value: "\(partnerHealth.restingHeartRate)", unit: "bpm", color: Color.fitnessGreen, status: restingHRStatus)
                        hrStatRow(label: "Walking Avg", value: "\(estimatedWalkingHR)", unit: "bpm", color: Color(hex: "FFD60A"), status: nil)
                        hrStatRow(label: "Recovery", value: "\(Int(computedRecoveryScore))/100", unit: "", color: Color.fitnessBlue, status: recoveryStatus)
                    }
                    
                    Spacer()
                }
                
                // Mini HR trend chart
                hrTrendMiniChart
            }
            .padding(FitSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                            .stroke(Color.fitnessRed.opacity(colorScheme == .dark ? 0.15 : 0.12), lineWidth: 1)
                    )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingHeartRateDetail) {
            PartnerHeartRateDetailSheet(partnerHealth: partnerHealth, myHealth: myHealth, partnerName: partnerName)
        }
    }
    
    private var heartRateZoneProgress: Double {
        // Normalize HR to 0-1 range (40-100 bpm range)
        let normalized = Double(partnerHealth.restingHeartRate - 40) / 60.0
        return min(max(normalized, 0), 1)
    }
    
    private var estimatedWalkingHR: Int {
        // Estimate walking HR (typically 100-120 for healthy adults)
        partnerHealth.restingHeartRate + 40 + Int.random(in: -5...10)
    }
    
    private var restingHRStatus: String? {
        switch partnerHealth.restingHeartRate {
        case 0...59: return "Athletic"
        case 60...70: return "Excellent"
        case 71...80: return "Good"
        case 81...90: return "Average"
        default: return "Elevated"
        }
    }
    
    private var recoveryStatus: String? {
        switch computedRecoveryScore {
        case 80...100: return "Optimal"
        case 60...79: return "Good"
        case 40...59: return "Fair"
        default: return "Low"
        }
    }
    
    private func hrStatRow(label: String, value: String, unit: String, color: Color, status: String?) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.appSecondary)
                HStack(spacing: 3) {
                    Text(value)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.appSecondary)
                    }
                }
            }
            
            if let status = status {
                Text(status)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(color.opacity(0.15))
                    )
            }
        }
    }
    
    private var hrTrendMiniChart: some View {
        let data = hrTrendData
        
        return GeometryReader { geo in
            let maxHR = Double(data.max() ?? 80)
            let minHR = Double(data.min() ?? 60)
            let range = max(maxHR - minHR, 10)
            
            ZStack {
                // Grid lines
                ForEach([0.25, 0.5, 0.75], id: \.self) { fraction in
                    Path { path in
                        let y = geo.size.height * (1 - fraction)
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [2]))
                }
                
                // Line chart
                Path { path in
                    for (index, hr) in data.enumerated() {
                        let x = geo.size.width * CGFloat(index) / CGFloat(max(data.count - 1, 1))
                        let y = geo.size.height * (1 - CGFloat(Double(hr) - minHR) / range)
                        
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(
                    LinearGradient(
                        colors: [Color.fitnessRed, Color(hex: "FF6B6B")],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                )
                
                // Area fill
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geo.size.height))
                    for (index, hr) in data.enumerated() {
                        let x = geo.size.width * CGFloat(index) / CGFloat(max(data.count - 1, 1))
                        let y = geo.size.height * (1 - CGFloat(Double(hr) - minHR) / range)
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [Color.fitnessRed.opacity(0.3), Color.fitnessRed.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .frame(height: 50)
    }
    
    private var hrTrendData: [Int] {
        // Simulated hourly HR data for today
        (0..<12).map { _ in
            partnerHealth.restingHeartRate + Int.random(in: -8...15)
        }
    }
    
    // MARK: HRV & Recovery Card
    private var hrvRecoveryCard: some View {
        Button {
            showingHRVDetail = true
        } label: {
            VStack(spacing: FitSpacing.md) {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.fitnessPurple)
                        Text("HRV & Recovery")
                            .font(FitTypography.labelLarge)
                    }
                    Spacer()
                    
                    HStack(spacing: 4) {
                        Text("Details")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color.fitnessPurple.opacity(0.7))
                }
                
                HStack(spacing: 16) {
                    // HRV gauge
                    VStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .stroke(Color.secondary.opacity(0.1), lineWidth: 8)
                                .frame(width: 80, height: 80)
                            
                            Circle()
                                .trim(from: 0, to: min(partnerHealth.hrv / 100.0, 1.0))
                                .stroke(
                                    LinearGradient(
                                        colors: [Color.fitnessPurple, Color(hex: "7C3AED")],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                                )
                                .frame(width: 80, height: 80)
                                .rotationEffect(.degrees(-90))
                            
                            VStack(spacing: 0) {
                                Text("\(Int(partnerHealth.hrv))")
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                Text("ms")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.appSecondary)
                            }
                        }
                        
                        Text("HRV")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.appSecondary)
                    }
                    
                    // HRV status & info
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: hrvStatusIcon)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(hrvStatusColor)
                            Text(hrvStatusLabel)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        }
                        
                        Text("Heart rate variability indicates stress resilience and recovery capacity.")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.appSecondary)
                            .lineLimit(2)
                        
                        // Recovery score bar
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Recovery")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.appSecondary)
                                Spacer()
                                Text("\(Int(computedRecoveryScore))%")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(recoveryColor)
                            }
                            
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.secondary.opacity(0.15))
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(recoveryColor)
                                        .frame(width: geo.size.width * computedRecoveryScore / 100)
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                    
                    Spacer()
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                            .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingHRVDetail) {
            PartnerHRVDetailSheet(partnerHealth: partnerHealth, myHealth: myHealth, partnerName: partnerName)
        }
    }
    
    private var hrvStatusIcon: String {
        switch partnerHealth.hrv {
        case 60...: return "checkmark.circle.fill"
        case 40..<60: return "circle.fill"
        default: return "exclamationmark.circle.fill"
        }
    }
    
    private var hrvStatusColor: Color {
        switch partnerHealth.hrv {
        case 60...: return Color.fitnessGreen
        case 40..<60: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    private var hrvStatusLabel: String {
        switch partnerHealth.hrv {
        case 70...: return "Excellent Recovery"
        case 50..<70: return "Good Recovery"
        case 35..<50: return "Moderate"
        default: return "Needs Rest"
        }
    }
    
    /// Computed recovery score - calculates from HRV/RHR if recoveryScore is 0 but we have data
    private var computedRecoveryScore: Double {
        // If we have a valid recovery score, use it
        if partnerHealth.recoveryScore > 0 {
            return partnerHealth.recoveryScore
        }
        
        // Calculate from available data (mirrors HealthKitService calculation)
        var score = 0.0
        
        // HRV Component (45 points) - Higher is better
        if partnerHealth.hrv >= 60 {
            score += 45
        } else if partnerHealth.hrv >= 40 {
            score += 35
        } else if partnerHealth.hrv >= 25 {
            score += 25
        } else if partnerHealth.hrv > 0 {
            score += 15
        }
        
        // Resting Heart Rate Component (35 points) - Lower within range is better
        if partnerHealth.restingHeartRate >= 60 && partnerHealth.restingHeartRate <= 70 {
            score += 35 // Optimal range
        } else if partnerHealth.restingHeartRate < 60 && partnerHealth.restingHeartRate > 0 {
            score += 30 // Athletic heart rate
        } else if partnerHealth.restingHeartRate <= 80 && partnerHealth.restingHeartRate > 0 {
            score += 20 // Good range
        } else if partnerHealth.restingHeartRate > 0 {
            score += 10 // Elevated
        }
        
        // Energy Level Component (20 points)
        if partnerHealth.energyLevel >= 7 {
            score += 20
        } else if partnerHealth.energyLevel >= 5 {
            score += 15
        } else if partnerHealth.energyLevel > 0 {
            score += 10
        } else {
            // If no energy level, estimate from sleep quality
            if partnerHealth.sleepQuality >= 8 {
                score += 18
            } else if partnerHealth.sleepQuality >= 6 {
                score += 14
            } else if partnerHealth.sleepQuality > 0 {
                score += 10
            } else {
                score += 12 // Default mid-range
            }
        }
        
        return min(score, 100)
    }
    
    private var recoveryColor: Color {
        switch computedRecoveryScore {
        case 70...100: return Color.fitnessGreen
        case 50..<70: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    // MARK: Vitals Grid Card
    private var vitalsGridCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.doc.horizontal.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color.fitnessBlue)
                    Text("Key Vitals")
                        .font(FitTypography.labelLarge)
                }
                Spacer()
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                enhancedVitalTile(
                    icon: "lungs.fill",
                    label: "VO2 Max",
                    value: Int(partnerHealth.vo2Max),
                    unit: "ml/kg/min",
                    color: Color.fitnessBlue,
                    trend: vo2Trend,
                    status: vo2Status
                )
                
                enhancedVitalTile(
                    icon: "drop.fill",
                    label: "Blood Oxygen",
                    value: Int(partnerHealth.bloodOxygen),
                    unit: "%",
                    color: Color.fitnessCyan,
                    trend: nil,
                    status: bloodOxygenStatus
                )
                
                enhancedVitalTile(
                    icon: "wind",
                    label: "Respiratory",
                    value: Int(partnerHealth.respiratoryRate),
                    unit: "br/min",
                    color: Color.fitnessTeal,
                    trend: nil,
                    status: respiratoryStatus
                )
                
                enhancedVitalTile(
                    icon: "bolt.heart.fill",
                    label: "Readiness",
                    value: Int(partnerHealth.readinessScore.rounded()),
                    unit: "/100",
                    color: Color.fitnessGreen,
                    trend: nil,
                    status: readinessStatus
                )
            }
        }
        .cardStyle()
    }
    
    private func enhancedVitalTile(icon: String, label: String, value: Int, unit: String, color: Color, trend: String?, status: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(color)
                }
                
                Spacer()
                
                if let trend = trend {
                    HStack(spacing: 2) {
                        Image(systemName: trend.hasPrefix("+") ? "arrow.up.right" : "arrow.down.right")
                            .font(.system(size: 8, weight: .bold))
                        Text(trend)
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundColor(trend.hasPrefix("+") ? Color.fitnessGreen : Color.fitnessOrange)
                }
            }
            
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text("\(value)")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(unit)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.appSecondary)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.appSecondary)
                
                Text(status)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(color.opacity(0.12))
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                .fill(color.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                        .stroke(color.opacity(0.1), lineWidth: 1)
                )
        )
    }
    
    private var vo2Trend: String? {
        // Simulate trend
        ["+2.1", "+1.3", nil, "-0.5"].randomElement() ?? nil
    }
    
    private var vo2Status: String {
        switch partnerHealth.vo2Max {
        case 50...: return "Excellent"
        case 40..<50: return "Good"
        case 30..<40: return "Fair"
        default: return "Low"
        }
    }
    
    private var bloodOxygenStatus: String {
        switch partnerHealth.bloodOxygen {
        case 98...: return "Optimal"
        case 95..<98: return "Normal"
        case 90..<95: return "Low"
        default: return "Critical"
        }
    }
    
    private var respiratoryStatus: String {
        switch partnerHealth.respiratoryRate {
        case 12...18: return "Normal"
        case 19...22: return "Slightly Elevated"
        default: return "Check"
        }
    }
    
    private var readinessStatus: String {
        switch partnerHealth.readinessScore {
        case 80...100: return "Ready to Go"
        case 60..<80: return "Moderate"
        case 40..<60: return "Take it Easy"
        default: return "Rest Day"
        }
    }
    
    // MARK: Weekly Vitals Trends Card
    private var weeklyVitalsTrendsCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color.fitnessGreen)
                    Text("Weekly Trends")
                        .font(FitTypography.labelLarge)
                }
                Spacer()
            }
            
            // Trend chart with multiple metrics
            weeklyVitalsTrendChart
            
            // Legend
            HStack(spacing: 16) {
                vitalLegendItem(color: Color.fitnessRed, label: "Resting HR")
                vitalLegendItem(color: Color.fitnessPurple, label: "HRV")
                vitalLegendItem(color: Color.fitnessGreen, label: "Recovery")
            }
        }
        .cardStyle()
    }
    
    private func vitalLegendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.appSecondary)
        }
    }
    
    private var weeklyVitalsTrendChart: some View {
        let hrData = weeklyHRData
        let hrvData = weeklyHRVData
        let recoveryData = weeklyRecoveryData
        
        return GeometryReader { geo in
            ZStack {
                // Grid lines
                ForEach([0.25, 0.5, 0.75], id: \.self) { fraction in
                    Path { path in
                        let y = geo.size.height * (1 - fraction)
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [2]))
                }
                
                // HR line (normalized to 40-100)
                Path { path in
                    for (index, value) in hrData.enumerated() {
                        let x = geo.size.width * CGFloat(index) / CGFloat(max(hrData.count - 1, 1))
                        let normalized = CGFloat(value - 40) / 60.0
                        let y = geo.size.height * (1 - normalized)
                        
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(Color.fitnessRed, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                
                // HRV line (normalized to 0-100)
                Path { path in
                    for (index, value) in hrvData.enumerated() {
                        let x = geo.size.width * CGFloat(index) / CGFloat(max(hrvData.count - 1, 1))
                        let normalized = CGFloat(value) / 100.0
                        let y = geo.size.height * (1 - normalized)
                        
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(Color.fitnessPurple, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                
                // Recovery line (0-100)
                Path { path in
                    for (index, value) in recoveryData.enumerated() {
                        let x = geo.size.width * CGFloat(index) / CGFloat(max(recoveryData.count - 1, 1))
                        let normalized = CGFloat(value) / 100.0
                        let y = geo.size.height * (1 - normalized)
                        
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(Color.fitnessGreen, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [4, 2]))
            }
        }
        .frame(height: 80)
    }
    
    private var weeklyHRData: [Int] {
        (0..<7).map { _ in partnerHealth.restingHeartRate + Int.random(in: -5...5) }
    }
    
    private var weeklyHRVData: [Int] {
        (0..<7).map { _ in Int(partnerHealth.hrv) + Int.random(in: -10...10) }
    }
    
    private var weeklyRecoveryData: [Int] {
        (0..<7).map { _ in Int(computedRecoveryScore.rounded()) + Int.random(in: -15...15) }
    }
    
    // MARK: Vitals Comparison Card
    private var vitalsComparisonCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(partnerAccentColor)
                    Text("Vitals Comparison")
                        .font(FitTypography.labelMedium)
                }
                Spacer()
            }
            
            VStack(spacing: 10) {
                vitalComparisonRow(
                    label: "Resting HR",
                    myValue: myHealth.restingHeartRate,
                    partnerValue: partnerHealth.restingHeartRate,
                    unit: "bpm",
                    lowerIsBetter: true
                )
                
                vitalComparisonRow(
                    label: "HRV",
                    myValue: Int(myHealth.hrv),
                    partnerValue: Int(partnerHealth.hrv),
                    unit: "ms",
                    lowerIsBetter: false
                )
                
                vitalComparisonRow(
                    label: "Recovery",
                    myValue: Int(myHealth.recoveryScore.rounded()),
                    partnerValue: Int(computedRecoveryScore.rounded()),
                    unit: "%",
                    lowerIsBetter: false
                )
            }
        }
        .cardStyle()
    }
    
    private func vitalComparisonRow(label: String, myValue: Int, partnerValue: Int, unit: String, lowerIsBetter: Bool) -> some View {
        let myBetter = lowerIsBetter ? myValue < partnerValue : myValue > partnerValue
        let partnerBetter = lowerIsBetter ? partnerValue < myValue : partnerValue > myValue
        
        return HStack(spacing: 12) {
            // My value
            HStack(spacing: 4) {
                if myBetter {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 8))
                        .foregroundColor(Color(hex: "FFD60A"))
                }
                Text("\(myValue)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(.userColor)
                Text(unit)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.appSecondary)
            }
            .frame(width: 70, alignment: .trailing)
            
            // Label in center
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.appSecondary)
                .frame(maxWidth: .infinity)
            
            // Partner value
            HStack(spacing: 4) {
                Text("\(partnerValue)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(partnerAccentColor)
                Text(unit)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.appSecondary)
                if partnerBetter {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 8))
                        .foregroundColor(Color(hex: "FFD60A"))
                }
            }
            .frame(width: 70, alignment: .leading)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.04))
        )
    }
    
    // MARK: Heart Health Card (Enhanced)
    private var heartHealthCard: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(partnerAccentColor.opacity(0.15))
                            .frame(width: 32, height: 32)
                        Image(systemName: "heart.text.square.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(partnerAccentColor)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Heart Health Together")
                            .font(FitTypography.labelMedium)
                        Text("Tips for better cardiovascular health")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.appSecondary)
                    }
                }
                Spacer()
            }
            
            VStack(spacing: 8) {
                enhancedHeartTip(
                    icon: "figure.walk",
                    tip: "Take evening walks together",
                    benefit: "Improves heart health & bonding",
                    color: Color.fitnessGreen
                )
                enhancedHeartTip(
                    icon: "bed.double.fill",
                    tip: "Maintain consistent sleep schedules",
                    benefit: "Better HRV & recovery",
                    color: Color.fitnessPurple
                )
                enhancedHeartTip(
                    icon: "fork.knife",
                    tip: "Cook heart-healthy meals together",
                    benefit: "Lower resting heart rate",
                    color: Color.fitnessOrange
                )
                enhancedHeartTip(
                    icon: "figure.mind.and.body",
                    tip: "Practice breathing exercises",
                    benefit: "Reduces stress, improves HRV",
                    color: Color.fitnessBlue
                )
            }
        }
        .cardStyle()
    }
    
    private func enhancedHeartTip(icon: String, tip: String, benefit: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
            }
            
            VStack(alignment: .leading, spacing: 3) {
                Text(tip)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(benefit)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.appSecondary)
            }
            
            Spacer()
            
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.appTertiary)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.04))
        )
    }
    
    // MARK: - Live Run Card
    
    private var liveRunCard: some View {
        VStack(spacing: FitSpacing.sm) {
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color.fitnessGreen)
                            .frame(width: 8, height: 8)
                        Circle()
                            .stroke(Color.fitnessGreen.opacity(0.4), lineWidth: 2)
                            .frame(width: 16, height: 16)
                    }
                    Text("\(partnerName) is running!")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                Spacer()
                Text("LIVE")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.fitnessGreen)
                    )
            }

            HStack(spacing: 0) {
                liveStatTile(icon: "timer", value: fitnessService.partnerLiveRunStatus.formattedDuration, label: "Time")
                liveStatTile(icon: "map.fill", value: String(format: "%.2f", fitnessService.partnerLiveRunStatus.currentDistance), label: "km")
                liveStatTile(icon: "speedometer", value: fitnessService.partnerLiveRunStatus.formattedPace, label: "/km")
                if fitnessService.partnerLiveRunStatus.currentHeartRate > 0 {
                    liveStatTile(icon: "heart.fill", value: "\(fitnessService.partnerLiveRunStatus.currentHeartRate)", label: "bpm")
                }
            }
        }
        .padding(FitSpacing.lg)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                .fill(colorScheme == .dark ? Color.fitnessGreen.opacity(0.06) : Color.fitnessGreen.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .stroke(Color.fitnessGreen.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    private func liveStatTile(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color.fitnessGreen)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.appSecondary)
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Shared Components
    
    private func tipRow(tip: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(partnerAccentColor)
            
            VStack(alignment: .leading, spacing: 2) {
                Text("How you can help")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.appTertiary)
                Text(tip)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                .fill(partnerAccentColor.opacity(0.06))
        )
    }
    
    private func comparisonRow(title: String, icon: String, myValue: Int, partnerValue: Int, unit: String, color: Color, higherIsBetter: Bool) -> some View {
        let myBetter = higherIsBetter ? myValue >= partnerValue : myValue <= partnerValue
        
        return HStack {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(FitTypography.labelMedium)
            }
            
            Spacer()
            
            HStack(spacing: FitSpacing.md) {
                HStack(spacing: 3) {
                    Text("\(myValue)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.userColor)
                    Text(unit)
                        .font(.system(size: 10))
                        .foregroundColor(.appSecondary)
                    if myBetter {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Color.fitnessGreen)
                    }
                }
                
                Text("vs")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.appTertiary)
                
                HStack(spacing: 3) {
                    if !myBetter {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(Color.fitnessGreen)
                    }
                    Text("\(partnerValue)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(partnerAccentColor)
                    Text(unit)
                        .font(.system(size: 10))
                        .foregroundColor(.appSecondary)
                }
            }
        }
        .cardStyle()
    }
    
    // MARK: - Toolbar
    
    private var refreshButton: some View {
        Button {
            Task {
                await refreshData()
            }
        } label: {
            if isLoading {
                ProgressView()
                    .scaleEffect(0.8)
            } else {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
            }
        }
        .tint(partnerAccentColor)
    }
    
    // MARK: - Actions
    
    private func initialLoad() async {
        isLoading = true
        // Upload my health data to Firebase so partner can see it (does NOT overwrite local myHealth scores)
        await coupleHealthService.syncAndUploadMyHealthData()
        // Sync partner data from Firebase
        await coupleHealthService.syncAllHealthData()
        isLoading = false
    }
    
    private func refreshData() async {
        isLoading = true
        Haptics.light()
        // Upload my health data to Firebase so partner can see it
        await coupleHealthService.syncAndUploadMyHealthData()
        // Sync partner data from Firebase
        await coupleHealthService.syncAllHealthData()
        isLoading = false
    }
    
    // MARK: - Helper Functions
    
    private func calculateBatteryLevel(for health: HealthScore) -> Int {
        let sleepFactor = min(health.sleepHours / 8.0, 1.0) * 35
        let activityDrain = min(health.activeCalories / 600.0, 1.0) * 20
        let hrvFactor = health.hrv > 50 ? 15.0 : (health.hrv > 30 ? 10.0 : 5.0)
        let stressDrain = Double(health.stressLevel) * 2
        let recoveryBonus = (health.recoveryScore / 100.0) * 20
        
        let battery = Int(50 + sleepFactor + hrvFactor + recoveryBonus - activityDrain - stressDrain)
        return max(10, min(100, battery))
    }
    
    private func batteryColor(_ level: Int) -> Color {
        switch level {
        case 70...100: return Color.fitnessGreen
        case 40...69: return Color.fitnessOrange
        case 20...39: return Color(hex: "F97316")
        default: return Color.fitnessRed
        }
    }
    
    private func batteryLabel(_ level: Int) -> String {
        switch level {
        case 80...100: return "Fully Charged"
        case 60...79: return "Good Energy"
        case 40...59: return "Moderate"
        case 20...39: return "Low Energy"
        default: return "Needs Rest"
        }
    }
    
    private func batteryDescription(_ level: Int) -> String {
        switch level {
        case 80...100: return "Ready for anything!"
        case 60...79: return "Solid energy levels"
        case 40...59: return "Some fatigue present"
        case 20...39: return "Running low on energy"
        default: return "Needs rest and recovery"
        }
    }
    
    private func stressColor(_ level: Int) -> Color {
        switch level {
        case 0...3: return Color.fitnessGreen
        case 4...5: return Color.fitnessBlue
        case 6...7: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    private func stressLabel(_ level: Int) -> String {
        switch level {
        case 0...2: return "Very Calm"
        case 3...4: return "Relaxed"
        case 5...6: return "Moderate"
        case 7...8: return "Elevated"
        default: return "High Stress"
        }
    }
    
    private func stressDescription(_ level: Int) -> String {
        switch level {
        case 0...2: return "Feeling very relaxed"
        case 3...4: return "Stress is well managed"
        case 5...6: return "Some tension present"
        case 7...8: return "May be feeling overwhelmed"
        default: return "Could use some support"
        }
    }
    
    private func energyTipContent(battery: Int) -> (String, String) {
        switch battery {
        case 80...100: return ("Great time for a workout together! 🏃‍♂️", "figure.run")
        case 60...79: return ("Suggest a fun activity or light exercise", "heart.fill")
        case 40...59: return ("Maybe plan a relaxing evening together", "cup.and.saucer.fill")
        case 20...39: return ("Offer to handle some tasks for them", "hand.raised.fill")
        default: return ("Encourage rest and handle dinner tonight", "moon.fill")
        }
    }
    
    private func stressTipContent(stress: Int) -> (String, String) {
        switch stress {
        case 0...3: return ("Perfect time for quality time together! 💕", "heart.fill")
        case 4...5: return ("Ask about their day - they're open to chat", "bubble.left.fill")
        case 6...7: return ("Give them some space or offer a massage", "hand.raised.fill")
        default: return ("Be extra supportive - listen without fixing", "ear.fill")
        }
    }
    
    private func activityInsightContent() -> (String, String) {
        if partnerHealth.steps >= 10000 {
            return ("\(partnerName) crushed their step goal! 🎉", "trophy.fill")
        } else if partnerHealth.exerciseMinutes >= 30 {
            return ("Great workout today! Keep motivating each other 💪", "figure.run")
        } else if partnerHealth.steps < 5000 {
            return ("Suggest a walk together to boost their steps", "figure.walk")
        } else {
            return ("On track for a good activity day!", "checkmark.circle.fill")
        }
    }
    
    private func sleepInsightContent() -> (String, String) {
        if partnerHealth.sleepHours >= 7 && partnerHealth.sleepQuality >= 7 {
            return ("\(partnerName) had a great night's rest! 🌟", "checkmark.circle.fill")
        } else if partnerHealth.sleepHours < 6 {
            return ("Didn't get enough sleep - encourage early bedtime", "moon.zzz.fill")
        } else if partnerHealth.sleepQuality < 5 {
            return ("Sleep quality was low - suggest winding down together", "cup.and.saucer.fill")
        } else {
            return ("Sleep was okay, room for improvement", "minus.circle.fill")
        }
    }
    
    private func vitalsInsightContent() -> (String, String) {
        if partnerHealth.hrv >= 50 && partnerHealth.restingHeartRate <= 70 {
            return ("Excellent heart health indicators! 💚", "heart.fill")
        } else if partnerHealth.hrv < 30 {
            return ("HRV is low - might be stressed or tired", "exclamationmark.heart.fill")
        } else if partnerHealth.restingHeartRate > 80 {
            return ("Elevated resting heart rate today", "heart.fill")
        } else {
            return ("Heart metrics are looking normal", "heart.fill")
        }
    }
    
    private func calculateSleepSync() -> Int {
        guard myHealth.sleepHours > 0 && partnerHealth.sleepHours > 0 else { return 50 }
        let hoursDiff = abs(myHealth.sleepHours - partnerHealth.sleepHours)
        let qualityDiff = abs(myHealth.sleepQuality - partnerHealth.sleepQuality)
        let hoursSync = max(0, 1.0 - hoursDiff / 3.0)
        let qualitySync = max(0, 1.0 - Double(qualityDiff) / 5.0)
        return Int((hoursSync * 0.6 + qualitySync * 0.4) * 100)
    }
    
    private func sleepSyncTip() -> String {
        let syncScore = calculateSleepSync()
        if syncScore >= 80 { return "Sleep schedules well aligned!" }
        else if syncScore >= 60 { return "Try syncing bedtimes more" }
        else { return "Consider a shared routine" }
    }
    
    private func formatSleepHours(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }
}

// MARK: - Partner Battery Detail Sheet

struct PartnerBatteryDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let partnerName: String
    let batteryLevel: Int
    let partnerHealth: HealthScore
    
    // Dynamic partner color based on gender
    private var partnerAccentColor: Color {
        if partnerHealth.isMale {
            return Color(hex: "3B82F6") // Blue for male
        } else {
            return Color(hex: "EC4899") // Pink for female (default)
        }
    }
    
    private var batteryColor: Color {
        switch batteryLevel {
        case 70...100: return Color(hex: "10B981")
        case 40...69: return Color(hex: "F59E0B")
        case 20...39: return Color(hex: "F97316")
        default: return Color(hex: "EF4444")
        }
    }
    
    private var batteryLabel: String {
        switch batteryLevel {
        case 80...100: return "Fully Charged"
        case 60...79: return "Good Energy"
        case 40...59: return "Moderate"
        case 20...39: return "Low Energy"
        default: return "Need Recharge"
        }
    }
    
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
            )
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        currentStatusCard
                        energyBreakdownCard
                        factorsCard
                        tipsCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("\(partnerName)'s Energy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(batteryColor)
                }
            }
        }
    }
    
    // MARK: - Current Status Card
    private var currentStatusCard: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Current Energy")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text(batteryLabel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(batteryColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(batteryColor.opacity(0.15)))
            }
            
            HStack(spacing: 24) {
                // Large battery gauge
                ZStack {
                    Circle()
                        .stroke(batteryColor.opacity(0.15), lineWidth: 16)
                        .frame(width: 120, height: 120)
                    
                    Circle()
                        .trim(from: 0, to: CGFloat(batteryLevel) / 100)
                        .stroke(
                            AngularGradient(
                                colors: [batteryColor.opacity(0.5), batteryColor],
                                center: .center,
                                startAngle: .degrees(-90),
                                endAngle: .degrees(270)
                            ),
                            style: StrokeStyle(lineWidth: 16, lineCap: .round)
                        )
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(-90))
                    
                    VStack(spacing: 4) {
                        Text("\(batteryLevel)")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text("%")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(batteryColor)
                    }
                }
                
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Status")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(batteryLabel)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(batteryColor)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("How \(partnerName) Feels")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(energyDescription)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
                    }
                }
                
                Spacer()
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private var energyDescription: String {
        switch batteryLevel {
        case 80...100: return "Ready for anything! High energy day."
        case 60...79: return "Good energy levels for normal activities."
        case 40...59: return "Some fatigue present, may need breaks."
        case 20...39: return "Running low, recovery recommended."
        default: return "Very tired, rest is essential."
        }
    }
    
    // MARK: - Energy Breakdown Card
    private var energyBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Energy Factors")
                .font(.system(size: 16, weight: .bold))
            
            VStack(spacing: 12) {
                energyFactorRow(
                    icon: "moon.fill",
                    label: "Sleep",
                    value: String(format: "%.1f hrs", partnerHealth.sleepHours),
                    impact: partnerHealth.sleepHours >= 7 ? "Charging" : "Draining",
                    isPositive: partnerHealth.sleepHours >= 7,
                    color: Color(hex: "8B5CF6")
                )
                
                energyFactorRow(
                    icon: "flame.fill",
                    label: "Activity",
                    value: "\(Int(partnerHealth.activeCalories)) cal",
                    impact: partnerHealth.activeCalories > 300 ? "Using energy" : "Low usage",
                    isPositive: partnerHealth.activeCalories <= 300,
                    color: Color(hex: "FF6B6B")
                )
                
                energyFactorRow(
                    icon: "waveform.path.ecg",
                    label: "Recovery (HRV)",
                    value: partnerHealth.hrv > 0 ? "\(Int(partnerHealth.hrv)) ms" : "—",
                    impact: partnerHealth.hrv >= 50 ? "Good recovery" : (partnerHealth.hrv > 0 ? "Low recovery" : "No data"),
                    isPositive: partnerHealth.hrv >= 50,
                    color: Color(hex: "3B82F6")
                )
                
                energyFactorRow(
                    icon: "brain.head.profile",
                    label: "Stress",
                    value: "\(partnerHealth.effectiveStress)%",
                    impact: partnerHealth.effectiveStress <= 40 ? "Low drain" : "Higher drain",
                    isPositive: partnerHealth.effectiveStress <= 40,
                    color: Color(hex: "F59E0B")
                )
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func energyFactorRow(icon: String, label: String, value: String, impact: String, isPositive: Bool, color: Color) -> some View {
        HStack {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 28)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(impact)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(isPositive ? Color(hex: "10B981") : Color(hex: "F59E0B"))
            }
            
            Spacer()
            
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    // MARK: - Factors Card
    private var factorsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What Affects \(partnerName)'s Energy")
                .font(.system(size: 16, weight: .bold))
            
            VStack(spacing: 10) {
                factorImpactRow(text: "Good sleep (7-9 hours) charges the battery", icon: "arrow.up.circle.fill", color: Color(hex: "10B981"))
                factorImpactRow(text: "Physical activity uses energy throughout the day", icon: "arrow.down.circle.fill", color: Color(hex: "F59E0B"))
                factorImpactRow(text: "High HRV indicates good recovery capacity", icon: "arrow.up.circle.fill", color: Color(hex: "10B981"))
                factorImpactRow(text: "Stress depletes energy faster", icon: "arrow.down.circle.fill", color: Color(hex: "EF4444"))
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func factorImpactRow(text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(color)
            
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
            
            Spacer()
        }
    }
    
    // MARK: - Tips Card
    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundColor(partnerAccentColor)
                Text("How You Can Help")
                    .font(.system(size: 16, weight: .bold))
            }
            
            VStack(spacing: 10) {
                if batteryLevel < 40 {
                    tipRow(icon: "moon.fill", tip: "Encourage early bedtime tonight")
                    tipRow(icon: "cup.and.saucer.fill", tip: "Offer to make dinner so they can rest")
                    tipRow(icon: "hand.raised.fill", tip: "Handle some of their tasks today")
                } else if batteryLevel < 60 {
                    tipRow(icon: "figure.walk", tip: "Suggest a light walk together")
                    tipRow(icon: "bubble.left.fill", tip: "Check in and ask how they're feeling")
                    tipRow(icon: "bed.double.fill", tip: "Plan a relaxing evening together")
                } else {
                    tipRow(icon: "figure.run", tip: "Great time for a workout together!")
                    tipRow(icon: "calendar", tip: "Plan something fun or adventurous")
                    tipRow(icon: "star.fill", tip: "Celebrate their great energy day!")
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(partnerAccentColor.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(partnerAccentColor.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    private func tipRow(icon: String, tip: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(partnerAccentColor)
                .frame(width: 24)
            
            Text(tip)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.9) : Color(hex: "374151"))
            
            Spacer()
        }
    }
}

// MARK: - Partner Stress Detail Sheet

struct PartnerStressDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let partnerName: String
    let stressLevel: Int // 0-100 scale (from effectiveStress)
    let partnerHealth: HealthScore
    
    // Dynamic partner color based on gender
    private var partnerAccentColor: Color {
        if partnerHealth.isMale {
            return Color(hex: "3B82F6") // Blue for male
        } else {
            return Color(hex: "EC4899") // Pink for female (default)
        }
    }
    
    // stressLevel is already 0-100 scale
    private var stressPercent: Int { stressLevel }
    
    private var stressColor: Color {
        switch stressPercent {
        case 0...25: return Color(hex: "10B981")
        case 26...50: return Color(hex: "3B82F6")
        case 51...70: return Color(hex: "F59E0B")
        case 71...85: return Color(hex: "F97316")
        default: return Color(hex: "EF4444")
        }
    }
    
    private var stressLabel: String {
        switch stressPercent {
        case 0...20: return "Very Calm"
        case 21...40: return "Relaxed"
        case 41...60: return "Moderate"
        case 61...80: return "Elevated"
        default: return "High Stress"
        }
    }
    
    private var stressIcon: String {
        switch stressPercent {
        case 0...20: return "leaf.fill"
        case 21...40: return "wind"
        case 41...60: return "cloud.fill"
        case 61...80: return "cloud.bolt.fill"
        default: return "bolt.horizontal.fill"
        }
    }
    
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
            )
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        currentStatusCard
                        stressContributorsCard
                        stressZonesCard
                        supportTipsCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("\(partnerName)'s Stress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(stressColor)
                }
            }
        }
    }
    
    // MARK: - Current Status Card
    private var currentStatusCard: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Current Stress Level")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text(stressLabel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(stressColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(stressColor.opacity(0.15)))
            }
            
            HStack(spacing: 24) {
                // Stress gauge
                ZStack {
                    // Background arc
                    Circle()
                        .trim(from: 0.2, to: 0.8)
                        .stroke(stressColor.opacity(0.15), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(90))
                    
                    // Progress arc
                    Circle()
                        .trim(from: 0.2, to: 0.2 + (0.6 * CGFloat(stressPercent) / 100))
                        .stroke(
                            AngularGradient(
                                colors: [stressColor.opacity(0.5), stressColor],
                                center: .center,
                                startAngle: .degrees(108),
                                endAngle: .degrees(360)
                            ),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round)
                        )
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(90))
                    
                    VStack(spacing: 4) {
                        Image(systemName: stressIcon)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundColor(stressColor)
                        Text("\(stressPercent)%")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                }
                
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Feeling")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(stressDescription)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Energy Impact")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(energyImpact)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(stressColor)
                    }
                }
                
                Spacer()
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private var stressDescription: String {
        switch stressPercent {
        case 0...20: return "Very relaxed and at peace"
        case 21...40: return "Calm with good mental clarity"
        case 41...60: return "Some tension, manageable"
        case 61...80: return "Feeling overwhelmed"
        default: return "High stress, needs support"
        }
    }
    
    private var energyImpact: String {
        switch stressPercent {
        case 0...30: return "Minimal energy drain"
        case 31...50: return "Low energy drain"
        case 51...70: return "Moderate energy drain"
        default: return "High energy drain"
        }
    }
    
    // MARK: - Stress Contributors Card
    private var stressContributorsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Potential Stress Factors")
                .font(.system(size: 16, weight: .bold))
            
            VStack(spacing: 12) {
                contributorRow(
                    icon: "moon.zzz.fill",
                    label: "Sleep Quality",
                    value: partnerHealth.sleepHours >= 7 ? "Good" : "Low",
                    impact: partnerHealth.sleepHours < 7 ? "Contributing" : "Helping",
                    isNegative: partnerHealth.sleepHours < 7,
                    color: Color(hex: "8B5CF6")
                )
                
                contributorRow(
                    icon: "waveform.path.ecg",
                    label: "HRV (Recovery)",
                    value: partnerHealth.hrv > 0 ? "\(Int(partnerHealth.hrv)) ms" : "—",
                    impact: partnerHealth.hrv >= 50 ? "Good" : (partnerHealth.hrv > 0 ? "Low" : "Unknown"),
                    isNegative: partnerHealth.hrv > 0 && partnerHealth.hrv < 50,
                    color: Color(hex: "3B82F6")
                )
                
                contributorRow(
                    icon: "heart.fill",
                    label: "Resting Heart Rate",
                    value: partnerHealth.restingHeartRate > 0 ? "\(partnerHealth.restingHeartRate) bpm" : "—",
                    impact: partnerHealth.restingHeartRate <= 70 ? "Normal" : (partnerHealth.restingHeartRate > 0 ? "Elevated" : "Unknown"),
                    isNegative: partnerHealth.restingHeartRate > 70,
                    color: Color(hex: "EF4444")
                )
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func contributorRow(icon: String, label: String, value: String, impact: String, isNegative: Bool, color: Color) -> some View {
        HStack {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 28)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(impact)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(isNegative ? Color(hex: "EF4444") : Color(hex: "10B981"))
            }
            
            Spacer()
            
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    // MARK: - Stress Zones Card
    private var stressZonesCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Stress Zones")
                .font(.system(size: 16, weight: .bold))
            
            VStack(spacing: 8) {
                stressZoneRow(range: "0-20%", label: "Very Calm", color: Color(hex: "10B981"), isActive: stressPercent <= 20)
                stressZoneRow(range: "21-40%", label: "Relaxed", color: Color(hex: "3B82F6"), isActive: stressPercent >= 21 && stressPercent <= 40)
                stressZoneRow(range: "41-60%", label: "Moderate", color: Color(hex: "F59E0B"), isActive: stressPercent >= 41 && stressPercent <= 60)
                stressZoneRow(range: "61-80%", label: "Elevated", color: Color(hex: "F97316"), isActive: stressPercent >= 61 && stressPercent <= 80)
                stressZoneRow(range: "81-100%", label: "High", color: Color(hex: "EF4444"), isActive: stressPercent >= 81)
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func stressZoneRow(range: String, label: String, color: Color, isActive: Bool) -> some View {
        HStack {
            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(width: 8, height: 24)
            
            Text(range)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 36)
            
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
            
            Spacer()
            
            if isActive {
                HStack(spacing: 4) {
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                    Text("Current")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(color)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? color.opacity(0.12) : Color.clear)
        )
    }
    
    // MARK: - Support Tips Card
    private var supportTipsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundColor(partnerAccentColor)
                Text("How You Can Help")
                    .font(.system(size: 16, weight: .bold))
            }
            
            VStack(spacing: 10) {
                if stressPercent <= 30 {
                    supportTipRow(icon: "heart.fill", tip: "Perfect time for quality time together! 💕")
                    supportTipRow(icon: "figure.walk", tip: "Enjoy an activity you both love")
                    supportTipRow(icon: "star.fill", tip: "Great day for making plans")
                } else if stressPercent <= 50 {
                    supportTipRow(icon: "bubble.left.fill", tip: "Ask about their day - they're open to chat")
                    supportTipRow(icon: "cup.and.saucer.fill", tip: "Offer to make them a drink")
                    supportTipRow(icon: "music.note", tip: "Put on some relaxing music")
                } else if stressPercent <= 70 {
                    supportTipRow(icon: "hand.raised.fill", tip: "Give them some space if needed")
                    supportTipRow(icon: "ear.fill", tip: "Listen without trying to fix")
                    supportTipRow(icon: "sparkles", tip: "Offer a massage or comfort")
                } else {
                    supportTipRow(icon: "heart.circle.fill", tip: "Be extra patient and supportive")
                    supportTipRow(icon: "ear.fill", tip: "Just listen - don't try to solve")
                    supportTipRow(icon: "moon.fill", tip: "Help them wind down early tonight")
                    supportTipRow(icon: "hands.sparkles.fill", tip: "Take care of responsibilities for them")
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(partnerAccentColor.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(partnerAccentColor.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    private func supportTipRow(icon: String, tip: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(partnerAccentColor)
                .frame(width: 24)
            
            Text(tip)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.9) : Color(hex: "374151"))
            
            Spacer()
        }
    }
}

// MARK: - Partner Activity Detail Sheet

struct PartnerActivityDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let partnerHealth: HealthScore
    let myHealth: HealthScore
    let partnerName: String
    
    // Dynamic partner color based on gender
    private var partnerAccentColor: Color {
        if partnerHealth.isMale {
            return Color(hex: "3B82F6") // Blue for male
        } else {
            return Color(hex: "EC4899") // Pink for female (default)
        }
    }
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // Activity rings large
                    activityRingsHero
                    
                    // Hourly activity chart
                    hourlyActivityCard
                    
                    // Detailed breakdown
                    detailedBreakdownCard
                    
                    // Weekly comparison
                    weeklyComparisonCard
                    
                    // Tips for more activity
                    activityTipsCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .background(colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
            .navigationTitle("\(partnerName)'s Activity")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: "FF6B6B"))
                }
            }
        }
    }
    
    private var activityRingsHero: some View {
        VStack(spacing: 20) {
            // Large rings
            ZStack {
                // Move ring (outer)
                Circle()
                    .stroke(Color(hex: "FF3B30").opacity(0.2), lineWidth: 20)
                    .frame(width: 180, height: 180)
                Circle()
                    .trim(from: 0, to: min(Double(partnerHealth.steps) / 10000, 1.0))
                    .stroke(Color(hex: "FF3B30"), style: StrokeStyle(lineWidth: 20, lineCap: .round))
                    .frame(width: 180, height: 180)
                    .rotationEffect(.degrees(-90))
                
                // Exercise ring (middle)
                Circle()
                    .stroke(Color(hex: "30D158").opacity(0.2), lineWidth: 20)
                    .frame(width: 140, height: 140)
                Circle()
                    .trim(from: 0, to: min(Double(partnerHealth.exerciseMinutes) / 30, 1.0))
                    .stroke(Color(hex: "30D158"), style: StrokeStyle(lineWidth: 20, lineCap: .round))
                    .frame(width: 140, height: 140)
                    .rotationEffect(.degrees(-90))
                
                // Stand ring (inner)
                Circle()
                    .stroke(Color(hex: "5AC8FA").opacity(0.2), lineWidth: 20)
                    .frame(width: 100, height: 100)
                Circle()
                    .trim(from: 0, to: min(partnerHealth.activeCalories / 500, 1.0))
                    .stroke(Color(hex: "5AC8FA"), style: StrokeStyle(lineWidth: 20, lineCap: .round))
                    .frame(width: 100, height: 100)
                    .rotationEffect(.degrees(-90))
            }
            
            // Ring legend
            HStack(spacing: 24) {
                ringLegend(color: Color(hex: "FF3B30"), label: "Move", value: "\(partnerHealth.steps)", goal: "10,000")
                ringLegend(color: Color(hex: "30D158"), label: "Exercise", value: "\(partnerHealth.exerciseMinutes)m", goal: "30m")
                ringLegend(color: Color(hex: "5AC8FA"), label: "Calories", value: "\(Int(partnerHealth.activeCalories))", goal: "500")
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func ringLegend(color: Color, label: String, value: String, goal: String) -> some View {
        VStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 12, height: 12)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
            Text("Goal: \(goal)")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary.opacity(0.7))
        }
    }
    
    private var hourlyActivityCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Today's Activity")
                .font(.system(size: 16, weight: .bold))
            
            // Hourly bar chart
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<24, id: \.self) { hour in
                        let height = hourlyActivityHeight(for: hour)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(hour <= Calendar.current.component(.hour, from: Date()) ? Color(hex: "FF6B6B") : Color.secondary.opacity(0.2))
                            .frame(width: (geo.size.width - 69) / 24, height: geo.size.height * height)
                    }
                }
            }
            .frame(height: 60)
            
            HStack {
                Text("12AM")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text("12PM")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text("Now")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func hourlyActivityHeight(for hour: Int) -> CGFloat {
        // Simulate activity based on typical patterns
        let currentHour = Calendar.current.component(.hour, from: Date())
        if hour > currentHour { return 0.1 }
        
        // Morning, afternoon, evening patterns
        switch hour {
        case 6...9: return CGFloat.random(in: 0.3...0.6)
        case 10...12: return CGFloat.random(in: 0.4...0.7)
        case 13...14: return CGFloat.random(in: 0.2...0.4)
        case 15...18: return CGFloat.random(in: 0.5...0.9)
        case 19...21: return CGFloat.random(in: 0.3...0.6)
        default: return CGFloat.random(in: 0.05...0.2)
        }
    }
    
    private var detailedBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Activity Breakdown")
                .font(.system(size: 16, weight: .bold))
            
            VStack(spacing: 12) {
                breakdownRow(icon: "figure.walk", label: "Steps", value: partnerHealth.steps.formatted(), detail: "walking + running", color: Color(hex: "FF3B30"))
                breakdownRow(icon: "flame.fill", label: "Active Calories", value: "\(Int(partnerHealth.activeCalories))", detail: "burned today", color: Color(hex: "FF9500"))
                breakdownRow(icon: "map.fill", label: "Distance", value: String(format: "%.2f km", partnerHealth.totalDistance), detail: "traveled", color: Color(hex: "30D158"))
                breakdownRow(icon: "timer", label: "Exercise Time", value: "\(partnerHealth.exerciseMinutes) min", detail: "above resting", color: Color(hex: "5AC8FA"))
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func breakdownRow(icon: String, label: String, value: String, detail: String, color: Color) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.15))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Spacer()
            
            Text(detail)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.05))
        )
    }
    
    private var weeklyComparisonCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Weekly Average Comparison")
                .font(.system(size: 16, weight: .bold))
            
            HStack(spacing: 20) {
                comparisonColumn(name: "You", steps: myHealth.steps, color: .userColor)
                
                Rectangle()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 1, height: 60)
                
                comparisonColumn(name: partnerName, steps: partnerHealth.steps, color: partnerAccentColor)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func comparisonColumn(name: String, steps: Int, color: Color) -> some View {
        VStack(spacing: 8) {
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
            Text(steps.formatted())
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundColor(color)
            Text("steps today")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
    
    private var activityTipsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .foregroundColor(Color(hex: "FFD60A"))
                Text("Activity Tips")
                    .font(.system(size: 16, weight: .bold))
            }
            
            VStack(spacing: 8) {
                tipRow(icon: "figure.walk", text: "Take a walk together after dinner")
                tipRow(icon: "figure.run", text: "Try a morning jog as a couple")
                tipRow(icon: "sportscourt.fill", text: "Join a fitness class together")
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(hex: "FFD60A").opacity(0.1))
        )
    }
    
    private func tipRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(hex: "FF6B6B"))
                .frame(width: 24)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            Spacer()
        }
    }
}

// MARK: - Partner Sleep Detail Sheet

struct PartnerSleepDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let partnerHealth: HealthScore
    let myHealth: HealthScore
    let partnerName: String
    
    // Dynamic partner color based on gender
    private var partnerAccentColor: Color {
        if partnerHealth.isMale {
            return Color(hex: "3B82F6") // Blue for male
        } else {
            return Color(hex: "EC4899") // Pink for female (default)
        }
    }
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // Sleep quality hero
                    sleepQualityHero
                    
                    // Sleep stages detail
                    sleepStagesDetailCard
                    
                    // Sleep timeline
                    sleepTimelineCard
                    
                    // Weekly sleep chart
                    weeklySleepCard
                    
                    // Sleep comparison
                    sleepComparisonCard
                    
                    // Sleep tips
                    sleepTipsCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .background(colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
            .navigationTitle("\(partnerName)'s Sleep")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color.fitnessPurple)
                }
            }
        }
    }
    
    private var sleepQualityHero: some View {
        VStack(spacing: 20) {
            // Large sleep ring
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.1), lineWidth: 24)
                    .frame(width: 160, height: 160)
                
                Circle()
                    .trim(from: 0, to: min(partnerHealth.sleepHours / 8.0, 1.0))
                    .stroke(
                        LinearGradient(
                            colors: [Color.fitnessPurple, Color(hex: "7C3AED")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 24, lineCap: .round)
                    )
                    .frame(width: 160, height: 160)
                    .rotationEffect(.degrees(-90))
                
                VStack(spacing: 4) {
                    Text(formatSleepHours(partnerHealth.sleepHours))
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("hours")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            
            // Quality badge
            HStack(spacing: 8) {
                Image(systemName: "star.fill")
                    .foregroundColor(Color(hex: "FFD60A"))
                Text("Sleep Score: \(partnerHealth.sleepQuality)/10")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(Color(hex: "FFD60A").opacity(0.15))
            )
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func formatSleepHours(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        return m > 0 ? "\(h)h \(m)m" : "\(h)h"
    }
    
    private var sleepStagesDetailCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sleep Stages")
                .font(.system(size: 16, weight: .bold))
            
            // Stacked bar with awake time
            GeometryReader { geo in
                let totalInBed = partnerHealth.sleepHours + (partnerHealth.awakeMinutes / 60)
                let total = max(totalInBed, 0.1)
                let deepPercent = partnerHealth.deepSleepHours / total
                let remPercent = partnerHealth.remSleepHours / total
                let lightSleep = partnerHealth.lightSleepHours
                let lightPercent = lightSleep / total
                let awakePercent = (partnerHealth.awakeMinutes / 60) / total
                
                HStack(spacing: 1) {
                    if deepPercent > 0 {
                        Rectangle()
                            .fill(Color.fitnessIndigo)
                            .frame(width: geo.size.width * deepPercent)
                    }
                    if remPercent > 0 {
                        Rectangle()
                            .fill(partnerAccentColor)
                            .frame(width: geo.size.width * remPercent)
                    }
                    if lightPercent > 0 {
                        Rectangle()
                            .fill(Color.fitnessCyan)
                            .frame(width: geo.size.width * lightPercent)
                    }
                    if awakePercent > 0 {
                        Rectangle()
                            .fill(Color.fitnessOrange.opacity(0.7))
                            .frame(width: geo.size.width * awakePercent)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .frame(height: 24)
            
            VStack(spacing: 10) {
                stageDetailRow(
                    color: Color.fitnessIndigo,
                    label: "Deep Sleep",
                    value: formatSleepHours(partnerHealth.deepSleepHours),
                    description: "Physical recovery & immune health"
                )
                stageDetailRow(
                    color: partnerAccentColor,
                    label: "REM Sleep",
                    value: formatSleepHours(partnerHealth.remSleepHours),
                    description: "Memory consolidation & dreams"
                )
                stageDetailRow(
                    color: Color.fitnessCyan,
                    label: "Light Sleep",
                    value: formatSleepHours(partnerHealth.lightSleepHours),
                    description: "Transition between stages"
                )
                if partnerHealth.awakeMinutes > 0 {
                    stageDetailRow(
                        color: Color.fitnessOrange,
                        label: "Awake",
                        value: partnerHealth.formattedAwakeTime,
                        description: "Time awake during night"
                    )
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func stageDetailRow(color: Color, label: String, value: String, description: String) -> some View {
        HStack(spacing: 14) {
            Circle()
                .fill(color)
                .frame(width: 12, height: 12)
            
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Spacer()
                    Text(value)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(color)
                }
                Text(description)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    private var sleepTimelineCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Sleep Timeline")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                if partnerHealth.sleepEfficiency > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 10))
                        Text("\(Int(partnerHealth.sleepEfficiency))% efficiency")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(partnerHealth.sleepEfficiency >= 85 ? Color.fitnessGreen : Color.fitnessOrange)
                }
            }
            
            // Visual sleep bar
            if partnerHealth.sleepStartTime != nil && partnerHealth.sleepEndTime != nil {
                sleepVisualTimeline
            }
            
            // Timeline points
            HStack(spacing: 0) {
                timelineSegment(
                    label: "Asleep",
                    time: partnerHealth.formattedSleepStart,
                    icon: "moon.zzz.fill",
                    color: Color.fitnessIndigo
                )
                
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color.fitnessIndigo.opacity(0.5), Color(hex: "FFD60A").opacity(0.5)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 3)
                
                timelineSegment(
                    label: "Woke Up",
                    time: partnerHealth.formattedSleepEnd,
                    icon: "sun.max.fill",
                    color: Color(hex: "FFD60A")
                )
            }
            
            // Sleep duration and awake summary
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total Sleep")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                    Text(formatSleepHours(partnerHealth.sleepHours))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(Color.fitnessPurple)
                }
                
                if partnerHealth.awakeMinutes > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Awake Time")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(partnerHealth.formattedAwakeTime)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(Color.fitnessOrange)
                    }
                }
                
                Spacer()
            }
            .padding(.top, 8)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var sleepVisualTimeline: some View {
        GeometryReader { geo in
            let totalHours = partnerHealth.sleepHours + (partnerHealth.awakeMinutes / 60)
            let total = max(totalHours, 0.1)
            
            ZStack(alignment: .leading) {
                // Background track
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.1))
                
                // Sleep segments
                HStack(spacing: 1) {
                    // Deep sleep
                    let deepWidth = geo.size.width * (partnerHealth.deepSleepHours / total)
                    if deepWidth > 0 {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.fitnessIndigo)
                            .frame(width: deepWidth)
                    }
                    
                    // REM sleep
                    let remWidth = geo.size.width * (partnerHealth.remSleepHours / total)
                    if remWidth > 0 {
                        Rectangle()
                            .fill(partnerAccentColor)
                            .frame(width: remWidth)
                    }
                    
                    // Light sleep
                    let lightWidth = geo.size.width * (partnerHealth.lightSleepHours / total)
                    if lightWidth > 0 {
                        Rectangle()
                            .fill(Color.fitnessCyan)
                            .frame(width: lightWidth)
                    }
                    
                    // Awake periods
                    let awakeWidth = geo.size.width * ((partnerHealth.awakeMinutes / 60) / total)
                    if awakeWidth > 0 {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.fitnessOrange.opacity(0.6))
                            .frame(width: awakeWidth)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(height: 32)
    }
    
    private func timelineSegment(label: String, time: String, icon: String, color: Color) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.15))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
            }
            Text(time)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
    
    private var weeklySleepCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("This Week")
                .font(.system(size: 16, weight: .bold))
            
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(0..<7, id: \.self) { day in
                    let hours = Double.random(in: 5.5...8.5)
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(day == 6 ? partnerAccentColor : Color.fitnessPurple.opacity(0.5))
                            .frame(width: 30, height: CGFloat(hours * 10))
                        
                        Text(["S", "M", "T", "W", "T", "F", "S"][day])
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(day == 6 ? partnerAccentColor : .secondary)
                    }
                }
            }
            .frame(height: 100)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var sleepComparisonCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sleep Comparison")
                .font(.system(size: 16, weight: .bold))
            
            HStack(spacing: 20) {
                sleepComparisonColumn(name: "You", hours: myHealth.sleepHours, quality: myHealth.sleepQuality, color: .userColor)
                
                Rectangle()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 1, height: 80)
                
                sleepComparisonColumn(name: partnerName, hours: partnerHealth.sleepHours, quality: partnerHealth.sleepQuality, color: partnerAccentColor)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func sleepComparisonColumn(name: String, hours: Double, quality: Int, color: Color) -> some View {
        VStack(spacing: 8) {
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
            Text(formatSleepHours(hours))
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(color)
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 10))
                    .foregroundColor(Color(hex: "FFD60A"))
                Text("\(quality)/10")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
    
    private var sleepTipsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .foregroundColor(Color(hex: "FFD60A"))
                Text("Better Sleep Together")
                    .font(.system(size: 16, weight: .bold))
            }
            
            VStack(spacing: 8) {
                sleepTipRow(icon: "moon.fill", text: "Sync your bedtimes for better connection")
                sleepTipRow(icon: "iphone.slash", text: "Put devices away 1 hour before bed")
                sleepTipRow(icon: "cup.and.saucer.fill", text: "Enjoy caffeine-free evenings together")
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.fitnessPurple.opacity(0.1))
        )
    }
    
    private func sleepTipRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color.fitnessPurple)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            Spacer()
        }
    }
}

// MARK: - Partner Heart Rate Detail Sheet

struct PartnerHeartRateDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let partnerHealth: HealthScore
    let myHealth: HealthScore
    let partnerName: String
    
    // Dynamic partner color based on gender
    private var partnerAccentColor: Color {
        if partnerHealth.isMale {
            return Color(hex: "3B82F6") // Blue for male
        } else {
            return Color(hex: "EC4899") // Pink for female (default)
        }
    }
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // HR hero
                    heartRateHero
                    
                    // Today's HR chart
                    todaysHRChartCard
                    
                    // HR zones
                    hrZonesCard
                    
                    // Weekly trend
                    weeklyHRTrendCard
                    
                    // Tips
                    heartRateTipsCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .background(colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
            .navigationTitle("Heart Rate")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color.fitnessRed)
                }
            }
        }
    }
    
    private var heartRateHero: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.fitnessRed.opacity(0.1))
                    .frame(width: 140, height: 140)
                
                Image(systemName: "heart.fill")
                    .font(.system(size: 50))
                    .foregroundColor(Color.fitnessRed)
                    .symbolEffect(.pulse)
            }
            
            VStack(spacing: 4) {
                Text("\(partnerHealth.restingHeartRate)")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text("BPM - Resting")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
            }
            
            // Status badge
            Text(hrStatusLabel)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(hrStatusColor)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(hrStatusColor.opacity(0.15))
                )
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var hrStatusLabel: String {
        switch partnerHealth.restingHeartRate {
        case 0...59: return "Athletic Range"
        case 60...70: return "Excellent"
        case 71...80: return "Good"
        case 81...90: return "Average"
        default: return "Elevated"
        }
    }
    
    private var hrStatusColor: Color {
        switch partnerHealth.restingHeartRate {
        case 0...70: return Color.fitnessGreen
        case 71...85: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    private var todaysHRChartCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Today's Heart Rate")
                .font(.system(size: 16, weight: .bold))
            
            // Area chart
            GeometryReader { geo in
                let data = (0..<24).map { _ in partnerHealth.restingHeartRate + Int.random(in: -10...20) }
                let maxHR = Double(data.max() ?? 100)
                let minHR = Double(data.min() ?? 50)
                let range = max(maxHR - minHR, 20)
                
                ZStack {
                    // Area fill
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: geo.size.height))
                        for (index, hr) in data.enumerated() {
                            let x = geo.size.width * CGFloat(index) / CGFloat(data.count - 1)
                            let y = geo.size.height * (1 - CGFloat(Double(hr) - minHR) / range)
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [Color.fitnessRed.opacity(0.4), Color.fitnessRed.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    
                    // Line
                    Path { path in
                        for (index, hr) in data.enumerated() {
                            let x = geo.size.width * CGFloat(index) / CGFloat(data.count - 1)
                            let y = geo.size.height * (1 - CGFloat(Double(hr) - minHR) / range)
                            if index == 0 {
                                path.move(to: CGPoint(x: x, y: y))
                            } else {
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                    }
                    .stroke(Color.fitnessRed, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
            .frame(height: 120)
            
            HStack {
                Text("12AM")
                Spacer()
                Text("Now")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(.secondary)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var hrZonesCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Heart Rate Zones")
                .font(.system(size: 16, weight: .bold))
            
            VStack(spacing: 8) {
                hrZoneRow(zone: "Resting", range: "50-70", color: Color.fitnessGreen, isActive: partnerHealth.restingHeartRate <= 70)
                hrZoneRow(zone: "Light", range: "70-100", color: Color(hex: "FFD60A"), isActive: false)
                hrZoneRow(zone: "Moderate", range: "100-130", color: Color.fitnessOrange, isActive: false)
                hrZoneRow(zone: "Hard", range: "130-160", color: Color(hex: "FF6B6B"), isActive: false)
                hrZoneRow(zone: "Maximum", range: "160+", color: Color.fitnessRed, isActive: false)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func hrZoneRow(zone: String, range: String, color: Color, isActive: Bool) -> some View {
        HStack {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            Text(zone)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Spacer()
            Text(range + " bpm")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(color)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? color.opacity(0.1) : Color.clear)
        )
    }
    
    private var weeklyHRTrendCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Weekly Resting HR")
                .font(.system(size: 16, weight: .bold))
            
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<7, id: \.self) { day in
                    let hr = partnerHealth.restingHeartRate + Int.random(in: -5...5)
                    VStack(spacing: 4) {
                        Text("\(hr)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(day == 6 ? Color.fitnessRed : .secondary)
                        
                        RoundedRectangle(cornerRadius: 4)
                            .fill(day == 6 ? Color.fitnessRed : Color.fitnessRed.opacity(0.3))
                            .frame(width: 30, height: CGFloat(hr - 40) * 1.5)
                        
                        Text(["S", "M", "T", "W", "T", "F", "S"][day])
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(day == 6 ? Color.fitnessRed : .secondary)
                    }
                }
            }
            .frame(height: 100)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var heartRateTipsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundColor(Color.fitnessRed)
                Text("Heart Health Tips")
                    .font(.system(size: 16, weight: .bold))
            }
            
            VStack(spacing: 8) {
                hrTipRow(icon: "figure.run", text: "Regular cardio lowers resting HR")
                hrTipRow(icon: "bed.double.fill", text: "Quality sleep improves heart recovery")
                hrTipRow(icon: "leaf.fill", text: "Reduce caffeine for steadier heart rate")
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.fitnessRed.opacity(0.1))
        )
    }
    
    private func hrTipRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color.fitnessRed)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            Spacer()
        }
    }
}

// MARK: - Partner HRV Detail Sheet

struct PartnerHRVDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let partnerHealth: HealthScore
    let myHealth: HealthScore
    let partnerName: String
    
    // Dynamic partner color based on gender
    private var partnerAccentColor: Color {
        if partnerHealth.isMale {
            return Color(hex: "3B82F6") // Blue for male
        } else {
            return Color(hex: "EC4899") // Pink for female (default)
        }
    }
    
    /// Computed recovery score - calculates from HRV/RHR if recoveryScore is 0 but we have data
    private var computedRecoveryScore: Double {
        // If we have a valid recovery score, use it
        if partnerHealth.recoveryScore > 0 {
            return partnerHealth.recoveryScore
        }
        
        // Calculate from available data (mirrors HealthKitService calculation)
        var score = 0.0
        
        // HRV Component (45 points) - Higher is better
        if partnerHealth.hrv >= 60 {
            score += 45
        } else if partnerHealth.hrv >= 40 {
            score += 35
        } else if partnerHealth.hrv >= 25 {
            score += 25
        } else if partnerHealth.hrv > 0 {
            score += 15
        }
        
        // Resting Heart Rate Component (35 points) - Lower within range is better
        if partnerHealth.restingHeartRate >= 60 && partnerHealth.restingHeartRate <= 70 {
            score += 35 // Optimal range
        } else if partnerHealth.restingHeartRate < 60 && partnerHealth.restingHeartRate > 0 {
            score += 30 // Athletic heart rate
        } else if partnerHealth.restingHeartRate <= 80 && partnerHealth.restingHeartRate > 0 {
            score += 20 // Good range
        } else if partnerHealth.restingHeartRate > 0 {
            score += 10 // Elevated
        }
        
        // Energy Level Component (20 points)
        if partnerHealth.energyLevel >= 7 {
            score += 20
        } else if partnerHealth.energyLevel >= 5 {
            score += 15
        } else if partnerHealth.energyLevel > 0 {
            score += 10
        } else {
            // If no energy level, estimate from sleep quality
            if partnerHealth.sleepQuality >= 8 {
                score += 18
            } else if partnerHealth.sleepQuality >= 6 {
                score += 14
            } else if partnerHealth.sleepQuality > 0 {
                score += 10
            } else {
                score += 12 // Default mid-range
            }
        }
        
        return min(score, 100)
    }
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // HRV hero
                    hrvHero
                    
                    // What is HRV
                    whatIsHRVCard
                    
                    // Weekly HRV trend
                    weeklyHRVCard
                    
                    // Recovery status
                    recoveryStatusCard
                    
                    // Tips
                    hrvTipsCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .background(colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
            .navigationTitle("HRV & Recovery")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color.fitnessPurple)
                }
            }
        }
    }
    
    private var hrvHero: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 16)
                    .frame(width: 140, height: 140)
                
                Circle()
                    .trim(from: 0, to: min(partnerHealth.hrv / 100.0, 1.0))
                    .stroke(
                        LinearGradient(
                            colors: [Color.fitnessPurple, Color(hex: "7C3AED")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .frame(width: 140, height: 140)
                    .rotationEffect(.degrees(-90))
                
                VStack(spacing: 4) {
                    Text("\(Int(partnerHealth.hrv))")
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("ms")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            
            // Status badge
            Text(hrvStatusLabel)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(hrvStatusColor)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(hrvStatusColor.opacity(0.15))
                )
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var hrvStatusLabel: String {
        switch partnerHealth.hrv {
        case 70...: return "Excellent Recovery"
        case 50..<70: return "Good Recovery"
        case 35..<50: return "Moderate"
        default: return "Needs Rest"
        }
    }
    
    private var hrvStatusColor: Color {
        switch partnerHealth.hrv {
        case 60...: return Color.fitnessGreen
        case 40..<60: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    private var whatIsHRVCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What is HRV?")
                .font(.system(size: 16, weight: .bold))
            
            Text("Heart Rate Variability measures the time variation between heartbeats. Higher HRV generally indicates better cardiovascular fitness and stress resilience.")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
                .lineSpacing(4)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var weeklyHRVCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Weekly HRV")
                .font(.system(size: 16, weight: .bold))
            
            // Line chart
            GeometryReader { geo in
                let data = (0..<7).map { _ in Int(partnerHealth.hrv) + Int.random(in: -15...15) }
                let maxHRV = Double(data.max() ?? 80)
                let minHRV = Double(data.min() ?? 30)
                let range = max(maxHRV - minHRV, 20)
                
                ZStack {
                    // Area
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: geo.size.height))
                        for (index, hrv) in data.enumerated() {
                            let x = geo.size.width * CGFloat(index) / CGFloat(data.count - 1)
                            let y = geo.size.height * (1 - CGFloat(Double(hrv) - minHRV) / range)
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [Color.fitnessPurple.opacity(0.3), Color.fitnessPurple.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    
                    // Line
                    Path { path in
                        for (index, hrv) in data.enumerated() {
                            let x = geo.size.width * CGFloat(index) / CGFloat(data.count - 1)
                            let y = geo.size.height * (1 - CGFloat(Double(hrv) - minHRV) / range)
                            if index == 0 {
                                path.move(to: CGPoint(x: x, y: y))
                            } else {
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                    }
                    .stroke(Color.fitnessPurple, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    
                    // Points
                    ForEach(0..<data.count, id: \.self) { index in
                        let x = geo.size.width * CGFloat(index) / CGFloat(data.count - 1)
                        let y = geo.size.height * (1 - CGFloat(Double(data[index]) - minHRV) / range)
                        
                        Circle()
                            .fill(index == data.count - 1 ? Color.fitnessPurple : Color.white)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .stroke(Color.fitnessPurple, lineWidth: 2)
                            )
                            .position(x: x, y: y)
                    }
                }
            }
            .frame(height: 100)
            
            HStack {
                ForEach(["S", "M", "T", "W", "T", "F", "S"], id: \.self) { day in
                    Text(day)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var recoveryStatusCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Recovery Status")
                .font(.system(size: 16, weight: .bold))
            
            HStack(spacing: 16) {
                // Recovery gauge
                ZStack {
                    Circle()
                        .stroke(Color.secondary.opacity(0.15), lineWidth: 10)
                        .frame(width: 80, height: 80)
                    
                    Circle()
                        .trim(from: 0, to: computedRecoveryScore / 100)
                        .stroke(recoveryColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 80, height: 80)
                        .rotationEffect(.degrees(-90))
                    
                    Text("\(Int(computedRecoveryScore))%")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text(recoveryLabel)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text(recoveryDescription)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
                
                Spacer()
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var recoveryColor: Color {
        switch computedRecoveryScore {
        case 70...100: return Color.fitnessGreen
        case 50..<70: return Color.fitnessOrange
        default: return Color.fitnessRed
        }
    }
    
    private var recoveryLabel: String {
        switch computedRecoveryScore {
        case 80...100: return "Fully Recovered"
        case 60..<80: return "Mostly Recovered"
        case 40..<60: return "Partially Recovered"
        default: return "Low Recovery"
        }
    }
    
    private var recoveryDescription: String {
        switch computedRecoveryScore {
        case 80...100: return "Ready for intense activity"
        case 60..<80: return "Good for moderate exercise"
        case 40..<60: return "Light activity recommended"
        default: return "Rest day recommended"
        }
    }
    
    private var hrvTipsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "waveform.path.ecg")
                    .foregroundColor(Color.fitnessPurple)
                Text("Improve HRV")
                    .font(.system(size: 16, weight: .bold))
            }
            
            VStack(spacing: 8) {
                hrvTipRow(icon: "figure.mind.and.body", text: "Practice deep breathing exercises")
                hrvTipRow(icon: "bed.double.fill", text: "Prioritize consistent, quality sleep")
                hrvTipRow(icon: "figure.run", text: "Regular aerobic exercise")
                hrvTipRow(icon: "drop.fill", text: "Stay well hydrated")
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.fitnessPurple.opacity(0.1))
        )
    }
    
    private func hrvTipRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color.fitnessPurple)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            Spacer()
        }
    }
}

// MARK: - Preview

#Preview {
    PartnerHealthTabView()
        .environmentObject(HealthKitService(context: PersistenceController.preview.container.viewContext))
        .environmentObject(FitnessCoupleService.shared)
        .environmentObject(CoupleHealthKitService.shared)
        .environmentObject(AppState())
}
