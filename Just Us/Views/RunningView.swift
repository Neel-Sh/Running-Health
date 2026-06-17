import SwiftUI
import UIKit
import CoreData
import Charts
import Combine

// MARK: - Professional Running Dashboard
struct RunningView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var advancedService = AdvancedRunningService.shared
    @StateObject private var runningService = RunningService.shared
    @StateObject private var featuresService = RunningFeaturesService.shared
    @ObservedObject private var userProfile = UserProfileManager.shared
    @EnvironmentObject var healthKitService: HealthKitService
    @EnvironmentObject var fitnessCoupleService: FitnessCoupleService
    @EnvironmentObject var appState: AppState
    
    @State private var selectedTab: RunningTab = .overview
    @State private var showingCheerSheet = false
    @State private var showingSettings = false
    @State private var showingRunDetail: AdvancedRunData?
    @State private var showingAllRuns = false
    @State private var showingGoalEditor = false
    @State private var showingAddShoe = false
    @State private var showingMatchedRuns: MatchedRunComparison?
    @State private var shoePendingDeletion: RunningShoe?
    
    @State private var overviewRange: OverviewRange = .week
    @State private var overviewPeriodAnalytics: PeriodRunningAnalytics?
    
    // Forces SwiftUI to rebuild the tab content when fresh data arrives (avoids “switch tabs to refresh” glitches).
    @State private var refreshToken = UUID()
    @State private var hasConfigured = false
    @State private var isRefreshing = false
    @State private var pendingRefresh = false
    @State private var lastRefreshAt: Date?
    
    // Premium color palette
    private let accentColor = Color(hex: "10B981")
    private let secondaryAccent = Color(hex: "3B82F6")
    private let warningColor = Color(hex: "F59E0B")
    private let dangerColor = Color(hex: "EF4444")
    
    // MARK: - Overview Range + Aggregates
    private enum OverviewRange: String, CaseIterable, Identifiable {
        case week
        case month
        case year
        
        var id: String { rawValue }
        
        var title: String {
            switch self {
            case .week: return "Week"
            case .month: return "Month"
            case .year: return "Year"
            }
        }
        
        var headerTitle: String {
            switch self {
            case .week: return "This Week"
            case .month: return "This Month"
            case .year: return "This Year"
            }
        }
    }
    
    private struct PeriodRunningAnalytics {
        let range: OverviewRange
        let totalRuns: Int
        let totalDistance: Double
        let totalDuration: Double
        let totalCalories: Double
        let totalElevation: Double
        let averagePace: Double
        let averageHeartRate: Int
        let longestRun: Double
        let fastestPace: Double
        let runsWithHeartRate: Int
        let easyRunCount: Int
        let aerobicRunCount: Int
        let hardRunCount: Int
        let zone2Distance: Double
        let hardDistance: Double
        let averageHRPercentOfMax: Double
        let cardioLoadScore: Double
        
        // Optional goal progress (we only have a weekly goal today)
        let goalProgress: Double?
        
        // Chart
        let chartValues: [Double]
        let chartLabels: [String]
        
        var formattedDuration: String {
            let hours = Int(totalDuration) / 3600
            let minutes = Int(totalDuration) % 3600 / 60
            return "\(hours)h \(minutes)m"
        }
        
        var formattedPace: String {
            guard averagePace > 0 else { return "--:--" }
            let minutes = Int(averagePace) / 60
            let seconds = Int(averagePace) % 60
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundGradient
                GeometryReader { geo in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            // Header
                            headerSection
                            
                            // Tab Selector
                            tabSelector
                                .padding(.top, 8)
                            
                            // Content based on selected tab
                            tabContent
                                .id(refreshToken)
                                .padding(.top, 20)
                        }
                        // Lock content width to the visible viewport to prevent accidental horizontal panning
                        .frame(width: geo.size.width)
                        .padding(.bottom, 120)
                    }
                }
                
                // Loading overlay
                if advancedService.isLoading {
                    loadingOverlay
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingSettings) {
                RunningSettingsSheet(service: advancedService)
            }
            .sheet(item: $showingRunDetail) { run in
                AdvancedRunDetailView(run: run, service: advancedService, featuresService: featuresService)
            }
            .sheet(isPresented: $showingAllRuns) {
                AllRunsView(advancedService: advancedService, featuresService: featuresService)
            }
            .sheet(isPresented: $showingCheerSheet) {
                CheerSheetView(fitnessCoupleService: fitnessCoupleService)
            }
            .task {
                guard !hasConfigured else { return }
                hasConfigured = true
                advancedService.configure(with: viewContext, healthKitService: healthKitService)
                runningService.configure(with: viewContext)
                featuresService.configure(with: viewContext)
                
                // Initial load
                await refreshRunningData(force: true)
            }
            // TabView can keep this view alive off-screen; ensure we refresh whenever the user lands on Running.
            .onAppear {
                guard hasConfigured else { return }
                Task { await refreshRunningData(force: false) }
            }
            // Refresh when HealthKit finishes syncing (or when this view is reactivated)
            .task(id: healthKitService.lastSyncDate) {
                guard hasConfigured else { return }
                await refreshRunningData(force: false)
            }
            .onChange(of: scenePhase) { phase in
                guard hasConfigured else { return }
                if phase == .active {
                    Task { await refreshRunningData(force: false) }
                }
            }
        }
    }
    
    private func refreshRunningData(force: Bool) async {
        // Coalesce refresh triggers (onAppear, HealthKit sync, scenePhase) to avoid multiple expensive refreshes.
        if isRefreshing {
            pendingRefresh = true
            return
        }
        
        if !force, let last = lastRefreshAt, Date().timeIntervalSince(last) < 12 {
            // Prevent refresh storms when multiple triggers fire close together.
            return
        }
        
        isRefreshing = true
        lastRefreshAt = Date()
        defer { isRefreshing = false }
        
        await advancedService.refreshAllData()
        await featuresService.refreshAllFeatures()
        await refreshOverviewPeriodAnalytics()
        
        // Avoid rebuilding the entire Overview tab (it contains Maps and heavy subtrees).
        // Rebuild other tabs when refreshed to avoid “switch tabs to refresh” glitches.
        await MainActor.run {
            if selectedTab != .overview {
                refreshToken = UUID()
            }
        }
        
        if pendingRefresh {
            pendingRefresh = false
            await refreshRunningData(force: true)
        }
    }
    
    // MARK: - Background
    private var backgroundGradient: some View {
        ZStack {
            (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                .ignoresSafeArea()
            
            // Subtle gradient overlay
            LinearGradient(
                colors: [
                    accentColor.opacity(colorScheme == .dark ? 0.08 : 0.04),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
        }
    }
    
    // MARK: - Header
    private var headerSection: some View {
        VStack(spacing: 16) {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Running")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                    if let profile = advancedService.fitnessProfile {
                        HStack(spacing: 8) {
                            Image(systemName: "star.fill")
                        .font(.system(size: 12))
                                .foregroundColor(Color(hex: profile.fitnessLevel.color))
                            
                            Text(profile.fitnessLevel.rawValue)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Color(hex: profile.fitnessLevel.color))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color(hex: profile.fitnessLevel.color).opacity(0.15))
                        )
                    }
                }
                
                Spacer()
                
                Button {
                    showingSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        .frame(width: 44, height: 44)
                        .background(
                            Circle()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white)
                        )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            
            // Training Status Card
            if let load = advancedService.trainingLoad {
                trainingStatusCard(load)
                    .padding(.horizontal, 20)
            }
        }
    }
    
    private func trainingStatusCard(_ load: TrainingLoadAnalysis) -> some View {
        HStack(spacing: 16) {
            // Status indicator
            ZStack {
                Circle()
                    .fill(Color(hex: load.status.color).opacity(0.15))
                    .frame(width: 50, height: 50)
                
                Image(systemName: statusIcon(for: load.status))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Color(hex: load.status.color))
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(load.status.rawValue)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(hex: load.status.color))
                
                Text("AC Ratio: \(String(format: "%.2f", load.acuteChronicRatio))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
            }
            
            Spacer()
            
            // Weekly load bar
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(Int(load.acuteLoad)) TSS")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("This Week")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color(hex: load.status.color).opacity(0.3), lineWidth: 1)
                )
        )
    }
    
    private func statusIcon(for status: TrainingStatus) -> String {
        switch status {
        case .undertraining: return "arrow.down.circle"
        case .optimal: return "checkmark.circle"
        case .overreaching: return "exclamationmark.triangle"
        case .overtraining: return "xmark.circle"
        }
    }
    
    // MARK: - Tab Selector
    private var tabSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RunningTab.allCases, id: \.self) { tab in
                    tabButton(tab)
                }
            }
            .padding(.horizontal, 20)
        }
    }
    
    private func tabButton(_ tab: RunningTab) -> some View {
            Button {
            withAnimation(.spring(response: 0.3)) {
                selectedTab = tab
            }
            } label: {
                HStack(spacing: 6) {
                Image(systemName: tab.icon)
                    .font(.system(size: 12, weight: .semibold))
                
                Text(tab.rawValue)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(selectedTab == tab ? .white : (colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B")))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
                .background(
                    Capsule()
                    .fill(selectedTab == tab ? accentColor : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white))
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Tab Content
    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .overview:
            overviewTab
        case .together:
            togetherTab
        case .achievements:
            achievementsTab
        case .insights:
            insightsTab
        case .gear:
            shoesTab
        }
    }
    
    // MARK: - Together Tab (Couple Running)
    
    /// Check if user actually has a connected partner (not just skipped pairing)
    private var hasConnectedPartner: Bool {
        guard let partnerUID = appState.partnerUID, !partnerUID.isEmpty else {
            return false
        }
        return true
    }
    
    private var hasPartnerRunningData: Bool {
        let partner = fitnessCoupleService.partnerFitnessData
        return partner.weeklyDistanceKm > 0 || partner.weeklyRunCount > 0 || partner.lastRunDate != nil
    }
    
    private var togetherTab: some View {
        LazyVStack(spacing: 20) {
            // Check if paired with actual partner and has data
            if !hasConnectedPartner {
                notPairedEmptyState
            } else if !hasPartnerRunningData {
                partnerNoRunningDataState
            } else {
                // Partner Live Status (Enhanced)
                if fitnessCoupleService.partnerFitnessData.isRunning || fitnessCoupleService.partnerLiveRunStatus.isActive {
                    enhancedPartnerLiveRunCard
                }
                
                // Combined Weekly Stats with Chart
                coupleWeeklyStatsCard
                
                // Weekly Distance Comparison Chart
                weeklyComparisonChart
                
                // Side-by-side comparison
                runningComparisonCard
                
                // Synced Runs Section (runs together)
                syncedRunsSection
                
                // Active Couple Challenges
                coupleChallengesSection
                
                // Personal Records Comparison
                personalRecordsComparison
                
                // Partner's Recent Activity (individual runs)
                partnerRecentActivitySection
                
                // Couple Achievements
                coupleAchievementsSection
            }
        }
        .padding(.horizontal, 20)
    }
    
    // MARK: - Together Tab Empty States
    
    private var notPairedEmptyState: some View {
        VStack(spacing: 24) {
            Spacer()
                .frame(height: 60)
            
            ZStack {
                Circle()
                    .fill(secondaryAccent.opacity(0.12))
                    .frame(width: 100, height: 100)
                
                Image(systemName: "person.2.fill")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundColor(secondaryAccent)
            }
            
            VStack(spacing: 12) {
                Text("Connect with Your Partner")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("Pair with your partner to see combined running stats, challenges, and cheer each other on!")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
    
    private var partnerNoRunningDataState: some View {
        VStack(spacing: 24) {
            Spacer()
                .frame(height: 60)
            
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.12))
                    .frame(width: 100, height: 100)
                
                Image(systemName: "figure.run")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundColor(accentColor)
            }
            
            VStack(spacing: 12) {
                Text("Waiting for \(fitnessCoupleService.partnerUsername)")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("Your partner hasn't logged any runs yet. Once they start running with their Apple Watch, their data will appear here.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            
            VStack(alignment: .leading, spacing: 16) {
                Text("What \(fitnessCoupleService.partnerUsername) needs:")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "374151"))
                
                togetherSetupRow(icon: "applewatch", text: "Wear an Apple Watch while running")
                togetherSetupRow(icon: "heart.fill", text: "Connect Apple Health in the app")
                togetherSetupRow(icon: "figure.run", text: "Complete at least one run")
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F3F4F6"))
            )
            
            // Send reminder hint
            HStack(spacing: 6) {
                Image(systemName: "message.fill")
                    .font(.system(size: 12))
                    .foregroundColor(secondaryAccent)
                
                Text("Send them a reminder to get started!")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            .padding(.top, 8)
            
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
    
    private func togetherSetupRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(accentColor)
                .frame(width: 24)
            
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))
            
            Spacer()
        }
    }
    
    // MARK: - Enhanced Partner Live Run Card
    private var enhancedPartnerLiveRunCard: some View {
        let liveStatus = fitnessCoupleService.partnerLiveRunStatus
        
        return VStack(spacing: 16) {
            // Header with pulsing indicator
            HStack(spacing: 12) {
                ZStack {
                    // Pulsing animation circles
                    Circle()
                        .fill(Color.fitnessGreen.opacity(0.15))
                        .frame(width: 56, height: 56)
                    
                    Circle()
                        .fill(Color.fitnessGreen.opacity(0.3))
                        .frame(width: 44, height: 44)
                    
                    Circle()
                        .fill(Color.fitnessGreen)
                        .frame(width: 32, height: 32)
                    
                    Image(systemName: "figure.run")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(fitnessCoupleService.partnerUsername)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.fitnessGreen)
                                .frame(width: 6, height: 6)
                            Text("LIVE")
                                .font(.system(size: 9, weight: .heavy))
                        }
                        .foregroundColor(.fitnessGreen)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(Color.fitnessGreen.opacity(0.15))
                        )
                    }
                    
                    if liveStatus.isActive, let startTime = liveStatus.startTime {
                        Text("Started \(startTime, style: .relative) ago")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    } else {
                        Text("is running right now!")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                }
                
                Spacer()
            }
            
            // Live Stats Grid (if available)
            if liveStatus.isActive && (liveStatus.currentDistance > 0 || liveStatus.currentDuration > 0) {
                HStack(spacing: 0) {
                    liveStatItem(
                        value: String(format: "%.2f", liveStatus.currentDistance),
                        unit: "km",
                        icon: "arrow.left.and.right"
                    )
                    
                    Divider()
                        .frame(height: 40)
                        .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                    
                    liveStatItem(
                        value: liveStatus.formattedDuration,
                        unit: "time",
                        icon: "clock.fill"
                    )
                    
                    Divider()
                        .frame(height: 40)
                        .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                    
                    liveStatItem(
                        value: liveStatus.formattedPace,
                        unit: "/km",
                        icon: "speedometer"
                    )
                    
                    if liveStatus.currentHeartRate > 0 {
                        Divider()
                            .frame(height: 40)
                            .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                        
                        liveStatItem(
                            value: "\(liveStatus.currentHeartRate)",
                            unit: "bpm",
                            icon: "heart.fill"
                        )
                    }
                }
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.6))
                )
            }
            
            // Quick cheer buttons
            HStack(spacing: 8) {
                ForEach(Array(EncouragementMessage.quickMessages.prefix(4)), id: \.1) { emoji, msg in
                    Button {
                        Task {
                            await fitnessCoupleService.sendEncouragement(
                                message: msg,
                                emoji: emoji,
                                context: .duringRun
                            )
                            Haptics.success()
                        }
                    } label: {
                        Text("\(emoji)")
                            .font(.system(size: 22))
                            .frame(width: 48, height: 48)
                            .background(
                                Circle()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.8))
                            )
                    }
                    .buttonStyle(.plain)
                }
                
                Spacer()
                
                Button {
                    showingCheerSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "megaphone.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Cheer")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(
                        Capsule()
                            .fill(Color.fitnessGreen)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.fitnessGreen.opacity(colorScheme == .dark ? 0.15 : 0.1),
                            Color.fitnessGreen.opacity(colorScheme == .dark ? 0.08 : 0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.fitnessGreen.opacity(0.3), lineWidth: 1)
                )
        )
    }
    
    private func liveStatItem(value: String, unit: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color.fitnessGreen)
            
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(unit)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Weekly Comparison Chart
    private var weeklyComparisonChart: some View {
        let stats = fitnessCoupleService.weeklyStats
        let dayLabels = ["M", "T", "W", "T", "F", "S", "S"]
        
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Daily Breakdown")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Circle().fill(accentColor).frame(width: 8, height: 8)
                        Text("You")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    }
                    HStack(spacing: 4) {
                        Circle().fill(Color.partnerColor).frame(width: 8, height: 8)
                        Text(fitnessCoupleService.partnerUsername)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    }
                }
            }
            
            // Bar chart
            HStack(alignment: .bottom, spacing: 8) {
                // Calculate partner's effective daily distances
                let partnerDailyData = stats?.partnerDailyDistances ?? Array(repeating: 0.0, count: 7)
                let partnerDailyTotal = partnerDailyData.reduce(0, +)
                let partnerTotalFromStats = stats?.partnerTotalDistance ?? 0
                
                // Check if we have meaningful daily data (at least 50% of total accounted for)
                // This handles cases where daily data wasn't synced yet
                let partnerHasDailyData = partnerDailyTotal > 0.1 && partnerDailyTotal >= partnerTotalFromStats * 0.5
                
                // Calculate effective partner daily distances
                let effectivePartnerDaily: [Double] = {
                    if partnerHasDailyData {
                        return partnerDailyData
                    } else if partnerTotalFromStats > 0, let runCount = stats?.partnerRunCount, runCount > 0 {
                        // Distribute partner's total distance evenly across the number of runs
                        // Put runs on most recent days
                        var estimated = Array(repeating: 0.0, count: 7)
                        let calendar = Calendar.current
                        let weekday = calendar.component(.weekday, from: Date())
                        // Convert to Monday=0 index
                        let todayIndex = (weekday + 5) % 7
                        
                        // Distribute runs across recent days
                        let distancePerRun = partnerTotalFromStats / Double(runCount)
                        for i in 0..<min(runCount, 7) {
                            let dayIndex = (todayIndex - i + 7) % 7
                            estimated[dayIndex] += distancePerRun
                        }
                        return estimated
                    }
                    return Array(repeating: 0.0, count: 7)
                }()
                
                let myMax = stats?.userDailyDistances.max() ?? 0
                let partnerMax = effectivePartnerDaily.max() ?? 0
                let maxDistance = max(myMax, partnerMax, 0.1)
                
                ForEach(0..<7, id: \.self) { index in
                    let myDistance = stats?.userDailyDistances[index] ?? 0
                    let partnerDistance = effectivePartnerDaily[index]
                    
                    VStack(spacing: 6) {
                        HStack(alignment: .bottom, spacing: 3) {
                            // My bar
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(accentColor)
                                .frame(width: 14, height: max(4, CGFloat(myDistance / maxDistance) * 60))
                            
                            // Partner bar
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.partnerColor)
                                .frame(width: 14, height: max(4, CGFloat(partnerDistance / maxDistance) * 60))
                        }
                        .frame(height: 60, alignment: .bottom)
                        
                        Text(dayLabels[index])
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 80)
            
            // Summary row
            if let stats = stats {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your Total")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        Text(String(format: "%.1f km", stats.userTotalDistance))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(accentColor)
                    }
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(fitnessCoupleService.partnerUsername)'s Total")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        Text(String(format: "%.1f km", stats.partnerTotalDistance))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(Color.partnerColor)
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Combined")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        Text(String(format: "%.1f km", stats.combinedDistance))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    // MARK: - Synced Runs Section
    private var syncedRunsSection: some View {
        let syncedRuns = fitnessCoupleService.myRecentRuns.filter { $0.wasSynced }
        
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "heart.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(Color.partnerColor)
                    
                    Text("Runs Together")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                Text("\(syncedRuns.count) synced")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color.partnerColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.partnerColor.opacity(0.12))
                    )
            }
            
            if syncedRuns.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "figure.run.circle")
                        .font(.system(size: 36, weight: .light))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
                    
                    Text("No synced runs yet")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    Text("Run at the same time as your partner!")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                VStack(spacing: 10) {
                    ForEach(syncedRuns.prefix(3)) { run in
                        syncedRunCard(run)
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }
    
    private func syncedRunCard(_ run: CoupleRunSummary) -> some View {
        HStack(spacing: 14) {
            // Date badge
            VStack(spacing: 2) {
                Text(run.date.formatted(.dateTime.day()))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(Color.partnerColor)
                Text(run.date.formatted(.dateTime.month(.abbreviated)))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            .frame(width: 44)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.partnerColor.opacity(0.1))
            )
            
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Combined:")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    Text(String(format: "%.2f km", run.totalDistance))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Circle().fill(accentColor).frame(width: 6, height: 6)
                        Text(String(format: "%.1f km", run.userDistance))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                    }
                    
                    HStack(spacing: 4) {
                        Circle().fill(Color.partnerColor).frame(width: 6, height: 6)
                        Text(String(format: "%.1f km", run.partnerDistance))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                    }
                }
            }
            
            Spacer()
            
            // Heart icon for synced
            Image(systemName: "heart.fill")
                .font(.system(size: 16))
                .foregroundColor(Color.partnerColor)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    // MARK: - Personal Records Comparison
    private var personalRecordsComparison: some View {
        let myPRs = fitnessCoupleService.myPersonalRecords
        
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 16))
                        .foregroundColor(warningColor)
                    
                    Text("Personal Records")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
            }
            
            if myPRs.isEmpty {
                VStack(spacing: 10) {
                    Text("Complete more runs to unlock PRs!")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                VStack(spacing: 10) {
                    ForEach(myPRs.prefix(4)) { pr in
                        prComparisonRow(pr)
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }
    
    private func prComparisonRow(_ pr: RunningPersonalRecord) -> some View {
        HStack {
            // Distance badge
            Text(pr.distanceName)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [warningColor, warningColor.opacity(0.7)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                Text(pr.formattedTime)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text(pr.formattedPace + " /km")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            if pr.isEstimated {
                Image(systemName: "sparkles")
                    .font(.system(size: 12))
                    .foregroundColor(warningColor)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    // MARK: - Couple Achievements Section
    private var coupleAchievementsSection: some View {
        let coupleAchievements = fitnessCoupleService.achievements.filter { $0.category == .couple && $0.isUnlocked }
        
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "medal.fill")
                        .font(.system(size: 16))
                        .foregroundColor(Color(hex: "8B5CF6"))
                    
                    Text("Couple Achievements")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                if coupleAchievements.count > 0 {
                    Text("\(coupleAchievements.count) unlocked")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(hex: "8B5CF6"))
                }
            }
            
            if coupleAchievements.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "star.circle")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
                    
                    Text("Complete challenges together to earn couple achievements!")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(coupleAchievements) { achievement in
                            achievementBadge(achievement)
                        }
                    }
                }
            }
            
            // Upcoming achievements preview
            let upcomingAchievements = fitnessCoupleService.achievements.filter { $0.category == .couple && !$0.isUnlocked }.prefix(2)
            if !upcomingAchievements.isEmpty {
                Divider()
                    .padding(.vertical, 4)
                
                Text("Coming Up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                
                VStack(spacing: 8) {
                    ForEach(upcomingAchievements) { achievement in
                        upcomingAchievementRow(achievement)
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }
    
    private func achievementBadge(_ achievement: FitnessAchievement) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [achievement.color, achievement.color.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 56, height: 56)
                
                Image(systemName: achievement.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
            }
            
            Text(achievement.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .lineLimit(1)
                .frame(width: 70)
        }
    }
    
    private func upcomingAchievementRow(_ achievement: FitnessAchievement) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "E5E7EB"))
                    .frame(width: 36, height: 36)
                
                Image(systemName: achievement.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(achievement.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                
                Text(achievement.description)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                    .lineLimit(1)
            }
            
            Spacer()
            
            // Progress indicator
            if achievement.currentProgress > 0 {
                Text("\(Int(achievement.progress * 100))%")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(achievement.color)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    // MARK: - Couple Weekly Stats Card
    private var coupleWeeklyStatsCard: some View {
        let myKm = fitnessCoupleService.myFitnessData.weeklyDistanceKm
        let partnerKm = fitnessCoupleService.partnerFitnessData.weeklyDistanceKm
        let combinedKm = myKm + partnerKm
        let myRuns = fitnessCoupleService.myFitnessData.weeklyRunCount
        let partnerRuns = fitnessCoupleService.partnerFitnessData.weeklyRunCount
        let stats = fitnessCoupleService.weeklyStats
        
        return VStack(spacing: 16) {
            // Header with combined distance
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 12))
                            .foregroundColor(Color.partnerColor)
                        Text("Together This Week")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    }
                    
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text(String(format: "%.1f", combinedKm))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        Text("km")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                }
                
                Spacer()
                
                // Stats badges
                VStack(alignment: .trailing, spacing: 8) {
                    // Combined runs
                    HStack(spacing: 6) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 11))
                        Text("\(myRuns + partnerRuns) runs")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(accentColor.opacity(0.12))
                    )
                    
                    // Combined time (if available)
                    if let stats = stats, stats.combinedDuration > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.fill")
                                .font(.system(size: 11))
                            Text(formatDuration(stats.combinedDuration))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(secondaryAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(secondaryAccent.opacity(0.12))
                        )
                    }
                }
            }
            
            // Split progress bar with labels
            VStack(spacing: 8) {
                GeometryReader { geo in
                    let total = max(combinedKm, 1)
                    let myWidth = (myKm / total) * geo.size.width
                    let partnerWidth = (partnerKm / total) * geo.size.width
                    
                    HStack(spacing: 2) {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [accentColor, accentColor.opacity(0.7)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(myWidth, 4))
                        
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.partnerColor.opacity(0.7), Color.partnerColor],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(partnerWidth, 4))
                    }
                    .frame(height: 10)
                    .clipShape(Capsule())
                }
                .frame(height: 10)
            }
            
            // Legend
            HStack(spacing: 20) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 8, height: 8)
                    Text("You: \(String(format: "%.1f", myKm)) km")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                }
                
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.partnerColor)
                        .frame(width: 8, height: 8)
                    Text("\(fitnessCoupleService.partnerUsername): \(String(format: "%.1f", partnerKm)) km")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                }
                
                Spacer()
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    // MARK: - Running Comparison Card
    private var runningComparisonCard: some View {
        let myData = fitnessCoupleService.myFitnessData
        let partnerData = fitnessCoupleService.partnerFitnessData
        
        return VStack(spacing: 16) {
            HStack {
                Text("Head to Head")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("This Week")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            
            VStack(spacing: 12) {
                comparisonRow(
                    label: "Distance",
                    myValue: String(format: "%.1f km", myData.weeklyDistanceKm),
                    partnerValue: String(format: "%.1f km", partnerData.weeklyDistanceKm),
                    myWins: myData.weeklyDistanceKm > partnerData.weeklyDistanceKm
                )
                
                comparisonRow(
                    label: "Runs",
                    myValue: "\(myData.weeklyRunCount)",
                    partnerValue: "\(partnerData.weeklyRunCount)",
                    myWins: myData.weeklyRunCount > partnerData.weeklyRunCount
                )
                
                comparisonRow(
                    label: "Best Pace",
                    myValue: myData.formattedPace + " /km",
                    partnerValue: partnerData.formattedPace + " /km",
                    myWins: myData.bestPaceSecondsPerKm > 0 && (partnerData.bestPaceSecondsPerKm == 0 || myData.bestPaceSecondsPerKm < partnerData.bestPaceSecondsPerKm)
                )
                
                comparisonRow(
                    label: "Streak",
                    myValue: "\(featuresService.runningStreak.currentStreak) days",
                    partnerValue: "\(partnerData.currentStreak) days",
                    myWins: featuresService.runningStreak.currentStreak > partnerData.currentStreak
                )
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func comparisonRow(label: String, myValue: String, partnerValue: String, myWins: Bool) -> some View {
        HStack {
            // My value
            HStack(spacing: 6) {
                if myWins {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 10))
                        .foregroundColor(warningColor)
                }
                Text(myValue)
                    .font(.system(size: 14, weight: myWins ? .bold : .medium))
                    .foregroundColor(myWins ? accentColor : (colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563")))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // Label
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                .frame(width: 70)
            
            // Partner value
            HStack(spacing: 6) {
                Text(partnerValue)
                    .font(.system(size: 14, weight: !myWins ? .bold : .medium))
                    .foregroundColor(!myWins ? Color.partnerColor : (colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563")))
                if !myWins && myValue != partnerValue {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 10))
                        .foregroundColor(warningColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    // MARK: - Couple Challenges Section
    private var coupleChallengesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Couple Challenges")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if fitnessCoupleService.activeChallenges.count > 2 {
                    Text("See All")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accentColor)
                }
            }
            
            if fitnessCoupleService.activeChallenges.isEmpty {
                emptyCoupleChallengesState
            } else {
                VStack(spacing: 12) {
                    ForEach(fitnessCoupleService.activeChallenges.prefix(3)) { challenge in
                        coupleChallengeCard(challenge)
                    }
                }
            }
        }
    }
    
    private func coupleChallengeCard(_ challenge: CoupleChallenge) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // Icon
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(challenge.color.opacity(0.15))
                        .frame(width: 44, height: 44)
                    
                    Image(systemName: challenge.icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(challenge.color)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(challenge.name)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text(challenge.description)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        .lineLimit(1)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Int(challenge.progressPercentage * 100))%")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(challenge.color)
                    
                    Text("\(challenge.daysRemaining)d left")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
            }
            
            // Progress bar with split
            GeometryReader { geo in
                let total = challenge.targetValue
                let myWidth = (challenge.userProgress / total) * geo.size.width
                let partnerWidth = (challenge.partnerProgress / total) * geo.size.width
                
                ZStack(alignment: .leading) {
                    // Background
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "E5E7EB"))
                    
                    // Combined progress
                    HStack(spacing: 1) {
                        Rectangle()
                            .fill(accentColor)
                            .frame(width: min(myWidth, geo.size.width))
                        
                        Rectangle()
                            .fill(Color.partnerColor)
                            .frame(width: min(partnerWidth, geo.size.width - myWidth))
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 6)
            
            // Who contributed what
            HStack(spacing: 16) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 6, height: 6)
                    Text("You: \(formatChallengeProgress(challenge.userProgress, type: challenge.type))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.partnerColor)
                        .frame(width: 6, height: 6)
                    Text("\(fitnessCoupleService.partnerUsername): \(formatChallengeProgress(challenge.partnerProgress, type: challenge.type))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                Spacer()
            }
        }
        .padding(14)
        .background(cardBackground)
    }
    
    private func formatChallengeProgress(_ value: Double, type: CoupleChallenge.ChallengeType) -> String {
        switch type {
        case .combinedDistance:
            return String(format: "%.1f km", value)
        case .combinedSteps:
            return "\(Int(value).formatted()) steps"
        case .combinedWorkouts:
            return "\(Int(value)) workouts"
        default:
            return String(format: "%.0f", value)
        }
    }
    
    private var emptyCoupleChallengesState: some View {
        VStack(spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 32, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
            
            Text("No active challenges")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            Text("Start a challenge together!")
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(cardBackground)
    }
    
    // MARK: - Partner Recent Runs Section
    // MARK: - Partner Recent Activity Section
    private var partnerRecentActivitySection: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color.partnerColor.opacity(0.15))
                            .frame(width: 32, height: 32)
                        Image(systemName: "figure.run")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color.partnerColor)
                    }
                    
                    Text("\(fitnessCoupleService.partnerUsername)'s Recent Activity")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                // Weekly summary badge
                HStack(spacing: 4) {
                    Text("\(fitnessCoupleService.partnerFitnessData.weeklyRunCount)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(accentColor)
                    Text("this week")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
            }
            
            // Partner's recent runs list
            if fitnessCoupleService.partnerRecentRuns.isEmpty {
                // Empty state
                VStack(spacing: 12) {
                    Image(systemName: "figure.run.circle")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
                    
                    Text("No recent runs")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    if let lastRun = fitnessCoupleService.partnerFitnessData.lastRunDate {
                        Text("Last run: \(formatRelativeDate(lastRun))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                // Show partner's runs
                VStack(spacing: 0) {
                    ForEach(Array(fitnessCoupleService.partnerRecentRuns.prefix(5).enumerated()), id: \.element.id) { index, run in
                        partnerRunRow(run, showDivider: index < min(fitnessCoupleService.partnerRecentRuns.count - 1, 4))
                    }
                }
            }
            
            // Weekly stats summary
            HStack(spacing: 12) {
                partnerStatPill(
                    icon: "arrow.left.and.right",
                    value: String(format: "%.1f km", fitnessCoupleService.partnerFitnessData.weeklyDistanceKm),
                    color: Color.partnerColor
                )
                
                partnerStatPill(
                    icon: "speedometer",
                    value: fitnessCoupleService.partnerFitnessData.formattedPace + "/km",
                    color: secondaryAccent
                )
                
                if fitnessCoupleService.partnerFitnessData.currentStreak > 0 {
                    partnerStatPill(
                        icon: "flame.fill",
                        value: "\(fitnessCoupleService.partnerFitnessData.currentStreak) day streak",
                        color: warningColor
                    )
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func partnerRunRow(_ run: PartnerRunData, showDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                // Date/time
                VStack(alignment: .leading, spacing: 2) {
                    Text(run.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text(run.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                .frame(width: 70, alignment: .leading)
                
                // Distance
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%.2f km", run.distanceKm))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(Color.partnerColor)
                    
                    Text("distance")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                
                Spacer()
                
                // Pace
                VStack(alignment: .trailing, spacing: 2) {
                    Text(run.formattedPace)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("/km")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                
                // Duration
                VStack(alignment: .trailing, spacing: 2) {
                    Text(run.formattedDuration)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    
                    if run.avgHeartRate > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 8))
                                .foregroundColor(.red.opacity(0.7))
                            Text("\(run.avgHeartRate)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        }
                    }
                }
            }
            .padding(.vertical, 12)
            
            if showDivider {
                Rectangle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color(hex: "E5E7EB"))
                    .frame(height: 1)
            }
        }
    }
    
    private func partnerStatPill(icon: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(color)
            
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(color.opacity(colorScheme == .dark ? 0.15 : 0.1))
        )
    }
    
    // MARK: - Overview Tab
    private var overviewTab: some View {
        LazyVStack(spacing: 20) {
            // Period Progress (Week/Month/Year)
            periodProgressSection
            
            // Quick Stats Grid
            quickStatsGrid
                .drawingGroup()

            // Your Zones (personalized)
            yourZonesCard

            // How current running lines up with heart-health training targets
            cardioTrainingBalanceCard

            // What to do before the next run
            runReadinessCard

            // Heart-rate drift and aerobic efficiency from steady runs
            aerobicEfficiencyCard
            
            // Weekly Activity Heatmap
            WeeklyHeatmapCalendar(runDates: advancedService.recentRuns.map { $0.date })
                .drawingGroup()
            
            // When You Run (if we have enough data)
            if advancedService.recentRuns.count >= 5 {
                WhenYouRunCard(runs: advancedService.recentRuns.map { run in
                    (hour: Calendar.current.component(.hour, from: run.date),
                     pace: run.pace,
                     distance: run.distance)
                })
            }
            
            // Route Heatmap Preview (conditionally rendered, heavy view)
            if let heatmap = featuresService.routeHeatmap, !heatmap.coordinates.isEmpty {
                routeHeatmapPreview(heatmap)
            }
            
            // Recent Runs
            recentRunsSection
        }
        .padding(.horizontal, 20)
        .animation(.easeInOut(duration: 0.2), value: advancedService.weeklyAnalytics != nil)
        .task(id: overviewRange) {
            await refreshOverviewPeriodAnalytics()
        }
    }

    // MARK: - Overview Zones Card
    private var yourZonesCard: some View {
        let zones = userProfile.getHeartRateZones()
        let resting = userProfile.restingHeartRate ?? 60
        let zone2Range = "\(zones.zone1Max + 1)–\(zones.zone2Max) bpm"
        let hasDerived = userProfile.derivedAerobicThresholdHR != nil
        let confidenceLabel = zoneConfidenceLabel(confidence: userProfile.derivedAerobicThresholdConfidence, hasDerived: hasDerived)
        let confidenceColor = zoneConfidenceColor(confidence: userProfile.derivedAerobicThresholdConfidence, hasDerived: hasDerived)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accentColor)
                Text("Your Zones")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                Text(confidenceLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(confidenceColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(confidenceColor.opacity(colorScheme == .dark ? 0.2 : 0.12))
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Zone 2 target")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                Text(zone2Range)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }

            Text("Resting HR \(resting) • Max HR \(zones.maxHR)")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))

            Text(zoneFactorsText(hasDerived: hasDerived))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 2) {
                overviewZoneSegment(label: "1", color: "6EE7B7", bpm: "\(resting)-\(zones.zone1Max)")
                overviewZoneSegment(label: "2", color: "34D399", bpm: "\(zones.zone1Max + 1)-\(zones.zone2Max)")
                overviewZoneSegment(label: "3", color: "FBBF24", bpm: "\(zones.zone2Max + 1)-\(zones.zone3Max)")
                overviewZoneSegment(label: "4", color: "F97316", bpm: "\(zones.zone3Max + 1)-\(zones.zone4Max)")
                overviewZoneSegment(label: "5", color: "EF4444", bpm: "\(zones.zone4Max + 1)+")
            }
            .padding(.top, 6)
        }
        .padding(18)
        .background(cardBackground)
    }

    private func zoneConfidenceLabel(confidence: Double, hasDerived: Bool) -> String {
        guard hasDerived else { return "Baseline" }
        switch confidence {
        case 0.7...: return "High"
        case 0.4..<0.7: return "Medium"
        case 0.1..<0.4: return "Low"
        default: return "Building"
        }
    }

    private func zoneConfidenceColor(confidence: Double, hasDerived: Bool) -> Color {
        guard hasDerived else { return Color(hex: "9CA3AF") }
        switch confidence {
        case 0.7...: return Color(hex: "10B981")
        case 0.4..<0.7: return Color(hex: "F59E0B")
        default: return Color(hex: "9CA3AF")
        }
    }

    private func zoneFactorsText(hasDerived: Bool) -> String {
        if hasDerived {
            return "Factors: resting HR, max HR, and steady runs (pace stability + low HR drift). Updates as you log more steady runs."
        }
        return "Factors: resting HR and age-based max HR. Add 2–3 steady runs (20+ min, stable pace) to personalize."
    }

    private func overviewZoneSegment(label: String, color: String, bpm: String) -> some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(hex: color))
                .frame(height: 10)
            Text("Z\(label)")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(Color(hex: color))
            Text(bpm)
                .font(.system(size: 8, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .frame(maxWidth: .infinity)
    }

    private var cardioTrainingBalanceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(dangerColor)

                Text("Cardio Balance")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                if let analytics = overviewPeriodAnalytics, analytics.runsWithHeartRate > 0 {
                    Text("\(analytics.runsWithHeartRate) HR runs")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(dangerColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(dangerColor.opacity(colorScheme == .dark ? 0.2 : 0.12)))
                }
            }

            if let analytics = overviewPeriodAnalytics, analytics.runsWithHeartRate > 0 {
                let easyShare = Double(analytics.easyRunCount) / Double(analytics.runsWithHeartRate)
                let aerobicShare = Double(analytics.aerobicRunCount) / Double(analytics.runsWithHeartRate)
                let hardShare = Double(analytics.hardRunCount) / Double(analytics.runsWithHeartRate)

                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { geometry in
                        HStack(spacing: 0) {
                            cardioBalanceSegment(width: geometry.size.width * easyShare, color: Color(hex: "34D399"), label: "Easy", ratio: easyShare)
                            cardioBalanceSegment(width: geometry.size.width * aerobicShare, color: Color(hex: "FBBF24"), label: "Aerobic", ratio: aerobicShare)
                            cardioBalanceSegment(width: geometry.size.width * hardShare, color: Color(hex: "EF4444"), label: "Hard", ratio: hardShare)
                        }
                    }
                    .frame(height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    HStack {
                        balanceLegend(color: Color(hex: "34D399"), label: "Z1-Z2", value: "\(Int((easyShare * 100).rounded()))%")
                        Spacer()
                        balanceLegend(color: Color(hex: "FBBF24"), label: "Z3", value: "\(Int((aerobicShare * 100).rounded()))%")
                        Spacer()
                        balanceLegend(color: Color(hex: "EF4444"), label: "Z4-Z5", value: "\(Int((hardShare * 100).rounded()))%")
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    cardioMetricTile(
                        icon: "heart.fill",
                        title: "Avg HR Load",
                        value: "\(Int(analytics.averageHRPercentOfMax.rounded()))%",
                        detail: "of max HR",
                        color: dangerColor
                    )
                    cardioMetricTile(
                        icon: "figure.run.circle.fill",
                        title: "Zone 2 Work",
                        value: String(format: "%.1f km", analytics.zone2Distance),
                        detail: "easy base",
                        color: accentColor
                    )
                    cardioMetricTile(
                        icon: "bolt.heart.fill",
                        title: "Hard Work",
                        value: String(format: "%.1f km", analytics.hardDistance),
                        detail: "threshold+",
                        color: Color(hex: "F97316")
                    )
                    cardioMetricTile(
                        icon: "waveform.path.ecg",
                        title: "Load Score",
                        value: String(format: "%.0f", analytics.cardioLoadScore),
                        detail: overviewRange.title.lowercased(),
                        color: secondaryAccent
                    )
                }

                Text(cardioBalanceAdvice(for: analytics))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Run with heart-rate tracking to see easy, aerobic, and hard distribution.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.65) : Color(hex: "4B5563"))

                    Text("A strong base usually comes from mostly conversational work with small, intentional doses of hard running.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    private func cardioBalanceSegment(width: CGFloat, color: Color, label: String, ratio: Double) -> some View {
        Rectangle()
            .fill(color)
            .overlay {
                if ratio > 0.18 {
                    Text(label)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
            }
            .frame(width: max(0, width))
    }

    private func balanceLegend(color: Color, label: String, value: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Text(value)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }

    private func cardioMetricTile(icon: String, title: String, value: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.55) : Color(hex: "6B6B6B"))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(detail)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.035) : Color(hex: "F9FAFB"))
        )
    }

    private func cardioBalanceAdvice(for analytics: PeriodRunningAnalytics) -> String {
        guard analytics.runsWithHeartRate > 0 else {
            return "Add heart-rate data to personalize your cardio balance."
        }

        let easyShare = Double(analytics.easyRunCount) / Double(analytics.runsWithHeartRate)
        let hardShare = Double(analytics.hardRunCount) / Double(analytics.runsWithHeartRate)

        if analytics.runsWithHeartRate < 3 {
            return "Good start. Log a few more HR-tracked runs before changing the plan."
        }
        if hardShare >= 0.35 {
            return "Hard running is taking a large share. Add an easy Zone 2 run to support recovery and aerobic base."
        }
        if easyShare >= 0.75 {
            return "Nice aerobic base pattern. Keep most runs conversational and place hard work deliberately."
        }
        if analytics.averageHRPercentOfMax >= 82 {
            return "Average run HR is high for base building. Slow one run down until breathing feels controlled."
        }
        return "Balanced week. Keep easy days easy so quality sessions stay useful."
    }

    private var runReadinessCard: some View {
        let summary = currentRunReadinessSummary()

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: summary.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(summary.color)

                Text("Run Readiness")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                Text(summary.status)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(summary.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(summary.color.opacity(colorScheme == .dark ? 0.2 : 0.12)))
            }

            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(summary.color.opacity(0.14), lineWidth: 10)
                        .frame(width: 82, height: 82)
                    Circle()
                        .trim(from: 0, to: CGFloat(summary.score / 100))
                        .stroke(summary.color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 82, height: 82)
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 0) {
                        Text("\(Int(summary.score.rounded()))")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text("ready")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(summary.recommendation)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                    Text(summary.detail)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.65) : Color(hex: "4B5563"))
                        .fixedSize(horizontal: false, vertical: true)

                    if let workout = featuresService.recoveryAdvice?.suggestedWorkout {
                        HStack(spacing: 6) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 10, weight: .semibold))
                            Text("\(workout.type) - \(workout.duration) min")
                                .font(.system(size: 11, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundColor(accentColor)
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 8) {
                ForEach(summary.factors.prefix(3), id: \.title) { factor in
                    readinessFactorRow(factor)
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    private struct ReadinessFactor {
        let title: String
        let value: String
        let icon: String
        let color: Color
    }

    private struct RunReadinessSummary {
        let score: Double
        let status: String
        let recommendation: String
        let detail: String
        let icon: String
        let color: Color
        let factors: [ReadinessFactor]
    }

    private func currentRunReadinessSummary() -> RunReadinessSummary {
        let score = max(0, min(100, featuresService.readinessScore))
        let color: Color
        let status: String
        let icon: String
        let recommendation: String

        switch score {
        case 82...:
            color = accentColor
            status = "Green"
            icon = "checkmark.circle.fill"
            recommendation = "Quality work is available"
        case 65..<82:
            color = secondaryAccent
            status = "Steady"
            icon = "figure.run.circle.fill"
            recommendation = "Run steady or easy"
        case 45..<65:
            color = warningColor
            status = "Yellow"
            icon = "exclamationmark.triangle.fill"
            recommendation = "Keep this one easy"
        default:
            color = dangerColor
            status = "Red"
            icon = "bed.double.fill"
            recommendation = "Recovery beats intensity"
        }

        let detail: String
        if let advice = featuresService.recoveryAdvice {
            detail = advice.recommendation
        } else {
            detail = "Sync recent sleep, heart rate, and runs to personalize today's readiness."
        }

        let lastRun = advancedService.recentRuns.first
        let hoursSinceLastRun = lastRun.map { Date().timeIntervalSince($0.date) / 3600 }
        let lastRunValue: String
        if let hours = hoursSinceLastRun {
            lastRunValue = hours < 24 ? "\(Int(hours.rounded()))h ago" : "\(Int((hours / 24).rounded()))d ago"
        } else {
            lastRunValue = "No runs"
        }

        let weeklyLoad = advancedService.trainingLoad?.acuteLoad ?? overviewPeriodAnalytics?.cardioLoadScore ?? 0
        let hrDataLabel = overviewPeriodAnalytics.map { "\($0.runsWithHeartRate)/\($0.totalRuns)" } ?? "--"

        var factors: [ReadinessFactor] = [
            ReadinessFactor(title: "Last Run", value: lastRunValue, icon: "clock.fill", color: secondaryAccent),
            ReadinessFactor(title: "Weekly Load", value: weeklyLoad > 0 ? String(format: "%.0f", weeklyLoad) : "--", icon: "flame.fill", color: warningColor),
            ReadinessFactor(title: "HR Coverage", value: hrDataLabel, icon: "heart.fill", color: dangerColor)
        ]

        if let advice = featuresService.recoveryAdvice {
            if let hrv = advice.hrv {
                factors.append(ReadinessFactor(title: "HRV", value: "\(Int(hrv)) ms", icon: "waveform.path.ecg", color: Color(hex: "8B5CF6")))
            }
            if let rhr = advice.restingHR {
                factors.append(ReadinessFactor(title: "Resting HR", value: "\(rhr) bpm", icon: "heart.text.square.fill", color: dangerColor))
            }
        }

        return RunReadinessSummary(
            score: score,
            status: status,
            recommendation: recommendation,
            detail: detail,
            icon: icon,
            color: color,
            factors: factors
        )
    }

    private func readinessFactorRow(_ factor: ReadinessFactor) -> some View {
        HStack(spacing: 10) {
            Image(systemName: factor.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(factor.color)
                .frame(width: 24, height: 24)
                .background(factor.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))

            Text(factor.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.62) : Color(hex: "4B5563"))

            Spacer()

            Text(factor.value)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }

    private var aerobicEfficiencyCard: some View {
        let snapshot = recentAerobicEfficiencySnapshot()

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg.rectangle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(snapshot.color)

                Text("Aerobic Efficiency")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                Text(snapshot.badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(snapshot.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(snapshot.color.opacity(colorScheme == .dark ? 0.2 : 0.12)))
            }

            if snapshot.hasData {
                HStack(spacing: 12) {
                    cardioMetricTile(
                        icon: "arrow.up.heart.fill",
                        title: "HR Drift",
                        value: snapshot.formattedDrift,
                        detail: snapshot.driftDetail,
                        color: snapshot.color
                    )
                    cardioMetricTile(
                        icon: "speedometer",
                        title: "Efficiency",
                        value: snapshot.formattedEfficiency,
                        detail: "bpm per km/h",
                        color: secondaryAccent
                    )
                }

                Text(snapshot.message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Do a steady 20+ minute run with heart-rate tracking to measure drift.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.65) : Color(hex: "4B5563"))
                    Text("Lower drift means your heart rate stays controlled as the run progresses.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    private struct AerobicEfficiencySnapshot {
        let hasData: Bool
        let driftPercent: Double
        let efficiency: Double
        let badge: String
        let driftDetail: String
        let message: String
        let color: Color

        var formattedDrift: String {
            driftPercent > 0 ? "+\(Int(driftPercent.rounded()))%" : "--"
        }

        var formattedEfficiency: String {
            efficiency > 0 ? String(format: "%.1f", efficiency) : "--"
        }
    }

    private func recentAerobicEfficiencySnapshot() -> AerobicEfficiencySnapshot {
        let candidates = advancedService.recentRuns
            .filter { $0.duration >= 1200 && $0.avgHeartRate > 0 && $0.pace > 0 }
            .prefix(8)

        let driftValues = candidates.compactMap { heartRateDriftPercent(for: $0) }
        let efficiencyValues = candidates.compactMap { aerobicEfficiency(for: $0) }

        guard !driftValues.isEmpty || !efficiencyValues.isEmpty else {
            return AerobicEfficiencySnapshot(
                hasData: false,
                driftPercent: 0,
                efficiency: 0,
                badge: "Building",
                driftDetail: "needs HR series",
                message: "",
                color: Color(hex: "9CA3AF")
            )
        }

        let drift = driftValues.isEmpty ? 0 : driftValues.reduce(0, +) / Double(driftValues.count)
        let efficiency = efficiencyValues.isEmpty ? 0 : efficiencyValues.reduce(0, +) / Double(efficiencyValues.count)

        let badge: String
        let color: Color
        let detail: String
        let message: String

        switch drift {
        case ..<5:
            badge = "Stable"
            color = accentColor
            detail = "controlled"
            message = "Your HR is staying steady during recent aerobic runs. This is a strong sign of base fitness."
        case 5..<10:
            badge = "Moderate"
            color = warningColor
            detail = "watch pacing"
            message = "Some drift is showing. Start the first 10 minutes easier and build duration gradually."
        default:
            badge = "Elevated"
            color = dangerColor
            detail = "reduce load"
            message = "HR is climbing late in steady runs. Shorter easy runs or walk breaks will build efficiency faster."
        }

        return AerobicEfficiencySnapshot(
            hasData: true,
            driftPercent: drift,
            efficiency: efficiency,
            badge: badge,
            driftDetail: detail,
            message: message,
            color: color
        )
    }

    private func heartRateDriftPercent(for run: AdvancedRunData) -> Double? {
        let samples = run.heartRateSeries.sorted { $0.t < $1.t }.filter { $0.bpm > 0 }
        guard samples.count >= 6 else {
            if run.maxHeartRate > run.avgHeartRate, run.avgHeartRate > 0 {
                return min(20, max(0, Double(run.maxHeartRate - run.avgHeartRate) / Double(run.avgHeartRate) * 100))
            }
            return nil
        }

        let midpoint = run.duration / 2
        let first = samples.filter { $0.t <= midpoint }
        let second = samples.filter { $0.t > midpoint }
        guard first.count >= 2, second.count >= 2 else { return nil }

        let firstAvg = Double(first.reduce(0) { $0 + $1.bpm }) / Double(first.count)
        let secondAvg = Double(second.reduce(0) { $0 + $1.bpm }) / Double(second.count)
        guard firstAvg > 0 else { return nil }

        return max(0, (secondAvg - firstAvg) / firstAvg * 100)
    }

    private func aerobicEfficiency(for run: AdvancedRunData) -> Double? {
        guard run.avgHeartRate > 0, run.pace > 0 else { return nil }
        let speedKmh = 3600 / run.pace
        guard speedKmh > 0 else { return nil }
        return Double(run.avgHeartRate) / speedKmh
    }
    
    private var compactStreakBadge: some View {
        HStack(spacing: 14) {
            // Flame icon with animation
            ZStack {
                Circle()
                    .fill(Color(hex: "F59E0B").opacity(0.15))
                    .frame(width: 48, height: 48)
                
                Image(systemName: featuresService.runningStreak.streakStatus.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(Color(hex: featuresService.runningStreak.streakStatus.color))
            }
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(featuresService.runningStreak.currentStreak)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("day streak")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                if featuresService.runningStreak.isStreakAtRisk {
                    Text("Run today to keep it going!")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(warningColor)
                } else if featuresService.runningStreak.currentStreak > 0 {
                    Text("Personal best: \(featuresService.runningStreak.longestStreak) days")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
            }
            
            Spacer()
            
            // View all button - navigate to insights tab
            Button {
                withAnimation { selectedTab = .insights }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB"))
            }
        }
        .padding(16)
        .background(cardBackground)
    }
    
    private func routeHeatmapPreview(_ heatmap: RouteHeatmapData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "map.fill")
                    .foregroundColor(secondaryAccent)
                
                Text("Your Running Map")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(heatmap.totalRuns) runs")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(secondaryAccent)
            }
            
            RouteHeatmapView(heatmapData: heatmap)
                .frame(height: 200)
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private var periodProgressSection: some View {
        VStack(spacing: 16) {
            HStack {
                Text(overviewRange.headerTitle)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Picker("", selection: $overviewRange) {
                    ForEach(OverviewRange.allCases) { range in
                        Text(range.title).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
            }
            
            if let analytics = overviewPeriodAnalytics {
                HStack(spacing: 20) {
                // Progress Ring
                ZStack {
                    Circle()
                            .stroke(accentColor.opacity(0.15), lineWidth: 10)
                        .frame(width: 100, height: 100)
                    
                    Circle()
                            .trim(from: 0, to: min(analytics.goalProgress ?? 1.0, 1.0))
                        .stroke(
                                AngularGradient(
                                    colors: [accentColor, accentColor.opacity(0.6), accentColor],
                                    center: .center
                                ),
                                style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .frame(width: 100, height: 100)
                        .rotationEffect(.degrees(-90))
                    
                    VStack(spacing: 2) {
                            Text(String(format: "%.1f", analytics.totalDistance))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        Text("km")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
                
                    // Stats column
                VStack(alignment: .leading, spacing: 12) {
                        weeklyStatRow(icon: "figure.run", label: "Runs", value: "\(analytics.totalRuns)")
                        weeklyStatRow(icon: "clock.fill", label: "Time", value: analytics.formattedDuration)
                        weeklyStatRow(icon: "speedometer", label: "Avg Pace", value: "\(analytics.formattedPace) /km")
                        weeklyStatRow(
                            icon: "heart.fill",
                            label: "Avg HR",
                            value: analytics.averageHeartRate > 0 ? "\(analytics.averageHeartRate) bpm" : "--"
                        )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                }
                
                // Period bar chart
                periodDistanceChart(values: analytics.chartValues, labels: analytics.chartLabels)
            } else {
                emptyWeekState
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func weeklyStatRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(accentColor)
                .frame(width: 20)
            
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            Spacer()
            
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }
    
    private func periodDistanceChart(values: [Double], labels: [String]) -> some View {
        let maxValue = max(values.max() ?? 0, 0.1)
        return GeometryReader { geometry in
            let spacing: CGFloat = 8
            let count = max(values.count, 1)
            let availableWidth = max(0, geometry.size.width - spacing * CGFloat(count - 1))
            let barWidth = max(8, min(28, availableWidth / CGFloat(count)))

            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(
                                value > 0
                                    ? accentColor
                                    : (colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                            )
                            .frame(
                                width: barWidth,
                                height: max(4, CGFloat(value / maxValue) * 50)
                            )

                        if index < labels.count {
                            Text(labels[index])
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(width: barWidth + 4)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: 74)
        .padding(.top, 16)
    }
    
    private var emptyWeekState: some View {
        VStack(spacing: 12) {
            Image(systemName: "figure.run")
                .font(.system(size: 32, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
            
            Text("No runs this \(overviewRange.title.lowercased())")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .padding(.vertical, 24)
    }
    
    private var quickStatsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            if let analytics = overviewPeriodAnalytics {
            quickStatCard(
                title: "Longest Run",
                    value: String(format: "%.1f", analytics.longestRun),
                unit: "km",
                icon: "arrow.up.right",
                color: secondaryAccent
            )
            
            quickStatCard(
                title: "Best Pace",
                    value: formatPace(analytics.fastestPace),
                unit: "/km",
                icon: "bolt.fill",
                    color: warningColor
                )
                
                quickStatCard(
                    title: "Elevation",
                    value: String(format: "%.0f", analytics.totalElevation),
                    unit: "m",
                    icon: "mountain.2.fill",
                    color: Color(hex: "8B5CF6")
                )
                
                quickStatCard(
                    title: "Calories",
                    value: String(format: "%.0f", analytics.totalCalories),
                    unit: "kcal",
                    icon: "flame.fill",
                    color: dangerColor
                )
            }
        }
    }

    // MARK: - Period Analytics Loader (Week/Month/Year)
    private func refreshOverviewPeriodAnalytics() async {
        // Only compute when the overview tab is active (it can be heavy on older devices if done too often).
        guard selectedTab == .overview else { return }
        let computed = await computePeriodAnalytics(range: overviewRange)
        await MainActor.run {
            self.overviewPeriodAnalytics = computed
        }
    }
    
    private func computePeriodAnalytics(range: OverviewRange) async -> PeriodRunningAnalytics? {
        // Calendar helpers (Monday-based for week charts to match "M T W T F S S").
        var calendar = Calendar.current
        calendar.locale = .current
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        
        guard let interval: DateInterval = {
            switch range {
            case .week:  return calendar.dateInterval(of: .weekOfYear, for: Date())
            case .month: return calendar.dateInterval(of: .month, for: Date())
            case .year:  return calendar.dateInterval(of: .year, for: Date())
            }
        }() else {
            return nil
        }
        
        let runs: [WorkoutLog] = (try? await viewContext.perform {
            let req: NSFetchRequest<WorkoutLog> = WorkoutLog.fetchRequest()
            req.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "workoutType CONTAINS[c] %@", "run"),
                NSPredicate(format: "timestamp >= %@ AND timestamp < %@", interval.start as NSDate, interval.end as NSDate)
            ])
            req.sortDescriptors = [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)]
            req.fetchLimit = 2000
            return try viewContext.fetch(req)
        }) ?? []
        
        guard !runs.isEmpty else { return nil }
        
        let totalDistance = runs.reduce(0.0) { $0 + $1.distance }
        let totalDuration = runs.reduce(0.0) { $0 + $1.duration }
        let totalCalories = runs.reduce(0.0) { $0 + $1.calories }
        let totalElevation = runs.reduce(0.0) { $0 + $1.elevation }
        
        let averagePace = totalDistance > 0 ? totalDuration / totalDistance : 0
        
        let hrValues = runs.map { Int($0.avgHeartRate) }.filter { $0 > 0 }
        let averageHeartRate = hrValues.isEmpty ? 0 : (hrValues.reduce(0, +) / hrValues.count)
        
        let longestRun = runs.map(\.distance).max() ?? 0
        let fastestPace = runs.map(\.pace).filter { $0 > 0 }.min() ?? 0

        let profile = await MainActor.run {
            (zones: userProfile.getHeartRateZones(), maxHR: max(userProfile.maxHeartRate, 1))
        }
        var easyRunCount = 0
        var aerobicRunCount = 0
        var hardRunCount = 0
        var zone2Distance = 0.0
        var hardDistance = 0.0
        var cardioLoadScore = 0.0

        for run in runs where run.avgHeartRate > 0 {
            let avgHR = Int(run.avgHeartRate)
            let zone = profile.zones.zoneFor(heartRate: avgHR)

            switch zone {
            case 1, 2:
                easyRunCount += 1
            case 3:
                aerobicRunCount += 1
            default:
                hardRunCount += 1
            }

            if zone == 2 {
                zone2Distance += run.distance
            } else if zone >= 4 {
                hardDistance += run.distance
            }

            let intensity = min(1.0, max(0.0, Double(avgHR) / Double(profile.maxHR)))
            cardioLoadScore += (run.duration / 3600.0) * pow(intensity, 2) * 100
        }

        let averageHRPercentOfMax = averageHeartRate > 0
            ? Double(averageHeartRate) / Double(profile.maxHR) * 100
            : 0
        
        // Chart building
        let chart: (values: [Double], labels: [String]) = {
            switch range {
            case .week:
                // Mon=0...Sun=6
                var daily: [Double] = Array(repeating: 0, count: 7)
                let startOfWeek = interval.start
                for run in runs {
                    let day = calendar.startOfDay(for: run.timestamp)
                    let idx = calendar.dateComponents([.day], from: startOfWeek, to: day).day ?? 0
                    if idx >= 0 && idx < 7 { daily[idx] += run.distance }
                }
                return (daily, ["M", "T", "W", "T", "F", "S", "S"])
                
            case .month:
                // Week-of-month buckets (1..6)
                var buckets: [Int: Double] = [:]
                var maxWeek = 1
                for run in runs {
                    let w = calendar.component(.weekOfMonth, from: run.timestamp)
                    buckets[w, default: 0] += run.distance
                    maxWeek = max(maxWeek, w)
                }
                let count = max(4, min(6, maxWeek))
                let values = (1...count).map { buckets[$0, default: 0] }
                let labels = (1...count).map { "W\($0)" }
                return (values, labels)
                
            case .year:
                var months: [Double] = Array(repeating: 0, count: 12)
                for run in runs {
                    let m = calendar.component(.month, from: run.timestamp) // 1..12
                    if m >= 1 && m <= 12 { months[m - 1] += run.distance }
                }
                let df = DateFormatter()
                df.locale = .current
                let labels = df.shortMonthSymbols ?? ["J","F","M","A","M","J","J","A","S","O","N","D"]
                return (months, labels)
            }
        }()
        
        let goalProgress: Double? = (range == .week && advancedService.weeklyGoalKm > 0)
            ? (totalDistance / advancedService.weeklyGoalKm)
            : nil
        
        return PeriodRunningAnalytics(
            range: range,
            totalRuns: runs.count,
            totalDistance: totalDistance,
            totalDuration: totalDuration,
            totalCalories: totalCalories,
            totalElevation: totalElevation,
            averagePace: averagePace,
            averageHeartRate: averageHeartRate,
            longestRun: longestRun,
            fastestPace: fastestPace,
            runsWithHeartRate: hrValues.count,
            easyRunCount: easyRunCount,
            aerobicRunCount: aerobicRunCount,
            hardRunCount: hardRunCount,
            zone2Distance: zone2Distance,
            hardDistance: hardDistance,
            averageHRPercentOfMax: averageHRPercentOfMax,
            cardioLoadScore: cardioLoadScore,
            goalProgress: goalProgress,
            chartValues: chart.values,
            chartLabels: chart.labels
        )
    }
    
    private func quickStatCard(title: String, value: String, unit: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
                
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text(unit)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(cardBackground)
    }
    
    private var recentRunsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Recent Runs")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Button {
                    showingAllRuns = true
                } label: {
                    Text("All Runs")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12))
                        )
                }
                .buttonStyle(.plain)
                .disabled(advancedService.recentRuns.isEmpty)
                .opacity(advancedService.recentRuns.isEmpty ? 0.5 : 1)
            }
            
            if advancedService.recentRuns.isEmpty {
                emptyRunsState
            } else {
                // Use Array for stable IDs and prevent unnecessary rebuilds
                let displayRuns = Array(advancedService.recentRuns.prefix(5))
                VStack(spacing: 10) {
                    ForEach(displayRuns) { run in
                        runRowCard(run)
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                .animation(.easeOut(duration: 0.25), value: displayRuns.map(\.id))
            }
        }
    }
    
    private func runRowCard(_ run: AdvancedRunData) -> some View {
        let physioInsight = getPhysiologicalInsight(for: run)
        
        return Button {
            showingRunDetail = run
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    // Physiological status indicator (replaces effort level)
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(hex: physioInsight.statusColor).opacity(0.15))
                            .frame(width: 48, height: 48)
                        
                        Image(systemName: physioInsight.statusIcon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(Color(hex: physioInsight.statusColor))
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(run.formattedDistance)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            // Physiological intensity badge (HR-based, not pace-based)
                            Text(physioInsight.intensityLabel)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(Color(hex: physioInsight.statusColor))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(Color(hex: physioInsight.statusColor).opacity(0.15))
                                )
                            
                            // Route indicator
                            if !run.routePoints.isEmpty {
                                Image(systemName: "map.fill")
                                    .font(.system(size: 9))
                                    .foregroundColor(accentColor)
                            }
                        }
                        
                        // HR-first metrics
                        HStack(spacing: 8) {
                            if run.avgHeartRate > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(Color(hex: "EF4444"))
                                    Text("\(run.avgHeartRate) bpm")
                                }
                                Text("•")
                            }
                            Text(run.formattedDuration)
                            Text("•")
                            Text("\(run.formattedPace) /km")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(formatRelativeDate(run.date))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        
                        // Goal contribution indicator
                        if physioInsight.contributesToGoal {
                            HStack(spacing: 3) {
                                Image(systemName: "target")
                                    .font(.system(size: 9))
                                Text("On track")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundColor(accentColor)
                        }
                    }
                    
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB"))
                }
                .padding(14)
                
                // Coaching insight row (if there's useful feedback)
                if let insight = physioInsight.coachingInsight {
                    HStack(spacing: 8) {
                        Image(systemName: physioInsight.insightIcon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color(hex: physioInsight.insightColor))
                        
                        Text(insight)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                            .lineLimit(1)
                        
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                    .padding(.top, -4)
                }
            }
            .background(cardBackground)
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Physiological Run Insight
    
    private struct RunPhysiologicalInsight {
        let intensityLabel: String
        let statusColor: String
        let statusIcon: String
        let contributesToGoal: Bool
        let coachingInsight: String?
        let insightIcon: String
        let insightColor: String
    }
    
    private func getPhysiologicalInsight(for run: AdvancedRunData) -> RunPhysiologicalInsight {
        let coachingService = RunGoalCoachingService.shared
        let physiologicalEngine = PhysiologicalCoachingEngine.shared
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        // Determine physiological intensity from the NEW Apple-style HRR zones.
        // Prefer time-in-zone (dominant zone) when available; fallback to avg HR zone.
        func zoneDisplayName(_ zone: Int) -> String {
            switch zone {
            case 1: return "Recovery"
            case 2: return "Aerobic Base"
            case 3: return "Tempo"
            case 4: return "Threshold"
            case 5: return "VO2 Max"
            default: return "Unknown"
            }
        }
        
        func zoneDisplayColor(_ zone: Int) -> String {
            switch zone {
            case 1: return "6EE7B7"
            case 2: return "34D399"
            case 3: return "FBBF24"
            case 4: return "F97316"
            case 5: return "EF4444"
            default: return "9CA3AF"
            }
        }
        
        func zoneIcon(_ zone: Int) -> String {
            switch zone {
            case 1: return "leaf.fill"
            case 2: return "heart.fill"
            case 3: return "bolt.fill"
            case 4: return "flame.fill"
            case 5: return "bolt.heart.fill"
            default: return "waveform.path.ecg"
            }
        }
        
        let zone: Int?
        let zoneName: String
        let statusColor: String
        let statusIcon: String
        
        if let dominant = run.heartRateZones.filter({ $0.duration > 0 }).max(by: { $0.duration < $1.duration }) {
            zone = dominant.zone
            zoneName = dominant.name
            statusColor = dominant.color
            statusIcon = zoneIcon(dominant.zone)
        } else if run.avgHeartRate > 0 {
            let b = UserProfileManager.shared.getHeartRateZones()
            let z = b.zoneFor(heartRate: run.avgHeartRate)
            zone = z
            zoneName = zoneDisplayName(z)
            statusColor = zoneDisplayColor(z)
            statusIcon = zoneIcon(z)
        } else {
            zone = nil
            zoneName = "No HR"
            statusColor = "6B7280"
            statusIcon = "waveform.path.ecg"
        }
        
        // Determine if this run contributes to goal
        var contributesToGoal = false
        var coachingInsight: String? = nil
        var insightIcon = "info.circle.fill"
        var insightColor = "6B7280"
        
        if let goal = coachingService.activeGoal {
            // For beginners building aerobic base, easy runs (HR < 70%) are most valuable
            if aerobicStatus == .needsDevelopment || aerobicStatus == .developing {
                if let z = zone, z <= 2 {
                    contributesToGoal = true
                    coachingInsight = "Good aerobic work toward your \(goal.formattedTargetTime) goal"
                    insightIcon = "checkmark.circle.fill"
                    insightColor = "10B981"
                } else if let z = zone, z >= 4 {
                    contributesToGoal = false
                    coachingInsight = "HR was high—slowing down builds base faster"
                    insightIcon = "arrow.down.circle.fill"
                    insightColor = "F59E0B"
                } else if let z = zone, z == 3 {
                    contributesToGoal = true
                    coachingInsight = "Moderate effort—aim for easier runs mostly"
                    insightIcon = "info.circle.fill"
                    insightColor = "3B82F6"
                }
            } else {
                // For more advanced runners, tempo and intervals also contribute
                if let z = zone {
                    contributesToGoal = true
                    switch z {
                    case 1, 2:
                        coachingInsight = "Maintaining aerobic base"
                        insightIcon = "checkmark.circle.fill"
                        insightColor = "10B981"
                    case 3:
                        coachingInsight = "Tempo work building fitness"
                        insightIcon = "bolt.fill"
                        insightColor = "FBBF24"
                    case 4:
                        coachingInsight = "Quality session building threshold"
                        insightIcon = "flame.fill"
                        insightColor = "F97316"
                    default:
                        coachingInsight = "High intensity—ensure recovery follows"
                        insightIcon = "bolt.heart.fill"
                        insightColor = "EF4444"
                    }
                }
            }
        }
        
        // If no goal, just provide general HR-based insight
        if coachingService.activeGoal == nil, let z = zone {
            if z <= 2 {
                coachingInsight = "Good aerobic effort"
                insightIcon = "checkmark.circle.fill"
                insightColor = "10B981"
            } else if z == 3 {
                coachingInsight = "Moderate to hard effort"
                insightIcon = "bolt.fill"
                insightColor = "FBBF24"
            } else {
                coachingInsight = "High intensity effort"
                insightIcon = "flame.fill"
                insightColor = "EF4444"
            }
        }
        
        return RunPhysiologicalInsight(
            intensityLabel: zoneName,
            statusColor: statusColor,
            statusIcon: statusIcon,
            contributesToGoal: contributesToGoal,
            coachingInsight: coachingInsight,
            insightIcon: insightIcon,
            insightColor: insightColor
        )
    }
    
    private var emptyRunsState: some View {
        VStack(spacing: 16) {
            Image(systemName: "figure.run")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
            
            VStack(spacing: 4) {
                Text("No runs yet")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                
                Text("Your runs from Apple Watch will appear here")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(cardBackground)
    }
    
    // MARK: - Challenges & Streaks Tab (Nike Run Club Style)
    private var challengesTab: some View {
        VStack(spacing: 20) {
            // Streak Card
            streakCard
            
            // Active Challenges
            activeChallengesSection
            
            // Completed Challenges
            if !featuresService.completedChallenges.isEmpty {
                completedChallengesSection
            }
        }
        .padding(.horizontal, 20)
    }
    
    private var streakCard: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Running Streak")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text("\(featuresService.runningStreak.currentStreak)")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                            .foregroundColor(Color(hex: featuresService.runningStreak.streakStatus.color))
                        
                        Text("days")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
                
                Spacer()
                
                // Flame animation
                ZStack {
                    Circle()
                        .fill(Color(hex: "F59E0B").opacity(0.15))
                        .frame(width: 80, height: 80)
                    
                    Image(systemName: featuresService.runningStreak.streakStatus.icon)
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundColor(Color(hex: featuresService.runningStreak.streakStatus.color))
                }
            }
            
            // Streak stats row
            HStack(spacing: 0) {
                streakStatItem(label: "Longest", value: "\(featuresService.runningStreak.longestStreak)", icon: "crown.fill")
                Divider().frame(height: 30)
                streakStatItem(label: "Weekly", value: "\(featuresService.runningStreak.weeklyStreak)w", icon: "calendar")
                Divider().frame(height: 30)
                streakStatItem(label: "Status", value: featuresService.runningStreak.streakStatus == .active ? "Active" : "At Risk", icon: featuresService.runningStreak.isStreakAtRisk ? "exclamationmark.triangle" : "checkmark.circle")
            }
            
            // Streak freeze button (if at risk)
            if featuresService.runningStreak.isStreakAtRisk && featuresService.runningStreak.streakFreezeAvailable {
                Button {
                    featuresService.useStreakFreeze()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "snowflake")
                        Text("Use Streak Freeze")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(secondaryAccent)
                    )
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func streakStatItem(label: String, value: String, icon: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundColor(warningColor)
                Text(value)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private var activeChallengesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "flag.fill")
                    .foregroundColor(accentColor)
                Text("Active Challenges")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(featuresService.activeChallenges.count)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(accentColor))
            }
            
            if featuresService.activeChallenges.isEmpty {
                emptyChallengesState
            } else {
                ForEach(featuresService.activeChallenges) { challenge in
                    challengeCard(challenge)
                }
            }
        }
    }
    
    private func challengeCard(_ challenge: RunningChallenge) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                // Challenge icon
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(hex: challenge.color).opacity(0.15))
                        .frame(width: 50, height: 50)
                    
                    Image(systemName: challenge.icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(Color(hex: challenge.color))
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(challenge.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text(challenge.description)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(challenge.daysRemaining)d")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(challenge.daysRemaining <= 2 ? dangerColor : secondaryAccent)
                    
                    Text("left")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
            }
            
            // Progress bar
            VStack(spacing: 6) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(hex: challenge.color).opacity(0.2))
                            .frame(height: 8)
                        
                        RoundedRectangle(cornerRadius: 4)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: challenge.color), Color(hex: challenge.color).opacity(0.7)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geometry.size.width * min(challenge.progressPercentage / 100, 1), height: 8)
                    }
                }
                .frame(height: 8)
                
                HStack {
                    Text(String(format: "%.1f / %.0f %@", challenge.progress, challenge.target, challenge.type == .distance ? "km" : (challenge.type == .duration ? "min" : "")))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    Spacer()
                    
                    HStack(spacing: 4) {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 9))
                        Text("\(challenge.participants.formatted())")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color(hex: challenge.color).opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    private var emptyChallengesState: some View {
        VStack(spacing: 12) {
            Image(systemName: "flag.badge.ellipsis")
                .font(.system(size: 28, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
            
            Text("Join a challenge to start competing!")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
    
    private var completedChallengesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Completed")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(featuresService.completedChallenges.prefix(5)) { challenge in
                        completedChallengeChip(challenge)
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func completedChallengeChip(_ challenge: RunningChallenge) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(accentColor)
            Text(challenge.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(accentColor.opacity(0.12))
        )
    }
    
    private var personalRecordsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "trophy.fill")
                    .foregroundColor(warningColor)
                Text("Personal Records")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                // Show count of actual vs estimated
                let actualCount = advancedService.personalBests.filter { !$0.isEstimated }.count
                let estimatedCount = advancedService.personalBests.filter { $0.isEstimated }.count
                if actualCount > 0 || estimatedCount > 0 {
                    HStack(spacing: 6) {
                        if actualCount > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "trophy.fill")
                                    .font(.system(size: 8))
                                Text("\(actualCount)")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(warningColor)
                        }
                        if estimatedCount > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "chart.line.uptrend.xyaxis")
                                    .font(.system(size: 8))
                                Text("\(estimatedCount)")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(Color(hex: "3B82F6"))
                        }
                    }
                }
            }
            
            if !advancedService.personalBests.isEmpty {
                // Sort to show actual PRs first, then estimated
                let sortedPRs = advancedService.personalBests.sorted { 
                    if $0.isEstimated != $1.isEstimated {
                        return !$0.isEstimated // Actual PRs come first
                    }
                    return $0.distance < $1.distance // Then sort by distance
                }
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(sortedPRs.prefix(10)) { pr in
                        personalBestCard(pr)
                    }
                }
                
                // Legend
                HStack(spacing: 16) {
                    HStack(spacing: 4) {
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 9))
                            .foregroundColor(warningColor)
                        Text("Actual PR")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                    
                    HStack(spacing: 4) {
                        Text("EST")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(Color(hex: "3B82F6"))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color(hex: "3B82F6").opacity(0.15), in: Capsule())
                        Text("Projected")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 4)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 32))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
                    
                    Text("Complete more runs to see your personal records")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func personalBestCard(_ pr: PersonalBest) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: pr.isEstimated ? "chart.line.uptrend.xyaxis" : "trophy.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(pr.isEstimated ? Color(hex: "3B82F6") : warningColor)
                
                Text(pr.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                
                Spacer()
                
                // Estimated badge
                if pr.isEstimated {
                    Text("EST")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(Color(hex: "3B82F6"))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: "3B82F6").opacity(0.15), in: Capsule())
                }
            }
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(pr.formattedTime)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    if pr.isEstimated {
                        Text("~")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: "3B82F6").opacity(0.6))
                    }
                }
                
                // Show context for the PR
                if pr.isEstimated, let actualDist = pr.actualDistance {
                    Text("projected from \(String(format: "%.1f", actualDist)) km run")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(Color(hex: "3B82F6").opacity(0.7))
                } else if let actualDist = pr.actualDistance, abs(actualDist - pr.distance) > 0.1 {
                    Text("from \(String(format: "%.2f", actualDist)) km run")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                }
            }
            
            HStack {
                Text(pr.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                
                Spacer()
                
                // Show pace
                if pr.pace > 0 {
                    let paceMin = Int(pr.pace / 60)
                    let paceSec = Int(pr.pace.truncatingRemainder(dividingBy: 60))
                    Text("\(paceMin):\(String(format: "%02d", paceSec))/km")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(accentColor)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(pr.isEstimated 
                    ? (colorScheme == .dark ? Color(hex: "3B82F6").opacity(0.08) : Color(hex: "EFF6FF"))
                    : (colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB")))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(pr.isEstimated ? Color(hex: "3B82F6").opacity(0.2) : Color.clear, lineWidth: 1)
        )
    }
    
    private var trendsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundColor(accentColor)
                Text("This Week")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            if let analytics = advancedService.weeklyAnalytics {
                VStack(spacing: 12) {
                    statRow(label: "Total Distance", value: String(format: "%.1f km", analytics.totalDistance))
                    statRow(label: "Avg Pace", value: analytics.formattedPace)
                    statRow(label: "Total Duration", value: analytics.formattedDuration)
                    statRow(label: "Total Runs", value: "\(analytics.totalRuns)")
                    if analytics.averageHeartRate > 0 {
                        statRow(label: "Avg Heart Rate", value: "\(analytics.averageHeartRate) bpm")
                    }
                }
            } else {
                Text("No data for this week yet")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func statRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
            
            Spacer()
            
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }
    
    // MARK: - Training Tab (Combined: Training + Recovery + Form)
    private var trainingTabCombined: some View {
        VStack(spacing: 20) {
            // Readiness Score
            readinessScoreCard
            
            // Recovery Status (from Recovery)
            if let advice = featuresService.recoveryAdvice {
                recoveryStatusCard(advice)
                
                // Suggested Workout
                if let workout = advice.suggestedWorkout {
                    suggestedWorkoutCard(workout)
                }
            }
            
            // Running Form Summary (from Form)
            runningFormSummaryCard
            
            // Heart Rate Zones with personalized BPM ranges
            heartRateZonesCompact
        }
        .padding(.horizontal, 20)
    }
    
    private var runningFormSummaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "figure.run")
                    .foregroundColor(secondaryAccent)
                Text("Running Form")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            if let form = advancedService.runningFormScore {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    formMetricTile(label: "Cadence", value: String(format: "%.0f", form.cadence), unit: "spm", rating: form.cadenceRating)
                    formMetricTile(label: "Stride", value: String(format: "%.2f", form.strideLength), unit: "m", rating: form.strideLengthRating)
                    formMetricTile(label: "Ground Time", value: String(format: "%.0f", form.groundContactTime), unit: "ms", rating: form.groundContactRating)
                    formMetricTile(label: "Vertical Osc", value: String(format: "%.1f", form.verticalOscillation), unit: "cm", rating: form.verticalOscillationRating)
                }
            } else {
                Text("Record more runs with Apple Watch to see form analysis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func formMetricTile(label: String, value: String, unit: String, rating: MetricRating) -> some View {
        let score = ratingToScore(rating)
        return VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(unit)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            
            // Score indicator
            HStack(spacing: 4) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: rating.color))
                            .frame(width: geometry.size.width * score)
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    private func ratingToScore(_ rating: MetricRating) -> Double {
        switch rating {
        case .excellent: return 1.0
        case .good: return 0.75
        case .average: return 0.5
        case .needsWork: return 0.25
        }
    }
    
    private var heartRateZonesCompact: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundColor(dangerColor)
                Text("Your Heart Rate Zones")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                // Show max HR info
                Text("Max: \(UserProfileManager.shared.maxHeartRate) bpm")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            // Use the user's Apple-style HRR zones (from profile/max/resting HR) instead of static defaults.
            let b = UserProfileManager.shared.getHeartRateZones()
            let resting = UserProfileManager.shared.restingHeartRate ?? 60
            let z1 = b.zone1Max
            let z2 = b.zone2Max
            let z3 = b.zone3Max
            let z4 = b.zone4Max
            let z5 = max(b.maxHR, z4 + 1)
            
            // Visual zone bar
            GeometryReader { geometry in
                let totalRange = max(1, Double(z5 - resting))
                let barWidth = geometry.size.width
                
                ZStack(alignment: .leading) {
                    // Zone gradient bar
                    HStack(spacing: 0) {
                        // Zone 1
                        Rectangle()
                            .fill(Color(hex: "6EE7B7"))
                            .frame(width: barWidth * max(0, Double(z1 - resting) / totalRange))
                        // Zone 2
                        Rectangle()
                            .fill(Color(hex: "34D399"))
                            .frame(width: barWidth * max(0, Double(z2 - z1) / totalRange))
                        // Zone 3
                        Rectangle()
                            .fill(Color(hex: "FBBF24"))
                            .frame(width: barWidth * max(0, Double(z3 - z2) / totalRange))
                        // Zone 4
                        Rectangle()
                            .fill(Color(hex: "F97316"))
                            .frame(width: barWidth * max(0, Double(z4 - z3) / totalRange))
                        // Zone 5
                        Rectangle()
                            .fill(Color(hex: "EF4444"))
                            .frame(width: barWidth * max(0, Double(z5 - z4) / totalRange))
                    }
                    .cornerRadius(6)
                }
            }
            .frame(height: 12)
            
            // Zone labels with BPM ranges
            VStack(spacing: 10) {
                hrZoneRow(zone: 1, name: "Recovery", minHR: resting, maxHR: z1, color: "6EE7B7", description: "Active recovery & warm-up")
                hrZoneRow(zone: 2, name: "Aerobic", minHR: z1 + 1, maxHR: z2, color: "34D399", description: "Fat burning & base building")
                hrZoneRow(zone: 3, name: "Tempo", minHR: z2 + 1, maxHR: z3, color: "FBBF24", description: "Improving aerobic capacity")
                hrZoneRow(zone: 4, name: "Threshold", minHR: z3 + 1, maxHR: z4, color: "F97316", description: "Lactate threshold training")
                hrZoneRow(zone: 5, name: "VO2 Max", minHR: z4 + 1, maxHR: z5, color: "EF4444", description: "Maximum effort")
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func hrZoneRow(zone: Int, name: String, minHR: Int, maxHR: Int, color: String, description: String) -> some View {
        HStack(spacing: 12) {
            // Zone badge
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(hex: color).opacity(0.2))
                    .frame(width: 28, height: 28)
                Text("\(zone)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(hex: color))
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(description)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            
                        Spacer()
            
            // HR range with prominent display
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 4) {
                    Text("\(minHR)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Color(hex: color))
                    Text("-")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Text("\(maxHR)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Color(hex: color))
                }
                Text("bpm")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
        }
    }
    
    // heartRateTargetsCard removed - consolidated into heartRateZonesCompact above
    
    // MARK: - Insights Tab (Real Data Focused)
    private var insightsTab: some View {
        VStack(spacing: 20) {
            // Recovery Readiness Card
            recoveryReadinessCard

            // Running Form Analysis
            if advancedService.runningFormScore != nil {
                runningFormCard
            }

            // Training Load Analysis
            if let load = advancedService.trainingLoad {
                trainingLoadDetailsCard(load)
            }
        }
        .padding(.horizontal, 20)
    }
    
    // MARK: - Recovery Readiness Card
    private var recoveryReadinessCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(recoveryColor)
                
                Text("Recovery Readiness")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text(recoveryStatusText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(recoveryColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(recoveryColor.opacity(0.15), in: Capsule())
            }
            
            // Recovery Score Ring
            HStack(spacing: 24) {
                ZStack {
                    Circle()
                        .stroke(recoveryColor.opacity(0.15), lineWidth: 10)
                        .frame(width: 80, height: 80)
                    
                    Circle()
                        .trim(from: 0, to: featuresService.readinessScore / 100)
                        .stroke(recoveryColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 80, height: 80)
                        .rotationEffect(.degrees(-90))
                    
                    VStack(spacing: 0) {
                        Text("\(Int(featuresService.readinessScore))")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        Text("%")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    if let advice = featuresService.recoveryAdvice {
                        // HRV indicator
                        if let hrv = advice.hrv {
                            recoveryMetricRow(icon: "waveform.path.ecg", label: "HRV", value: String(format: "%.0f ms", hrv), isGood: hrv > 40)
                        }
                        
                        // Resting HR indicator
                        if let rhr = advice.restingHR {
                            recoveryMetricRow(icon: "heart.fill", label: "Resting HR", value: "\(rhr) bpm", isGood: rhr < 70)
                        }
                        
                        // Fatigue level
                        recoveryMetricRow(icon: "battery.100", label: "Fatigue", value: advice.fatigueLevel.rawValue, isGood: advice.fatigueLevel == .none || advice.fatigueLevel == .low)
                    } else {
                        Text("Sync your watch for detailed recovery data")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            
            // Recommendation
            if let advice = featuresService.recoveryAdvice {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()
                        .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                    
                    Text(advice.recommendation)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
                        .lineSpacing(4)
                    
                    if let workout = advice.suggestedWorkout {
                        HStack(spacing: 8) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 12))
                            Text("Suggested: \(workout.type) (\(workout.duration) min)")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(accentColor)
                        .padding(.top, 4)
                    }
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private var recoveryColor: Color {
        let score = featuresService.readinessScore
        if score >= 80 { return Color(hex: "10B981") }
        if score >= 60 { return Color(hex: "F59E0B") }
        return Color(hex: "EF4444")
    }
    
    private var recoveryStatusText: String {
        let score = featuresService.readinessScore
        if score >= 80 { return "Ready to Go" }
        if score >= 60 { return "Moderate" }
        if score >= 40 { return "Take it Easy" }
        return "Rest Day"
    }
    
    private func recoveryMetricRow(icon: String, label: String, value: String, isGood: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundColor(isGood ? Color(hex: "10B981") : Color(hex: "F59E0B"))
            
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
            
            Spacer()
            
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }
    
    // MARK: - Weekly Training Summary Card
    private var weeklyTrainingSummaryCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "calendar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(secondaryAccent)
                
                Text("This Week")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
            }
            
            let weekRuns = advancedService.recentRuns.filter {
                Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .weekOfYear)
            }
            
            if weekRuns.isEmpty {
                Text("No runs this week yet. Get out there!")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    weeklyStatItem(
                        icon: "figure.run",
                        label: "Runs",
                        value: "\(weekRuns.count)",
                        color: accentColor
                    )
                    
                    weeklyStatItem(
                        icon: "road.lanes",
                        label: "Distance",
                        value: String(format: "%.1f km", weekRuns.reduce(0) { $0 + $1.distance }),
                        color: secondaryAccent
                    )
                    
                    weeklyStatItem(
                        icon: "clock.fill",
                        label: "Duration",
                        value: formatDuration(weekRuns.reduce(0) { $0 + $1.duration }),
                        color: Color(hex: "8B5CF6")
                    )
                    
                    weeklyStatItem(
                        icon: "flame.fill",
                        label: "Calories",
                        value: String(format: "%.0f", weekRuns.reduce(0) { $0 + $1.calories }),
                        color: Color(hex: "F59E0B")
                    )
                }
                
                // Weekly progress bar
                if advancedService.weeklyGoalKm > 0 {
                    let weekDistance = weekRuns.reduce(0) { $0 + $1.distance }
                    let progress = min(weekDistance / advancedService.weeklyGoalKm, 1.0)
                    
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Weekly Goal")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                            
                            Spacer()
                            
                            Text("\(String(format: "%.1f", weekDistance)) / \(String(format: "%.0f", advancedService.weeklyGoalKm)) km")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(accentColor)
                        }
                        
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(accentColor.opacity(0.2))
                                    .frame(height: 8)
                                
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(accentColor)
                                    .frame(width: geometry.size.width * progress, height: 8)
                            }
                        }
                        .frame(height: 8)
                    }
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func weeklyStatItem(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02))
        )
    }
    
    private func formatDuration(_ seconds: Double) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes) min"
    }
    
    // MARK: - Running Form Card
    private var runningFormCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "figure.run.motion")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "8B5CF6"))
                
                Text("Running Form")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if let form = advancedService.runningFormScore {
                    let scoreRating = formScoreRating(form.overallScore)
                    Text(scoreRating.rawValue)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: scoreRating.color))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color(hex: scoreRating.color).opacity(0.15), in: Capsule())
                }
            }
            
            if let form = advancedService.runningFormScore {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    formMetricItem(label: "Cadence", rating: form.cadenceRating, icon: "metronome")
                    formMetricItem(label: "Stride", rating: form.strideLengthRating, icon: "ruler")
                    formMetricItem(label: "GCT", rating: form.groundContactRating, icon: "timer")
                    formMetricItem(label: "Oscillation", rating: form.verticalOscillationRating, icon: "arrow.up.arrow.down")
                }
                
                if !form.improvements.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Divider()
                            .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                        
                        Text("Tips to Improve")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        
                        ForEach(form.improvements.prefix(2), id: \.self) { tip in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "lightbulb.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(Color(hex: "F59E0B"))
                                
                                Text(tip)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    /// Convert overall form score (0-100) to a MetricRating
    private func formScoreRating(_ score: Double) -> MetricRating {
        switch score {
        case 80...100: return .excellent
        case 60..<80: return .good
        case 40..<60: return .average
        default: return .needsWork
        }
    }
    
    private func formMetricItem(label: String, rating: MetricRating, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: rating.color))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                
                Text(rating.rawValue)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: rating.color))
            }
            
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: rating.color).opacity(0.1))
        )
    }
    
    // MARK: - Earned Achievements Section
    private var earnedAchievementsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "trophy.fill")
                    .foregroundColor(warningColor)
                Text("Achievements")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                let unlockedCount = featuresService.achievements.filter { $0.isUnlocked }.count
                Text("\(unlockedCount) earned")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(featuresService.achievements.filter { $0.isUnlocked }.prefix(8)) { achievement in
                    achievementBadgeCompact(achievement)
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    // MARK: - Legacy Challenges Tab (keeping for reference, unused)
    private var challengesTabCombined: some View {
        insightsTab // Redirect to new insights tab
    }
    
    private var allBadgesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "star.fill")
                    .foregroundColor(warningColor)
                Text("All Badges")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                let unlockedCount = featuresService.achievements.filter { $0.isUnlocked }.count
                Text("\(unlockedCount)/\(featuresService.achievements.count)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(featuresService.achievements.sorted { $0.isUnlocked && !$1.isUnlocked }) { achievement in
                    achievementBadgeCompact(achievement)
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func achievementBadgeCompact(_ achievement: RunningAchievement) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(achievement.isUnlocked ? Color(hex: achievement.tier.color).opacity(0.2) : (colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F3F4F6")))
                    .frame(width: 44, height: 44)
                
                Image(systemName: achievement.icon)
                    .font(.system(size: 18))
                    .foregroundColor(achievement.isUnlocked ? Color(hex: achievement.tier.color) : (colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB")))
                
                if !achievement.isUnlocked {
                    Circle()
                        .trim(from: 0, to: achievement.progress)
                        .stroke(secondaryAccent.opacity(0.5), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 44, height: 44)
                        .rotationEffect(.degrees(-90))
                }
            }
            
            Text(achievement.name)
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(achievement.isUnlocked ? (colorScheme == .dark ? .white : Color(hex: "1A1A1A")) : (colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF")))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
    }
    
    // MARK: - Shoes Tab
    private var shoesTab: some View {
        VStack(spacing: 20) {
            // Add shoe button
            addShoeButton
            
            // Shoe list
            if featuresService.shoes.isEmpty {
                emptyShoesState
            } else {
                ForEach(featuresService.shoes) { shoe in
                    shoeCard(shoe)
                        .contextMenu {
                            Button {
                                featuresService.setDefaultShoe(shoe)
                            } label: {
                                Label("Set as Default", systemImage: "checkmark.seal.fill")
                            }
                            
                            if shoe.isRetired {
                                Button {
                                    featuresService.unretireShoe(shoe)
                                } label: {
                                    Label("Unretire", systemImage: "arrow.uturn.left")
                                }
                            } else {
                                Button {
                                    featuresService.retireShoe(shoe)
                                } label: {
                                    Label("Retire", systemImage: "archivebox.fill")
                                }
                            }
                            
                            Button(role: .destructive) {
                                shoePendingDeletion = shoe
                            } label: {
                                Label("Delete Shoe", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .padding(.horizontal, 20)
        .sheet(isPresented: $showingAddShoe) {
            AddShoeSheet(service: featuresService)
        }
        .alert("Delete Shoe?", isPresented: Binding(
            get: { shoePendingDeletion != nil },
            set: { if !$0 { shoePendingDeletion = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let shoe = shoePendingDeletion {
                    featuresService.deleteShoe(shoe)
                }
                shoePendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { shoePendingDeletion = nil }
        } message: {
            Text("This will remove the shoe and unassign it from any runs.")
        }
    }
    
    private var addShoeButton: some View {
        Button {
            showingAddShoe = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 18))
                Text("Add Running Shoe")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(accentColor)
            )
        }
    }
    
    private func shoeCard(_ shoe: RunningShoe) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                // Shoe icon
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(hex: shoe.color).opacity(0.15))
                        .frame(width: 56, height: 56)
                    
                    Image(systemName: "shoe.fill")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(Color(hex: shoe.color))
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(shoe.name)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        if shoe.isDefault {
                            Text("DEFAULT")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(accentColor))
                        }
                    }
                    
                    Text("\(shoe.brand) \(shoe.model)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                Spacer()
                
                // Wear status
                VStack(alignment: .trailing, spacing: 2) {
                    Image(systemName: shoe.wearStatus.icon)
                        .font(.system(size: 16))
                        .foregroundColor(Color(hex: shoe.wearStatus.color))
                    
                    Text(shoe.wearStatus.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color(hex: shoe.wearStatus.color))
                }
            }
            
            // Mileage progress
            VStack(spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                            .frame(height: 12)
                        
                        RoundedRectangle(cornerRadius: 6)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(hex: shoe.wearStatus.color),
                                        Color(hex: shoe.wearStatus.color).opacity(0.7)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geometry.size.width * min(shoe.wearPercentage / 100, 1), height: 12)
                    }
                }
                .frame(height: 12)
                
                HStack {
                    Text(String(format: "%.1f km logged", shoe.totalMileage))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Spacer()
                    
                    Text(String(format: "%.0f km remaining", shoe.remainingMileage))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: shoe.wearStatus.color))
                }
            }
            
            // Shoe stats
            HStack(spacing: 0) {
                shoeStatItem(label: "Runs", value: "\(shoe.runs.count)", icon: "figure.run")
                Divider().frame(height: 24)
                shoeStatItem(label: "Age", value: shoeAge(shoe.purchaseDate), icon: "calendar")
                Divider().frame(height: 24)
                shoeStatItem(label: "Target", value: "\(Int(shoe.targetMileage)) km", icon: "flag.fill")
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func shoeStatItem(label: String, value: String, icon: String) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9))
                    .foregroundColor(secondaryAccent)
                Text(value)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func shoeAge(_ date: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days < 30 { return "\(days)d" }
        if days < 365 { return "\(days / 30)mo" }
        return "\(days / 365)yr"
    }
    
    private var emptyShoesState: some View {
        VStack(spacing: 16) {
            Image(systemName: "shoe.2")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
            
            VStack(spacing: 4) {
                Text("No shoes tracked")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                
                Text("Add your running shoes to track mileage")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(40)
        .background(cardBackground)
    }
    
    // MARK: - Recovery Tab
    private var recoveryTab: some View {
        VStack(spacing: 20) {
            // Readiness Score
            readinessScoreCard
            
            // Recovery Status
            if let advice = featuresService.recoveryAdvice {
                recoveryStatusCard(advice)
                
                // Suggested Workout
                if let workout = advice.suggestedWorkout {
                    suggestedWorkoutCard(workout)
                }
                
                // Recovery Tips
                recoveryTipsCard(advice.recoveryTips)
            }
        }
        .padding(.horizontal, 20)
    }
    
    private var readinessScoreCard: some View {
        VStack(spacing: 20) {
            Text("Recovery Readiness")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            ZStack {
                // Background circle
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(hex: "EF4444").opacity(0.3),
                                Color(hex: "F59E0B").opacity(0.3),
                                Color(hex: "10B981").opacity(0.3)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 16
                    )
                    .frame(width: 160, height: 160)
                
                // Progress arc
                Circle()
                    .trim(from: 0, to: featuresService.readinessScore / 100)
                    .stroke(
                        AngularGradient(
                            colors: [
                                Color(hex: featuresService.recoveryAdvice?.status.color ?? "10B981"),
                                Color(hex: featuresService.recoveryAdvice?.status.color ?? "10B981").opacity(0.6)
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .frame(width: 160, height: 160)
                    .rotationEffect(.degrees(-90))
                
                VStack(spacing: 4) {
                    Text("\(Int(featuresService.readinessScore))")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text(featuresService.recoveryAdvice?.status.rawValue ?? "Calculating...")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: featuresService.recoveryAdvice?.status.color ?? "6B7280"))
                }
            }
            
            // Quick metrics
            if let advice = featuresService.recoveryAdvice {
                HStack(spacing: 20) {
                    if let hrv = advice.hrv {
                        recoveryMetricItem(icon: "waveform.path.ecg", label: "HRV", value: String(format: "%.0f ms", hrv))
                    }
                    if let rhr = advice.restingHR {
                        recoveryMetricItem(icon: "heart.fill", label: "RHR", value: "\(rhr) bpm")
                    }
                    recoveryMetricItem(icon: "battery.50", label: "Fatigue", value: advice.fatigueLevel.rawValue)
                }
            }
        }
        .padding(24)
        .background(cardBackground)
    }
    
    private func recoveryMetricItem(icon: String, label: String, value: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(secondaryAccent)
            
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func recoveryStatusCard(_ advice: RecoveryAdvice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: advice.status.icon)
                    .font(.system(size: 18))
                    .foregroundColor(Color(hex: advice.status.color))
                
                Text("Recommendation")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Text(advice.recommendation)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
                .lineSpacing(4)
            
            HStack {
                Image(systemName: "clock.fill")
                    .font(.system(size: 11))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                
                Text("Full recovery: \(advice.estimatedFullRecovery.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func suggestedWorkoutCard(_ workout: RecoveryAdvice.SuggestedWorkout) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "figure.run")
                    .foregroundColor(accentColor)
                Text("Suggested Today")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(workout.type)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(accentColor)
                    
                    Text("\(workout.duration) min • \(workout.intensity)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                Spacer()
                
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 28))
                    .foregroundColor(accentColor)
            }
            
            Text(workout.description)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(accentColor.opacity(0.3), lineWidth: 1)
                )
        )
    }
    
    private func recoveryTipsCard(_ tips: [RecoveryAdvice.RecoveryTip]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recovery Tips")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            ForEach(tips.sorted(by: { $0.priority.rawValue < $1.priority.rawValue })) { tip in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: tip.icon)
                        .font(.system(size: 14))
                        .foregroundColor(tip.priority == .high ? warningColor : secondaryAccent)
                        .frame(width: 24)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tip.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        Text(tip.description)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    // MARK: - Trends Tab
    private var trendsTab: some View {
        VStack(spacing: 20) {
            // Timeframe picker
            trendTimeframePicker
            
            // Trend cards
            ForEach(featuresService.runTrends) { trend in
                trendCard(trend)
            }
        }
        .padding(.horizontal, 20)
    }
    
    private var trendTimeframePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RunTrend.TrendTimeframe.allCases, id: \.self) { timeframe in
                    Button {
                        withAnimation {
                            featuresService.selectedTrendTimeframe = timeframe
                        }
                    } label: {
                        Text(timeframe.rawValue)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(featuresService.selectedTrendTimeframe == timeframe ? .white : (colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B")))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule()
                                    .fill(featuresService.selectedTrendTimeframe == timeframe ? secondaryAccent : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white))
                            )
                    }
                }
            }
        }
    }
    
    private func trendCard(_ trend: RunTrend) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: trend.metric.icon)
                    .font(.system(size: 14))
                    .foregroundColor(secondaryAccent)
                
                Text(trend.metric.rawValue)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                HStack(spacing: 4) {
                    Image(systemName: trend.trend.icon)
                        .font(.system(size: 10, weight: .bold))
                    Text(String(format: "%.1f%%", abs(trend.percentageChange)))
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Color(hex: trend.trend.color))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color(hex: trend.trend.color).opacity(0.15))
                )
            }
            
            // Mini sparkline chart
            if !trend.dataPoints.isEmpty {
                trendSparkline(trend)
            }
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Current")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Text(formatTrendValue(trend.currentValue, metric: trend.metric))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                VStack(alignment: .center, spacing: 2) {
                    Text("Average")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Text(formatTrendValue(trend.averageValue, metric: trend.metric))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "6B6B6B"))
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Previous")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Text(formatTrendValue(trend.previousValue, metric: trend.metric))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "9CA3AF"))
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func trendSparkline(_ trend: RunTrend) -> some View {
        GeometryReader { geometry in
            let data = trend.dataPoints.map { $0.value }
            let maxValue = data.max() ?? 1
            let minValue = data.min() ?? 0
            let range = maxValue - minValue > 0 ? maxValue - minValue : 1
            
            Path { path in
                for (index, value) in data.enumerated() {
                    let x = CGFloat(index) / CGFloat(max(data.count - 1, 1)) * geometry.size.width
                    let y = (1 - CGFloat((value - minValue) / range)) * geometry.size.height
                    
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(
                LinearGradient(
                    colors: [secondaryAccent, secondaryAccent.opacity(0.5)],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(height: 50)
    }
    
    private func formatTrendValue(_ value: Double, metric: RunTrend.TrendMetric) -> String {
        switch metric {
        case .distance:
            return String(format: "%.1f km", value)
        case .pace:
            let minutes = Int(value) / 60
            let seconds = Int(value) % 60
            return String(format: "%d:%02d /km", minutes, seconds)
        case .duration:
            return String(format: "%.0f min", value)
        case .heartRate:
            return String(format: "%.0f bpm", value)
        case .cadence:
            return String(format: "%.0f spm", value)
        case .elevation:
            return String(format: "%.0f m", value)
        case .trainingLoad:
            return String(format: "%.0f", value)
        case .vo2Max:
            return String(format: "%.1f", value)
        }
    }
    
    // MARK: - Achievements Tab
    private var achievementsTab: some View {
        VStack(spacing: 20) {
            // Points summary
            achievementPointsCard
            
            // Recent achievements
            if !featuresService.recentAchievements.isEmpty {
                recentAchievementsSection
            }
            
            // Achievement categories
            ForEach(RunningAchievement.AchievementCategory.allCases, id: \.self) { category in
                achievementCategorySection(category)
            }

            // Streak + Challenges
            streakCard
            activeChallengesSection
            if !featuresService.completedChallenges.isEmpty {
                completedChallengesSection
            }
        }
        .padding(.horizontal, 20)
    }
    
    private var achievementPointsCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text("Total Points")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                
                Text("\(featuresService.totalPoints.formatted())")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundColor(warningColor)
            }
            
            Spacer()
            
            // Badge count
            VStack(alignment: .trailing, spacing: 6) {
                let unlockedCount = featuresService.achievements.filter { $0.isUnlocked }.count
                
                Text("\(unlockedCount)/\(featuresService.achievements.count)")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("Badges Earned")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            warningColor.opacity(colorScheme == .dark ? 0.15 : 0.1),
                            colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(warningColor.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    private var recentAchievementsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundColor(warningColor)
                Text("Recently Earned")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(featuresService.recentAchievements) { achievement in
                        recentAchievementCard(achievement)
                    }
                }
            }
        }
    }
    
    private func recentAchievementCard(_ achievement: RunningAchievement) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(hex: achievement.tier.color).opacity(0.2))
                    .frame(width: 60, height: 60)
                
                Image(systemName: achievement.icon)
                    .font(.system(size: 24))
                    .foregroundColor(Color(hex: achievement.tier.color))
            }
            
            Text(achievement.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .lineLimit(1)
            
            Text("+\(achievement.points)")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(warningColor)
        }
        .frame(width: 90)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func achievementCategorySection(_ category: RunningAchievement.AchievementCategory) -> some View {
        let categoryAchievements = featuresService.achievements.filter { $0.category == category }
        guard !categoryAchievements.isEmpty else { return AnyView(EmptyView()) }
        
        return AnyView(
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: category.icon)
                        .foregroundColor(secondaryAccent)
                    Text(category.rawValue)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Spacer()
                    
                    let earned = categoryAchievements.filter { $0.isUnlocked }.count
                    Text("\(earned)/\(categoryAchievements.count)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(categoryAchievements) { achievement in
                        achievementBadge(achievement)
                    }
                }
            }
            .padding(18)
            .background(cardBackground)
        )
    }
    
    private func achievementBadge(_ achievement: RunningAchievement) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(achievement.isUnlocked ? Color(hex: achievement.tier.color).opacity(0.2) : (colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F3F4F6")))
                    .frame(width: 50, height: 50)
                
                Image(systemName: achievement.icon)
                    .font(.system(size: 20))
                    .foregroundColor(achievement.isUnlocked ? Color(hex: achievement.tier.color) : (colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB")))
                
                if !achievement.isUnlocked {
                    // Progress ring
                    Circle()
                        .trim(from: 0, to: achievement.progress)
                        .stroke(secondaryAccent.opacity(0.5), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 50, height: 50)
                        .rotationEffect(.degrees(-90))
                }
            }
            
            Text(achievement.name)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(achievement.isUnlocked ? (colorScheme == .dark ? .white : Color(hex: "1A1A1A")) : (colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF")))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Analytics Tab
    private var analyticsTab: some View {
        VStack(spacing: 20) {
            // Race Predictions
            if let predictions = advancedService.racePredictor {
                racePredictionsCard(predictions)
            }
            
            // Monthly Summary
            if let monthly = advancedService.monthlyAnalytics {
                monthlySummaryCard(monthly)
            }
            
            // Training Load Details
            if let load = advancedService.trainingLoad {
                trainingLoadDetailsCard(load)
            }
        }
        .padding(.horizontal, 20)
    }
    
    private func racePredictionsCard(_ predictions: RacePredictions) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "stopwatch.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(warningColor)
                
                Text("Race Predictions")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(Int(predictions.confidence))% confidence")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                racePredictionItem(distance: "5K", time: predictions.formattedTime(predictions.fiveK))
                racePredictionItem(distance: "10K", time: predictions.formattedTime(predictions.tenK))
                racePredictionItem(distance: "Half", time: predictions.formattedTime(predictions.halfMarathon))
                racePredictionItem(distance: "Marathon", time: predictions.formattedTime(predictions.marathon))
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func racePredictionItem(distance: String, time: String) -> some View {
        VStack(spacing: 6) {
            Text(distance)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            Text(time)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F3F4F6"))
        )
    }
    
    private func monthlySummaryCard(_ monthly: MonthlyRunningAnalytics) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("This Month")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                HStack(spacing: 4) {
                    Image(systemName: monthly.distanceTrend >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                    
                    Text("\(String(format: "%.0f", abs(monthly.distanceTrend)))%")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(monthly.distanceTrend >= 0 ? accentColor : dangerColor)
            }
            
            HStack(spacing: 20) {
                monthlyStatItem(label: "Distance", value: String(format: "%.1f km", monthly.totalDistance))
                monthlyStatItem(label: "Runs", value: "\(monthly.totalRuns)")
                monthlyStatItem(label: "Time", value: monthly.formattedDuration)
            }
            
            // Weekly breakdown chart
            VStack(alignment: .leading, spacing: 8) {
                Text("Weekly Breakdown")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                
                weeklyBreakdownBars(monthly.weeklyTotals)
            }
            
            // Consistency score
            HStack {
                Text("Consistency Score")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                
                Spacer()
                
                HStack(spacing: 6) {
                    Text("\(Int(monthly.consistencyScore))%")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(accentColor)
                    
                    Image(systemName: consistencyIcon(monthly.consistencyScore))
                        .font(.system(size: 12))
                        .foregroundColor(accentColor)
                }
            }
            .padding(.top, 8)
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func monthlyStatItem(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func weeklyBreakdownBars(_ weeklyTotals: [Double]) -> some View {
        let maxWeekly = weeklyTotals.max() ?? 1
        
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(0..<min(5, weeklyTotals.count), id: \.self) { index in
                VStack(spacing: 4) {
                    Text(String(format: "%.0f", weeklyTotals[index]))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(accentColor.opacity(weeklyTotals[index] > 0 ? 1 : 0.2))
                        .frame(height: max(4, CGFloat(weeklyTotals[index] / maxWeekly) * 40))
                    
                    Text("W\(index + 1)")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
    
    private func consistencyIcon(_ score: Double) -> String {
        switch score {
        case 80...100: return "checkmark.seal.fill"
        case 60..<80: return "star.fill"
        case 40..<60: return "hand.thumbsup.fill"
        default: return "arrow.up.circle"
        }
    }
    
    private func trainingLoadDetailsCard(_ load: TrainingLoadAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Training Load Analysis")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            // Load metrics
            HStack(spacing: 16) {
                loadMetricItem(label: "Acute (7d)", value: Int(load.acuteLoad), color: dangerColor)
                loadMetricItem(label: "Chronic (28d)", value: Int(load.chronicLoad), color: secondaryAccent)
                loadMetricItem(label: "Balance", value: Int(load.trainingBalance), color: accentColor, showSign: true)
            }
            
            // AC Ratio gauge
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Acute:Chronic Ratio")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    
                    Spacer()
                    
                    Text(String(format: "%.2f", load.acuteChronicRatio))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(hex: load.status.color))
                }
                
                // Ratio gauge
                acRatioGauge(ratio: load.acuteChronicRatio)
            }
            
            // Recommendation
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 14))
                    .foregroundColor(warningColor)
                
                Text(load.recommendation)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(warningColor.opacity(0.1))
            )
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func loadMetricItem(label: String, value: Int, color: Color, showSign: Bool = false) -> some View {
        VStack(spacing: 4) {
            Text(showSign && value >= 0 ? "+\(value)" : "\(value)")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(color)
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func acRatioGauge(ratio: Double) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let position = min(max(ratio / 2.0, 0), 1) * width
            
            ZStack(alignment: .leading) {
                // Background gradient
                LinearGradient(
                    colors: [
                        Color(hex: "3B82F6"), // Undertraining
                        Color(hex: "10B981"), // Optimal
                        Color(hex: "F59E0B"), // Overreaching
                        Color(hex: "EF4444")  // Overtraining
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 8)
                .cornerRadius(4)
                
                // Optimal zone indicator
                RoundedRectangle(cornerRadius: 2)
                    .stroke(Color.white, lineWidth: 2)
                    .frame(width: width * 0.25, height: 12)
                    .offset(x: width * 0.4)
                
                // Current position indicator
                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 1)
                    .offset(x: position - 8)
            }
        }
        .frame(height: 16)
    }
    
    // MARK: - Training Tab
    private var trainingTab: some View {
        VStack(spacing: 20) {
            // Fitness Profile
            if let profile = advancedService.fitnessProfile {
                fitnessProfileCard(profile)
            }
            
            // Training Plan
            trainingPlanSection
        }
        .padding(.horizontal, 20)
    }
    
    private func fitnessProfileCard(_ profile: RunnerFitnessProfile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Fitness Profile")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text(profile.fitnessLevel.rawValue)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: profile.fitnessLevel.color))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color(hex: profile.fitnessLevel.color).opacity(0.15))
                    )
            }
            
            HStack(spacing: 20) {
                profileMetric(label: "VO₂ Max", value: String(format: "%.1f", profile.vo2MaxEstimate), unit: "ml/kg/min")
                profileMetric(label: "Running Age", value: "\(profile.runningAge)", unit: "years")
                profileMetric(label: "Longest Run", value: String(format: "%.1f", profile.longestRunEver), unit: "km")
            }
            
            // Strengths
            if !profile.strengths.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your Strengths")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    HStack(spacing: 8) {
                        ForEach(profile.strengths, id: \.self) { strength in
                            Text(strength.rawValue)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(accentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(accentColor.opacity(0.12))
                                )
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func profileMetric(label: String, value: String, unit: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(unit)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private var trainingPlanSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("This Week's Plan")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Button {
                    showingGoalEditor = true
                } label: {
                    Text("Customize")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(accentColor)
                }
            }
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(runningService.weeklyPlan) { plannedRun in
                        trainingDayCard(plannedRun)
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func trainingDayCard(_ run: PlannedRun) -> some View {
        let runTypeColor = Color(hex: run.type.color)
        
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(run.day.prefix(3)))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                
                Spacer()
                
                if run.isCompleted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(accentColor)
                        .font(.system(size: 14))
                }
            }
            
            Text(run.type.rawValue)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(runTypeColor)
            
            Text(run.description)
                .font(.system(size: 10, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                .lineLimit(2)
            
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 9))
                Text("\(run.duration) min")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .padding(14)
        .frame(width: 120)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(runTypeColor.opacity(0.3), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Records Tab
    private var recordsTab: some View {
        VStack(spacing: 20) {
            // Personal Bests
            personalBestsSection
        }
        .padding(.horizontal, 20)
    }
    
    private var personalBestsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(warningColor)
                
                Text("Personal Bests")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            if advancedService.personalBests.isEmpty {
                emptyPRsState
            } else {
                VStack(spacing: 10) {
                    ForEach(advancedService.personalBests) { pr in
                        prRowCard(pr)
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func prRowCard(_ pr: PersonalBest) -> some View {
            HStack(spacing: 14) {
                ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(warningColor.opacity(0.15))
                        .frame(width: 44, height: 44)
                    
                Image(systemName: "trophy.fill")
                    .font(.system(size: 16))
                    .foregroundColor(warningColor)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                Text(pr.displayName)
                    .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                Text(pr.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                Text(pr.formattedTime)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundColor(accentColor)
                
                Text("\(pr.formattedPace) /km")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
        }
        .padding(12)
            .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F9FAFB"))
        )
    }
    
    private var emptyPRsState: some View {
                HStack(spacing: 14) {
                    Image(systemName: "trophy")
                        .font(.system(size: 20))
                .foregroundColor(warningColor.opacity(0.5))
                    
                    Text("Complete more runs to earn PRs!")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    // MARK: - Running Form Tab
    private var runningFormTab: some View {
        VStack(spacing: 20) {
            // Show latest form metrics from HealthKit
            if let latestMetrics = advancedService.latestFormMetrics, latestMetrics.hasData {
                latestFormMetricsCard(latestMetrics)
            }
            
            // Show form analysis and score
            if let formAnalysis = advancedService.runningFormScore {
                runningFormAnalysisCard(formAnalysis)
            } else if advancedService.latestFormMetrics == nil || !(advancedService.latestFormMetrics?.hasData ?? false) {
                noFormDataCard
            }
        }
        .padding(.horizontal, 20)
        .onAppear {
            // Refresh form data when tab appears
            Task {
                await advancedService.refreshAllData()
            }
        }
    }
    
    private func latestFormMetricsCard(_ metrics: RunningFormMetrics) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "figure.run.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(secondaryAccent)
                
                Text("Latest Running Metrics")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("from Apple Health")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                if let stride = metrics.strideLength {
                    formMetricCard(icon: "ruler", label: "Stride", value: String(format: "%.2f m", stride), color: secondaryAccent)
                }
                if let gct = metrics.groundContactTime {
                    formMetricCard(icon: "timer", label: "Ground Contact", value: String(format: "%.0f ms", gct), color: accentColor)
                }
                if let vo = metrics.verticalOscillation {
                    formMetricCard(icon: "arrow.up.arrow.down", label: "Vert. Osc.", value: String(format: "%.1f cm", vo), color: warningColor)
                }
                if let cadence = metrics.cadence {
                    formMetricCard(icon: "metronome", label: "Cadence", value: String(format: "%.0f spm", cadence), color: Color(hex: "8B5CF6"))
                }
                if let power = metrics.runningPower {
                    formMetricCard(icon: "bolt.fill", label: "Power", value: String(format: "%.0f W", power), color: dangerColor)
                }
                if let speed = metrics.runningSpeed {
                    let paceSecondsPerKm = speed > 0 ? 1000.0 / speed : 0
                    let minutes = Int(paceSecondsPerKm) / 60
                    let seconds = Int(paceSecondsPerKm) % 60
                    formMetricCard(icon: "speedometer", label: "Pace", value: String(format: "%d:%02d /km", minutes, seconds), color: accentColor)
                }
                
                if let stepLen = metrics.stepLength {
                    formMetricCard(icon: "shoeprints.fill", label: "Step Length", value: String(format: "%.2f m", stepLen), color: secondaryAccent)
                }
                
                if let vRatio = metrics.verticalRatio {
                    formMetricCard(icon: "chart.bar.fill", label: "Vertical Ratio", value: String(format: "%.1f%%", vRatio), color: warningColor)
                }
                
                if let asym = metrics.asymmetryPercentage {
                    formMetricCard(icon: "arrow.left.and.right", label: "Asymmetry", value: String(format: "%.1f%%", asym), color: dangerColor)
                }
                
                if let gctBal = metrics.groundContactTimeBalance {
                    formMetricCard(icon: "figure.walk", label: "GCT Balance", value: String(format: "%.1f%%", gctBal), color: accentColor)
                }
                
                if let ds = metrics.doubleSupportPercentage {
                    formMetricCard(icon: "figure.walk.motion", label: "Double Support", value: String(format: "%.1f%%", ds), color: Color(hex: "8B5CF6"))
                }
                
                if let recovery = metrics.cardioRecovery1Min {
                    formMetricCard(icon: "heart.slash.fill", label: "Recovery (1m)", value: String(format: "%.0f bpm", recovery), color: dangerColor)
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func formMetricCard(icon: String, label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F9FAFB"))
        )
    }
    
    private func runningFormAnalysisCard(_ analysis: RunningFormAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            // Overall Score
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Running Form Score")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("Based on Apple Watch data")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                Spacer()
                
                ZStack {
                    Circle()
                        .stroke(accentColor.opacity(0.15), lineWidth: 6)
                        .frame(width: 70, height: 70)
                    
                    Circle()
                        .trim(from: 0, to: analysis.overallScore / 100)
                        .stroke(accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .frame(width: 70, height: 70)
                        .rotationEffect(.degrees(-90))
                    
                    Text("\(Int(analysis.overallScore))")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
            }
            
            Divider()
                .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
            
            // Metrics
            VStack(spacing: 14) {
                formMetricRow(
                    icon: "ruler",
                    label: "Stride Length",
                    value: String(format: "%.2f m", analysis.strideLength),
                    rating: analysis.strideLengthRating
                )
                
                formMetricRow(
                    icon: "timer",
                    label: "Ground Contact",
                    value: String(format: "%.0f ms", analysis.groundContactTime),
                    rating: analysis.groundContactRating
                )
                
                formMetricRow(
                    icon: "arrow.up.arrow.down",
                    label: "Vertical Oscillation",
                    value: String(format: "%.1f cm", analysis.verticalOscillation),
                    rating: analysis.verticalOscillationRating
                )
                
                formMetricRow(
                    icon: "metronome",
                    label: "Cadence",
                    value: String(format: "%.0f spm", analysis.cadence),
                    rating: analysis.cadenceRating
                )
            }
            
            // Improvement suggestions
            if !analysis.improvements.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Areas for Improvement")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
                    ForEach(analysis.improvements, id: \.self) { improvement in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "lightbulb.fill")
                                .font(.system(size: 12))
                                .foregroundColor(warningColor)
                            
                            Text(improvement)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                        }
                    }
        }
        .padding(14)
        .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(warningColor.opacity(0.08))
                )
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func formMetricRow(icon: String, label: String, value: String, rating: MetricRating) -> some View {
        HStack {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundColor(secondaryAccent)
                    .frame(width: 24)
                
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
            }
            
            Spacer()
            
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(rating.rawValue)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Color(hex: rating.color))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color(hex: rating.color).opacity(0.15))
                )
        }
    }
    
    private var noFormDataCard: some View {
        VStack(spacing: 20) {
            Image(systemName: "figure.run.circle")
                .font(.system(size: 56, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
            
            VStack(spacing: 8) {
                Text("No Running Dynamics Data")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "374151"))
                
                Text("Complete outdoor runs with your Apple Watch to collect running form data")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B7280"))
                    .multilineTextAlignment(.center)
            }
            
            // Requirements list
            VStack(alignment: .leading, spacing: 10) {
                requirementRow(icon: "applewatch", text: "Apple Watch Series 4 or later", isMet: true)
                requirementRow(icon: "location.fill", text: "Outdoor running workout", isMet: true)
                requirementRow(icon: "figure.run", text: "Complete at least one run", isMet: false)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F3F4F6"))
            )
            
            // Refresh button
            Button {
                Task {
                    await advancedService.refreshAllData()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Refresh Data")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(
                    Capsule()
                        .fill(accentColor)
                )
            }
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(cardBackground)
    }
    
    private func requirementRow(icon: String, text: String, isMet: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(isMet ? accentColor : (colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF")))
                .frame(width: 20)
            
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
            
            Spacer()
            
            Image(systemName: isMet ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(isMet ? accentColor : (colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB")))
        }
    }
    
    // MARK: - Helpers
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04),
                            lineWidth: 1
                        )
                )
            .shadow(
                color: colorScheme == .dark ? .clear : .black.opacity(0.04),
                radius: 12, x: 0, y: 4
            )
    }
    
    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
            
            VStack(spacing: 16) {
                ProgressView()
                    .scaleEffect(1.2)
                    .tint(accentColor)
                
                Text("Loading analytics...")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(.ultraThinMaterial)
            )
        }
    }
    
    private func formatPace(_ pace: Double) -> String {
        guard pace > 0 else { return "--:--" }
        let minutes = Int(pace) / 60
        let seconds = Int(pace) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    private func formatRelativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
    
}

// MARK: - Tab Enum
enum RunningTab: String, CaseIterable {
    case overview = "Overview"
    case together = "Together"
    case achievements = "Achievements"
    case insights = "Insights"
    case gear = "Gear"
    
    var icon: String {
        switch self {
        case .overview: return "chart.bar.fill"
        case .together: return "person.2.fill"
        case .achievements: return "trophy.fill"
        case .insights: return "sparkles"
        case .gear: return "shoe.fill"
        }
    }
}

// MARK: - Settings Sheet
struct RunningSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var service: AdvancedRunningService
    @ObservedObject var userProfile = UserProfileManager.shared
    
    @State private var maxHR: Double
    @State private var restingHR: Double
    @State private var vo2Max: Double
    @State private var weight: Double
    @State private var height: Double
    @State private var weeklyGoal: Double
    
    private let accentColor = Color(hex: "10B981")
    private let secondaryColor = Color(hex: "3B82F6")
    
    init(service: AdvancedRunningService) {
        self.service = service
        _maxHR = State(initialValue: Double(service.maxHeartRate))
        _restingHR = State(initialValue: Double(service.restingHeartRate))
        _vo2Max = State(initialValue: service.vo2Max)
        _weight = State(initialValue: service.weight)
        _height = State(initialValue: service.height)
        _weeklyGoal = State(initialValue: service.weeklyGoalKm)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Profile Summary from HealthKit
                        profileSummarySection
                        
                        // Heart Rate Settings
                        settingsSection(title: "Heart Rate Zones") {
                            sliderSetting(label: "Max Heart Rate", value: $maxHR, range: 150...220, unit: "bpm", info: maxHRInfo)
                            sliderSetting(label: "Resting Heart Rate", value: $restingHR, range: 40...100, unit: "bpm", info: restingHRInfo)
                        }
                        
                        // Body Metrics
                        settingsSection(title: "Body Metrics") {
                            sliderSetting(label: "Weight", value: $weight, range: 40...150, unit: "kg", info: nil)
                            sliderSetting(label: "Height", value: $height, range: 140...220, unit: "cm", info: nil)
                            sliderSetting(label: "VO₂ Max Estimate", value: $vo2Max, range: 20...80, unit: "ml/kg/min", info: vo2MaxInfo)
                        }
                        
                        // Training Goals
                        settingsSection(title: "Training Goals") {
                            sliderSetting(label: "Weekly Distance Goal", value: $weeklyGoal, range: 5...150, unit: "km", info: nil)
                        }
                        
                        // Sync button
                        syncFromHealthKitButton
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Running Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        service.updateSettings(
                            maxHR: Int(maxHR),
                            restingHR: Int(restingHR),
                            vo2: vo2Max,
                            weight: weight,
                            height: height,
                            weeklyGoal: weeklyGoal
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(accentColor)
                }
            }
        }
    }
    
    // MARK: - Profile Summary
    private var profileSummarySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "person.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(secondaryColor)
                
                Text("Your Profile")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if userProfile.isLoaded {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                        Text("Synced from Health")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundColor(accentColor)
                }
            }
            
            HStack(spacing: 16) {
                profileItem(label: "Age", value: userProfile.displayAge, icon: "calendar")
                profileItem(label: "Gender", value: userProfile.genderString, icon: "person")
                profileItem(label: "BMI", value: userProfile.displayBMI, icon: "chart.bar")
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func profileItem(label: String, value: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(secondaryColor)
            
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Info Texts
    private var maxHRInfo: String? {
        if let age = userProfile.age {
            return "Calculated from age: 208 - (0.7 × \(age)) = \(userProfile.maxHeartRate) bpm"
        }
        return "Set your age in Apple Health for automatic calculation"
    }
    
    private var restingHRInfo: String? {
        if userProfile.restingHeartRate != nil {
            return "From Apple Watch measurements"
        }
        return nil
    }
    
    private var vo2MaxInfo: String? {
        if userProfile.vo2Max != nil {
            return "Estimated from your recent runs"
        }
        return nil
    }
    
    // MARK: - Sync Button
    private var syncFromHealthKitButton: some View {
        Button {
            Task {
                await service.resyncFromHealthKit()
                // Update local state
                maxHR = Double(service.maxHeartRate)
                restingHR = Double(service.restingHeartRate)
                vo2Max = service.vo2Max
                weight = service.weight
                height = service.height
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 14, weight: .semibold))
                Text("Sync from Apple Health")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(secondaryColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(secondaryColor.opacity(0.5), lineWidth: 1)
            )
        }
    }
    
    private func settingsSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            VStack(spacing: 20) {
                content()
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
        }
    }
    
    private func sliderSetting(label: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String, info: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(label)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                
                Spacer()
                
                Text("\(Int(value.wrappedValue)) \(unit)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(accentColor)
            }
            
            Slider(value: value, in: range, step: 1)
                .tint(accentColor)
            
            if let info = info {
                Text(info)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
        }
    }
}

// MARK: - Advanced Run Detail View (Professional Enhanced)
struct AdvancedRunDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let run: AdvancedRunData
    let service: AdvancedRunningService
    @ObservedObject var featuresService: RunningFeaturesService
    
    @State private var selectedDetailTab: DetailTab = .summary
    @State private var showingShoePicker = false
    @State private var selectedShoeIds: Set<UUID> = []
    @State private var shareImage: UIImage?
    @State private var metricSeries: RunMetricSeries?
    
    private let accentColor = Color(hex: "10B981")
    private let secondaryColor = Color(hex: "3B82F6")
    
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.04), radius: 12, x: 0, y: 4)
    }
    
    // MARK: - Physiological Intensity (matches recent runs list)
    
    /// Determines intensity from dominant HR zone (time-in-zone) or avg HR using HRR zones
    private var dominantZone: Int {
        // First try dominant zone from time-in-zone data
        if let dominant = run.heartRateZones.filter({ $0.duration > 0 }).max(by: { $0.duration < $1.duration }) {
            return dominant.zone
        }
        
        // Fallback to avg HR using HRR-based zones
        if run.avgHeartRate > 0 {
            let zones = UserProfileManager.shared.getHeartRateZones()
            return zones.zoneFor(heartRate: run.avgHeartRate)
        }
        
        return 0
    }
    
    private var intensityLabel: String {
        switch dominantZone {
        case 1: return "Recovery"
        case 2: return "Aerobic Base"
        case 3: return "Tempo"
        case 4: return "Threshold"
        case 5: return "VO2 Max"
        default: return "Unknown"
        }
    }
    
    private var intensityColor: Color {
        switch dominantZone {
        case 1: return Color(hex: "6EE7B7")
        case 2: return Color(hex: "34D399")
        case 3: return Color(hex: "FBBF24")
        case 4: return Color(hex: "F97316")
        case 5: return Color(hex: "EF4444")
        default: return Color(hex: "9CA3AF")
        }
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                // Background
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7"))
                    .ignoresSafeArea()
                
                GeometryReader { geo in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            // Immersive Map Hero (if route exists)
                            if !run.routePoints.isEmpty {
                                immersiveMapHero
                            }
                            
                            // Floating Summary Card
                            summaryOverlayCard
                                .padding(.top, run.routePoints.isEmpty ? 16 : -70)
                                .zIndex(1)
                            
                            // Main content with proper spacing
                            VStack(spacing: 16) {
                                // Heart Rate Overview (always show if we have HR data)
                                if run.avgHeartRate > 0 {
                                    heartRateOverviewCard
                                }
                                
                                // Tab Selector
                                detailTabSelector
                                
                                // Tab Content
                                detailTabContent
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 20)
                            .padding(.bottom, 50)
                        }
                        .frame(width: geo.size.width, alignment: .center)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(accentColor)
                }
            }
        }
        .onAppear {
            selectedShoeIds = Set(featuresService.shoeIds(for: run.id))
        }
        .task {
            if metricSeries == nil {
                metricSeries = await service.loadMetricSeries(for: run)
            }
        }
        .sheet(isPresented: $showingShoePicker) {
            RunShoePickerSheet(
                runId: run.id,
                shoes: featuresService.shoes.filter { !$0.isRetired },
                selectedShoeIds: $selectedShoeIds
            ) { ids in
                featuresService.setShoes(for: run.id, shoeIds: ids)
            }
        }
    }
    
    // MARK: - Immersive Map Hero (Enhanced)
    private var immersiveMapHero: some View {
        ZStack(alignment: .top) {
            // Pace-colored map if we have splits, otherwise basic route
            Group {
                if !run.splits.isEmpty {
                    PaceColoredRouteMap(points: run.routePoints, splits: run.splits)
                } else {
                    RouteMapView(points: run.routePoints, strokeColor: accentColor)
                }
            }
            .frame(height: 340)
            .frame(maxWidth: .infinity)
                .overlay(
                    // Gradient overlay for depth
                    LinearGradient(
                        colors: [
                            .clear,
                            (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")).opacity(0.6),
                            (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7"))
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    VStack {
                        Spacer()
                        HStack {
                            // Start marker with pulse effect
                            HStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: "10B981").opacity(0.3))
                                        .frame(width: 16, height: 16)
                                    Circle()
                                        .fill(Color(hex: "10B981"))
                                        .frame(width: 8, height: 8)
                                }
                                Text("Start")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            
                            Spacer()
                            
                            // Distance badge (prominent)
                            VStack(spacing: 2) {
                                Text(run.formattedDistance)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                Text("Total Distance")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(.white.opacity(0.8))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [accentColor, accentColor.opacity(0.8)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                            )
                            
                            Spacer()
                            
                            // End marker
                            HStack(spacing: 6) {
                                ZStack {
                                    Circle()
                                        .fill(Color(hex: "EF4444").opacity(0.3))
                                        .frame(width: 16, height: 16)
                                    Circle()
                                        .fill(Color(hex: "EF4444"))
                                        .frame(width: 8, height: 8)
                                }
                                Text("Finish")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 90)
                    }
                )
                .clipped()
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Summary Overlay Card (Enhanced)
    private var summaryOverlayCard: some View {
        VStack(spacing: 20) {
            // Run icon with animated ring
            ZStack {
                Circle()
                    .fill(accentColor.opacity(colorScheme == .dark ? 0.15 : 0.1))
                    .frame(width: 80, height: 80)
                Circle()
                    .stroke(accentColor.opacity(0.2), lineWidth: 3)
                    .frame(width: 80, height: 80)
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 80, height: 80)
                    .rotationEffect(.degrees(-90))
                Image(systemName: "figure.run")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundColor(accentColor)
            }
            
            VStack(spacing: 8) {
                Text(run.formattedDistance)
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                HStack(spacing: 10) {
                    Text(run.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    Text(intensityLabel)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(intensityColor)
                        )
                }
            }
            
            // Quick stats row with better separation
            HStack(spacing: 0) {
                summaryStatItem(run.formattedDuration, label: "Duration")
                
                Rectangle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "E5E7EB"))
                    .frame(width: 1, height: 44)
                
                summaryStatItem("\(run.formattedPace) /km", label: "Pace")
                
                Rectangle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "E5E7EB"))
                    .frame(width: 1, height: 44)
                
                summaryStatItem("\(Int(run.calories))", label: "Calories")
            }
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F9FAFB"))
            )
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: "141416") : Color.white)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.3 : 0.1), radius: 24, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.clear, lineWidth: 1)
        )
        .padding(.horizontal, 20)
    }
    
    private func summaryStatItem(_ value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Heart Rate Overview Card (Enhanced)
    private var heartRateOverviewCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "heart.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: "EF4444"))
                
                Text("Heart Rate")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                // Cardio recovery indicator (if available)
                if let recovery = run.cardioRecovery1Min, recovery > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.heart.fill")
                            .font(.system(size: 11))
                        Text("\(Int(recovery)) bpm/min")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(Color(hex: "10B981"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: "10B981").opacity(0.12), in: Capsule())
                }
            }
            
            // HR Stats Grid with better spacing
            HStack(spacing: 10) {
                hrStatBox(value: "\(run.avgHeartRate)", label: "Avg", color: Color(hex: "F59E0B"))
                hrStatBox(value: "\(run.maxHeartRate)", label: "Max", color: Color(hex: "EF4444"))
                hrStatBox(value: "\(run.minHeartRate)", label: "Min", color: Color(hex: "10B981"))
                if run.heartRateVariability > 0 {
                    hrStatBox(value: String(format: "%.0f", run.heartRateVariability), label: "HRV", color: Color(hex: "8B5CF6"))
                }
            }
            
            // HR Zone Summary Bar with improved styling
            if !run.heartRateZones.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Time in Zones")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    GeometryReader { geometry in
                        HStack(spacing: 2) {
                            ForEach(run.heartRateZones) { zone in
                                if zone.percentage > 0 {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color(hex: zone.color))
                                        .frame(width: max(geometry.size.width * zone.percentage / 100, zone.percentage > 0 ? 4 : 0))
                                }
                            }
                        }
                    }
                    .frame(height: 14)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    
                    // Zone legend with better spacing
                    HStack(spacing: 14) {
                        ForEach(run.heartRateZones.filter { $0.percentage > 5 }.prefix(4)) { zone in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color(hex: zone.color))
                                    .frame(width: 8, height: 8)
                                Text("Z\(zone.zone)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func hrStatBox(value: String, label: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(color)
            
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(colorScheme == .dark ? 0.12 : 0.08))
        )
    }
    
    // Legacy hero section removed - using immersive map + summary overlay instead
    
    private func heroStat(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private var detailTabSelector: some View {
        HStack(spacing: 0) {
            ForEach(DetailTab.allCases, id: \.self) { tab in
                Button {
                    // Use minimal animation for snappy tab switching
                    withAnimation(.easeOut(duration: 0.15)) {
                        selectedDetailTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(selectedDetailTab == tab ? accentColor : (colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B")))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            selectedDetailTab == tab
                                ? accentColor.opacity(0.1)
                                : Color.clear
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    
    @ViewBuilder
    private var detailTabContent: some View {
        // Use Group with explicit id to prevent view hierarchy confusion
        // and transaction to disable expensive layout animations
        Group {
            switch selectedDetailTab {
            case .summary:
                summaryContent
            case .heartRate:
                heartRateContent
            case .splits:
                splitsContent
            case .maps:
                mapsContent
            case .dynamics:
                dynamicsContent
            }
        }
        .id(selectedDetailTab) // Stable identity for clean transitions
        .transaction { transaction in
            // Disable animations on heavy content to prevent lag
            transaction.animation = nil
        }
    }
    
    // MARK: - Maps Content (Enhanced Visualizations)
    private var mapsContent: some View {
        VStack(spacing: 16) {
            // Pace-Colored Route Map
            if !run.routePoints.isEmpty && !run.splits.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "map.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(accentColor)
                        Text("Pace Map")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                    
                    PaceColoredRouteMap(points: run.routePoints, splits: run.splits)
                        .frame(height: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(20)
                .background(cardBackground)
            }
            
            // Heart Rate Zone Map
            if !run.routePoints.isEmpty && !run.heartRateSeries.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Color(hex: "EF4444"))
                        Text("Heart Rate Zones Map")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                    
                    HeartRateZoneRouteMap(
                        points: run.routePoints,
                        heartRateSeries: run.heartRateSeries,
                        zones: service.heartRateZones
                    )
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(20)
                .background(cardBackground)
            }
            
            // Empty state if no route
            if run.routePoints.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "map")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB"))
                    Text("No route data available")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    Text("Route data is recorded by your Apple Watch during outdoor runs")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .padding(.horizontal, 20)
                .background(cardBackground)
            }
        }
    }
    
    private var summaryContent: some View {
        VStack(spacing: 14) {
            // Shoes used card
            shoesUsedCard
            
            // Training Effect
            trainingEffectCard

            // Plain-language post-run benefit
            postRunTrainingBenefitCard
            
            // All Stats Grid
            allStatsGrid
            
            // Performance insights
            performanceInsightsCard
            
            // Share Card Preview
            shareCardPreview
        }
    }

    // MARK: - Post-Run Training Benefit
    private var postRunTrainingBenefitCard: some View {
        let summary = trainingBenefitSummary()

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: summary.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(summary.color)

                Text("What This Run Did")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                Text(summary.badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(summary.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(summary.color.opacity(colorScheme == .dark ? 0.2 : 0.12)))
            }

            Text(summary.title)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

            Text(summary.message)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.68) : Color(hex: "4B5563"))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                benefitMiniMetric(
                    icon: "heart.fill",
                    label: "Dominant",
                    value: intensityLabel,
                    color: intensityColor
                )
                benefitMiniMetric(
                    icon: "arrow.up.heart.fill",
                    label: "HR Drift",
                    value: summary.driftText,
                    color: summary.driftColor
                )
                benefitMiniMetric(
                    icon: "flame.fill",
                    label: "Load",
                    value: String(format: "%.0f", run.trainingStress),
                    color: run.trainingStress >= 100 ? Color(hex: "EF4444") : run.trainingStress >= 50 ? Color(hex: "F59E0B") : Color(hex: "3B82F6")
                )
            }

            HStack(spacing: 8) {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(summary.color)
                Text(summary.nextStep)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.75) : Color(hex: "374151"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(summary.color.opacity(colorScheme == .dark ? 0.12 : 0.08))
            )
        }
        .padding(20)
        .background(cardBackground)
    }

    private struct TrainingBenefitSummary {
        let badge: String
        let title: String
        let message: String
        let nextStep: String
        let icon: String
        let color: Color
        let driftText: String
        let driftColor: Color
    }

    private func trainingBenefitSummary() -> TrainingBenefitSummary {
        let drift = localHeartRateDriftPercent()
        let driftText = drift.map { "+\(Int($0.rounded()))%" } ?? "--"
        let driftColor: Color = {
            guard let drift else { return Color(hex: "9CA3AF") }
            if drift < 5 { return Color(hex: "10B981") }
            if drift < 10 { return Color(hex: "F59E0B") }
            return Color(hex: "EF4444")
        }()

        let highDrift = (drift ?? 0) >= 10
        let highLoad = run.trainingStress >= 100

        let badge: String
        let title: String
        let message: String
        let nextStep: String
        let icon: String
        let color: Color

        switch dominantZone {
        case 1:
            badge = "Recovery"
            title = "Recovery and circulation"
            message = "This was light enough to add movement without much stress. It supports blood flow and helps you absorb harder training."
            nextStep = "You can run easy again soon if sleep and resting HR look normal."
            icon = "leaf.fill"
            color = Color(hex: "6EE7B7")
        case 2:
            badge = "Base"
            title = "Aerobic base builder"
            message = highDrift
                ? "The effort targeted aerobic base, but HR drift suggests the duration or pace was a little ambitious today."
                : "This is the bread-and-butter work for heart health: oxygen delivery, mitochondrial density, and sustainable endurance."
            nextStep = highDrift ? "Repeat this at an easier start or slightly shorter duration." : "Keep stacking runs like this; they make faster work more productive."
            icon = "heart.fill"
            color = Color(hex: "10B981")
        case 3:
            badge = "Aerobic"
            title = "Upper aerobic development"
            message = "This sat above easy base work and created a stronger cardiovascular stimulus. Useful, but it needs more recovery than Zone 2."
            nextStep = "Make the next run easy unless readiness is clearly green."
            icon = "lungs.fill"
            color = Color(hex: "FBBF24")
        case 4:
            badge = "Threshold"
            title = "Threshold fitness"
            message = "This challenged your ability to clear lactate and hold a strong effort. It can move performance, but it is not an everyday stimulus."
            nextStep = "Follow with easy running or rest so the adaptation lands."
            icon = "flame.fill"
            color = Color(hex: "F97316")
        case 5:
            badge = "VO2"
            title = "High-intensity stimulus"
            message = "This pushed near maximum aerobic demand. It can improve top-end capacity, but it carries a high recovery cost."
            nextStep = "Plan 24-48 hours of easy work before another hard effort."
            icon = "bolt.heart.fill"
            color = Color(hex: "EF4444")
        default:
            badge = "Logged"
            title = "Training logged"
            message = "Distance, pace, and duration were captured. Add heart-rate data to explain the physiological benefit more clearly."
            nextStep = "Use Apple Watch heart-rate tracking on the next run for richer coaching."
            icon = "figure.run"
            color = Color(hex: "6B7280")
        }

        let adjustedNextStep = highLoad && dominantZone >= 3
            ? "High load day. Prioritize sleep, food, hydration, and easy movement next."
            : nextStep

        return TrainingBenefitSummary(
            badge: badge,
            title: title,
            message: message,
            nextStep: adjustedNextStep,
            icon: icon,
            color: color,
            driftText: driftText,
            driftColor: driftColor
        )
    }

    private func benefitMiniMetric(icon: String, label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)

            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.42) : Color(hex: "9CA3AF"))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F9FAFB"))
        )
    }

    private func localHeartRateDriftPercent() -> Double? {
        let samples = run.heartRateSeries.sorted { $0.t < $1.t }.filter { $0.bpm > 0 }
        guard samples.count >= 6 else {
            if run.maxHeartRate > run.avgHeartRate, run.avgHeartRate > 0 {
                return min(20, max(0, Double(run.maxHeartRate - run.avgHeartRate) / Double(run.avgHeartRate) * 100))
            }
            return nil
        }

        let midpoint = run.duration / 2
        let first = samples.filter { $0.t <= midpoint }
        let second = samples.filter { $0.t > midpoint }
        guard first.count >= 2, second.count >= 2 else { return nil }

        let firstAvg = Double(first.reduce(0) { $0 + $1.bpm }) / Double(first.count)
        let secondAvg = Double(second.reduce(0) { $0 + $1.bpm }) / Double(second.count)
        guard firstAvg > 0 else { return nil }

        return max(0, (secondAvg - firstAvg) / firstAvg * 100)
    }
    
    // MARK: - Share Card Preview
    private var shareCardPreview: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header
            HStack {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "10B981"))
                
                Text("Share Run")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if let image = shareImage {
                    ShareLink(
                        item: Image(uiImage: image),
                        preview: SharePreview("Run Summary", image: Image(uiImage: image))
                    ) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Share")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(Color(hex: "10B981"))
                        )
                    }
                } else {
                    HStack(spacing: 6) {
                        ProgressView()
                            .scaleEffect(0.7)
                        Text("Loading...")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
            }
            
            // Share card preview
            RunSummaryShareCard(run: run, userName: "You")
        }
        .padding(20)
        .background(cardBackground)
        .onAppear { renderShareImage() }
        .onChange(of: run.id) { _ in renderShareImage() }
    }

    private func renderShareImage() {
        let card = RunSummaryShareCard(run: run, userName: "You")
            .frame(width: 340)
            .environment(\.colorScheme, .dark) // Always render in dark mode for sharing
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0 // High quality for sharing
        shareImage = renderer.uiImage
    }
    
    // MARK: - Performance Insights Card
    private var performanceInsightsCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: "F59E0B"))
                
                Text("Performance Insights")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            VStack(spacing: 14) {
                // Running economy insight
                if run.runningEconomy > 0 {
                    insightRow(
                        icon: "gauge.high",
                        title: "Running Economy",
                        value: String(format: "%.1f", run.runningEconomy),
                        description: run.runningEconomy < 180 ? "Excellent efficiency" : run.runningEconomy < 200 ? "Good efficiency" : "Room to improve",
                        color: run.runningEconomy < 180 ? Color(hex: "10B981") : run.runningEconomy < 200 ? Color(hex: "F59E0B") : Color(hex: "EF4444")
                    )
                }
                
                // Fat burn estimate (from HR zones when available)
                if let fat = run.fatBurnEstimate {
                    let detail: String = {
                        if fat.method == .heartRateZones, fat.zone2Minutes > 0 {
                            return "≈ \(fat.formattedCalories) from fat • \(fat.zone2Minutes)m in Zone 2"
                        }
                        return "≈ \(fat.formattedCalories) from fat (\(fat.method.rawValue))"
                    }()
                    
                    insightRow(
                        icon: "drop.fill",
                        title: "Fat Burn",
                        value: fat.formattedGrams,
                        description: detail,
                        color: Color(hex: "F59E0B")
                    )
                }
                
                // Training stress insight
                insightRow(
                    icon: "flame.fill",
                    title: "Training Stress",
                    value: String(format: "%.0f TSS", run.trainingStress),
                    description: run.trainingStress < 50 ? "Light training load" : run.trainingStress < 100 ? "Moderate training load" : "High training load",
                    color: run.trainingStress < 50 ? Color(hex: "3B82F6") : run.trainingStress < 100 ? Color(hex: "F59E0B") : Color(hex: "EF4444")
                )
                
                // Aerobic effect
                if run.aerobicEffect > 0 {
                    insightRow(
                        icon: "lungs.fill",
                        title: "Aerobic Benefit",
                        value: String(format: "%.1f", run.aerobicEffect),
                        description: run.aerobicEffect >= 3.0 ? "Great aerobic workout" : run.aerobicEffect >= 2.0 ? "Maintaining fitness" : "Light aerobic stimulus",
                        color: run.aerobicEffect >= 3.0 ? Color(hex: "10B981") : run.aerobicEffect >= 2.0 ? Color(hex: "3B82F6") : Color(hex: "6B6B6B")
                    )
                }
                
                // Elevation insight
                if run.elevationGain > 20 {
                    insightRow(
                        icon: "mountain.2.fill",
                        title: "Elevation Gain",
                        value: String(format: "%.0f m", run.elevationGain),
                        description: run.elevationGain > 100 ? "Hilly run - great strength work" : "Some elevation changes",
                        color: Color(hex: "8B5CF6")
                    )
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func insightRow(icon: String, title: String, value: String, description: String, color: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Spacer()
                    
                    Text(value)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(color)
                }
                
                Text(description)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
        }
        .padding(.vertical, 6)
    }
    
    private var shoesUsedCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "shoe.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: "F59E0B"))
                
                Text("Shoes Used")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Button {
                    showingShoePicker = true
                } label: {
                    Text("Edit")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(accentColor)
                }
                .disabled(featuresService.shoes.filter { !$0.isRetired }.isEmpty)
            }
            
            let activeShoes = featuresService.shoes.filter { !$0.isRetired }
            let selected = activeShoes.filter { selectedShoeIds.contains($0.id) }
            
            if activeShoes.isEmpty {
                Text("Add shoes in the Shoes tab to track mileage automatically.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            } else if selected.isEmpty {
                Text("No shoes selected — mileage will go to your default shoe.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(selected) { shoe in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: shoe.color))
                                .frame(width: 10, height: 10)
                            Text(shoe.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "F3F4F6"))
                        )
                    }
                }
                
                Text("This run's \(String(format: "%.2f", run.distance)) km will be added to the selected shoe(s).")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    .padding(.top, 4)
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private var routeMapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "map.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accentColor)
                
                Text("Route")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
            }
            
            RouteMapView(points: run.routePoints, strokeColor: accentColor)
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var trainingEffectCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Training Effect")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            HStack(spacing: 16) {
                effectCircle(label: "Aerobic", value: run.aerobicEffect, color: Color(hex: "3B82F6"))
                effectCircle(label: "Anaerobic", value: run.anaerobicEffect, color: Color(hex: "EF4444"))
                
                VStack(alignment: .leading, spacing: 10) {
                    trainingEffectRow(label: "Training Stress", value: String(format: "%.0f TSS", run.trainingStress))
                    trainingEffectRow(label: "Running Economy", value: run.runningEconomy > 0 ? String(format: "%.1f", run.runningEconomy) : "—")
                    trainingEffectRow(label: "Calories", value: "\(Int(run.calories)) kcal")
                    if let fat = run.fatBurnEstimate {
                        trainingEffectRow(label: "Fat Burn", value: "\(fat.formattedGrams) • \(fat.formattedCalories)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func effectCircle(label: String, value: Double, color: Color) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.15), lineWidth: 8)
                    .frame(width: 68, height: 68)
                
                Circle()
                    .trim(from: 0, to: value / 5)
                    .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .frame(width: 68, height: 68)
                    .rotationEffect(.degrees(-90))
                
                Text(String(format: "%.1f", value))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(color)
            }
            
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
    }
    
    private func trainingEffectRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            Spacer()
            
            Text(value)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }
    
    private var allStatsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            statGridItem(icon: "heart.fill", label: "Max HR", value: "\(run.maxHeartRate) bpm", color: Color(hex: "EF4444"))
            statGridItem(icon: "heart", label: "Min HR", value: "\(run.minHeartRate) bpm", color: Color(hex: "10B981"))
            statGridItem(icon: "mountain.2.fill", label: "Elevation", value: String(format: "%.0f m", run.elevationGain), color: Color(hex: "8B5CF6"))
            statGridItem(icon: "waveform.path.ecg", label: "HRV", value: run.heartRateVariability > 0 ? String(format: "%.1f ms", run.heartRateVariability) : "—", color: Color(hex: "F59E0B"))
        }
    }
    
    private func statGridItem(icon: String, label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(color)
            
            VStack(alignment: .leading, spacing: 3) {
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(cardBackground)
    }
    
    private var heartRateContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(hex: "EF4444"))
                    Text("Heart Rate Analysis")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                Spacer()
                if !run.heartRateSeries.isEmpty {
                    Text("\(run.heartRateSeries.count) samples")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "F3F4F6")))
                }
            }
            
            // Real HR chart (downsampled from HealthKit)
            if run.heartRateSeries.count >= 2 {
                WorkoutHeartRateChart(
                    points: run.heartRateSeries,
                    zones: run.heartRateZones
                )
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05), lineWidth: 1)
                )
                
                HStack(spacing: 10) {
                    hrMiniMetric(label: "Min", value: "\(run.minHeartRate)", color: Color(hex: "10B981"))
                    hrMiniMetric(label: "Avg", value: "\(run.avgHeartRate)", color: Color(hex: "F59E0B"))
                    hrMiniMetric(label: "Max", value: "\(run.maxHeartRate)", color: Color(hex: "EF4444"))
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "heart.slash")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB"))
                    Text("No detailed heart-rate samples available for this workout.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            
            // Zones
            if !run.heartRateZones.isEmpty {
                Text("Time in Zones")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    .padding(.top, 6)
                
                VStack(spacing: 10) {
                    ForEach(run.heartRateZones) { zone in
                        hrZoneRow(zone)
                    }
                }
            }
            
            // Your personalized HR Zones reference
            yourHRZonesReference
        }
        .padding(20)
        .background(cardBackground)
    }
    
    /// Shows the user's personalized HR zone boundaries at the bottom of the HR tab
    private var yourHRZonesReference: some View {
        let userZones = UserProfileManager.shared.getHeartRateZones()
        let resting = UserProfileManager.shared.restingHeartRate ?? 60
        
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "person.badge.clock")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accentColor)
                Text("Your HR Zones (HRR)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                Text("Max: \(userZones.maxHR) bpm")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            // Visual zone bar
            HStack(spacing: 2) {
                zoneSegment(label: "1", color: "6EE7B7", bpm: "\(resting)-\(userZones.zone1Max)")
                zoneSegment(label: "2", color: "34D399", bpm: "\(userZones.zone1Max+1)-\(userZones.zone2Max)")
                zoneSegment(label: "3", color: "FBBF24", bpm: "\(userZones.zone2Max+1)-\(userZones.zone3Max)")
                zoneSegment(label: "4", color: "F97316", bpm: "\(userZones.zone3Max+1)-\(userZones.zone4Max)")
                zoneSegment(label: "5", color: "EF4444", bpm: "\(userZones.zone4Max+1)+")
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "F9FAFB"))
        )
        .padding(.top, 8)
    }

    
    private func zoneSegment(label: String, color: String, bpm: String) -> some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(hex: color))
                .frame(height: 10)
            Text("Z\(label)")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(Color(hex: color))
            Text(bpm)
                .font(.system(size: 8, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func hrMiniMetric(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(colorScheme == .dark ? 0.16 : 0.10))
        )
    }
    
    private func hrZoneRow(_ zone: HeartRateZone) -> some View {
        // Get user's actual HRR-based zone boundaries for accurate display
        let userZones = UserProfileManager.shared.getHeartRateZones()
        let displayMinHR: Int
        let displayMaxHR: Int
        
        // Use user's calculated HRR zones for BPM ranges
        switch zone.zone {
        case 1:
            displayMinHR = UserProfileManager.shared.restingHeartRate ?? 60
            displayMaxHR = userZones.zone1Max
        case 2:
            displayMinHR = userZones.zone1Max + 1
            displayMaxHR = userZones.zone2Max
        case 3:
            displayMinHR = userZones.zone2Max + 1
            displayMaxHR = userZones.zone3Max
        case 4:
            displayMinHR = userZones.zone3Max + 1
            displayMaxHR = userZones.zone4Max
        case 5:
            displayMinHR = userZones.zone4Max + 1
            displayMaxHR = userZones.maxHR
        default:
            displayMinHR = zone.minHR
            displayMaxHR = zone.maxHR
        }
        
        return VStack(spacing: 8) {
            HStack {
                // Zone badge with number
                ZStack {
                    Circle()
                        .fill(Color(hex: zone.color).opacity(0.2))
                        .frame(width: 24, height: 24)
                    Text("\(zone.zone)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: zone.color))
                }
                
                VStack(alignment: .leading, spacing: 1) {
                    Text(zone.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    // BPM range display
                    Text("\(displayMinHR)-\(displayMaxHR) bpm")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Color(hex: zone.color).opacity(0.8))
                }
                
                Spacer()
                
                // Time and percentage
                VStack(alignment: .trailing, spacing: 1) {
                    Text(zone.formattedDuration)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("\(Int(zone.percentage))%")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: zone.color))
                }
            }
            
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(hex: zone.color).opacity(0.2))
                        .frame(height: 8)
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(hex: zone.color))
                        .frame(width: geometry.size.width * zone.percentage / 100, height: 8)
                }
            }
            .frame(height: 8)
        }
    }
    
    private var splitsContent: some View {
        let isKilometerBased = run.splits.allSatisfy { split in
            // Kilometer splits: most rows are "KM n" (not partial). If we have per-row distances < ~0.95km,
            // it's not kilometer-based (e.g., lap events / segment splits).
            if split.isPartialSplit, let d = split.partialDistance, d < 0.95 { return false }
            return true
        }
        let splitCount = run.splits.count
        return VStack(spacing: 16) {
            // Elevation Profile (if we have route points)
            if !run.routePoints.isEmpty {
                ElevationProfileChart(
                    points: run.routePoints,
                    elevationGain: run.elevationGain,
                    elevationLoss: run.elevationLoss
                )
            }
            
            // Split list card
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "ruler")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(secondaryColor)
                    Text(isKilometerBased ? "Kilometer Splits" : "Splits")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Spacer()
                    if !run.splits.isEmpty {
                        Text("\(splitCount) splits")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
                    }
                }
                
                if run.splits.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "ruler")
                            .font(.system(size: 28, weight: .light))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB"))
                        Text("No split data available")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(run.splits.indices, id: \.self) { index in
                            splitRow(run.splits[index], isLast: index == splitCount - 1)
                        }
                    }
                }
            }
            .padding(20)
            .background(cardBackground)
        }
    }
    
    private func splitRow(_ split: RunSplit, isLast: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(split.isPartialSplit ? String(format: "%.2f km", split.partialDistance ?? 0) : "KM \(split.kilometer)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(accentColor)
                    .frame(width: 55, alignment: .leading)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(split.formattedPace)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    if split.heartRate > 0 {
                        Text("\(split.heartRate) bpm")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
                
                Spacer()
                
                HStack(spacing: 14) {
                    if split.heartRate > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "EF4444"))
                            Text("\(split.heartRate)")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    }
                    
                    if split.cadence > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "metronome")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "8B5CF6"))
                            Text("\(split.cadence)")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    }
                    
                    if split.elevationGain > 1 {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9, weight: .bold))
                            Text("\(Int(split.elevationGain))m")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(Color(hex: "F59E0B"))
                    }
                }
            }
            .padding(.vertical, 12)
            
            if !isLast {
                Rectangle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color(hex: "E5E7EB"))
                    .frame(height: 1)
            }
        }
    }
    
    private var dynamicsContent: some View {
        VStack(spacing: 16) {
            if let series = metricSeries {
                let hrSeries = run.heartRateSeries.map { MetricSamplePoint(t: $0.t, value: Double($0.bpm)) }

                metricCharts(series, hr: hrSeries)

                extendedDynamicsCard

                if !hasAnyChart(series, hr: hrSeries) && !hasExtendedDynamics {
                    dynamicsEmptyCard
                }
            } else {
                metricsLoadingCard
            }
        }
    }

    private func hasAnyChart(_ series: RunMetricSeries, hr: [MetricSamplePoint]) -> Bool {
        series.elevation.count >= 2 || hr.count >= 2 || series.pace.count >= 2 ||
        series.power.count >= 2 || series.cadence.count >= 2 ||
        series.verticalOscillation.count >= 2 || series.groundContactTime.count >= 2 ||
        series.strideLength.count >= 2
    }

    // Apple Fitness-style stack of per-metric graphs, in screenshot order.
    @ViewBuilder
    private func metricCharts(_ series: RunMetricSeries, hr: [MetricSamplePoint]) -> some View {
        if series.elevation.count >= 2 {
            metricChartCard("Elevation", series: series.elevation, unit: "m",
                            color: Color(hex: "10B981"), style: .bars)
        }
        if hr.count >= 2 {
            metricChartCard("Heart Rate", series: hr, unit: "bpm",
                            color: Color(hex: "EF4444"), style: .line)
        }
        if series.pace.count >= 2 {
            metricChartCard("Pace", series: series.pace, unit: "/km",
                            color: Color(hex: "06B6D4"), style: .bars,
                            valueFormat: Self.paceFormat, invertRange: true)
        }
        if series.power.count >= 2 {
            metricChartCard("Power", series: series.power, unit: "W",
                            color: Color(hex: "EC4899"), style: .dots)
        }
        if series.cadence.count >= 2 {
            metricChartCard("Cadence", series: series.cadence, unit: "spm",
                            color: Color(hex: "8B5CF6"), style: .bars)
        }
        if series.verticalOscillation.count >= 2 {
            metricChartCard("Vertical Oscillation", series: series.verticalOscillation, unit: "cm",
                            color: Color(hex: "F59E0B"), style: .bars,
                            valueFormat: { String(format: "%.1f", $0) })
        }
        if series.groundContactTime.count >= 2 {
            metricChartCard("Ground Contact Time", series: series.groundContactTime, unit: "ms",
                            color: Color(hex: "FBBF24"), style: .bars)
        }
        if series.strideLength.count >= 2 {
            metricChartCard("Stride Length", series: series.strideLength, unit: "m",
                            color: Color(hex: "3B82F6"), style: .dots,
                            valueFormat: { String(format: "%.2f", $0) })
        }
    }

    private static func paceFormat(_ v: Double) -> String {
        let s = max(0, Int(v.rounded()))
        return String(format: "%d'%02d\"", s / 60, s % 60)
    }

    private func metricChartCard(
        _ title: String,
        series: [MetricSamplePoint],
        unit: String,
        color: Color,
        style: WorkoutMetricChart.Style,
        valueFormat: @escaping (Double) -> String = { String(format: "%.0f", $0) },
        invertRange: Bool = false
    ) -> some View {
        WorkoutMetricChart(
            title: title,
            series: series,
            unit: unit,
            color: color,
            style: style,
            totalDuration: run.duration,
            valueFormat: valueFormat,
            invertRange: invertRange
        )
        .padding(20)
        .background(cardBackground)
    }

    private var hasExtendedDynamics: Bool {
        run.verticalRatio != nil || run.asymmetryPercentage != nil ||
        run.groundContactTimeBalance != nil || run.doubleSupportPercentage != nil ||
        run.cardioRecovery1Min != nil
    }

    // Metrics HealthKit only exposes as a single value (no time series).
    @ViewBuilder
    private var extendedDynamicsCard: some View {
        if hasExtendedDynamics {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(hex: "8B5CF6"))
                    Text("More Dynamics")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                .padding(.bottom, 4)

                VStack(spacing: 0) {
                    if let vRatio = run.verticalRatio {
                        dynamicsRow(icon: "chart.bar.fill", label: "Vertical Ratio", value: String(format: "%.1f%%", vRatio), isFirst: true)
                    }
                    if let asym = run.asymmetryPercentage {
                        dynamicsRow(icon: "arrow.left.and.right", label: "Asymmetry", value: String(format: "%.1f%%", asym))
                    }
                    if let balance = run.groundContactTimeBalance {
                        dynamicsRow(icon: "figure.walk", label: "GCT Balance", value: String(format: "%.1f%%", balance))
                    }
                    if let ds = run.doubleSupportPercentage {
                        dynamicsRow(icon: "figure.walk.motion", label: "Double Support", value: String(format: "%.1f%%", ds))
                    }
                    if let recovery = run.cardioRecovery1Min {
                        dynamicsRow(icon: "arrow.down.heart.fill", label: "Cardio Recovery (1m)", value: String(format: "%.0f bpm", recovery))
                    }
                }
            }
            .padding(20)
            .background(cardBackground)
        }
    }

    private var metricsLoadingCard: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(accentColor)
            Text("Loading detailed metrics\u{2026}")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
        .background(cardBackground)
    }

    private var dynamicsEmptyCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.path")
                .font(.system(size: 32, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB"))
            Text("No detailed metrics available")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text("Apple Watch records these during outdoor runs")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .background(cardBackground)
    }

    private func dynamicsRow(icon: String, label: String, value: String, isFirst: Bool = false) -> some View {
        VStack(spacing: 0) {
            if !isFirst {
                Rectangle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color(hex: "E5E7EB"))
                    .frame(height: 1)
            }
            
            HStack {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 14))
                        .foregroundColor(Color(hex: "3B82F6"))
                        .frame(width: 24)
                    
                    Text(label)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                }
                
                Spacer()
                
                Text(value)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            .padding(.vertical, 14)
        }
    }
}

// MARK: - Workout Heart Rate Chart
fileprivate struct WorkoutHeartRateChart: View {
    let points: [HeartRateSamplePoint]
    let zones: [HeartRateZone]
    
    private func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double {
        min(b, max(a, v))
    }
    
    private var sanitized: [(t: TimeInterval, bpm: Double)] {
        points
            .filter { $0.bpm > 0 && $0.t.isFinite }
            .map { ($0.t, Double($0.bpm)) }
            .sorted { $0.t < $1.t }
    }
    
    private func smoothed(_ values: [(t: TimeInterval, bpm: Double)], window: Int = 5) -> [(t: TimeInterval, bpm: Double)] {
        guard values.count >= 3, window >= 3 else { return values }
        let half = window / 2
        return values.indices.map { idx in
            let lo = max(0, idx - half)
            let hi = min(values.count - 1, idx + half)
            let slice = values[lo...hi]
            let avg = slice.reduce(0.0) { $0 + $1.bpm } / Double(slice.count)
            return (values[idx].t, avg)
        }
    }
    
    private func zoneColor(for bpm: Double) -> Color {
        for z in zones {
            // Treat `maxHR` as inclusive (matches how Apple displays zone endpoints).
            if bpm >= Double(z.minHR) && bpm <= Double(z.maxHR) {
                return Color(hex: z.color)
            }
        }
        // Fallback
        return Color(hex: "EF4444")
    }
    
    var body: some View {
        GeometryReader { geo in
            let raw = sanitized
            let values = smoothed(raw, window: 7)
            
            let tMax = max(values.last?.t ?? 1, 1)
            let minBpm = values.map(\.bpm).min() ?? 0
            let maxBpm = values.map(\.bpm).max() ?? 1
            let pad = max(6.0, (maxBpm - minBpm) * 0.08)
            let yMin = minBpm - pad
            let yMax = maxBpm + pad
            let yRange = max(1.0, yMax - yMin)
            
            Canvas { ctx, size in
                // Zone bands (only if we have ranges)
                if !zones.isEmpty {
                    for z in zones {
                        let zLo = clamp(Double(z.minHR), yMin, yMax)
                        let zHi = clamp(Double(z.maxHR), yMin, yMax)
                        if zHi <= zLo { continue }
                        
                        let yTop = size.height * (1 - (zHi - yMin) / yRange)
                        let yBottom = size.height * (1 - (zLo - yMin) / yRange)
                        let rect = CGRect(x: 0, y: yTop, width: size.width, height: max(0, yBottom - yTop))
                        ctx.fill(Path(rect), with: .color(Color(hex: z.color).opacity(0.10)))
                    }
                }
                
                // HR line (colored by zone per segment)
                guard values.count >= 2 else { return }
                let pts: [CGPoint] = values.map { v in
                    let x = size.width * (v.t / tMax)
                    let y = size.height * (1 - (v.bpm - yMin) / yRange)
                    return CGPoint(x: x, y: y)
                }
                
                for i in 1..<pts.count {
                    var p = Path()
                    p.move(to: pts[i - 1])
                    p.addLine(to: pts[i])
                    let midBpm = (values[i - 1].bpm + values[i].bpm) / 2
                    let c = zoneColor(for: midBpm)
                    ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                }
            }
            .background(Color(hex: "0A0A0B").opacity(0.03))
        }
    }
}

// MARK: - Workout Metric Chart (Apple Fitness-style per-metric graph)
/// Generic time-series chart used by the run-detail "Dynamics" tab. Renders a title,
/// an `Average:` value, the min–max range, and a bar/dot/line graph over the run timeline.
/// Drag horizontally across the graph to scrub: a marker + callout shows the exact time
/// and value, and the subheader updates to that reading.
fileprivate struct WorkoutMetricChart: View {
    enum Style { case bars, dots, line }

    let title: String
    let series: [MetricSamplePoint]
    let unit: String
    let color: Color
    let style: Style
    let totalDuration: TimeInterval
    /// Formats a value for the Average + range labels (default: rounded integer).
    var valueFormat: (Double) -> String = { String(format: "%.0f", $0) }
    /// Show the range high→low instead of low→high (used for pace, where a larger
    /// sec/km number is a slower pace).
    var invertRange: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedIndex: Int?

    private var points: [MetricSamplePoint] {
        series.filter { $0.t.isFinite && $0.value.isFinite }
    }
    private var values: [Double] { points.map(\.value) }
    private var avg: Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }
    private var minV: Double { values.min() ?? 0 }
    private var maxV: Double { values.max() ?? 1 }
    private var tMax: Double { max(totalDuration, points.last?.t ?? 1, 1) }
    private var yPad: Double { max(0.0001, (maxV - minV) * 0.10) }
    private var yMin: Double { minV - yPad }
    private var yRange: Double { max(0.0001, (maxV + yPad) - yMin) }

    private var secondaryColor: Color {
        colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF")
    }

    private var selectedPoint: MetricSamplePoint? {
        guard let i = selectedIndex, points.indices.contains(i) else { return nil }
        return points[i]
    }

    private var rangeText: String {
        let lo = valueFormat(minV)
        let hi = valueFormat(maxV)
        return invertRange ? "\(hi)–\(lo)" : "\(lo)–\(hi)"
    }

    private func axisTime(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                Text("\(rangeText) \(unit)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(secondaryColor)
            }

            // Subheader: average normally, or the scrubbed time + value while dragging.
            if let p = selectedPoint {
                HStack(spacing: 6) {
                    Text(axisTime(p.t))
                        .foregroundColor(secondaryColor)
                    Text("·")
                        .foregroundColor(secondaryColor.opacity(0.6))
                    Text("\(valueFormat(p.value)) \(unit)")
                        .foregroundColor(color)
                }
                .font(.system(size: 15, weight: .semibold))
            } else {
                Text("Average: \(valueFormat(avg)) \(unit)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(color)
            }

            chartArea
                .frame(height: 88)

            HStack {
                Text("0:00:00")
                Spacer()
                Text(axisTime(totalDuration))
            }
            .font(.system(size: 11, weight: .regular))
            .foregroundColor(colorScheme == .dark ? .white.opacity(0.35) : Color(hex: "9CA3AF"))
        }
    }

    private var chartArea: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                metricCanvas
                if let p = selectedPoint {
                    callout(for: p, in: geo.size)
                }
            }
            .contentShape(Rectangle())
            // Simultaneous + horizontal-dominant so vertical list scrolling still works.
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        guard abs(v.translation.width) >= abs(v.translation.height) else { return }
                        select(at: v.location.x, width: geo.size.width)
                    }
                    .onEnded { _ in selectedIndex = nil }
            )
        }
    }

    private func select(at x: CGFloat, width: CGFloat) {
        guard width > 0, !points.isEmpty else { return }
        let frac = max(0, min(1, x / width))
        let targetT = Double(frac) * tMax
        var best = 0
        var bestDist = Double.greatestFiniteMagnitude
        for (i, p) in points.enumerated() {
            let d = abs(p.t - targetT)
            if d < bestDist { bestDist = d; best = i }
        }
        if selectedIndex != best {
            if selectedIndex == nil {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            selectedIndex = best
        }
    }

    private func callout(for p: MetricSamplePoint, in size: CGSize) -> some View {
        let dotX = size.width * CGFloat(p.t / tMax)
        let clampedX = max(44, min(size.width - 44, dotX))
        return VStack(spacing: 1) {
            Text("\(valueFormat(p.value)) \(unit)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(color)
            Text(axisTime(p.t))
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(secondaryColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(colorScheme == .dark ? Color(hex: "1C1C1E") : Color.white)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.15), radius: 5, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(color.opacity(0.25), lineWidth: 1)
        )
        .fixedSize()
        .position(x: clampedX, y: 14)
        .allowsHitTesting(false)
    }

    private var metricCanvas: some View {
        Canvas { ctx, size in
            let pts = points
            guard pts.count >= 2 else { return }

            func point(_ p: MetricSamplePoint) -> CGPoint {
                let x = size.width * CGFloat(p.t / tMax)
                let y = size.height * CGFloat(1 - (p.value - yMin) / yRange)
                return CGPoint(x: x, y: y)
            }

            switch style {
            case .bars:
                let barWidth = max(1.0, size.width / CGFloat(pts.count) * 0.65)
                for p in pts {
                    let pt = point(p)
                    let rect = CGRect(x: pt.x - barWidth / 2, y: pt.y, width: barWidth, height: max(1, size.height - pt.y))
                    ctx.fill(Path(roundedRect: rect, cornerRadius: min(barWidth / 2, 2)), with: .color(color))
                }
            case .dots:
                let r: CGFloat = 1.7
                for p in pts {
                    let pt = point(p)
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)), with: .color(color))
                }
            case .line:
                var path = Path()
                path.move(to: point(pts[0]))
                for p in pts.dropFirst() { path.addLine(to: point(p)) }
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }

            // Scrub indicator: dashed vertical line + filled marker at the selected sample.
            if let i = selectedIndex, pts.indices.contains(i) {
                let pt = point(pts[i])
                var line = Path()
                line.move(to: CGPoint(x: pt.x, y: 0))
                line.addLine(to: CGPoint(x: pt.x, y: size.height))
                ctx.stroke(line, with: .color(secondaryColor.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                let r: CGFloat = 4.5
                let dot = Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
                ctx.fill(dot, with: .color(color))
                ctx.stroke(dot, with: .color(.white), lineWidth: 1.5)
            }
        }
    }
}

// MARK: - Run Shoe Picker
struct RunShoePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let runId: UUID
    let shoes: [RunningShoe]
    @Binding var selectedShoeIds: Set<UUID>
    let onSave: ([UUID]) -> Void
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                List {
                    Section {
                        ForEach(shoes) { shoe in
                            Button {
                                toggle(shoe.id)
                            } label: {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(Color(hex: shoe.color))
                                        .frame(width: 10, height: 10)
                                    
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(shoe.name)
                                            .font(.system(size: 14, weight: .semibold))
                                        Text("\(shoe.brand) \(shoe.model)")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(.secondary)
                                    }
                                    
                                    Spacer()
                                    
                                    if selectedShoeIds.contains(shoe.id) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(Color(hex: "10B981"))
                                    } else {
                                        Image(systemName: "circle")
                                            .foregroundColor(.secondary.opacity(0.6))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Select shoe(s) for this run")
                    } footer: {
                        Text("If you select multiple shoes, the full run distance will be added to each shoe.")
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Shoes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(Array(selectedShoeIds))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
    
    private func toggle(_ id: UUID) {
        if selectedShoeIds.contains(id) {
            selectedShoeIds.remove(id)
        } else {
            selectedShoeIds.insert(id)
        }
    }
}

// MARK: - Simple Flow Layout for Chips
/// A lightweight wrapping layout for small "chip" views.
/// Usage:
/// `FlowLayout(spacing: 8) { ... }`
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? CGFloat.greatestFiniteMagnitude
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                usedWidth = max(usedWidth, x - spacing)
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        
        usedWidth = max(usedWidth, x > 0 ? x - spacing : 0)
        let finalWidth = proposal.width ?? usedWidth
        return CGSize(width: finalWidth, height: y + rowHeight)
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

enum DetailTab: String, CaseIterable {
    case summary = "Summary"
    case heartRate = "HR Zones"
    case splits = "Splits"
    case maps = "Maps"
    case dynamics = "Dynamics"
}

// MARK: - Add Shoe Sheet
struct AddShoeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var service: RunningFeaturesService
    
    @State private var name = ""
    @State private var brand = ""
    @State private var model = ""
    @State private var purchaseDate = Date()
    @State private var initialMileage: Double = 0
    @State private var targetMileage: Double = 800
    @State private var selectedColor = "3B82F6"
    @State private var notes = ""
    
    private let colors = ["3B82F6", "10B981", "8B5CF6", "F59E0B", "EF4444", "EC4899", "6366F1", "14B8A6"]
    private let accentColor = Color(hex: "10B981")
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Shoe Preview
                        ZStack {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color(hex: selectedColor).opacity(0.15))
                                .frame(height: 120)
                            
                            Image(systemName: "shoe.fill")
                                .font(.system(size: 48))
                                .foregroundColor(Color(hex: selectedColor))
                        }
                        
                        // Basic Info
                        VStack(spacing: 16) {
                            formField(label: "Shoe Name", placeholder: "e.g., Daily Trainer", text: $name)
                            formField(label: "Brand", placeholder: "e.g., Nike", text: $brand)
                            formField(label: "Model", placeholder: "e.g., Pegasus 40", text: $model)
                        }
                        .padding(20)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                        )
                        
                        // Color Picker
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Color")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            HStack(spacing: 12) {
                                ForEach(colors, id: \.self) { color in
                                    Circle()
                                        .fill(Color(hex: color))
                                        .frame(width: 36, height: 36)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.white, lineWidth: selectedColor == color ? 3 : 0)
                                        )
                                        .shadow(color: selectedColor == color ? Color(hex: color).opacity(0.5) : .clear, radius: 4)
                                        .onTapGesture {
                                            withAnimation { selectedColor = color }
                                        }
                                }
                            }
                        }
                        .padding(20)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                        )
                        
                        // Mileage Settings
                        VStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Initial Mileage (km)")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                                
                                HStack {
                                    Slider(value: $initialMileage, in: 0...500, step: 10)
                                        .tint(accentColor)
                                    
                                    Text("\(Int(initialMileage)) km")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(accentColor)
                                        .frame(width: 60)
                                }
                            }
                            
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Target Mileage (km)")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                                
                                HStack {
                                    Slider(value: $targetMileage, in: 400...1200, step: 50)
                                        .tint(accentColor)
                                    
                                    Text("\(Int(targetMileage)) km")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(accentColor)
                                        .frame(width: 60)
                                }
                            }
                            
                            DatePicker("Purchase Date", selection: $purchaseDate, displayedComponents: .date)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                        }
                        .padding(20)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                        )
                        
                        // Notes
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Notes (optional)")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                            
                            TextField("e.g., Great for easy runs", text: $notes)
                                .font(.system(size: 14))
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F3F4F6"))
                                )
                        }
                        .padding(20)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                        )
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Add Running Shoe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveShoe()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(accentColor)
                    .disabled(name.isEmpty || brand.isEmpty)
                }
            }
        }
    }
    
    private func formField(label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
            
            TextField(placeholder, text: text)
                .font(.system(size: 14))
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F3F4F6"))
                )
        }
    }
    
    private func saveShoe() {
        let shoe = RunningShoe(
            id: UUID(),
            name: name,
            brand: brand,
            model: model,
            purchaseDate: purchaseDate,
            initialMileage: initialMileage,
            totalMileage: initialMileage,
            targetMileage: targetMileage,
            color: selectedColor,
            isDefault: service.shoes.isEmpty,
            isRetired: false,
            notes: notes,
            imageData: nil,
            runs: []
        )
        service.addShoe(shoe)
    }
}

// MARK: - Cheer Sheet View
struct CheerSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var fitnessCoupleService: FitnessCoupleService
    
    @State private var customMessage = ""
    @State private var selectedEmoji = "🔥"
    @FocusState private var isMessageFocused: Bool
    
    private let emojis = ["🔥", "💪", "🏃", "❤️", "⚡️", "🌟", "👏", "🎉", "🙌", "✨", "💯", "🚀"]
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Header
                        VStack(spacing: 8) {
                            Text("Send to \(fitnessCoupleService.partnerUsername)")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            Text("Encourage your partner!")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        }
                        .padding(.top, 8)
                        
                        // Emoji picker
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Pick an emoji")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                            
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                                ForEach(emojis, id: \.self) { emoji in
                                    Button {
                                        selectedEmoji = emoji
                                        Haptics.light()
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 28))
                                            .frame(width: 48, height: 48)
                                            .background(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(selectedEmoji == emoji ?
                                                          Color.partnerColor.opacity(0.2) :
                                                          (colorScheme == .dark ? Color.white.opacity(0.06) : Color(hex: "F3F4F6")))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                            .stroke(selectedEmoji == emoji ? Color.partnerColor : Color.clear, lineWidth: 2)
                                                    )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        
                        // Quick messages
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Quick messages")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                            
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                ForEach(EncouragementMessage.quickMessages, id: \.1) { emoji, msg in
                                    Button {
                                        Task {
                                            await fitnessCoupleService.sendEncouragement(
                                                message: msg,
                                                emoji: emoji,
                                                context: .general
                                            )
                                            Haptics.success()
                                            dismiss()
                                        }
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(emoji)
                                                .font(.system(size: 18))
                                            Text(msg)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        
                        // Custom message
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Or write your own")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                            
                            HStack(spacing: 12) {
                                TextField("Type a message...", text: $customMessage)
                                    .font(.system(size: 15))
                                    .padding(14)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white)
                                    )
                                    .focused($isMessageFocused)
                                
                                Button {
                                    guard !customMessage.isEmpty else { return }
                                    Task {
                                        await fitnessCoupleService.sendEncouragement(
                                            message: customMessage,
                                            emoji: selectedEmoji,
                                            context: .general
                                        )
                                        Haptics.success()
                                        dismiss()
                                    }
                                } label: {
                                    Image(systemName: "paperplane.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(.white)
                                        .frame(width: 48, height: 48)
                                        .background(
                                            Circle()
                                                .fill(customMessage.isEmpty ? Color.gray : Color.partnerColor)
                                        )
                                }
                                .buttonStyle(.plain)
                                .disabled(customMessage.isEmpty)
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Send Cheer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

#Preview {
    let context = PersistenceController.preview.container.viewContext
    RunningView()
        .environment(\.managedObjectContext, context)
        .environmentObject(HealthKitService(context: context))
        .environmentObject(FitnessCoupleService.shared)
        .environmentObject(AppState())
}
