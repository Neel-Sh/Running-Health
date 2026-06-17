import SwiftUI
import CoreData

struct InsightsView: View {
    @ObservedObject private var insightService = InsightNotificationService.shared
    @State private var insights: [HealthNotificationInsight] = []
    @State private var isLoading = false
    @State private var showingSettings = false
    @State private var notificationSettings = NotificationSettings()
    
    @Environment(\.colorScheme) var colorScheme
    
    init() {
        // Uses the shared singleton instance
    }
    
    /// Legacy initializer for backward compatibility
    init(context: NSManagedObjectContext) {
        // Context parameter is ignored; we use the singleton
        _ = context
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                // Background gradient
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [Color(hex: "0a0a0f"), Color(hex: "1a1a2e")]
                        : [Color(hex: "f8f9fa"), Color(hex: "e9ecef")],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Header Card
                        headerCard
                        
                        // Notification Permission Card (if needed)
                        if !insightService.notificationsEnabled {
                            notificationPermissionCard
                        }
                        
                        // Insights Grid
                        if isLoading {
                            loadingView
                        } else if insights.isEmpty {
                            emptyStateView
                        } else {
                            insightsGrid
                        }
                        
                        // Quick Actions
                        quickActionsSection
                    }
                    .padding()
                }
            }
            .navigationTitle("Health Insights")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundStyle(.primary)
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task {
                            await refreshInsights()
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(.primary)
                    }
                    .disabled(isLoading)
                }
            }
            .sheet(isPresented: $showingSettings) {
                NotificationSettingsView(settings: $notificationSettings, insightService: insightService)
            }
            .task {
                await refreshInsights()
            }
        }
    }
    
    // MARK: - Header Card
    
    private var headerCard: some View {
        VStack(spacing: 16) {
            HStack(spacing: 16) {
                // Insights count
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(insights.count)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.blue, .purple],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    Text("Active Insights")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                // Priority breakdown
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.red)
                            .frame(width: 8, height: 8)
                        Text("\(insights.filter { $0.priority >= .high }.count) High")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.yellow)
                            .frame(width: 8, height: 8)
                        Text("\(insights.filter { $0.priority == .medium }.count) Medium")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                        Text("\(insights.filter { $0.priority == .low }.count) Tips")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            
            if let lastUpdate = insightService.lastAnalysisDate {
                HStack {
                    Image(systemName: "clock.fill")
                        .font(.caption)
                    Text("Updated \(lastUpdate, style: .relative) ago")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.05), radius: 10)
        }
    }
    
    // MARK: - Notification Permission Card
    
    private var notificationPermissionCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 40))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.orange, .red],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            
            Text("Enable Notifications")
                .font(.headline)
            
            Text("Get personalized health insights delivered at the right time to help you make better decisions.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            
            Button {
                Task {
                    await insightService.requestAuthorization()
                }
            } label: {
                Text("Enable Notifications")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background {
                        LinearGradient(
                            colors: [.blue, .purple],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .cornerRadius(12)
                    }
            }
        }
        .padding(24)
        .background {
            RoundedRectangle(cornerRadius: 20)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            LinearGradient(
                                colors: [.orange.opacity(0.5), .red.opacity(0.3)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
        }
    }
    
    // MARK: - Insights Grid
    
    private var insightsGrid: some View {
        LazyVStack(spacing: 16) {
            // High priority insights first
            let highPriority = insights.filter { $0.priority >= .high }
            if !highPriority.isEmpty {
                Section {
                    ForEach(highPriority) { insight in
                        InsightCard(insight: insight)
                    }
                } header: {
                    InsightsSectionHeader(title: "Needs Attention", icon: "exclamationmark.triangle.fill", color: .red)
                }
            }
            
            // Medium priority
            let mediumPriority = insights.filter { $0.priority == .medium }
            if !mediumPriority.isEmpty {
                Section {
                    ForEach(mediumPriority) { insight in
                        InsightCard(insight: insight)
                    }
                } header: {
                    InsightsSectionHeader(title: "Insights", icon: "lightbulb.fill", color: .yellow)
                }
            }
            
            // Low priority (tips)
            let tips = insights.filter { $0.priority == .low }
            if !tips.isEmpty {
                Section {
                    ForEach(tips) { insight in
                        InsightCard(insight: insight)
                    }
                } header: {
                    InsightsSectionHeader(title: "Tips & Achievements", icon: "star.fill", color: .green)
                }
            }
        }
    }
    
    // MARK: - Quick Actions
    
    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quick Actions")
                .font(.headline)
                .foregroundStyle(.secondary)
            
            HStack(spacing: 12) {
                QuickActionButton(
                    title: "Analyze Now",
                    icon: "waveform.path.ecg",
                    color: .blue
                ) {
                    Task {
                        await insightService.analyzeAndNotify()
                        await refreshInsights()
                    }
                }
                
                QuickActionButton(
                    title: "Test Alert",
                    icon: "bell.fill",
                    color: .orange
                ) {
                    Task {
                        // Send a test notification
                        if let topInsight = insights.first {
                            await sendTestNotification(insight: topInsight)
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - Empty State
    
    private var emptyStateView: some View {
        VStack(spacing: 20) {
            Image(systemName: "sparkles")
                .font(.system(size: 60))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.purple, .blue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            
            Text("No Insights Yet")
                .font(.title2.bold())
            
            Text("We're analyzing your health data. Check back soon for personalized insights!")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            
            Button {
                Task {
                    await refreshInsights()
                }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(40)
    }
    
    // MARK: - Loading View
    
    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
            Text("Analyzing your health data...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(60)
    }
    
    // MARK: - Helper Functions
    
    private func refreshInsights() async {
        isLoading = true
        insights = await insightService.getCurrentInsights()
        isLoading = false
    }
    
    private func sendTestNotification(insight: HealthNotificationInsight) async {
        // This would trigger a notification for testing
        await insightService.analyzeAndNotify()
    }
}

// MARK: - Insight Card

struct InsightCard: View {
    let insight: HealthNotificationInsight
    @State private var isExpanded = false
    
    var priorityColor: Color {
        switch insight.priority {
        case .urgent: return .red
        case .high: return .orange
        case .medium: return .yellow
        case .low: return .green
        }
    }
    
    var categoryIcon: String {
        switch insight.category {
        // Personal Health
        case .heartHealth: return "heart.fill"
        case .recovery: return "arrow.up.heart.fill"
        case .sleep: return "moon.fill"
        case .activity: return "figure.walk"
        case .workout: return "dumbbell.fill"
        case .running: return "figure.run"
        case .streak: return "flame.fill"
        case .milestone: return "trophy.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .sicknessAlert: return "medical.thermometer.fill"
        case .morning: return "sun.max.fill"
        case .evening: return "moon.stars.fill"
        // Couple Health
        case .coupleSync: return "heart.circle.fill"
        case .coupleHealth: return "heart.text.square.fill"
        case .coupleSleep: return "bed.double.fill"
        case .coupleRecovery: return "arrow.triangle.2.circlepath.circle.fill"
        case .coupleActivity: return "figure.2.arms.open"
        case .coupleRunning: return "figure.run.circle.fill"
        case .coupleChallenge: return "flag.checkered.2.crossed"
        case .coupleGoal: return "target"
        case .coupleStreak: return "flame.circle.fill"
        case .coupleMilestone: return "trophy.circle.fill"
        case .partnerUpdate: return "person.2.fill"
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                // Category Icon
                ZStack {
                    Circle()
                        .fill(priorityColor.opacity(0.15))
                        .frame(width: 44, height: 44)
                    
                    Image(systemName: categoryIcon)
                        .font(.system(size: 20))
                        .foregroundStyle(priorityColor)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(insight.emoji)
                        Text(insight.title)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    
                    Text(insight.category.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                // Priority indicator
                Circle()
                    .fill(priorityColor)
                    .frame(width: 10, height: 10)
            }
            
            Text(insight.body)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(isExpanded ? nil : 2)
            
            if insight.body.count > 100 {
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Text(isExpanded ? "Show Less" : "Read More")
                        .font(.caption.bold())
                        .foregroundStyle(.blue)
                }
            }
            
            // Timestamp
            HStack {
                Image(systemName: "clock")
                    .font(.caption2)
                Text(insight.generatedAt, style: .relative)
                    .font(.caption2)
            }
            .foregroundStyle(.tertiary)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(priorityColor.opacity(0.3), lineWidth: 1)
                }
        }
    }
}

// MARK: - Section Header

struct InsightsSectionHeader: View {
    let title: String
    let icon: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.top, 8)
    }
}

// MARK: - Quick Action Button

struct QuickActionButton: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption.bold())
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.ultraThinMaterial)
            }
        }
    }
}

// MARK: - Notification Settings View

struct NotificationSettingsView: View {
    @Binding var settings: NotificationSettings
    let insightService: InsightNotificationService
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Daily Briefings") {
                    Toggle("Morning Briefing", isOn: $settings.morningBriefingEnabled)
                    if settings.morningBriefingEnabled {
                        DatePicker("Time", selection: $settings.morningBriefingTime, displayedComponents: .hourAndMinute)
                    }
                    
                    Toggle("Evening Summary", isOn: $settings.eveningSummaryEnabled)
                    if settings.eveningSummaryEnabled {
                        DatePicker("Time", selection: $settings.eveningSummaryTime, displayedComponents: .hourAndMinute)
                    }
                }
                
                Section("Notification Types") {
                    Toggle(isOn: $settings.healthAlertsEnabled) {
                        Label("Health Alerts", systemImage: "heart.fill")
                    }
                    
                    Toggle(isOn: $settings.workoutRemindersEnabled) {
                        Label("Workout Reminders", systemImage: "dumbbell.fill")
                    }
                    
                    Toggle(isOn: $settings.activityRemindersEnabled) {
                        Label("Activity Reminders", systemImage: "figure.walk")
                    }
                    
                    Toggle(isOn: $settings.streakRemindersEnabled) {
                        Label("Streak Alerts", systemImage: "flame.fill")
                    }
                    
                    Toggle(isOn: $settings.milestoneNotificationsEnabled) {
                        Label("Milestones", systemImage: "trophy.fill")
                    }
                }
                
                Section("Quiet Hours") {
                    Toggle("Enable Quiet Hours", isOn: $settings.quietHoursEnabled)
                    if settings.quietHoursEnabled {
                        DatePicker("Start", selection: $settings.quietHoursStart, displayedComponents: .hourAndMinute)
                        DatePicker("End", selection: $settings.quietHoursEnd, displayedComponents: .hourAndMinute)
                    }
                }
                
                Section {
                    Button {
                        Task {
                            await insightService.scheduleIntelligentNotifications()
                            dismiss()
                        }
                    } label: {
                        Text("Save & Reschedule Notifications")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .navigationTitle("Notification Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}


#Preview {
    InsightsView(context: PersistenceController.preview.container.viewContext)
}

