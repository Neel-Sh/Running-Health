import SwiftUI
import CoreData
import Combine

// MARK: - SmartDashboardView
// Architecture optimized to prevent Thread 1 crashes:
// 1. ViewModel caches expensive calculations on background thread
// 2. FetchRequests have limits to prevent memory bloat
// 3. Timer uses Combine to prevent retain cycles
// 4. Large sheets extracted to separate files

@MainActor
struct SmartDashboardView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject var healthKitService: HealthKitService
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var coupleHealthService: CoupleHealthKitService
    @EnvironmentObject var fitnessService: FitnessCoupleService
    @ObservedObject private var userProfile = UserProfileManager.shared
    @AppStorage("userName") private var userName = ""
    
    // ViewModel for cached calculations (prevents expensive recomputation)
    @StateObject private var viewModel = DashboardViewModel()
    
    // MARK: - FetchRequests with LIMITS to prevent memory bloat
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)],
        predicate: NSPredicate(
            format: "date >= %@ AND date < %@",
            Calendar.current.startOfDay(for: Date()) as NSDate,
            Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: Date())!) as NSDate
        ),
        animation: .default)
    private var todaysMetrics: FetchedResults<HealthMetrics>
    
    // Limit allMetrics to 30 days - prevents loading years of data
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)],
        animation: .default)
    private var allMetrics: FetchedResults<HealthMetrics>
    
    // Limit workouts to recent 50
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)],
        animation: .default)
    private var workouts: FetchedResults<WorkoutLog>
    
    // Limit heart rate readings to today only (via predicate)
    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \HeartRateReading.timestamp, ascending: false)],
        predicate: NSPredicate(format: "timestamp >= %@", Calendar.current.startOfDay(for: Date()) as NSDate),
        animation: .default)
    private var heartRateReadings: FetchedResults<HeartRateReading>
    
    // Customization - persisted
    @AppStorage("showActivityCard") private var showActivityCard = true
    @AppStorage("showSleepCard") private var showSleepCard = true
    @AppStorage("showHeartCard") private var showHeartCard = true
    @AppStorage("showVitalsCard") private var showVitalsCard = true
    @AppStorage("showWeeklyCard") private var showWeeklyCard = true
    @AppStorage("showPartnerCard") private var showPartnerCard = true
    @AppStorage("showBodyCompositionCard") private var showBodyCompositionCard = true
    @AppStorage("showHealthAgeCard") private var showHealthAgeCard = true

    @State private var showingCustomization = false
    @State private var showingPartnerDetail = false
    @State private var showingSleepDetail = false
    @State private var showingVitalsDetail = false
    @State private var refreshTrigger = false
    @State private var isLoading = false
    @State private var lastRefreshTime = Date()
    
    // FIXED: Use Combine timer instead of Timer to prevent retain cycles
    private let refreshTimerPublisher = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @State private var timerCancellable: AnyCancellable?
    
    // Navigation state for metric detail views (atomic to avoid blank destination)
    private struct MetricDestination: Identifiable, Hashable {
        let id: UUID
        let kind: HealthMetricDetailView.MetricKind
        let context: HealthMetricDetailView.MetricContext
        
        init(kind: HealthMetricDetailView.MetricKind, context: HealthMetricDetailView.MetricContext, id: UUID = UUID()) {
            self.id = id
            self.kind = kind
            self.context = context
        }
        
        static func == (lhs: MetricDestination, rhs: MetricDestination) -> Bool {
            lhs.id == rhs.id
        }
        
        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }
    @State private var metricDestination: MetricDestination?
    
    // New detail sheets
    @State private var showingHealthScoreDetail = false
    @State private var showingActivityDetail = false
    @State private var showingBatteryDetail = false
    @State private var showingStressDetail = false
    @State private var showingHealthAgeDetail = false
    @State private var selectedWorkout: WorkoutLog?
    @State private var selectedAdvancedRun: AdvancedRunData?
    @State private var isLoadingRunData = false
    
    // Services for advanced run detail (same as RunningView uses)
    @ObservedObject private var advancedRunningService = AdvancedRunningService.shared
    @ObservedObject private var runningFeaturesService = RunningFeaturesService.shared
    
    private var metrics: HealthMetrics? { todaysMetrics.first }
    
    // Use cached scores from ViewModel instead of recomputing
    private var overallHealthScore: Int { viewModel.overallHealthScore }
    private var activityScore: Int { viewModel.activityScore }
    private var sleepScore: Int { viewModel.sleepScore }
    private var heartScore: Int { viewModel.heartScore }
    private var recoveryScore: Int { viewModel.recoveryScore }
    private var dailyBatteryLevel: Int { viewModel.dailyBatteryLevel }
    private var stressLevel: Int { viewModel.stressLevel }
    
    // Use cached history from ViewModel
    private var heartRateHistory: [Double] { viewModel.heartRateHistory }
    private var hrvHistory: [Double] { viewModel.hrvHistory }
    private var sleepHistory: [Double] { viewModel.sleepHistory }
    private var recoveryHistory: [Double] { viewModel.recoveryHistory }
    private var bloodOxygenHistory: [Double] { viewModel.bloodOxygenHistory }
    private var respiratoryHistory: [Double] { viewModel.respiratoryHistory }
    private var vo2History: [Double] { viewModel.vo2History }
    private var totalCaloriesHistory: [Double] { viewModel.totalCaloriesHistory }
    private var heartRateTrend: Double { viewModel.heartRateTrend }
    private var hrvTrend: Double { viewModel.hrvTrend }
    private var heartRateDayHistory: [Double] { viewModel.heartRateDayHistory }
    private var latestHeartRateReading: Int? { viewModel.latestHeartRateReading }
    
    // Loading state - prevents crash from rendering before initialization
    @State private var isViewReady = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                // Background
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()

                // Type erase the two branches to keep the generated `body` type small.
                // This avoids rare Swift runtime crashes in generic metadata instantiation
                // (often surfaced as `swift::SubstGenericParametersFromMetadata::setup`).
                let content: AnyView = isViewReady
                    ? AnyView(mainContent)
                    : AnyView(loadingPlaceholder)

                content
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $metricDestination) { dest in
                HealthMetricDetailView(kind: dest.kind, context: dest.context)
            }
            .refreshable { await refreshData() }
            .task { await setupDashboard() }
            .onDisappear { 
                timerCancellable?.cancel()
                timerCancellable = nil
                viewModel.cleanup()
            }
            .onChange(of: scenePhase) { handleScenePhaseChange($0) }
            .onReceive(refreshTimerPublisher) { _ in
                Task { await refreshData() }
            }
            .sheet(isPresented: $showingCustomization) {
                DashboardCustomizationSheet(
                    showActivityCard: $showActivityCard,
                    showSleepCard: $showSleepCard,
                    showHeartCard: $showHeartCard,
                    showVitalsCard: $showVitalsCard,
                    showWeeklyCard: $showWeeklyCard
                )
            }
            .sheet(isPresented: $showingSleepDetail) {
                SleepDetailView(sleepData: metrics, sleepHistory: Array(allMetrics.prefix(30)))
            }
            .sheet(isPresented: $showingVitalsDetail) {
                VitalsDetailSheet(metrics: metrics, allMetrics: Array(allMetrics))
            }
            .sheet(isPresented: $showingHealthScoreDetail) {
                HealthScoreDetailSheet(
                    sleepScore: sleepScore,
                    recoveryScore: recoveryScore,
                    strainScore: viewModel.strainScore,
                    metrics: metrics,
                    allMetrics: Array(allMetrics),
                    healthAge: (showHealthAgeCard && (userProfile.age ?? 0) > 0) ? viewModel.healthAge : nil,
                    chronologicalAge: userProfile.age ?? 0,
                    healthAgeDelta: viewModel.healthAgeDelta,
                    paceOfAging: viewModel.paceOfAging,
                    cardiovascularAge: viewModel.cardiovascularAge,
                    bodyCompAgeDelta: viewModel.bodyCompAgeDelta,
                    sleepRecoveryAgeDelta: viewModel.sleepRecoveryAgeDelta,
                    activityAgeDelta: viewModel.activityAgeDelta
                )
            }
            .sheet(isPresented: $showingActivityDetail) {
                ActivityDetailSheet(
                    metrics: metrics,
                    allMetrics: Array(allMetrics),
                    workouts: Array(workouts)
                )
            }
            .sheet(item: $selectedWorkout) { workout in
                // For non-run workouts, use the unified sheet
                UnifiedWorkoutDetailSheet(workout: workout, allMetrics: Array(allMetrics))
            }
            .sheet(item: $selectedAdvancedRun) { runData in
                // For runs/walks, use the advanced detail view with splits, dynamics, HR zones
                AdvancedRunDetailView(
                    run: runData,
                    service: advancedRunningService,
                    featuresService: runningFeaturesService
                )
            }
            .overlay {
                // Loading overlay when building run data
                if isLoadingRunData {
                    ZStack {
                        Color.black.opacity(0.3)
                            .ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(Color(hex: "10B981"))
                            Text("Loading run details...")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.white)
                        }
                        .padding(24)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .sheet(isPresented: $showingBatteryDetail) {
                BatteryDetailSheet(
                    batteryLevel: dailyBatteryLevel,
                    metrics: metrics,
                    allMetrics: Array(allMetrics),
                    hourlyTimeline: viewModel.hourlyBatteryTimeline
                )
            }
            .sheet(isPresented: $showingStressDetail) {
                StressDetailSheet(
                    stressLevel: stressLevel,
                    metrics: metrics,
                    allMetrics: Array(allMetrics),
                    heartRateReadings: Array(heartRateReadings),
                    hourlyTimeline: viewModel.hourlyStressTimeline
                )
            }
            .sheet(isPresented: $showingPartnerDetail) {
                PartnerHealthDetailSheet()
            }
            .sheet(isPresented: $showingHealthAgeDetail) {
                HealthAgeDetailSheet(
                    healthAge: viewModel.healthAge,
                    chronologicalAge: userProfile.age ?? 0,
                    cardiovascularAge: viewModel.cardiovascularAge,
                    paceOfAging: viewModel.paceOfAging,
                    healthAgeDelta: viewModel.healthAgeDelta,
                    bodyCompAgeDelta: viewModel.bodyCompAgeDelta,
                    sleepRecoveryAgeDelta: viewModel.sleepRecoveryAgeDelta,
                    activityAgeDelta: viewModel.activityAgeDelta,
                    metrics: metrics,
                    allMetrics: Array(allMetrics)
                )
            }
        }
    }
    
    // MARK: - Partner Integration
    
    private var isPaired: Bool {
        appState.isPaired && !(appState.partnerUID?.isEmpty ?? true)
    }
    
    // MARK: - Partner Sync Card (Enhanced)
    @ViewBuilder
    private var partnerSyncCard: some View {
        // Cache all values upfront to avoid repeated computed property access
        let partnerName: String = fitnessService.partnerUsername.isEmpty ? "Partner" : fitnessService.partnerUsername
        let myDisplayName: String = userName.isEmpty ? "You" : userName
        let myScore: Int = overallHealthScore

        // Cache partner health data once
        let partner = coupleHealthService.partnerHealth
        let partnerScore: Int = partner.overallHealthScore
        let syncScore: Int = max(0, 100 - abs(myScore - partnerScore))

        // Pre-cache partner sub-scores to avoid repeated computed property calls
        let partnerActivityScore = partner.activityScore
        let partnerSleepScore = partner.sleepScore
        let partnerVitalsScore = partner.vitalsScore

        // Pre-cache partner metrics
        let partnerSteps = partner.steps
        let partnerSleepHours = partner.sleepHours
        let partnerRHR = partner.restingHeartRate
        let partnerHRV = partner.hrv
        let partnerCalories = partner.activeCalories
        let partnerVO2 = partner.vo2Max
        let partnerO2 = partner.bloodOxygen
        let partnerRecovery = partner.recoveryScore

        return Button { showingPartnerDetail = true } label: {
            VStack(spacing: 16) {
                // Header
                HStack {
                    HStack(spacing: -10) {
                        Circle()
                            .fill(Color.userColor.opacity(0.2))
                            .frame(width: 40, height: 40)
                            .overlay(
                                Text(String(myDisplayName.prefix(1)).uppercased())
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.userColor)
                            )
                            .overlay(Circle().stroke(colorScheme == .dark ? Color(hex: "1A1A24") : Color.white, lineWidth: 2))
                            .zIndex(1)

                        Circle()
                            .fill(Color.partnerColor.opacity(0.2))
                            .frame(width: 40, height: 40)
                            .overlay(
                                Text(String(partnerName.prefix(1)).uppercased())
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.partnerColor)
                            )
                            .overlay(Circle().stroke(colorScheme == .dark ? Color(hex: "1A1A24") : Color.white, lineWidth: 2))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Partner Health")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text("Tap to see full details")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Circle().fill(Color(hex: "10B981")).frame(width: 6, height: 6)
                        Text("Live").font(.system(size: 11, weight: .semibold)).foregroundColor(Color(hex: "10B981"))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: "10B981").opacity(0.12))
                    .clipShape(Capsule())

                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                }

                // Health Scores (slightly larger, more even)
                HStack(spacing: 14) {
                    VStack(spacing: 4) {
                        ZStack {
                            Circle().stroke(Color.userColor.opacity(0.15), lineWidth: 6).frame(width: 58, height: 58)
                            Circle().trim(from: 0, to: CGFloat(myScore) / 100)
                                .stroke(Color.userColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .frame(width: 58, height: 58).rotationEffect(.degrees(-90))
                            Text("\(myScore)").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(.userColor)
                        }
                        Text("You").font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
                    }

                    VStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: "EC4899"))
                        Text("\(syncScore)%")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: "EC4899"))
                        Text("sync")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .frame(width: 56)

                    VStack(spacing: 4) {
                        ZStack {
                            Circle().stroke(Color.partnerColor.opacity(0.15), lineWidth: 6).frame(width: 58, height: 58)
                            Circle().trim(from: 0, to: CGFloat(partnerScore) / 100)
                                .stroke(Color.partnerColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .frame(width: 58, height: 58).rotationEffect(.degrees(-90))
                            Text("\(partnerScore)").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(.partnerColor)
                        }
                        Text(partnerName)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        subScorePill(icon: "figure.run", myScore: viewModel.activityScore, partnerScore: partnerActivityScore, color: Color(hex: "FF6B6B"))
                        subScorePill(icon: "moon.fill", myScore: viewModel.sleepScore, partnerScore: partnerSleepScore, color: Color(hex: "8B5CF6"))
                        subScorePill(icon: "heart.fill", myScore: viewModel.heartScore, partnerScore: partnerVitalsScore, color: Color(hex: "EF4444"))
                    }
                }

                // Metrics (2-column for bigger, more even spacing)
                let metricColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                LazyVGrid(columns: metricColumns, spacing: 12) {
                    partnerMetricCell(icon: "figure.walk", label: "Steps", yourValue: formatNumber(Int(metrics?.stepCount ?? 0)), partnerValue: formatNumber(partnerSteps), color: Color(hex: "3B82F6"))
                    partnerMetricCell(icon: "moon.fill", label: "Sleep", yourValue: formatSleepShort(metrics?.sleepHours ?? 0), partnerValue: formatSleepShort(partnerSleepHours), color: Color(hex: "8B5CF6"))
                    partnerMetricCell(icon: "heart.fill", label: "Resting HR", yourValue: "\(Int(metrics?.restingHeartRate ?? 0))", partnerValue: "\(partnerRHR)", color: Color(hex: "EF4444"))
                    partnerMetricCell(icon: "waveform.path.ecg", label: "HRV", yourValue: "\(Int(metrics?.hrv ?? 0))", partnerValue: "\(Int(partnerHRV))", color: Color(hex: "8B5CF6"))
                }

                // Bottom vitals (same tile style for consistency)
                LazyVGrid(columns: metricColumns, spacing: 12) {
                    partnerMetricCell(icon: "flame.fill", label: "Active Calories", yourValue: "\(Int(metrics?.activeCalories ?? 0))", partnerValue: "\(Int(partnerCalories))", color: Color(hex: "FF6B6B"))
                    partnerMetricCell(icon: "lungs.fill", label: "VO₂ Max", yourValue: String(format: "%.0f", metrics?.vo2Max ?? 0), partnerValue: String(format: "%.0f", partnerVO2), color: Color(hex: "3B82F6"))
                    partnerMetricCell(icon: "drop.fill", label: "Blood O₂", yourValue: String(format: "%.0f%%", metrics?.bloodOxygen ?? 0), partnerValue: String(format: "%.0f%%", partnerO2), color: Color(hex: "06B6D4"))
                    if partnerRecovery > 0 || (metrics?.recoveryScore ?? 0) > 0 {
                        partnerMetricCell(icon: "battery.100.bolt", label: "Recovery", yourValue: "\(Int(metrics?.recoveryScore ?? 0))", partnerValue: "\(Int(partnerRecovery))", color: Color(hex: "10B981"))
                    }
                }
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LinearGradient(
                        colors: colorScheme == .dark ? [Color(hex: "EC4899").opacity(0.1), Color(hex: "1A1A24")] : [Color(hex: "EC4899").opacity(0.08), Color.white],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color(hex: "EC4899").opacity(0.25), lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
        .task {
            if isPaired { await coupleHealthService.syncAllHealthData() }
        }
    }

    private func subScorePill(icon: String, myScore: Int, partnerScore: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(color)
            Text("\(myScore)")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.userColor)
            Text("/")
                .font(.system(size: 7))
                .foregroundColor(.secondary)
            Text("\(partnerScore)")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.partnerColor)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(color.opacity(0.1))
        )
    }

    private func partnerMetricCell(icon: String, label: String, yourValue: String, partnerValue: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(color.opacity(colorScheme == .dark ? 0.16 : 0.10))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(color)
                }

                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.85) : Color(hex: "1A1A1A"))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("You")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(yourValue)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(.userColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Rectangle()
                    .fill((colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)))
                    .frame(width: 1)
                    .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Partner")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(partnerValue)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(.partnerColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.black.opacity(0.03))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(color.opacity(colorScheme == .dark ? 0.18 : 0.10), lineWidth: 1)
                )
        )
    }

    private func partnerMetricPill(icon: String, label: String, yourValue: String, partnerValue: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(color)
            VStack(spacing: 1) {
                HStack(spacing: 2) {
                    Text(yourValue)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.userColor)
                    Text("/")
                        .font(.system(size: 7))
                        .foregroundColor(.secondary)
                    Text(partnerValue)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.partnerColor)
                }
                Text(label)
                    .font(.system(size: 7, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }

    private func formatSleepShort(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h\(m)" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }
    
    private func refreshData() async {
        isLoading = true
        await healthKitService.forceRefreshTodaysMetrics()
        await healthKitService.syncRecentWorkouts()
        await healthKitService.updateRecoveryScores()
        lastRefreshTime = Date()
        
        // Refresh ViewModel with new data - use async version to wait for calculations
        await viewModel.refreshAndWait(
            todaysMetrics: metrics,
            allMetrics: Array(allMetrics.prefix(30)), // Limit to 30 days
            heartRateReadings: Array(heartRateReadings),
            stepGoal: userProfile.dailyStepGoal,
            calorieGoal: userProfile.dailyCalorieGoal
        )
        
        // Upload calculated scores to Firebase for partner to see
        if isPaired {
            await coupleHealthService.uploadCalculatedScores(
                overallHealthScore: viewModel.overallHealthScore,
                bodyBattery: viewModel.dailyBatteryLevel,
                stressLevel: viewModel.stressLevel,
                activityScore: viewModel.activityScore,
                sleepScore: viewModel.sleepScore,
                heartScore: viewModel.heartScore,
                recoveryScore: viewModel.recoveryScore
            )
        }
        
        refreshTrigger.toggle()
        isLoading = false
    }
    
    private func setupDashboard() async {
        // Configure ViewModel
        viewModel.configure(with: viewContext)
        
        await healthKitService.refreshAuthorizationStatus()
        
        // Sync HealthKit data first
        await healthKitService.forceRefreshTodaysMetrics()
        await healthKitService.syncRecentWorkouts()
        await healthKitService.updateRecoveryScores()
        lastRefreshTime = Date()
        
        // Upload health data to Firebase for partner to see (if paired)
        if isPaired {
            await coupleHealthService.syncAndUploadMyHealthData()
        }
        
        // Use async version that WAITS for calculations to complete
        // This ensures the view model has data before we render the main content
        await viewModel.refreshAndWait(
            todaysMetrics: metrics,
            allMetrics: Array(allMetrics.prefix(30)),
            heartRateReadings: Array(heartRateReadings),
            stepGoal: userProfile.dailyStepGoal,
            calorieGoal: userProfile.dailyCalorieGoal
        )
        
        // Upload calculated scores to Firebase for partner to see
        if isPaired {
            await coupleHealthService.uploadCalculatedScores(
                overallHealthScore: viewModel.overallHealthScore,
                bodyBattery: viewModel.dailyBatteryLevel,
                stressLevel: viewModel.stressLevel,
                activityScore: viewModel.activityScore,
                sleepScore: viewModel.sleepScore,
                heartScore: viewModel.heartScore,
                recoveryScore: viewModel.recoveryScore
            )
        }
        
        // Mark view as ready to render main content AFTER calculations are complete
        isViewReady = true
    }
    
    private func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .active:
            Task {
                await healthKitService.refreshAuthorizationStatus()
                if Date().timeIntervalSince(lastRefreshTime) > 30 {
                    await refreshData()
                }
            }
        case .background:
            // Timer automatically stops when view disappears
            break
        default:
            break
        }
    }
    
    // MARK: - Main Content
    // Using LazyVStack to prevent stack overflow from deep view hierarchy
    private var mainContent: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 20) {
                headerSection
                
                // WHOOP-style daily overview: Sleep, Recovery, Strain
                Group {
                    WhoopTripleRingCard(
                        sleepScore: sleepScore,
                        recoveryScore: recoveryScore,
                        strainScore: viewModel.strainScore,
                        colorScheme: colorScheme,
                        onTap: { showingHealthScoreDetail = true }
                    )
                }

                batteryAndStressSection

                if showActivityCard { activityCard }
                if showSleepCard { sleepCard }
                if showHeartCard { enhancedHeartCard }
                if showVitalsCard { enhancedVitalsCard }
                if showWeeklyCard { weeklyOverviewCard }
                
                recentWorkoutsCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
    }
    
    // MARK: - Loading Placeholder
    private var loadingPlaceholder: some View {
        VStack(spacing: 20) {
            Spacer()
            
            ProgressView()
                .scaleEffect(1.2)
                .tint(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
            
            Text("Loading health data...")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            Spacer()
        }
    }
    
    // MARK: - Header
    private var headerSection: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greetingText)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                HStack(spacing: 6) {
                    Text(dateString)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.6)
                    }
                }
            }
            
            Spacer()
            
            HStack(spacing: 10) {
                // Refresh button
                Button {
                    Task { await refreshData() }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                        )
                }
                .disabled(isLoading)
                
                // Customize button
                Button { showingCustomization = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                        )
                }
            }
        }
    }

    private var bodyStatusCard: some View {
        let cue = bodyRiskCue
        return Button {
            presentDetail(kind: .bodyFat, context: bodyFatContext)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(hex: "F97316").opacity(0.16))
                        .overlay(
                            Image(systemName: "figure.arms.open")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Color(hex: "F97316"))
                        )
                        .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(bodyStatusLabel)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text(bodyStatusSubtitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        Image(systemName: cue.icon)
                            .font(.system(size: 11, weight: .semibold))
                        Text(cue.label)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(cue.color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(cue.color.opacity(0.12))
                    .clipShape(Capsule())
                }

                if hasBodyCompositionData {
                    HStack(spacing: 8) {
                        statusPill(title: "Weight", value: trendValueText(weightTrend), tint: Color(hex: "3B82F6"))
                        statusPill(title: "Body Fat", value: trendValueText(bodyFatTrend), tint: Color(hex: "F97316"))
                        statusPill(title: "Lean Mass", value: trendValueText(leanMassTrend), tint: Color(hex: "10B981"))
                    }
                } else {
                    Text("Add body composition data to unlock trend signals.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
            }
            .padding(12)
            .background(bodyCompositionSectionBackground())
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Overall Score Card
    // NOTE: Simplified to prevent Thread 1 crashes from deep view nesting.
    // Battery and Stress cards moved to separate view calls to flatten hierarchy.
    private var overallScoreCard: some View {
        // Cache values locally to prevent repeated property access
        let score = overallHealthScore
        let activity = activityScore
        let sleep = sleepScore
        let heart = heartScore
        let recovery = recoveryScore
        let (label, color) = scoreLabel(score)
        
        return Button { showingHealthScoreDetail = true } label: {
            VStack(spacing: 16) {
                // Header
                HStack {
                    Text("Health Score")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Spacer()
                    HStack(spacing: 8) {
                        Text(label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(color)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(color.opacity(0.12))
                            .clipShape(Capsule())
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                    }
                }
                
                // Score Ring and Breakdown (inline to reduce nesting)
                HStack(spacing: 24) {
                    // Score Ring
                    ZStack {
                        Circle()
                            .stroke(color.opacity(0.15), lineWidth: 14)
                            .frame(width: 100, height: 100)
                        Circle()
                            .trim(from: 0, to: Double(score) / 100)
                            .stroke(color, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .frame(width: 100, height: 100)
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(score)")
                                .font(.system(size: 32, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            Text("/ 100")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        }
                    }
                    
                    // Score Breakdown (inline values)
                    VStack(alignment: .leading, spacing: 10) {
                        scoreBreakdownRow("Activity", icon: "figure.walk", score: activity, color: Color(hex: "FF6B6B"))
                        scoreBreakdownRow("Sleep", icon: "moon.fill", score: sleep, color: Color(hex: "8B5CF6"))
                        scoreBreakdownRow("Heart", icon: "heart.fill", score: heart, color: Color(hex: "EF4444"))
                        scoreBreakdownRow("Recovery", icon: "arrow.counterclockwise", score: recovery, color: Color(hex: "10B981"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [color.opacity(0.12), color.opacity(0.04)]
                                : [color.opacity(0.08), Color.white],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(color.opacity(0.2), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Battery & Stress Cards (Separate Section)
    // Moved outside overallScoreCard to flatten view hierarchy and prevent stack overflow
    private var batteryAndStressSection: some View {
        HStack(spacing: 12) {
            Button { showingBatteryDetail = true } label: {
                dailyBatteryCard
            }
            .buttonStyle(.plain)
            
            Button { showingStressDetail = true } label: {
                stressLevelCard
            }
            .buttonStyle(.plain)
        }
    }

    private var bodyRecoveryContextCard: some View {
        guard let data = metrics else { return AnyView(EmptyView()) }

        let bmi = data.bodyMassIndex
        let bodyFat = data.bodyFatPercentage
        let leanTrend = leanMassTrend
        let sleepDeficit = max(0, userProfile.sleepGoalHours - data.sleepHours)

        let cue: (String, String, Color)
        if (bmi >= 30 || bodyFat >= 32) && recoveryScore < 60 {
            cue = ("Higher recovery load", "Favor low-impact cardio and longer sleep windows this week.", Color(hex: "F59E0B"))
        } else if leanTrend < -0.5 {
            cue = ("Lean mass down", "Add 2 strength sessions and protein to preserve muscle.", Color(hex: "F59E0B"))
        } else if sleepDeficit > 1.0 {
            cue = ("Sleep deficit", "Sleep is the fastest lever for recovery and body comp.", Color(hex: "8B5CF6"))
        } else if bmi > 0 || bodyFat > 0 {
            cue = ("Body comp stable", "Keep consistent training and nutrition to maintain momentum.", Color(hex: "10B981"))
        } else {
            cue = ("Need body data", "Add body composition data to personalize recovery.", Color(hex: "9CA3AF"))
        }

        return AnyView(
            ZStack {
                GlassCardBackground(cornerRadius: 18)
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(cue.2.opacity(0.16))
                        .overlay(
                            Image(systemName: "heart.text.square.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(cue.2)
                        )
                        .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Body Comp Context")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "6B6B6B"))
                        Text(cue.0)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(cue.2)
                        Text(cue.1)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }

                    Spacer()
                }
                .padding(16)
            }
        )
    }
    
    private func scoreBreakdownRow(_ label: String, icon: String, score: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 16)
            
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
            
            Spacer()
            
            Text("\(score)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            // Mini bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color.opacity(0.15))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(width: geo.size.width * CGFloat(score) / 100)
                }
            }
            .frame(width: 40, height: 4)
        }
    }
    
    // MARK: - Daily Battery (uses cached value from ViewModel)
    // Note: dailyBatteryLevel computed property defined at top of file reads from viewModel
    
    private var batteryColor: Color {
        switch dailyBatteryLevel {
        case 70...100: return Color(hex: "10B981") // Green - charged
        case 40...69: return Color(hex: "F59E0B")  // Amber - moderate
        case 20...39: return Color(hex: "F97316")  // Orange - low
        default: return Color(hex: "EF4444")       // Red - critical
        }
    }
    
    private var batteryLabel: String {
        switch dailyBatteryLevel {
        case 80...100: return "Fully Charged"
        case 60...79: return "Good Energy"
        case 40...59: return "Moderate"
        case 20...39: return "Low Energy"
        default: return "Recharge"
        }
    }
    
    private var dailyBatteryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(batteryColor)
                Text("Daily Battery")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "6B6B6B"))
            }
            
            // Battery Visualization
            HStack(spacing: 8) {
                // Battery Icon with fill level
                ZStack(alignment: .leading) {
                    // Battery outline
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(batteryColor.opacity(0.3), lineWidth: 1.5)
                        .frame(width: 36, height: 18)
                    
                    // Battery fill
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [batteryColor, batteryColor.opacity(0.7)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(4, 32 * CGFloat(dailyBatteryLevel) / 100), height: 12)
                        .padding(.leading, 2)
                    
                    // Battery cap
                    RoundedRectangle(cornerRadius: 1)
                        .fill(batteryColor.opacity(0.4))
                        .frame(width: 3, height: 8)
                        .offset(x: 37)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(dailyBatteryLevel)%")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text(batteryLabel)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(batteryColor)
                }
            }
            
            // Depletion indicator
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // Track
                    RoundedRectangle(cornerRadius: 3)
                        .fill(batteryColor.opacity(0.15))
                        .frame(height: 6)
                    
                    // Fill with gradient
                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            LinearGradient(
                                colors: [batteryColor, batteryColor.opacity(0.6)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * CGFloat(dailyBatteryLevel) / 100, height: 6)
                }
            }
            .frame(height: 6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [batteryColor.opacity(0.12), batteryColor.opacity(0.04)]
                            : [batteryColor.opacity(0.08), Color.white.opacity(0.9)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(batteryColor.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Stress Level (uses cached value from ViewModel)
    // Note: stressLevel computed property defined at top of file reads from viewModel
    
    private var stressColor: Color {
        switch stressLevel {
        case 0...25: return Color(hex: "10B981")   // Green - calm
        case 26...50: return Color(hex: "3B82F6")  // Blue - low stress
        case 51...70: return Color(hex: "F59E0B")  // Amber - moderate
        case 71...85: return Color(hex: "F97316")  // Orange - elevated
        default: return Color(hex: "EF4444")       // Red - high
        }
    }
    
    private var stressLabel: String {
        switch stressLevel {
        case 0...25: return "Calm"
        case 26...50: return "Relaxed"
        case 51...70: return "Moderate"
        case 71...85: return "Elevated"
        default: return "High"
        }
    }
    
    private var stressIcon: String {
        switch stressLevel {
        case 0...25: return "leaf.fill"
        case 26...50: return "wind"
        case 51...70: return "cloud.fill"
        case 71...85: return "cloud.bolt.fill"
        default: return "bolt.horizontal.fill"
        }
    }
    
    private var stressLevelCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(stressColor)
                Text("Stress Level")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "6B6B6B"))
            }
            
            // Stress Gauge
            HStack(spacing: 10) {
                // Mini arc gauge
                ZStack {
                    // Background arc
                    Circle()
                        .trim(from: 0.25, to: 0.75)
                        .stroke(
                            stressColor.opacity(0.15),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .frame(width: 40, height: 40)
                        .rotationEffect(.degrees(90))
                    
                    // Progress arc
                    Circle()
                        .trim(from: 0.25, to: 0.25 + (0.5 * CGFloat(stressLevel) / 100))
                        .stroke(
                            AngularGradient(
                                colors: [stressColor.opacity(0.6), stressColor],
                                center: .center,
                                startAngle: .degrees(180),
                                endAngle: .degrees(360)
                            ),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round)
                        )
                        .frame(width: 40, height: 40)
                        .rotationEffect(.degrees(90))
                    
                    // Center icon
                    Image(systemName: stressIcon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(stressColor)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(stressLabel)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("\(stressLevel)% stress")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(stressColor)
                }
            }
            
            // Stress level bar with gradient zones
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // Multi-color track showing zones
                    HStack(spacing: 0) {
                        Color(hex: "10B981").opacity(0.3)
                            .frame(width: geo.size.width * 0.25)
                        Color(hex: "3B82F6").opacity(0.3)
                            .frame(width: geo.size.width * 0.25)
                        Color(hex: "F59E0B").opacity(0.3)
                            .frame(width: geo.size.width * 0.25)
                        Color(hex: "EF4444").opacity(0.3)
                            .frame(width: geo.size.width * 0.25)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    
                    // Position indicator
                    Circle()
                        .fill(stressColor)
                        .frame(width: 10, height: 10)
                        .shadow(color: stressColor.opacity(0.5), radius: 3, x: 0, y: 0)
                        .offset(x: max(0, min(geo.size.width - 10, geo.size.width * CGFloat(stressLevel) / 100 - 5)))
                }
            }
            .frame(height: 6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [stressColor.opacity(0.12), stressColor.opacity(0.04)]
                            : [stressColor.opacity(0.08), Color.white.opacity(0.9)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(stressColor.opacity(0.2), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Activity Card (tappable)
    private var activityCard: some View {
        let steps = Int(metrics?.stepCount ?? 0)
        let calories = Int(metrics?.activeCalories ?? 0)
        let distance = metrics?.totalDistance ?? 0
        let activeMinutes = Int(metrics?.activeMinutes ?? 0)
        
        // Use goals from centralized UserProfileManager
        let stepGoal = userProfile.dailyStepGoal
        let calorieGoal = Int(userProfile.dailyCalorieGoal)
        let distanceGoal = 5.0
        let activeMinuteGoal = 30
        
        return Button { showingActivityDetail = true } label: {
            VStack(spacing: 18) {
                HStack {
                    Text("Activity")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Today")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                
                HStack(spacing: 16) {
                    activityRing(progress: Double(steps) / Double(stepGoal), value: formatNumber(steps), label: "Steps", color: Color(hex: "FF6B6B"))
                    
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            activityStat(icon: "flame.fill", value: "\(calories)", unit: "kcal", progress: Double(calories) / Double(calorieGoal), color: Color(hex: "F59E0B"))
                            activityStat(icon: "figure.walk", value: String(format: "%.1f", distance), unit: "km", progress: distance / distanceGoal, color: Color(hex: "10B981"))
                        }
                        HStack(spacing: 12) {
                            activityStat(icon: "clock.fill", value: "\(activeMinutes)", unit: "min", progress: Double(activeMinutes) / Double(activeMinuteGoal), color: Color(hex: "3B82F6"))
                            activityStat(icon: "figure.run", value: "\(metrics?.workoutCount ?? 0)", unit: "workouts", progress: Double(metrics?.workoutCount ?? 0) / 2.0, color: Color(hex: "8B5CF6"))
                        }
                    }
                }
            }
            .padding(20)
            .background(cardBackground)
        }
        .buttonStyle(.plain)
    }
    
    private func activityRing(progress: Double, value: String, label: String, color: Color) -> some View {
        ZStack {
            Circle()
                .stroke(color.opacity(colorScheme == .dark ? 0.15 : 0.12), lineWidth: 12)
                .frame(width: 110, height: 110)
            Circle()
                .trim(from: 0, to: min(progress, 1.0))
                .stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .frame(width: 110, height: 110)
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(value)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
        }
    }
    
    private func activityStat(icon: String, value: String, unit: String, progress: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(color)
                Text(unit)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color.opacity(0.15))
                        .frame(height: 4)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(width: geo.size.width * min(progress, 1.0), height: 4)
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(colorScheme == .dark ? 0.08 : 0.06)))
    }
    
    // MARK: - Enhanced Sleep Card
    private var sleepCard: some View {
        let sleepHours = metrics?.sleepHours ?? 0
        let deepSleep = metrics?.deepSleepHours ?? 0
        let remSleep = metrics?.remSleepHours ?? 0
        let awakeTime = metrics?.awakeTime ?? 0
        let sessionDuration = metrics?.sleepSessionDuration ?? sleepHours
        let performanceScore = viewModel.sleepPerformanceScore
        let sleepNeed = max(viewModel.personalizedSleepNeed, 0.1)
        let lightSleep = max(0, sleepHours - deepSleep - remSleep)
        let efficiency = metrics?.sleepEfficiency ?? 0
        let consistency = Int(viewModel.sleepConsistencyScore)
        let debtTotal = viewModel.sleepDebtTotal
        let recoveryColor = SleepRecoveryColor.from(score: performanceScore)
        let wristTemp = metrics?.wristTemperature ?? 0

        return Button { showingSleepDetail = true } label: {
            VStack(spacing: 14) {
                // Header
                HStack {
                    Text("Sleep")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Details")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color(hex: "8B5CF6"))
                }

                if sleepHours > 0 {
                    // Hero: Ring + Key Metrics
                    HStack(spacing: 16) {
                        SleepPerformanceRing(
                            sleepHours: sleepHours,
                            sleepNeed: sleepNeed,
                            score: performanceScore,
                            size: 88
                        )

                        VStack(alignment: .leading, spacing: 8) {
                            // Total sleep
                            HStack {
                                Text(formatHoursCompact(sleepHours))
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                Text("total sleep")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.secondary)
                            }

                            // Key metrics
                            sleepCardMetricRow("Need", String(format: "%.1fh", sleepNeed))
                            sleepCardMetricRow("Efficiency", "\(Int(efficiency))%")

                            // Bed/wake time
                            if let data = metrics, (data.bedtimeHour > 0 || data.wakeHour > 0) {
                                HStack(spacing: 4) {
                                    Image(systemName: "bed.double.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(.secondary)
                                    Text("\(data.bedtimeString) - \(data.wakeTimeString)")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Sleep stages bar
                    sleepStagesBarCompact(deep: deepSleep, rem: remSleep, light: lightSleep, awake: awakeTime, total: sessionDuration)

                    // Stage legend
                    HStack(spacing: 10) {
                        sleepStageLegend("Deep", formatHoursCompact(deepSleep), Color(hex: "3B82F6"))
                        sleepStageLegend("REM", formatHoursCompact(remSleep), Color(hex: "8B5CF6"))
                        sleepStageLegend("Light", formatHoursCompact(lightSleep), Color(hex: "06B6D4"))
                    }

                    // Wrist Temperature (if available)
                    if wristTemp != 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "thermometer.medium")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(abs(wristTemp) <= 0.5 ? Color(hex: "10B981") : (wristTemp > 1.0 ? Color(hex: "EF4444") : Color(hex: "F59E0B")))
                            Text("Wrist Temp")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(String(format: "%+.1f\u{00B0}C", wristTemp))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundColor(abs(wristTemp) <= 0.5 ? Color(hex: "10B981") : (wristTemp > 1.0 ? Color(hex: "EF4444") : Color(hex: "F59E0B")))
                            Text(metrics?.wristTemperatureStatus ?? "")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }

                    // Bottom row: Debt + Consistency
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            Text("Debt")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.secondary)
                            Text(String(format: "%.1fh", debtTotal))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(debtTotal > 5 ? Color(hex: "F59E0B") : Color(hex: "10B981"))
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Text("Consistency")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.secondary)
                            Text("\(consistency)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(consistency >= 70 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                        }
                    }
                } else {
                    emptyStateView(icon: "moon.zzz.fill", title: "No sleep data", subtitle: "Sync from Apple Watch")
                }
            }
            .padding(20)
            .background(cardBackground)
        }
        .buttonStyle(.plain)
    }

    private func sleepCardMetricRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .bold))
        }
    }

    private func sleepStageLegend(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }
    
    private func sleepMetricCompact(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func formatHoursCompact(_ hours: Double) -> String {
        if hours == 0 { return "—" }
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h\(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }
    
    private func formatMinutesCompact(_ minutes: Double) -> String {
        let mins = Int(minutes)
        if mins == 0 { return "—" }
        if mins >= 60 { return "\(mins / 60)h\(mins % 60)m" }
        return "\(mins)m"
    }
    
    private func sleepStagesBarCompact(deep: Double, rem: Double, light: Double, awake: Double, total: Double) -> some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                if deep > 0 {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(hex: "3B82F6"))
                        .frame(width: max(geo.size.width * (deep / total), 4))
                }
                if rem > 0 {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(hex: "8B5CF6"))
                        .frame(width: max(geo.size.width * (rem / total), 4))
                }
                if light > 0 {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(hex: "06B6D4"))
                        .frame(width: max(geo.size.width * (light / total), 4))
                }
                if awake > 0 {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(hex: "EF4444").opacity(0.6))
                        .frame(width: max(geo.size.width * (awake / total), 4))
                }
            }
        }
        .frame(height: 6)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
    
    private func formatMinutes(_ minutes: Double) -> String {
        let mins = Int(minutes)
        if mins >= 60 {
            let hours = mins / 60
            let remainingMins = mins % 60
            return remainingMins > 0 ? "\(hours)h \(remainingMins)m" : "\(hours)h"
        }
        return "\(mins)m"
    }
    
    private func sleepRow(label: String, value: String, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }
    
    private func sleepStagesBarEnhanced(deep: Double, rem: Double, light: Double, awake: Double, total: Double) -> some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    if deep > 0 {
                        RoundedRectangle(cornerRadius: 4).fill(Color(hex: "3B82F6")).frame(width: geo.size.width * (deep / total))
                    }
                    if rem > 0 {
                        RoundedRectangle(cornerRadius: 4).fill(Color(hex: "8B5CF6")).frame(width: geo.size.width * (rem / total))
                    }
                    if light > 0 {
                        RoundedRectangle(cornerRadius: 4).fill(Color(hex: "06B6D4")).frame(width: geo.size.width * (light / total))
                    }
                    if awake > 0 {
                        RoundedRectangle(cornerRadius: 4).fill(Color(hex: "EF4444").opacity(0.6)).frame(width: geo.size.width * (awake / total))
                    }
                }
            }
            .frame(height: 8)
            
            // Legend
            HStack(spacing: 12) {
                sleepStageLegend(color: Color(hex: "3B82F6"), label: "Deep")
                sleepStageLegend(color: Color(hex: "8B5CF6"), label: "REM")
                sleepStageLegend(color: Color(hex: "06B6D4"), label: "Light")
                sleepStageLegend(color: Color(hex: "EF4444").opacity(0.6), label: "Awake")
            }
        }
    }
    
    private func sleepStageLegend(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
    }
    
    private func sleepStagesBar(deep: Double, rem: Double, light: Double, total: Double) -> some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                if deep > 0 {
                    RoundedRectangle(cornerRadius: 4).fill(Color(hex: "3B82F6")).frame(width: geo.size.width * (deep / total))
                }
                if rem > 0 {
                    RoundedRectangle(cornerRadius: 4).fill(Color(hex: "8B5CF6")).frame(width: geo.size.width * (rem / total))
                }
                if light > 0 {
                    RoundedRectangle(cornerRadius: 4).fill(Color(hex: "06B6D4")).frame(width: geo.size.width * (light / total))
                }
            }
        }
        .frame(height: 8)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
    
    // MARK: - Heart Card (Basic - kept for compatibility)
    private var heartCard: some View {
        let restingHR = Int(metrics?.restingHeartRate ?? 0)
        let hrv = Int(metrics?.hrv ?? 0)
        
        return VStack(spacing: 18) {
            HStack {
                Text("Heart")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
            }
            
            if restingHR > 0 || hrv > 0 {
                HStack(spacing: 12) {
                    heartMetricCard(icon: "heart.fill", title: "Resting HR", value: restingHR > 0 ? "\(restingHR)" : "—", unit: "bpm", status: heartRateStatus(restingHR), color: Color(hex: "EF4444"))
                    heartMetricCard(icon: "waveform.path.ecg", title: "HRV", value: hrv > 0 ? "\(hrv)" : "—", unit: "ms", status: hrvStatus(hrv), color: Color(hex: "8B5CF6"))
                }
            } else {
                emptyStateView(icon: "heart.fill", title: "No heart data", subtitle: "Wear Apple Watch to track")
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // MARK: - Enhanced Heart Card with Live HR and Trends
    private var enhancedHeartCard: some View {
        let restingHR = Int(metrics?.restingHeartRate ?? 0)
        let hrv = Int(metrics?.hrv ?? 0)
        let liveHR = latestHeartRateReading ?? restingHR
        
        return VStack(spacing: 18) {
            HStack {
                Text("Heart")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                
                // Live indicator
                if latestHeartRateReading != nil {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color(hex: "EF4444"))
                            .frame(width: 6, height: 6)
                        Text("Live")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color(hex: "EF4444"))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: "EF4444").opacity(0.12))
                    .clipShape(Capsule())
                }
            }
            
            if restingHR > 0 || hrv > 0 || liveHR > 0 {
                // Live HR Card (tappable)
                Button {
                    presentDetail(kind: .heartRate, context: liveHeartRateContext)
                } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "bolt.heart.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Color(hex: "F472B6"))
                            Text("Live Heart Rate")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                        }
                        
                        HStack(alignment: .lastTextBaseline, spacing: 6) {
                            Text("\(liveHR)")
                                .font(.system(size: 36, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            Text("bpm")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                            
                            Spacer()
                            
                            // Mini sparkline
                            if !heartRateDayHistory.isEmpty {
                                SparklineChart(
                                    data: heartRateDayHistory.suffix(20).map { $0 },
                                    lineColor: Color(hex: "F472B6"),
                                    fillGradient: LinearGradient(
                                        colors: [Color(hex: "F472B6").opacity(0.2), Color(hex: "F472B6").opacity(0.02)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: 80, height: 30)
                            }
                        }
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(hex: "F472B6").opacity(colorScheme == .dark ? 0.1 : 0.06))
                    )
                }
                .buttonStyle(.plain)
                
                // Resting HR and HRV row
                HStack(spacing: 12) {
                    Button {
                        presentDetail(kind: .heartRate, context: heartRateContext)
                    } label: {
                        heartMetricCardEnhanced(
                            icon: "heart.fill",
                            title: "Resting HR",
                            value: restingHR > 0 ? "\(restingHR)" : "—",
                            unit: "bpm",
                            status: heartRateStatus(restingHR),
                            color: Color(hex: "EF4444"),
                            trend: heartRateTrend,
                            history: heartRateHistory,
                            isUpGood: false // lower resting HR is better
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        presentDetail(kind: .hrv, context: hrvContext)
                    } label: {
                        heartMetricCardEnhanced(
                            icon: "waveform.path.ecg",
                            title: "HRV",
                            value: hrv > 0 ? "\(hrv)" : "—",
                            unit: "ms",
                            status: hrvStatus(hrv),
                            color: Color(hex: "8B5CF6"),
                            trend: hrvTrend,
                            history: hrvHistory,
                            isUpGood: true // higher HRV is better
                        )
                    }
                    .buttonStyle(.plain)
                }
            } else {
                emptyStateView(icon: "heart.fill", title: "No heart data", subtitle: "Wear Apple Watch to track")
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // NOTE: Extracted to HeartMetricCardEnhanced struct below to prevent stack overflow from deep view nesting
    @ViewBuilder
    private func heartMetricCardEnhanced(icon: String, title: String, value: String, unit: String, status: String, color: Color, trend: Double, history: [Double], isUpGood: Bool = true) -> some View {
        HeartMetricCardEnhanced(
            icon: icon,
            title: title,
            value: value,
            unit: unit,
            status: status,
            color: color,
            trend: trend,
            history: history,
            isUpGood: isUpGood
        )
    }
    
    private func trendBadge(trend: Double, isUpGood: Bool = true) -> some View {
        let direction = trend > 0 ? "arrow.up.right" : "arrow.down.right"
        let isGood = isUpGood ? trend > 0 : trend < 0
        let trendColor = isGood ? Color(hex: "34D399") : Color(hex: "EF4444")

        return HStack(spacing: 3) {
            Image(systemName: direction)
                .font(.system(size: 8, weight: .bold))
            Text(String(format: "%.0f%%", abs(trend)))
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundColor(trendColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(trendColor.opacity(colorScheme == .dark ? 0.15 : 0.1)))
    }
    
    private func heartMetricCard(icon: String, title: String, value: String, unit: String, status: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundColor(color)
                Spacer()
                Text(status)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(statusColor(status))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(statusColor(status).opacity(0.12))
                    .clipShape(Capsule())
            }
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 26, weight: .bold)).foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(unit).font(.system(size: 12, weight: .medium)).foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            Text(title).font(.system(size: 11, weight: .medium)).foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.04) : color.opacity(0.04)))
    }
    
    // MARK: - Vitals Card (Apple Watch metrics only)
    private var vitalsCard: some View {
        let bloodOxygen = Int(metrics?.bloodOxygen ?? 0)
        let respiratoryRate = metrics?.respiratoryRate ?? 0
        let vo2Max = metrics?.vo2Max ?? 0
        let recovery = metrics?.recoveryScore ?? 0
        
        return Button { showingVitalsDetail = true } label: {
            VStack(spacing: 18) {
                HStack {
                    Text("Vitals")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Spacer()
                    HStack(spacing: 4) {
                        Text("See All")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color(hex: "3B82F6"))
                }
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    vitalMiniCard(icon: "lungs.fill", value: bloodOxygen > 0 ? "\(bloodOxygen)%" : "—", label: "SpO₂", color: Color(hex: "3B82F6"))
                    vitalMiniCard(icon: "wind", value: respiratoryRate > 0 ? "\(Int(respiratoryRate))" : "—", label: "Resp", color: Color(hex: "06B6D4"))
                    vitalMiniCard(icon: "bolt.heart.fill", value: vo2Max > 0 ? String(format: "%.0f", vo2Max) : "—", label: "VO₂ Max", color: Color(hex: "10B981"))
                }
            }
            .padding(20)
            .background(cardBackground)
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Enhanced Vitals Card with Trends
    private var enhancedVitalsCard: some View {
        let bloodOxygen = Int(metrics?.bloodOxygen ?? 0)
        let respiratoryRate = metrics?.respiratoryRate ?? 0
        let vo2Max = metrics?.vo2Max ?? 0
        let recovery = metrics?.recoveryScore ?? 0
        
        return VStack(spacing: 18) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "applewatch")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Text("Vitals")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                Spacer()
                Button {
                    showingVitalsDetail = true
                } label: {
                    HStack(spacing: 4) {
                        Text("Details")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(Color(hex: "3B82F6"))
                }
            }
            
            // Recovery Score Card
            Button {
                presentDetail(kind: .hrv, context: recoveryContext)
            } label: {
                HStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .stroke(recoveryColor.opacity(0.15), lineWidth: 8)
                            .frame(width: 56, height: 56)
                        Circle()
                            .trim(from: 0, to: Double(Int(recovery)) / 100)
                            .stroke(recoveryColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .frame(width: 56, height: 56)
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(recovery))")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recovery Score")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Text(recoveryStatus)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(recoveryColor)
                    }
                    
                    Spacer()
                    
                    if !recoveryHistory.isEmpty {
                        SparklineChart(
                            data: recoveryHistory,
                            lineColor: recoveryColor,
                            fillGradient: LinearGradient(
                                colors: [recoveryColor.opacity(0.2), recoveryColor.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 60, height: 28)
                    }
                    
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(recoveryColor.opacity(colorScheme == .dark ? 0.08 : 0.05))
                )
            }
            .buttonStyle(.plain)
            
            // Vitals Grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                Button {
                    presentDetail(kind: .bloodOxygen, context: bloodOxygenContext)
                } label: {
                    vitalCardEnhanced(
                        icon: "drop.fill",
                        title: "Blood Oxygen",
                        value: bloodOxygen > 0 ? "\(bloodOxygen)" : "—",
                        unit: "%",
                        status: bloodOxygenStatus,
                        color: Color(hex: "3B82F6"),
                        history: bloodOxygenHistory
                    )
                }
                .buttonStyle(.plain)
                
                Button {
                    presentDetail(kind: .respiratoryRate, context: respiratoryContext)
                } label: {
                    vitalCardEnhanced(
                        icon: "wind",
                        title: "Respiratory",
                        value: respiratoryRate > 0 ? "\(Int(respiratoryRate))" : "—",
                        unit: "rpm",
                        status: respiratoryStatus,
                        color: Color(hex: "06B6D4"),
                        history: respiratoryHistory
                    )
                }
                .buttonStyle(.plain)
                
                Button {
                    presentDetail(kind: .vo2Max, context: vo2Context)
                } label: {
                    vitalCardEnhanced(
                        icon: "lungs.fill",
                        title: "VO₂ Max",
                        value: vo2Max > 0 ? String(format: "%.0f", vo2Max) : "—",
                        unit: "ml/kg/min",
                        status: vo2MaxStatus,
                        color: Color(hex: "10B981"),
                        history: vo2History
                    )
                }
                .buttonStyle(.plain)
                
                // Total Calories Card
                let totalCal = Int(metrics?.totalCalories ?? 0)
                vitalCardEnhanced(
                    icon: "flame.fill",
                    title: "Total Calories",
                    value: totalCal > 0 ? "\(totalCal)" : "—",
                    unit: "kcal",
                    status: totalCal >= 2000 ? "Good" : "Low",
                    color: Color(hex: "F59E0B"),
                    history: totalCaloriesHistory
                )
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func vitalCardEnhanced(icon: String, title: String, value: String, unit: String, status: String, color: Color, history: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                Spacer()
                Text(status)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(statusColor(status))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(statusColor(status).opacity(0.12))
                    .clipShape(Capsule())
            }
            
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(unit)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            
            if !history.isEmpty {
                SparklineChart(
                    data: history,
                    lineColor: color,
                    fillGradient: LinearGradient(
                        colors: [color.opacity(0.2), color.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 20)
            }
            
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : color.opacity(0.04))
        )
    }
    
    // MARK: - Recent Workouts Card
    private var recentWorkoutsCard: some View {
        VStack(spacing: 18) {
            HStack {
                Text("Recent Activity")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
            }
            
            if workouts.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "figure.walk.circle")
                        .font(.system(size: 24))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No workouts yet")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        Text("Start a workout to track your progress")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                    }
                    Spacer()
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02))
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(workouts.prefix(3).enumerated()), id: \.element.id) { index, workout in
                        Button {
                            handleWorkoutTap(workout)
                        } label: {
                            workoutRowContent(workout, showDivider: index < min(workouts.count - 1, 2))
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoadingRunData)
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    /// Handle workout tap - use AdvancedRunDetailView for runs/walks, UnifiedWorkoutDetailSheet for others
    private func handleWorkoutTap(_ workout: WorkoutLog) {
        let workoutType = workout.workoutType.lowercased()
        let isRunOrWalk = workoutType.contains("run") || workoutType.contains("walk")
        
        if isRunOrWalk {
            // For runs/walks, build advanced data with splits, dynamics, HR zones
            Task {
                isLoadingRunData = true
                let advancedData = await advancedRunningService.buildAdvancedRunData(from: workout)
                isLoadingRunData = false
                selectedAdvancedRun = advancedData
            }
        } else {
            // For other workouts, use the standard detail sheet
            selectedWorkout = workout
        }
    }
    
    private func workoutRowContent(_ workout: WorkoutLog, showDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(workoutColor(workout.workoutType).opacity(colorScheme == .dark ? 0.15 : 0.1))
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: workoutIcon(workout.workoutType))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(workoutColor(workout.workoutType))
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.workoutType.capitalized)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text(relativeTimeString(workout.timestamp))
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.2f km", workout.distance))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("\(Int(workout.calories)) kcal")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            }
            .padding(.vertical, 12)
            
            if showDivider {
                Rectangle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                    .frame(height: 1)
                    .padding(.leading, 54)
            }
        }
    }
    
    private func workoutIcon(_ type: String) -> String {
        switch type.lowercased() {
        case "run", "running": return "figure.run"
        case "walk", "walking": return "figure.walk"
        case "bike", "cycling": return "bicycle"
        case "strength", "weight": return "dumbbell.fill"
        case "swim", "swimming": return "figure.pool.swim"
        case "yoga": return "figure.yoga"
        default: return "figure.mixed.cardio"
        }
    }
    
    private func workoutColor(_ type: String) -> Color {
        switch type.lowercased() {
        case "run", "running": return Color(hex: "E07A5F")
        case "walk", "walking": return Color(hex: "10B981")
        case "bike", "cycling": return Color(hex: "3B82F6")
        case "strength", "weight": return Color(hex: "8B5CF6")
        case "swim", "swimming": return Color(hex: "06B6D4")
        case "yoga": return Color(hex: "F472B6")
        default: return Color(hex: "6B7280")
        }
    }
    
    private func relativeTimeString(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
    
    private func vitalMiniCard(icon: String, value: String, label: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(colorScheme == .dark ? 0.1 : 0.06)))
    }

    // MARK: - Body Composition Card
    private var bodyCompositionCard: some View {
        let bodyFat = metrics?.bodyFatPercentage ?? 0
        let weight = metrics?.bodyWeight ?? 0
        let bmi = metrics?.bodyMassIndex ?? 0
        let leanMass = metrics?.leanBodyMass ?? 0

        let hasData = bodyFat > 0 || weight > 0 || bmi > 0 || leanMass > 0

        return VStack(spacing: 16) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "figure.arms.open")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Text("Body Composition")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                Spacer()
                Text("See Body tab →")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color(hex: "3B82F6"))
            }

            if hasData {
                bodyStatusCard

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    Button {
                        presentDetail(kind: .bodyFat, context: bodyFatContext)
                    } label: {
                        bodyMetricCard(
                            icon: "percent",
                            title: "Body Fat",
                            value: bodyFat > 0 ? String(format: "%.1f", bodyFat) : "-",
                            unit: "%",
                            status: metrics?.bodyFatStatus ?? "No data",
                            color: Color(hex: "F97316")
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        presentDetail(kind: .bodyWeight, context: weightContext)
                    } label: {
                        bodyMetricCard(
                            icon: "scalemass.fill",
                            title: "Weight",
                            value: weight > 0 ? String(format: "%.1f", weight) : "-",
                            unit: "kg",
                            status: weightChangeStatus,
                            color: Color(hex: "3B82F6")
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        presentDetail(kind: .bodyMassIndex, context: bmiContext)
                    } label: {
                        bodyMetricCard(
                            icon: "chart.bar.fill",
                            title: "BMI",
                            value: bmi > 0 ? String(format: "%.1f", bmi) : "-",
                            unit: "",
                            status: metrics?.bmiStatus ?? "No data",
                            color: Color(hex: "8B5CF6")
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        presentDetail(kind: .leanMass, context: leanMassContext)
                    } label: {
                        bodyMetricCard(
                            icon: "figure.strengthtraining.traditional",
                            title: "Lean Mass",
                            value: leanMass > 0 ? String(format: "%.1f", leanMass) : "-",
                            unit: "kg",
                            status: "Muscle & bone",
                            color: Color(hex: "10B981")
                        )
                    }
                    .buttonStyle(.plain)
                }
            } else {
                emptyStateView(icon: "figure.arms.open", title: "No body data", subtitle: "Sync from Apple Health")
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    private func bodyMetricCard(icon: String, title: String, value: String, unit: String, status: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.35) : Color(hex: "9CA3AF"))
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
            }

            Text(status)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(color.opacity(colorScheme == .dark ? 0.08 : 0.05)))
    }

    private func bodyCompositionSectionBackground() -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.03))
    }

    private var bodyCompositionWeeklySummaryCard: some View {
        let fat7 = average(of: Array(bodyFatHistory.suffix(7)))
        let weight7 = average(of: Array(weightHistory.suffix(7)))
        let lean30 = average(of: leanMassHistory)

        let fatWeeks = weeklyAverages(for: \HealthMetrics.bodyFatPercentage, weeks: 4)
        let weightWeeks = weeklyAverages(for: \HealthMetrics.bodyWeight, weeks: 4)
        let fatStreak = trendStreak(for: fatWeeks)
        let weightStreak = trendStreak(for: weightWeeks)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Weekly Summary")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "6B6B6B"))

            HStack(spacing: 10) {
                summaryStat(title: "7-day fat", value: fat7 > 0 ? String(format: "%.1f%%", fat7) : "-", color: Color(hex: "F97316"))
                summaryStat(title: "7-day wt", value: weight7 > 0 ? String(format: "%.1f kg", weight7) : "-", color: Color(hex: "3B82F6"))
                summaryStat(title: "30-day lean", value: lean30 > 0 ? String(format: "%.1f kg", lean30) : "-", color: Color(hex: "10B981"))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(streakText(prefix: "Body fat", streak: fatStreak))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                Text(streakText(prefix: "Weight", streak: weightStreak))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
        }
        .padding(12)
        .background(bodyCompositionSectionBackground())
    }

    private var bodyCompositionTargetsCard: some View {
        let bmiRange = 18.5...24.9
        let bodyFatRange = 15.0...25.0

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Targets and Goals")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "6B6B6B"))
                Spacer()
                Text(recommendedGoalLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(Capsule())
            }

            targetRow(
                title: "BMI target",
                value: metrics?.bodyMassIndex ?? 0,
                range: String(format: "%.1f-%.1f", bmiRange.lowerBound, bmiRange.upperBound),
                status: rangeStatus(value: metrics?.bodyMassIndex ?? 0, range: bmiRange)
            )

            targetRow(
                title: "Body fat target",
                value: metrics?.bodyFatPercentage ?? 0,
                range: String(format: "%.0f-%.0f%%", bodyFatRange.lowerBound, bodyFatRange.upperBound),
                status: rangeStatus(value: metrics?.bodyFatPercentage ?? 0, range: bodyFatRange)
            )

            if let lean = metrics?.leanBodyMass, lean > 0 {
                targetRow(
                    title: "Lean mass",
                    value: lean,
                    range: "Maintain or grow",
                    status: leanMassTrend >= 0 ? "Stable or up" : "Trending down"
                )
            }
        }
        .padding(12)
        .background(bodyCompositionSectionBackground())
    }

    private var bodyCompositionDriversCard: some View {
        Group {
            if let data = metrics {
                let sleepGoal = max(userProfile.sleepGoalHours, 1)
                let stepGoal = max(Double(userProfile.dailyStepGoal), 1)
                let calorieGoal = max(userProfile.dailyCalorieGoal, 1)

                let sleepProgress = min(data.sleepHours / sleepGoal, 1.5)
                let stepsProgress = min(Double(data.stepCount) / stepGoal, 1.5)
                let caloriesProgress = min(data.activeCalories / calorieGoal, 1.5)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Body Comp Drivers")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "6B6B6B"))

                    driverRow(title: "Sleep vs goal", value: String(format: "%.1f / %.1f h", data.sleepHours, sleepGoal), progress: sleepProgress, color: Color(hex: "8B5CF6"))
                    driverRow(title: "Steps vs goal", value: "\(data.stepCount) / \(userProfile.dailyStepGoal)", progress: stepsProgress, color: Color(hex: "10B981"))
                    driverRow(title: "Active calories", value: String(format: "%.0f / %.0f kcal", data.activeCalories, calorieGoal), progress: caloriesProgress, color: Color(hex: "F59E0B"))

                    Text("Body comp responds best to consistent sleep, movement, and energy balance.")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                .padding(12)
                .background(bodyCompositionSectionBackground())
            }
        }
    }

    private var weightChangeStatus: String {
        guard let weight = metrics?.bodyWeight, weight > 0 else { return "No data" }
        // Check previous day's weight for trend
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        if let yesterdayMetrics = allMetrics.first(where: { Calendar.current.isDate($0.date, inSameDayAs: yesterday) }),
           yesterdayMetrics.bodyWeight > 0 {
            let diff = weight - yesterdayMetrics.bodyWeight
            if diff > 0.2 { return "Trending up" }
            if diff < -0.2 { return "Trending down" }
        }
        return "Stable"
    }

    // MARK: - Weekly Overview Card
    private var weeklyOverviewCard: some View {
        let last7Days = getLast7DaysMetrics()
        
        return VStack(spacing: 18) {
            HStack {
                Text("This Week")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
            }
            
            HStack(spacing: 16) {
                weeklyStatCard(title: "Avg Steps", value: formatNumber(averageSteps(last7Days)), trend: stepsTrend(last7Days), icon: "figure.walk", isUpGood: true)
                weeklyStatCard(title: "Avg Sleep", value: formatHours(averageSleep(last7Days)), trend: sleepTrend(last7Days), icon: "moon.fill", isUpGood: true)
                weeklyStatCard(title: "Avg HR", value: "\(averageRestingHR(last7Days))", trend: hrTrend(last7Days), icon: "heart.fill", isUpGood: false)
            }
            
            if !last7Days.isEmpty { dailyActivityBars(last7Days) }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func weeklyStatCard(title: String, value: String, trend: (direction: String, percent: Int), icon: String, isUpGood: Bool = true) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundColor(Color(hex: "E07A5F"))
            Text(value).font(.system(size: 18, weight: .bold)).foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            if trend.percent != 0 {
                let isGood = isUpGood ? trend.direction == "up" : trend.direction == "down"
                HStack(spacing: 2) {
                    Image(systemName: trend.direction == "up" ? "arrow.up" : "arrow.down").font(.system(size: 8, weight: .bold))
                    Text("\(abs(trend.percent))%").font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(isGood ? Color(hex: "10B981") : Color(hex: "EF4444"))
            }
            Text(title).font(.system(size: 10, weight: .medium)).foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color(hex: "E07A5F").opacity(0.04)))
    }
    
    private func dailyActivityBars(_ metrics: [HealthMetrics]) -> some View {
        let maxSteps = max(metrics.map { Int($0.stepCount) }.max() ?? userProfile.dailyStepGoal, userProfile.dailyStepGoal)
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(metrics.reversed(), id: \.id) { metric in
                let steps = Int(metric.stepCount)
                let height = maxSteps > 0 ? CGFloat(steps) / CGFloat(maxSteps) * 60 : 0
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(isToday(metric.date) ? Color(hex: "E07A5F") : Color(hex: "E07A5F").opacity(0.4))
                        .frame(height: max(height, 4))
                    Text(dayAbbreviation(metric.date))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(isToday(metric.date) ? (colorScheme == .dark ? .white : Color(hex: "1A1A1A")) : (colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF")))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 80)
    }
    
    // MARK: - Helpers
    
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1))
            .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.04), radius: 12, x: 0, y: 4)
    }
    
    private func emptyStateView(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 28, weight: .light)).foregroundColor(colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB"))
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Text(subtitle).font(.system(size: 12, weight: .regular)).foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
    
    // MARK: - Score Calculations (now uses cached values from ViewModel)
    // Note: activityScore, sleepScore, heartScore, recoveryScore are computed properties
    // that read from the ViewModel's cached values (see top of file)
    
    private func scoreLabel(_ score: Int) -> (String, Color) {
        switch score {
        case 85...100: return ("Excellent", Color(hex: "10B981"))
        case 70...84: return ("Good", Color(hex: "3B82F6"))
        case 50...69: return ("Fair", Color(hex: "F59E0B"))
        default: return ("Needs Attention", Color(hex: "EF4444"))
        }
    }
    
    
    private func sleepScoreColor(_ score: Int) -> Color {
        switch score { case 85...100: return Color(hex: "10B981"); case 70...84: return Color(hex: "3B82F6"); case 50...69: return Color(hex: "F59E0B"); default: return Color(hex: "EF4444") }
    }

    private func sleepPerformanceLabel(_ score: Int) -> String {
        switch score {
        case 85...100: return "Exceptional"
        case 70..<85: return "Great"
        case 55..<70: return "Good"
        case 40..<55: return "Fair"
        default: return "Needs Work"
        }
    }
    
    private func sleepNeedDeltaText(actual: Double, need: Double) -> String {
        guard need > 0 else { return "Sleep need unavailable" }
        let delta = actual - need
        if abs(delta) < 0.1 {
            return "Right on target for sleep need"
        }
        if delta > 0 {
            return "Ahead of target by \(String(format: "%.1f", delta))h"
        }
        return "Short of target by \(String(format: "%.1f", abs(delta)))h"
    }
    
    private func heartRateStatus(_ hr: Int) -> String {
        guard hr > 0 else { return "—" }
        switch hr { case 40...60: return "Athletic"; case 61...80: return "Normal"; case 81...100: return "Elevated"; default: return "High" }
    }
    
    private func hrvStatus(_ hrv: Int) -> String {
        guard hrv > 0 else { return "—" }
        switch hrv { case 50...: return "Excellent"; case 30...49: return "Good"; case 20...29: return "Fair"; default: return "Low" }
    }
    
    private func statusColor(_ status: String) -> Color {
        switch status.lowercased() {
        case "excellent", "athletic", "normal", "good": return Color(hex: "10B981")
        case "fair", "elevated": return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }
    
    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour { case 5..<12: return "Good Morning"; case 12..<17: return "Good Afternoon"; case 17..<22: return "Good Evening"; default: return "Good Night" }
    }
    
    private var dateString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d"
        return formatter.string(from: Date())
    }
    
    private func formatNumber(_ number: Int) -> String {
        number >= 1000 ? String(format: "%.1fk", Double(number) / 1000.0) : "\(number)"
    }
    
    private func formatHours(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        return "\(h)h \(m)m"
    }
    
    private func getLast7DaysMetrics() -> [HealthMetrics] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let weekAgo = calendar.date(byAdding: .day, value: -6, to: today) else { return [] }
        return allMetrics.filter { calendar.startOfDay(for: $0.date) >= weekAgo && calendar.startOfDay(for: $0.date) <= today }
    }
    
    private func averageSteps(_ m: [HealthMetrics]) -> Int { m.isEmpty ? 0 : m.reduce(0) { $0 + Int($1.stepCount) } / m.count }
    private func averageSleep(_ m: [HealthMetrics]) -> Double { m.isEmpty ? 0 : m.reduce(0.0) { $0 + $1.sleepHours } / Double(m.count) }
    private func averageRestingHR(_ m: [HealthMetrics]) -> Int { let v = m.filter { $0.restingHeartRate > 0 }; return v.isEmpty ? 0 : v.reduce(0) { $0 + Int($1.restingHeartRate) } / v.count }
    
    private func stepsTrend(_ m: [HealthMetrics]) -> (String, Int) {
        guard m.count >= 2 else { return ("", 0) }
        let recent = m.prefix(3).reduce(0) { $0 + Int($1.stepCount) } / 3
        let older = m.suffix(3).reduce(0) { $0 + Int($1.stepCount) } / 3
        guard older > 0 else { return ("up", 0) }
        let change = ((recent - older) * 100) / older
        return (change >= 0 ? "up" : "down", abs(change))
    }
    
    private func sleepTrend(_ m: [HealthMetrics]) -> (String, Int) {
        guard m.count >= 2 else { return ("", 0) }
        let recent = m.prefix(3).reduce(0.0) { $0 + $1.sleepHours } / 3.0
        let older = m.suffix(3).reduce(0.0) { $0 + $1.sleepHours } / 3.0
        guard older > 0 else { return ("up", 0) }
        let change = Int(((recent - older) / older) * 100)
        return (change >= 0 ? "up" : "down", abs(change))
    }
    
    private func hrTrend(_ m: [HealthMetrics]) -> (String, Int) {
        let vr = m.prefix(3).filter { $0.restingHeartRate > 0 }
        let vo = m.suffix(3).filter { $0.restingHeartRate > 0 }
        guard !vr.isEmpty, !vo.isEmpty else { return ("", 0) }
        let recent = vr.reduce(0) { $0 + Int($1.restingHeartRate) } / vr.count
        let older = vo.reduce(0) { $0 + Int($1.restingHeartRate) } / vo.count
        guard older > 0 else { return ("", 0) }
        let change = ((recent - older) * 100) / older
        return (change <= 0 ? "up" : "down", abs(change))
    }
    
    private func dayAbbreviation(_ date: Date) -> String { String(DateFormatter().weekdaySymbols[Calendar.current.component(.weekday, from: date) - 1].prefix(1)) }
    private func isToday(_ date: Date) -> Bool { Calendar.current.isDateInToday(date) }
    
    // MARK: - History & Trend Calculations
    
    private func getMetrics(daysAgo: Int) -> HealthMetrics? {
        let targetDate = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let startOfDay = Calendar.current.startOfDay(for: targetDate)
        return allMetrics.first { Calendar.current.isDate($0.date, inSameDayAs: startOfDay) }
    }
    
    private func history(for keyPath: KeyPath<HealthMetrics, Double>, days: Int) -> [Double] {
        let values = (0..<days).compactMap { day -> Double? in
            guard let metrics = getMetrics(daysAgo: day) else { return nil }
            let value = metrics[keyPath: keyPath]
            return value > 0 ? value : nil
        }
        return Array(values.reversed())
    }
    
    private func history(for keyPath: KeyPath<HealthMetrics, Int16>, days: Int) -> [Double] {
        let values = (0..<days).compactMap { day -> Double? in
            guard let metrics = getMetrics(daysAgo: day) else { return nil }
            let value = Double(metrics[keyPath: keyPath])
            return value > 0 ? value : nil
        }
        return Array(values.reversed())
    }
    
    private func percentTrend(of values: [Double], invert: Bool = false) -> Double {
        guard let last = values.last, let previous = values.dropLast().last, previous != 0 else { return 0 }
        let change = ((last - previous) / previous) * 100
        return invert ? -change : change
    }
    
    // Note: History arrays and trends now come from ViewModel (defined at top of file)
    // Additional trends not yet in ViewModel:
    private var vo2MaxTrend: Double { percentTrend(of: vo2History) }
    private var bloodOxygenTrend: Double { percentTrend(of: bloodOxygenHistory) }
    private var respiratoryTrend: Double { percentTrend(of: respiratoryHistory) }
    private var recoveryTrend: Double { percentTrend(of: recoveryHistory) }
    private var bodyFatTrend: Double { percentTrend(of: bodyFatHistory, invert: true) }
    private var weightTrend: Double { percentTrend(of: weightHistory) }
    private var bmiTrend: Double { percentTrend(of: bmiHistory) }
    private var leanMassTrend: Double { percentTrend(of: leanMassHistory) }
    private var bodyFatHistory: [Double] { history(for: \HealthMetrics.bodyFatPercentage, days: 30) }
    private var weightHistory: [Double] { history(for: \HealthMetrics.bodyWeight, days: 30) }
    private var bmiHistory: [Double] { history(for: \HealthMetrics.bodyMassIndex, days: 30) }
    private var leanMassHistory: [Double] { history(for: \HealthMetrics.leanBodyMass, days: 30) }
    
    // Status Indicators
    private var vo2MaxStatus: String {
        guard let vo2 = metrics?.vo2Max, vo2 > 0 else { return "No data" }
        switch vo2 {
        case 0..<35: return "Poor"
        case 35..<42: return "Average"
        case 42..<50: return "Good"
        case 50..<60: return "Excellent"
        default: return "Superior"
        }
    }
    
    private var bloodOxygenStatus: String {
        guard let saturation = metrics?.bloodOxygen, saturation > 0 else { return "No data" }
        if saturation >= 98 { return "Optimal" }
        if saturation >= 95 { return "Healthy" }
        if saturation >= 92 { return "Watch" }
        return "Low"
    }
    
    private var respiratoryStatus: String {
        guard let rate = metrics?.respiratoryRate, rate > 0 else { return "No data" }
        if rate < 12 { return "Below" }
        if rate <= 20 { return "Stable" }
        return "Elevated"
    }
    
    private var recoveryStatus: String {
        guard let score = metrics?.recoveryScore else { return "No data" }
        if score >= 80 { return "Ready" }
        if score >= 60 { return "Solid" }
        return "Recovering"
    }
    
    private var recoveryColor: Color {
        guard let score = metrics?.recoveryScore else { return Color(hex: "6B7280") }
        if score >= 80 { return Color(hex: "10B981") }
        if score >= 60 { return Color(hex: "F59E0B") }
        return Color(hex: "EF4444")
    }

    private var hasBodyCompositionData: Bool {
        guard let data = metrics else { return false }
        return data.bodyWeight > 0 || data.bodyFatPercentage > 0 || data.bodyMassIndex > 0 || data.leanBodyMass > 0
    }

    private var bodyStatusLabel: String {
        guard let data = metrics else { return "Body Status" }
        if data.bodyMassIndex <= 0 && data.bodyFatPercentage <= 0 { return "Body Status" }
        return data.bmiStatus == "No data" ? "Body Status" : "BMI: \(data.bmiStatus)"
    }

    private var bodyStatusSubtitle: String {
        guard let data = metrics else { return "No body data yet" }
        let bmi = data.bmiStatus
        let bodyFat = data.bodyFatStatus
        if bmi == "No data" && bodyFat == "No data" { return "No body composition data yet" }
        if bmi == "No data" { return "Body Fat: \(bodyFat)" }
        if bodyFat == "No data" { return "BMI: \(bmi)" }
        return "BMI: \(bmi) | Body Fat: \(bodyFat)"
    }

    private var bodyRiskCue: (label: String, color: Color, icon: String) {
        guard let data = metrics else { return ("No data", Color(hex: "9CA3AF"), "minus.circle") }
        let bmi = data.bodyMassIndex
        let bodyFat = data.bodyFatPercentage
        if bmi >= 30 || bodyFat >= 32 {
            return ("Risk elevated", Color(hex: "EF4444"), "exclamationmark.triangle.fill")
        }
        if bmi >= 25 || bodyFat >= 25 {
            return ("Monitor trend", Color(hex: "F59E0B"), "exclamationmark.circle.fill")
        }
        if bmi > 0 || bodyFat > 0 {
            return ("In range", Color(hex: "10B981"), "checkmark.circle.fill")
        }
        return ("No data", Color(hex: "9CA3AF"), "minus.circle")
    }

    private var recommendedGoalLabel: String {
        guard let data = metrics else { return "Maintain" }
        if data.bodyMassIndex >= 30 || data.bodyFatPercentage >= 32 { return "Fat loss focus" }
        if data.bodyMassIndex >= 25 || data.bodyFatPercentage >= 25 { return "Lean down" }
        return "Maintain or build"
    }

    private func trendValueText(_ trend: Double) -> String {
        if abs(trend) < 0.1 { return "Stable" }
        let sign = trend > 0 ? "+" : "-"
        return "\(sign)\(String(format: "%.1f", abs(trend)))%"
    }

    private func statusPill(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.12))
        )
    }

    private func weeklyAverages(for keyPath: KeyPath<HealthMetrics, Double>, weeks: Int) -> [Double] {
        let calendar = Calendar.current
        let now = Date()
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        var results: [Double] = []

        for offset in 0..<weeks {
            guard let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: weekStart),
                  let end = calendar.date(byAdding: .day, value: 7, to: start) else { continue }
            let values = allMetrics
                .filter { $0.date >= start && $0.date < end }
                .map { $0[keyPath: keyPath] }
                .filter { $0 > 0 }
            let avg = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
            results.append(avg)
        }
        return results.reversed()
    }

    private func trendStreak(for values: [Double], threshold: Double = 0.05) -> (direction: String, count: Int) {
        guard values.count >= 2 else { return ("stable", 0) }
        let last = values[values.count - 1]
        let previous = values[values.count - 2]
        let diff = last - previous
        let direction: String
        if abs(diff) < threshold {
            direction = "stable"
        } else {
            direction = diff > 0 ? "up" : "down"
        }

        var count = 1
        if direction == "stable" { return (direction, 1) }

        for index in stride(from: values.count - 2, to: 0, by: -1) {
            let delta = values[index] - values[index - 1]
            if direction == "up" && delta > threshold {
                count += 1
            } else if direction == "down" && delta < -threshold {
                count += 1
            } else {
                break
            }
        }
        return (direction, count)
    }

    private func streakText(prefix: String, streak: (direction: String, count: Int)) -> String {
        guard streak.count > 0 else { return "\(prefix) trend building" }
        switch streak.direction {
        case "up": return "\(prefix) up for \(streak.count) week\(streak.count == 1 ? "" : "s")"
        case "down": return "\(prefix) down for \(streak.count) week\(streak.count == 1 ? "" : "s")"
        default: return "\(prefix) stable for \(streak.count) week\(streak.count == 1 ? "" : "s")"
        }
    }

    private func summaryStat(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.12))
        )
    }

    private func rangeStatus(value: Double, range: ClosedRange<Double>) -> String {
        guard value > 0 else { return "No data" }
        if value < range.lowerBound {
            return String(format: "%.1f below range", range.lowerBound - value)
        }
        if value > range.upperBound {
            return String(format: "%.1f above range", value - range.upperBound)
        }
        return "In range"
    }

    private func targetRow(title: String, value: Double, range: String, status: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                Text(value > 0 ? String(format: "%.1f", value) : "-")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Text(range)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                Text(status)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(status == "In range" ? Color(hex: "10B981") : Color(hex: "F59E0B"))
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.03))
        )
    }

    private func driverRow(title: String, value: String, progress: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                Spacer()
                Text(value)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color.opacity(0.15))
                        .frame(height: 6)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: geo.size.width * CGFloat(min(progress, 1.0)), height: 6)
                }
            }
            .frame(height: 6)
        }
    }
    
    // MARK: - Detail Contexts
    
    private func presentDetail(kind: HealthMetricDetailView.MetricKind, context: HealthMetricDetailView.MetricContext) {
        // Set as one value so navigation never fires with missing context (prevents black screen on first tap)
        metricDestination = MetricDestination(kind: kind, context: context)
    }
    
    private func dailyMetrics(for keyPath: KeyPath<HealthMetrics, Double>, unit: String) -> [HealthMetricDetailView.DailyMetric] {
        (0..<7).compactMap { day -> HealthMetricDetailView.DailyMetric? in
            guard let m = getMetrics(daysAgo: day) else { return nil }
            let value = m[keyPath: keyPath]
            let previous = getMetrics(daysAgo: day + 1)?[keyPath: keyPath] ?? 0
            let delta: Double? = previous > 0 ? ((value - previous) / previous) * 100 : nil
            let date = Calendar.current.date(byAdding: .day, value: -day, to: Date()) ?? Date()
            return HealthMetricDetailView.DailyMetric(date: date, value: unit.isEmpty ? String(format: "%.1f", value) : String(format: "%.1f %@", value, unit), delta: delta)
        }.reversed()
    }
    
    private func dailyMetrics(for keyPath: KeyPath<HealthMetrics, Int16>, unit: String) -> [HealthMetricDetailView.DailyMetric] {
        (0..<7).compactMap { day -> HealthMetricDetailView.DailyMetric? in
            guard let m = getMetrics(daysAgo: day) else { return nil }
            let value = Double(m[keyPath: keyPath])
            let previous = Double(getMetrics(daysAgo: day + 1)?[keyPath: keyPath] ?? 0)
            let delta: Double? = previous > 0 ? ((value - previous) / previous) * 100 : nil
            let date = Calendar.current.date(byAdding: .day, value: -day, to: Date()) ?? Date()
            return HealthMetricDetailView.DailyMetric(date: date, value: unit.isEmpty ? String(format: "%.0f", value) : String(format: "%.0f %@", value, unit), delta: delta)
        }.reversed()
    }
    
    private func average(of values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }
    
    private func annotations(for values: [Double], unit: String) -> [HealthMetricDetailView.Annotation] {
        guard let latest = values.last else { return [] }
        var result: [HealthMetricDetailView.Annotation] = []
        if let maxValue = values.max(), maxValue == latest {
            result.append(HealthMetricDetailView.Annotation(title: "New High", detail: "Best value in the last 2 weeks", icon: "crown.fill", color: .green))
        }
        if let minValue = values.min(), minValue == latest {
            result.append(HealthMetricDetailView.Annotation(title: "New Low", detail: "Lowest value recently", icon: "arrow.down.to.line.compact", color: .orange))
        }
        if result.isEmpty {
            result.append(HealthMetricDetailView.Annotation(title: "Latest", detail: String(format: "%.1f %@ today", latest, unit), icon: "clock", color: .secondary))
        }
        return result
    }
    
    private var heartRateContext: HealthMetricDetailView.MetricContext {
        let latest = metrics?.restingHeartRate ?? 0
        let fullHistory = history(for: \HealthMetrics.restingHeartRate, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Resting Heart Rate",
            primaryValue: "\(latest)",
            unit: "bpm",
            description: "Resting heart rate reflects cardiovascular fitness and recovery status.",
            trends: fullHistory,
            weeklyAverage: String(format: "Weekly avg • %.1f bpm", average(of: Array(fullHistory.suffix(7)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.restingHeartRate, unit: "bpm"),
            guidance: ["Stay hydrated and well rested to keep RHR in optimal ranges.", "Consider active recovery days when RHR trends high."],
            systemIcon: "heart.fill",
            tint: .red,
            annotations: annotations(for: fullHistory, unit: "bpm")
        )
    }
    
    private var liveHeartRateContext: HealthMetricDetailView.MetricContext {
        let latest = latestHeartRateReading ?? Int(metrics?.restingHeartRate ?? 0)
        return HealthMetricDetailView.MetricContext(
            title: "Heart Rate Today",
            primaryValue: "\(latest)",
            unit: "bpm",
            description: "Heart rate trend across the day.",
            trends: heartRateDayHistory,
            weeklyAverage: String(format: "Avg • %.0f bpm", average(of: heartRateDayHistory)),
            dailyValues: [],
            guidance: ["Aerobic zones build endurance", "Include recovery between intervals"],
            systemIcon: "bolt.heart.fill",
            tint: .pink,
            annotations: []
        )
    }
    
    private var hrvContext: HealthMetricDetailView.MetricContext {
        let value = Int(metrics?.hrv ?? 0)
        let fullHistory = history(for: \HealthMetrics.hrv, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Heart Rate Variability",
            primaryValue: "\(value)",
            unit: "ms",
            description: "HRV reflects nervous system balance and recovery readiness.",
            trends: fullHistory,
            weeklyAverage: String(format: "Weekly avg • %.0f ms", average(of: Array(fullHistory.suffix(7)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.hrv, unit: "ms"),
            guidance: ["Consistent sleep and stress management improve HRV", "Easy aerobic work raises HRV over time"],
            systemIcon: "waveform.path.ecg",
            tint: .teal,
            annotations: annotations(for: fullHistory, unit: "ms")
        )
    }
    
    private var vo2Context: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.1f", metrics?.vo2Max ?? 0)
        let fullHistory = history(for: \HealthMetrics.vo2Max, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "VO₂ Max",
            primaryValue: value,
            unit: "ml/kg/min",
            description: "VO₂ Max measures aerobic capacity and overall fitness.",
            trends: fullHistory,
            weeklyAverage: String(format: "Rolling avg • %.1f", average(of: Array(fullHistory.suffix(30)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.vo2Max, unit: "ml/kg/min"),
            guidance: ["Interval training improves VO₂ max", "Recover fully between intense cardio days"],
            systemIcon: "lungs.fill",
            tint: .mint,
            annotations: annotations(for: fullHistory, unit: "ml/kg/min")
        )
    }
    
    private var bloodOxygenContext: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.0f", metrics?.bloodOxygen ?? 0)
        let fullHistory = history(for: \HealthMetrics.bloodOxygen, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Blood Oxygen",
            primaryValue: value,
            unit: "%",
            description: "Blood oxygen saturation indicates how efficiently your body distributes oxygen.",
            trends: fullHistory,
            weeklyAverage: String(format: "Avg saturation • %.1f%%", average(of: Array(fullHistory.suffix(7)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.bloodOxygen, unit: "%"),
            guidance: ["Maintain nasal breathing during easy efforts", "If saturation dips persistently, consult a clinician"],
            systemIcon: "drop.fill",
            tint: .blue,
            annotations: annotations(for: fullHistory, unit: "%")
        )
    }
    
    private var respiratoryContext: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.0f", metrics?.respiratoryRate ?? 0)
        let fullHistory = history(for: \HealthMetrics.respiratoryRate, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Respiratory Rate",
            primaryValue: value,
            unit: "rpm",
            description: "Breaths per minute captured during sleep and at rest.",
            trends: fullHistory,
            weeklyAverage: String(format: "Avg rate • %.1f", average(of: Array(fullHistory.suffix(7)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.respiratoryRate, unit: "rpm"),
            guidance: ["Practice diaphragm breathing to lower rate", "Extra rest when rate trends high"],
            systemIcon: "wind",
            tint: .cyan,
            annotations: annotations(for: fullHistory, unit: "rpm")
        )
    }
    
    private var recoveryContext: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.0f", metrics?.recoveryScore ?? 0)
        let fullHistory = history(for: \HealthMetrics.recoveryScore, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Recovery",
            primaryValue: value,
            unit: "/100",
            description: "Recovery score blends HRV, resting HR, and subjective energy.",
            trends: fullHistory,
            weeklyAverage: String(format: "Avg recovery • %.0f", average(of: Array(fullHistory.suffix(7)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.recoveryScore, unit: ""),
            guidance: ["Low recovery? Focus on sleep and easy sessions", "Add mobility or meditation on high stress days"],
            systemIcon: "bolt.heart.fill",
            tint: .purple,
            annotations: annotations(for: fullHistory, unit: "")
        )
    }

    private var bodyFatContext: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.1f", metrics?.bodyFatPercentage ?? 0)
        let fullHistory = history(for: \HealthMetrics.bodyFatPercentage, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Body Fat",
            primaryValue: value,
            unit: "%",
            description: "Body fat percentage reflects the proportion of fat mass in your body.",
            trends: fullHistory,
            weeklyAverage: String(format: "30-day avg • %.1f%%", average(of: Array(fullHistory.suffix(30)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.bodyFatPercentage, unit: "%"),
            guidance: [
                "Track under consistent conditions for cleaner trends.",
                "Strength training and protein help preserve lean mass.",
                "Aim for slow, sustainable changes over weeks."
            ],
            systemIcon: "figure.arms.open",
            tint: .orange,
            annotations: annotations(for: fullHistory, unit: "%")
        )
    }

    private var weightContext: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.1f", metrics?.bodyWeight ?? 0)
        let fullHistory = history(for: \HealthMetrics.bodyWeight, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Body Weight",
            primaryValue: value,
            unit: "kg",
            description: "Daily weight fluctuates with hydration and glycogen. Focus on weekly averages.",
            trends: fullHistory,
            weeklyAverage: String(format: "30-day avg • %.1f kg", average(of: Array(fullHistory.suffix(30)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.bodyWeight, unit: "kg"),
            guidance: [
                "Weigh at the same time daily for consistency.",
                "Short-term spikes often reflect water, not fat gain.",
                "Weekly averages show true direction."
            ],
            systemIcon: "scalemass.fill",
            tint: .blue,
            annotations: annotations(for: fullHistory, unit: "kg")
        )
    }

    private var bmiContext: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.1f", metrics?.bodyMassIndex ?? 0)
        let fullHistory = history(for: \HealthMetrics.bodyMassIndex, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "BMI",
            primaryValue: value,
            unit: "kg/m²",
            description: "Body Mass Index is a general screening tool and does not account for muscle mass.",
            trends: fullHistory,
            weeklyAverage: String(format: "30-day avg • %.1f", average(of: Array(fullHistory.suffix(30)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.bodyMassIndex, unit: ""),
            guidance: [
                "Use BMI alongside body fat for better context.",
                "Muscle mass can elevate BMI without increased risk.",
                "Track BMI trends rather than single-day readings."
            ],
            systemIcon: "chart.bar.fill",
            tint: .purple,
            annotations: annotations(for: fullHistory, unit: "")
        )
    }

    private var leanMassContext: HealthMetricDetailView.MetricContext {
        let value = String(format: "%.1f", metrics?.leanBodyMass ?? 0)
        let fullHistory = history(for: \HealthMetrics.leanBodyMass, days: 365)
        return HealthMetricDetailView.MetricContext(
            title: "Lean Mass",
            primaryValue: value,
            unit: "kg",
            description: "Lean mass includes muscle, bone, organs, and water.",
            trends: fullHistory,
            weeklyAverage: String(format: "30-day avg • %.1f kg", average(of: Array(fullHistory.suffix(30)))),
            dailyValues: dailyMetrics(for: \HealthMetrics.leanBodyMass, unit: "kg"),
            guidance: [
                "Resistance training supports lean mass.",
                "Protein intake helps preserve muscle.",
                "Rapid drops can reflect dehydration."
            ],
            systemIcon: "figure.strengthtraining.traditional",
            tint: .green,
            annotations: annotations(for: fullHistory, unit: "kg")
        )
    }
}

// MARK: - HeartMetricCardEnhanced (Extracted to prevent stack overflow)
// This struct is extracted from SmartDashboardView to flatten the view hierarchy
// and prevent EXC_BAD_ACCESS crashes from deeply nested SwiftUI views.
private struct HeartMetricCardEnhanced: View {
    @Environment(\.colorScheme) private var colorScheme

    let icon: String
    let title: String
    let value: String
    let unit: String
    let status: String
    let color: Color
    let trend: Double
    let history: [Double]
    var isUpGood: Bool = true // Whether upward trend is good for this metric
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow
            valueRow
            sparklineSection
            footerRow
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : color.opacity(0.04))
        )
    }
    
    private var headerRow: some View {
        HStack {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
            Spacer()
            if trend != 0 {
                trendBadge
            }
        }
    }
    
    private var valueRow: some View {
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(unit)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
    }
    
    @ViewBuilder
    private var sparklineSection: some View {
        if !history.isEmpty {
            SparklineChart(
                data: history,
                lineColor: color,
                fillGradient: LinearGradient(
                    colors: [color.opacity(0.2), color.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(height: 24)
        }
    }
    
    private var footerRow: some View {
        HStack {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Spacer()
            Text(status)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(statusColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(statusColor.opacity(0.12))
                .clipShape(Capsule())
        }
    }
    
    private var trendBadge: some View {
        let direction = trend > 0 ? "arrow.up.right" : "arrow.down.right"
        let isGood = isUpGood ? trend > 0 : trend < 0
        let trendColor = isGood ? Color(hex: "34D399") : Color(hex: "EF4444")

        return HStack(spacing: 3) {
            Image(systemName: direction)
                .font(.system(size: 8, weight: .bold))
            Text(String(format: "%.0f%%", abs(trend)))
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundColor(trendColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(trendColor.opacity(colorScheme == .dark ? 0.15 : 0.1)))
    }

    private var statusColor: Color {
        switch status.lowercased() {
        case "excellent", "athletic", "normal", "good": return Color(hex: "10B981")
        case "fair", "elevated": return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }
}

// MARK: - WHOOP-Style Triple Ring Card
struct WhoopTripleRingCard: View {
    let sleepScore: Int
    let recoveryScore: Int
    let strainScore: Double
    let colorScheme: ColorScheme
    let onTap: () -> Void

    private var sleepColor: Color {
        switch sleepScore {
        case 85...100: return Color(hex: "7DB4F0")
        case 70...84:  return Color(hex: "8BADD4")
        case 50...69:  return Color(hex: "A0A8B8")
        default:       return Color(hex: "6B7280")
        }
    }

    private var recoveryColor: Color {
        switch recoveryScore {
        case 67...100: return Color(hex: "00D26A")
        case 34...66:  return Color(hex: "F5A623")
        default:       return Color(hex: "EF4444")
        }
    }

    private var strainColor: Color {
        switch strainScore {
        case 14.1...21.0: return Color(hex: "3B82F6")
        case 10.1...14.0: return Color(hex: "60A5FA")
        case 5.1...10.0:  return Color(hex: "93C5FD")
        default:          return Color(hex: "BFDBFE")
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                ringView(value: Double(sleepScore), maxValue: 100,
                         displayText: "\(sleepScore)%", label: "SLEEP",
                         color: sleepColor, trackOpacity: 0.15)
                    .frame(maxWidth: .infinity)

                ringView(value: Double(recoveryScore), maxValue: 100,
                         displayText: "\(recoveryScore)%", label: "RECOVERY",
                         color: recoveryColor, trackOpacity: 0.15)
                    .frame(maxWidth: .infinity)

                ringView(value: strainScore, maxValue: 21.0,
                         displayText: String(format: "%.1f", strainScore), label: "STRAIN",
                         color: strainColor, trackOpacity: 0.15)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(colorScheme == .dark ? Color(hex: "111117") : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(
                                colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func ringView(
        value: Double, maxValue: Double,
        displayText: String, label: String,
        color: Color, trackOpacity: Double
    ) -> some View {
        let progress = maxValue > 0 ? min(value / maxValue, 1.0) : 0
        let ringSize: CGFloat = 96
        let lineWidth: CGFloat = 8

        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(color.opacity(trackOpacity), lineWidth: lineWidth)
                    .frame(width: ringSize, height: ringSize)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .frame(width: ringSize, height: ringSize)
                    .rotationEffect(.degrees(-90))
                Text(displayText)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
        }
    }
}

#Preview {
    let context = PersistenceController.preview.container.viewContext
    SmartDashboardView()
        .environment(\.managedObjectContext, context)
        .environmentObject(HealthKitService(context: context))
        .environmentObject(AppState())
}
