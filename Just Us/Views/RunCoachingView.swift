import SwiftUI
import Charts

// MARK: - Run Coaching Dashboard View
struct RunCoachingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.managedObjectContext) private var viewContext
    @StateObject private var coachingService = RunGoalCoachingService.shared
    @StateObject private var advancedService = AdvancedRunningService.shared
    @EnvironmentObject var healthKitService: HealthKitService
    
    @State private var selectedSection: CoachingSection = .overview
    @State private var showingGoalSelector = false
    @State private var showingFeedbackDetail: PostRunFeedback?
    @State private var hasConfigured = false
    @State private var selectedCalendarItem: CalendarSelection?
    
    private let primaryColor = Color(hex: "10B981")
    private let secondaryColor = Color(hex: "3B82F6")
    private let warningColor = Color(hex: "F59E0B")
    private let dangerColor = Color(hex: "EF4444")
    
    enum CoachingSection: String, CaseIterable {
        case overview = "Overview"
        case calendar = "Calendar"
        case feedback = "Run Feedback"
        case plan = "Weekly Plan"
        case progress = "Goal Progress"
        
        var icon: String {
            switch self {
            case .overview: return "chart.bar.doc.horizontal"
            case .calendar: return "calendar"
            case .feedback: return "text.bubble.fill"
            case .plan: return "list.bullet.rectangle"
            case .progress: return "target"
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundGradient
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        headerSection
                        sectionPicker
                        contentSection
                    }
                    .padding(.bottom, 120)
                }
                
                if coachingService.isLoading {
                    loadingOverlay
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingGoalSelector) {
                GoalSelectorSheet(coachingService: coachingService)
            }
            .sheet(item: $showingFeedbackDetail) { feedback in
                FeedbackDetailSheet(feedback: feedback)
            }
            .task {
                guard !hasConfigured else { return }
                hasConfigured = true
                coachingService.configure(with: viewContext, advancedService: advancedService)
            }
        }
    }
    
    // MARK: - Background
    private var backgroundGradient: some View {
        ZStack {
            (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                .ignoresSafeArea()
            
            LinearGradient(
                colors: [
                    primaryColor.opacity(colorScheme == .dark ? 0.08 : 0.04),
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
                    Text("Run Coach")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    if let goal = coachingService.activeGoal {
                        HStack(spacing: 8) {
                            Image(systemName: goal.goalType.icon)
                                .font(.system(size: 12))
                                .foregroundColor(Color(hex: goal.goalType.color))
                            
                            Text(goal.goalType.displayName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Color(hex: goal.goalType.color))
                            
                            Text("• \(goal.formattedTargetTime)")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color(hex: goal.goalType.color).opacity(0.15))
                        )
                    }
                }
                
                Spacer()
                
                Button {
                    showingGoalSelector = true
                } label: {
                    Image(systemName: "target")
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
            
            // Quick stats card
            if let summary = coachingService.weeklyTrainingSummary {
                quickStatsCard(summary)
                    .padding(.horizontal, 20)
            }
        }
    }
    
    private func quickStatsCard(_ summary: WeeklyTrainingSummary) -> some View {
        HStack(spacing: 0) {
            statItem(
                value: summary.formattedTotalDistance,
                label: "Weekly Distance",
                icon: "figure.run",
                color: primaryColor
            )
            
            divider
            
            statItem(
                value: "\(summary.numberOfRuns)",
                label: "Runs",
                icon: "calendar.badge.plus",
                color: secondaryColor
            )
            
            divider
            
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: summary.trainingBalance.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: summary.trainingBalance.color))
                    
                    Text(summary.trainingBalance.rawValue)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(hex: summary.trainingBalance.color))
                }
                
                Text("Balance")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    private func statItem(value: String, label: String, icon: String, color: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                
                Text(value)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private var divider: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
            .frame(width: 1, height: 40)
    }
    
    // MARK: - Section Picker
    private var sectionPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CoachingSection.allCases, id: \.self) { section in
                    sectionButton(section)
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.top, 16)
    }
    
    private func sectionButton(_ section: CoachingSection) -> some View {
        Button {
            withAnimation(.spring(response: 0.3)) {
                selectedSection = section
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: section.icon)
                    .font(.system(size: 12, weight: .semibold))
                
                Text(section.rawValue)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(selectedSection == section ? .white : (colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B")))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(selectedSection == section ? primaryColor : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white))
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Content Section
    @ViewBuilder
    private var contentSection: some View {
        switch selectedSection {
        case .overview:
            overviewSection
        case .calendar:
            calendarSection
        case .feedback:
            feedbackSection
        case .plan:
            trainingPlanSection
        case .progress:
            goalProgressSection
        }
    }
    
    // MARK: - Overview Section
    private var overviewSection: some View {
        VStack(spacing: 20) {
            // Next Run Recommendation
            if let recommendation = coachingService.nextRunRecommendation {
                nextRunCard(recommendation)
            }
            
            // Overtraining Risk
            overtrainingRiskCard
            
            // Latest Feedback Summary
            if let feedback = coachingService.latestFeedback {
                latestFeedbackCard(feedback)
            }
            
            // Weekly Zone Distribution
            if let summary = coachingService.weeklyTrainingSummary {
                zoneDistributionCard(summary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }
    
    private func nextRunCard(_ recommendation: NextRunRecommendation) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Next Run")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    
                    Text(recommendation.workoutType.rawValue)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                ZStack {
                    Circle()
                        .fill(Color(hex: recommendation.workoutType.color).opacity(0.15))
                        .frame(width: 50, height: 50)
                    
                    Image(systemName: recommendation.workoutType.icon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(Color(hex: recommendation.workoutType.color))
                }
            }
            
            Text(recommendation.rationale)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                .lineSpacing(4)
            
            HStack(spacing: 16) {
                targetMetric(
                    icon: "ruler",
                    value: "\(String(format: "%.0f", recommendation.suggestedDistance.lowerBound))-\(String(format: "%.0f", recommendation.suggestedDistance.upperBound)) km",
                    label: "Distance"
                )
                
                targetMetric(
                    icon: "clock",
                    value: "\(recommendation.suggestedDuration.lowerBound)-\(recommendation.suggestedDuration.upperBound) min",
                    label: "Duration"
                )
                
                targetMetric(
                    icon: "heart.fill",
                    value: "Zone \(recommendation.targetHRZone.lowerBound)-\(recommendation.targetHRZone.upperBound)",
                    label: "HR Zone"
                )
            }
            
            // Pace guidance
            VStack(alignment: .leading, spacing: 8) {
                Text("Target Pace")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                HStack {
                    Text("\(RunCoachingFormatter.formatPace(recommendation.targetPaceRange.lowerBound)) - \(RunCoachingFormatter.formatPace(recommendation.targetPaceRange.upperBound)) /km")
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(hex: recommendation.workoutType.color))
                    
                    Spacer()
                    
                    Text(recommendation.priority.rawValue)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(hex: recommendation.priority.color)))
                }
            }
            .padding(.top, 8)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color(hex: recommendation.workoutType.color).opacity(0.3), lineWidth: 1)
        )
    }
    
    private func targetMetric(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                Text(value)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private var overtrainingRiskCard: some View {
        let risk = coachingService.overtrainingRisk
        let riskColor = risk > 70 ? dangerColor : (risk > 40 ? warningColor : primaryColor)
        
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Training Load Status")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(Int(risk))%")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(riskColor)
            }
            
            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                        .frame(height: 8)
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(riskColor)
                        .frame(width: geo.size.width * (risk / 100), height: 8)
                }
            }
            .frame(height: 8)
            
            HStack {
                Text(risk > 70 ? "High Risk - Prioritize Recovery" : (risk > 40 ? "Moderate - Monitor Closely" : "Low - Training Balanced"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                
                Spacer()
                
                Image(systemName: risk > 70 ? "exclamationmark.triangle.fill" : (risk > 40 ? "exclamationmark.circle.fill" : "checkmark.circle.fill"))
                    .font(.system(size: 14))
                    .foregroundColor(riskColor)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(riskColor.opacity(0.2), lineWidth: 1)
        )
    }
    
    private func latestFeedbackCard(_ feedback: PostRunFeedback) -> some View {
        Button {
            showingFeedbackDetail = feedback
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Latest Run Feedback")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                        
                        Text(feedback.insightTitle)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            .multilineTextAlignment(.leading)
                    }
                    
                    Spacer()
                    
                    ZStack {
                        Circle()
                            .fill(Color(hex: feedback.classification.color).opacity(0.15))
                            .frame(width: 44, height: 44)
                        
                        Image(systemName: feedback.classification.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(Color(hex: feedback.classification.color))
                    }
                }
                
                Text(feedback.insightBody)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    .lineLimit(3)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                
                HStack {
                    ForEach(Array(feedback.keyTakeaways.prefix(2).enumerated()), id: \.offset) { _, takeaway in
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(primaryColor)
                            
                            Text(takeaway)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                                .lineLimit(1)
                        }
                    }
                    
                    Spacer()
                    
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
    
    private func zoneDistributionCard(_ summary: WeeklyTrainingSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Weekly Zone Distribution")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            HStack(spacing: 4) {
                zoneBar(zone: 1, time: summary.zone1Time, total: summary.totalZoneTime, color: "6EE7B7")
                zoneBar(zone: 2, time: summary.zone2Time, total: summary.totalZoneTime, color: "34D399")
                zoneBar(zone: 3, time: summary.zone3Time, total: summary.totalZoneTime, color: "FBBF24")
                zoneBar(zone: 4, time: summary.zone4Time, total: summary.totalZoneTime, color: "F97316")
                zoneBar(zone: 5, time: summary.zone5Time, total: summary.totalZoneTime, color: "EF4444")
            }
            .frame(height: 32)
            
            // Zone legend
            HStack(spacing: 12) {
                ForEach(1...5, id: \.self) { zone in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(zoneColor(zone))
                            .frame(width: 8, height: 8)
                        
                        Text("Z\(zone)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    }
                }
            }
            
            if summary.highIntensityPercentage > 20 {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(warningColor)
                    
                    Text("\(Int(summary.highIntensityPercentage))% high intensity - aim for under 20%")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(warningColor)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    private func zoneBar(zone: Int, time: TimeInterval, total: TimeInterval, color: String) -> some View {
        let percentage = total > 0 ? time / total : 0
        
        return VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(hex: color))
                .frame(width: nil, height: CGFloat(percentage) * 32)
                .frame(maxHeight: .infinity, alignment: .bottom)
            
            Text("\(Int(percentage * 100))%")
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func zoneColor(_ zone: Int) -> Color {
        switch zone {
        case 1: return Color(hex: "6EE7B7")
        case 2: return Color(hex: "34D399")
        case 3: return Color(hex: "FBBF24")
        case 4: return Color(hex: "F97316")
        case 5: return Color(hex: "EF4444")
        default: return Color(hex: "9CA3AF")
        }
    }
    
    // MARK: - Feedback Section
    private var feedbackSection: some View {
        VStack(spacing: 16) {
            if coachingService.recentFeedback.isEmpty {
                emptyFeedbackState
            } else {
                ForEach(coachingService.recentFeedback) { feedback in
                    feedbackRow(feedback)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }
    
    private var emptyFeedbackState: some View {
        VStack(spacing: 16) {
            Image(systemName: "text.bubble")
                .font(.system(size: 48, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            
            Text("No Run Feedback Yet")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text("Complete a run to receive personalized coaching insights")
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 40)
    }
    
    private func feedbackRow(_ feedback: PostRunFeedback) -> some View {
        Button {
            showingFeedbackDetail = feedback
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color(hex: feedback.classification.color).opacity(0.15))
                        .frame(width: 44, height: 44)
                    
                    Image(systemName: feedback.classification.icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(Color(hex: feedback.classification.color))
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(feedback.insightTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        .lineLimit(1)
                    
                    HStack(spacing: 8) {
                        Text(feedback.classification.rawValue)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color(hex: feedback.classification.color))
                        
                        Text("•")
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                        
                        Text(formatDate(feedback.runDate))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
                
                Spacer()
                
                // Performance score
                VStack(spacing: 2) {
                    Text("\(Int(feedback.performanceScore))")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(scoreColor(feedback.performanceScore))
                    
                    Text("Score")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
    
    private func scoreColor(_ score: Double) -> Color {
        switch score {
        case 80...100: return primaryColor
        case 60..<80: return secondaryColor
        case 40..<60: return warningColor
        default: return dangerColor
        }
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
    
    // MARK: - Training Plan Section
    private var trainingPlanSection: some View {
        VStack(spacing: 16) {
            if coachingService.trainingPlanWeek.isEmpty {
                emptyPlanState
            } else {
                ForEach(coachingService.trainingPlanWeek) { workout in
                    plannedWorkoutRow(workout)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }
    
    // MARK: - Training Calendar Section
    @State private var selectedMonth: Int = 0
    
    private var calendarSection: some View {
        VStack(spacing: 20) {
            // Plan Summary Card
            if let plan = coachingService.fullTrainingPlan {
                trainingPlanSummaryCard(plan)
            }
            
            // Phase Overview
            if let plan = coachingService.fullTrainingPlan {
                phaseOverviewCard(plan)
            }
            
            // Calendar View
            if !coachingService.calendarMonths.isEmpty {
                calendarMonthsView
            } else {
                emptyCalendarState
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .sheet(item: $selectedCalendarItem) { item in
            TrainingDayDetailSheet(
                day: item.day,
                run: item.run,
                goal: coachingService.activeGoal,
                coachingService: coachingService,
                colorScheme: colorScheme
            )
        }
    }
    
    private func trainingPlanSummaryCard(_ plan: TrainingCalendarPlan) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header with goal and timeline
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Training Plan")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    
                    Text("\(plan.goalType.displayName) Goal")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(plan.daysUntilGoal)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(primaryColor)
                    
                    Text("days left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
            }
            
            // Progress bar
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Week \(plan.currentWeek) of \(plan.totalWeeks)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    
                    Spacer()
                    
                    Text("\(Int(plan.progressPercentage))% Complete")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(primaryColor)
                }
                
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                        
                        RoundedRectangle(cornerRadius: 4)
                            .fill(
                                LinearGradient(
                                    colors: [primaryColor, primaryColor.opacity(0.7)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geometry.size.width * CGFloat(plan.progressPercentage / 100))
                    }
                }
                .frame(height: 8)
            }
            
            // Target + expected dates
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Goal Target Date")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    
                    Text(formatTargetDate(plan.targetRaceDate))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Expected Goal Date")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    
                    Text(formatTargetDate(plan.estimatedGoalAchievementDate))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(plan.estimatedGoalAchievementDate > plan.targetRaceDate ? warningColor : secondaryColor)

                    Text(plan.estimatedGoalAchievementDate > plan.targetRaceDate ? "Based on your Health data" : "On track")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
                }
            }
            .padding(.top, 4)

            // Plan type (moved below to keep dates prominent)
            HStack {
                Text("Plan Type")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                Spacer()
                Text(plan.planType.rawValue)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(secondaryColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(secondaryColor.opacity(0.12)))
            }
            .padding(.top, 2)
            
            // Fitness assessment summary
            VStack(alignment: .leading, spacing: 10) {
                Text("Based on your current fitness")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                HStack(spacing: 12) {
                    fitnessChip(label: "\(String(format: "%.0f", plan.fitnessAssessment.weeklyMileage)) km/wk", icon: "figure.run")
                    fitnessChip(label: "VO₂ \(String(format: "%.0f", plan.fitnessAssessment.estimatedVO2Max))", icon: "lungs.fill")
                    fitnessChip(label: plan.fitnessAssessment.currentFitnessLevel.rawValue, icon: "chart.bar.fill")
                }
            }
            .padding(.top, 8)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(primaryColor.opacity(0.2), lineWidth: 1)
        )
    }
    
    private func fitnessChip(label: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
            
            Text(label)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "F3F4F6"))
        )
    }
    
    private func phaseOverviewCard(_ plan: TrainingCalendarPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Training Phases")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            // Horizontal scrolling phase timeline
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(TrainingPhase.allCases, id: \.self) { phase in
                        let weeksInPhase = plan.weeks.filter { $0.phase == phase }.count
                        if weeksInPhase > 0 {
                            phaseChip(phase: phase, weeks: weeksInPhase, isCurrentPhase: plan.weeks.first(where: { $0.isCurrentWeek })?.phase == phase)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func phaseChip(phase: TrainingPhase, weeks: Int, isCurrentPhase: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: phase.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: phase.color))
                
                Text(phase.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Text("\(weeks) week\(weeks > 1 ? "s" : "")")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isCurrentPhase ? Color(hex: phase.color).opacity(0.15) : (colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F9FAFB")))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isCurrentPhase ? Color(hex: phase.color).opacity(0.5) : Color.clear, lineWidth: 2)
        )
    }
    
    private var calendarMonthsView: some View {
        VStack(spacing: 16) {
            // Month selector
            HStack {
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedMonth = max(0, selectedMonth - 1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(selectedMonth > 0 ? primaryColor : (colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB")))
                }
                .disabled(selectedMonth == 0)
                
                Spacer()
                
                if selectedMonth < coachingService.calendarMonths.count {
                    Text(coachingService.calendarMonths[selectedMonth].monthName)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedMonth = min(coachingService.calendarMonths.count - 1, selectedMonth + 1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(selectedMonth < coachingService.calendarMonths.count - 1 ? primaryColor : (colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB")))
                }
                .disabled(selectedMonth >= coachingService.calendarMonths.count - 1)
            }
            .padding(.horizontal, 4)
            
            // Weekday headers (use indices so IDs are stable)
            HStack(spacing: 0) {
                let labels = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                ForEach(labels.indices, id: \.self) { i in
                    Text(labels[i])
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        .frame(maxWidth: .infinity)
                }
            }
            
            // Calendar grid
            if selectedMonth < coachingService.calendarMonths.count {
                let month = coachingService.calendarMonths[selectedMonth]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                    ForEach(month.days) { day in
                        calendarDayCell(day)
                    }
                }
            }
            
            // Legend
            calendarLegend
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func calendarDayCell(_ day: CalendarDay) -> some View {
        Button {
            if let trainingDay = day.trainingDay {
                selectedCalendarItem = CalendarSelection(
                    day: trainingDay,
                    run: coachingService.run(for: trainingDay.actualRunId)
                )
            }
        } label: {
            VStack(spacing: 2) {
                Text("\(day.dayNumber)")
                    .font(.system(size: 13, weight: day.isToday ? .bold : .medium))
                    .foregroundColor(dayNumberColor(day))
                
                if let trainingDay = day.trainingDay {
                    if trainingDay.isRestDay {
                        Circle()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.2) : Color(hex: "D1D5DB"))
                            .frame(width: 6, height: 6)
                    } else {
                        Circle()
                            .fill(Color(hex: trainingDay.workoutType.color))
                            .frame(width: 6, height: 6)
                    }
                } else {
                    Circle()
                        .fill(Color.clear)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(calendarDayBackground(day))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(day.isToday ? primaryColor : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .disabled(day.trainingDay == nil)
    }
    
    private func dayNumberColor(_ day: CalendarDay) -> Color {
        if day.isToday {
            return primaryColor
        } else if !day.isCurrentMonth {
            return colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB")
        } else {
            return colorScheme == .dark ? .white : Color(hex: "1A1A1A")
        }
    }
    
    private func calendarDayBackground(_ day: CalendarDay) -> Color {
        if day.isToday {
            return primaryColor.opacity(0.1)
        } else if day.trainingDay?.isCompleted == true {
            return primaryColor.opacity(0.05)
        } else if !day.isCurrentMonth {
            return Color.clear
        } else {
            return colorScheme == .dark ? Color.white.opacity(0.02) : Color(hex: "F9FAFB")
        }
    }
    
    private var calendarLegend: some View {
        HStack(spacing: 16) {
            legendItem(color: Color(hex: WorkoutClassification.easyBase.color), label: "Easy")
            legendItem(color: Color(hex: WorkoutClassification.tempo.color), label: "Tempo")
            legendItem(color: Color(hex: WorkoutClassification.intervals.color), label: "Intervals")
            legendItem(color: Color(hex: WorkoutClassification.longRun.color), label: "Long Run")
            legendItem(color: colorScheme == .dark ? Color.white.opacity(0.3) : Color(hex: "D1D5DB"), label: "Rest")
        }
        .padding(.top, 8)
    }
    
    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
    }
    
    private var emptyCalendarState: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 48, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            
            Text("No Training Plan Yet")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text("Set a goal and we'll create a personalized calendar with daily workouts")
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                .multilineTextAlignment(.center)
            
            Button {
                showingGoalSelector = true
            } label: {
                Text("Set Goal")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(primaryColor))
            }
        }
        .padding(.vertical, 40)
        .padding(.horizontal, 20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func formatTargetDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d, yyyy"
        formatter.locale = .current
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
    
    private var emptyPlanState: some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar")
                .font(.system(size: 48, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            
            Text("Set a Goal to Get Started")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text("Choose a running goal and we'll create a personalized training plan")
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                .multilineTextAlignment(.center)
            
            Button {
                showingGoalSelector = true
            } label: {
                Text("Set Goal")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(primaryColor))
            }
        }
        .padding(.vertical, 40)
    }
    
    private func plannedWorkoutRow(_ workout: PlannedWorkout) -> some View {
        HStack(spacing: 14) {
            // Day indicator
            VStack(spacing: 2) {
                Text(workout.shortDayName.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(workout.isToday ? .white : (colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF")))
                
                Text("\(Calendar.current.component(.day, from: workout.date))")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(workout.isToday ? .white : (colorScheme == .dark ? .white : Color(hex: "1A1A1A")))
            }
            .frame(width: 44, height: 50)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(workout.isToday ? primaryColor : (colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "F3F4F6")))
            )
            
            // Workout info
            VStack(alignment: .leading, spacing: 4) {
                if workout.isRestDay {
                    Text("Rest Day")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                } else {
                    Text(workout.workoutType.rawValue)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    HStack(spacing: 12) {
                        Label("\(workout.suggestedDistance.lowerBound, specifier: "%.0f")-\(workout.suggestedDistance.upperBound, specifier: "%.0f") km", systemImage: "ruler")
                            .font(.system(size: 12, weight: .medium))
                        
                        Label("Zone \(workout.targetHRZone.lowerBound)-\(workout.targetHRZone.upperBound)", systemImage: "heart")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
            }
            
            Spacer()
            
            if workout.isCompleted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(primaryColor)
            } else if !workout.isRestDay {
                ZStack {
                    Circle()
                        .fill(Color(hex: workout.workoutType.color).opacity(0.15))
                        .frame(width: 36, height: 36)
                    
                    Image(systemName: workout.workoutType.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Color(hex: workout.workoutType.color))
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(workout.isToday ? primaryColor.opacity(0.08) : (colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(workout.isToday ? primaryColor.opacity(0.3) : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04)), lineWidth: 1)
        )
    }
    
    // MARK: - Goal Progress Section (Your Progress Card)
    private var goalProgressSection: some View {
        VStack(spacing: 20) {
            // Main Your Progress Card - uses real physiological data
            if let coachingPlan = coachingService.weeklyCoachingPlan {
                YourProgressCard(
                    coachingPlan: coachingPlan,
                    goal: coachingService.activeGoal,
                    onSetGoal: { showingGoalSelector = true }
                )
            } else if coachingService.activeGoal != nil {
                // Fallback: show loading while plan generates
                progressLoadingCard
            } else {
                // No goal set yet
                NoGoalProgressCard(onSetGoal: { showingGoalSelector = true })
            }
            
            // Active Goal Summary (compact view if plan is showing)
            if let goal = coachingService.activeGoal, coachingService.weeklyCoachingPlan != nil {
                activeGoalSummaryCompact(goal)
            }
            
            // All goals list
            if coachingService.allGoals.count > 1 {
                allGoalsSection
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }
    
    private var progressLoadingCard: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.2)
                .tint(primaryColor)
            
            Text("Generating your coaching plan...")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B7280"))
        }
        .frame(maxWidth: .infinity)
        .padding(40)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func activeGoalSummaryCompact(_ goal: RunningTimeGoal) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color(hex: goal.goalType.color).opacity(0.15))
                    .frame(width: 44, height: 44)
                
                Image(systemName: goal.goalType.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Color(hex: goal.goalType.color))
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Active Goal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                Text("\(goal.goalType.displayName) in \(goal.formattedTargetTime)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                Text("Target Pace")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                Text(goal.formattedTargetPace + "/km")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(hex: goal.goalType.color))
            }
            
            if let currentBest = goal.currentBestTime, let timeToGoal = goal.timeToGoal, timeToGoal > 0 {
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Gap")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    
                    Text("-\(RunCoachingFormatter.formatDuration(timeToGoal))")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(warningColor)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(hex: goal.goalType.color).opacity(0.2), lineWidth: 1)
        )
    }
    
    private var allGoalsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("All Goals")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            ForEach(coachingService.allGoals.filter { $0.id != coachingService.activeGoal?.id }) { goal in
                goalRow(goal)
            }
        }
    }
    
    private func goalRow(_ goal: RunningTimeGoal) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color(hex: goal.goalType.color).opacity(0.15))
                    .frame(width: 40, height: 40)
                
                Image(systemName: goal.goalType.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: goal.goalType.color))
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text("\(goal.goalType.displayName) in \(goal.formattedTargetTime)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("Pace: \(goal.formattedTargetPace) /km")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
            
            Spacer()
            
            if goal.isActive {
                Text("Active")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(primaryColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(primaryColor.opacity(0.15)))
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F9FAFB"))
        )
    }
    
    // MARK: - Loading Overlay
    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
            
            VStack(spacing: 16) {
                ProgressView()
                    .scaleEffect(1.2)
                    .tint(.white)
                
                Text("Analyzing...")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color(hex: "1C1C1E") : Color(hex: "2C2C2E"))
            )
        }
    }
}

// MARK: - Goal Selector Sheet
struct GoalSelectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var coachingService: RunGoalCoachingService
    
    @State private var selectedGoalType: RunningGoalType = .fiveK
    @State private var targetTimeMinutes: Int = 30
    @State private var targetTimeSeconds: Int = 0
    
    private let primaryColor = Color(hex: "10B981")
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Goal type selector
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Select Distance")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            ForEach(RunningGoalType.allCases.filter { $0 != .custom }, id: \.self) { type in
                                goalTypeButton(type)
                            }
                        }
                    }
                    
                    // Time picker
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Target Time")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        HStack(spacing: 0) {
                            Picker("Minutes", selection: $targetTimeMinutes) {
                                ForEach(0..<180) { minute in
                                    Text("\(minute)").tag(minute)
                                }
                            }
                            .pickerStyle(.wheel)
                            .frame(width: 80)
                            
                            Text(":")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            Picker("Seconds", selection: $targetTimeSeconds) {
                                ForEach(0..<60) { second in
                                    Text(String(format: "%02d", second)).tag(second)
                                }
                            }
                            .pickerStyle(.wheel)
                            .frame(width: 80)
                        }
                        .frame(height: 120)
                    }
                    
                    // Presets
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Quick Presets")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                presetButton("5K in 30:00", type: .fiveK, time: 30 * 60)
                                presetButton("5K in 25:00", type: .fiveK, time: 25 * 60)
                                presetButton("10K in 60:00", type: .tenK, time: 60 * 60)
                                presetButton("10K in 50:00", type: .tenK, time: 50 * 60)
                                presetButton("Half in 2:00", type: .halfMarathon, time: 2 * 60 * 60)
                            }
                        }
                    }
                    
                    // Summary
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your Goal")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(selectedGoalType.displayName)")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(Color(hex: selectedGoalType.color))
                                
                                Text("in \(targetTimeMinutes):\(String(format: "%02d", targetTimeSeconds))")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            }
                            
                            Spacer()
                            
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("Target Pace")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                                
                                let targetTime = Double(targetTimeMinutes * 60 + targetTimeSeconds)
                                let pace = selectedGoalType.distance > 0 ? targetTime / selectedGoalType.distance : 0
                                Text("\(RunCoachingFormatter.formatPace(pace)) /km")
                                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                                    .foregroundColor(Color(hex: selectedGoalType.color))
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(hex: selectedGoalType.color).opacity(0.1))
                        )
                    }
                }
                .padding(20)
            }
            .background((colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea())
            .navigationTitle("Set Running Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveGoal()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(primaryColor)
                }
            }
        }
    }
    
    private func goalTypeButton(_ type: RunningGoalType) -> some View {
        Button {
            selectedGoalType = type
        } label: {
            VStack(spacing: 8) {
                Image(systemName: type.icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(selectedGoalType == type ? .white : Color(hex: type.color))
                
                Text(type.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(selectedGoalType == type ? .white : (colorScheme == .dark ? .white : Color(hex: "1A1A1A")))
                
                Text(String(format: "%.1f km", type.distance))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(selectedGoalType == type ? .white.opacity(0.8) : (colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF")))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selectedGoalType == type ? Color(hex: type.color) : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.white))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selectedGoalType == type ? Color.clear : Color(hex: type.color).opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
    
    private func presetButton(_ title: String, type: RunningGoalType, time: TimeInterval) -> some View {
        Button {
            selectedGoalType = type
            targetTimeMinutes = Int(time) / 60
            targetTimeSeconds = Int(time) % 60
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white)
                )
                .overlay(
                    Capsule()
                        .stroke(colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.06), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
    
    private func saveGoal() {
        let targetTime = Double(targetTimeMinutes * 60 + targetTimeSeconds)
        let goal = RunningTimeGoal(
            goalType: selectedGoalType,
            targetTime: targetTime
        )
        coachingService.setActiveGoal(goal)
    }
}

// MARK: - Feedback Detail Sheet
struct FeedbackDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let feedback: PostRunFeedback
    
    private let primaryColor = Color(hex: "10B981")
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Header
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: feedback.classification.color).opacity(0.15))
                                    .frame(width: 56, height: 56)
                                
                                Image(systemName: feedback.classification.icon)
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundColor(Color(hex: feedback.classification.color))
                            }
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text(feedback.classification.rawValue)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Color(hex: feedback.classification.color))
                                
                                Text(formatDate(feedback.runDate))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                            }
                            
                            Spacer()
                            
                            VStack(spacing: 2) {
                                Text("\(Int(feedback.performanceScore))")
                                    .font(.system(size: 28, weight: .bold))
                                    .foregroundColor(scoreColor(feedback.performanceScore))
                                
                                Text("Score")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                            }
                        }
                        
                        Text(feedback.insightTitle)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                    
                    // Insight body
                    Text(feedback.insightBody)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))
                        .lineSpacing(6)
                    
                    // Key Takeaways
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Key Takeaways")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        ForEach(feedback.keyTakeaways, id: \.self) { takeaway in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundColor(primaryColor)
                                
                                Text(takeaway)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(primaryColor.opacity(0.08))
                    )
                    
                    // Effort Assessment
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Effort Assessment")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        HStack {
                            Text(feedback.effortAssessment.perceivedDifficulty.rawValue)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Color(hex: feedback.effortAssessment.perceivedDifficulty.color))
                            
                            Spacer()
                            
                            Text("Training Benefit: \(feedback.trainingBenefit.rawValue)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        }
                        
                        Text(feedback.effortAssessment.explanation)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                            .lineSpacing(4)
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F9FAFB"))
                    )
                    
                    // Heart Rate Analysis
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Heart Rate Analysis")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        HStack(spacing: 16) {
                            hrMetric(value: "\(feedback.heartRateAnalysis.averageHR)", label: "Avg HR", unit: "bpm")
                            hrMetric(value: "\(feedback.heartRateAnalysis.maxHR)", label: "Max HR", unit: "bpm")
                            hrMetric(value: "\(Int(feedback.heartRateAnalysis.percentOfMaxHR))", label: "% Max", unit: "%")
                            hrMetric(value: "Z\(feedback.heartRateAnalysis.dominantZone)", label: "Zone", unit: "")
                        }
                        
                        Text(feedback.heartRateAnalysis.interpretation)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                            .lineSpacing(4)
                        
                        if let limitation = feedback.heartRateAnalysis.limitationIdentified {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(Color(hex: "F59E0B"))
                                    
                                    Text(limitation.rawValue)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(Color(hex: "F59E0B"))
                                }
                                
                                Text(limitation.explanation)
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                                
                                Text("→ \(limitation.recommendation)")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(primaryColor)
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color(hex: "F59E0B").opacity(0.1))
                            )
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F9FAFB"))
                    )
                    
                    // Warnings
                    if !feedback.warnings.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Warnings")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            ForEach(feedback.warnings) { warning in
                                warningCard(warning)
                            }
                        }
                    }
                    
                    // Goal Contribution
                    if let contribution = feedback.goalContribution {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Goal Contribution")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            HStack {
                                Image(systemName: contribution.contributionType.icon)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundColor(Color(hex: contribution.contributionType.color))
                                
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(contribution.contributionType.rawValue)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                    
                                    Text(contribution.explanation)
                                        .font(.system(size: 13, weight: .regular))
                                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                                }
                            }
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(hex: contribution.contributionType.color).opacity(0.1))
                        )
                    }
                }
                .padding(20)
            }
            .background((colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea())
            .navigationTitle("Run Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
    
    private func hrMetric(value: String, label: String, unit: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
            }
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func warningCard(_ warning: CoachingWarning) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: warning.severity.icon)
                    .font(.system(size: 14))
                    .foregroundColor(Color(hex: warning.severity.color))
                
                Text(warning.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: warning.severity.color))
            }
            
            Text(warning.message)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
            
            Text("→ \(warning.recommendation)")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(primaryColor)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: warning.severity.color).opacity(0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(hex: warning.severity.color).opacity(0.2), lineWidth: 1)
        )
    }
    
    private func scoreColor(_ score: Double) -> Color {
        switch score {
        case 80...100: return primaryColor
        case 60..<80: return Color(hex: "3B82F6")
        case 40..<60: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: date)
    }
}

// MARK: - Embedded Coaching View for RunningView Tab
/// A streamlined coaching view designed to be embedded within the RunningView tabs
struct RunCoachingEmbeddedView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.managedObjectContext) private var viewContext
    @StateObject private var coachingService = RunGoalCoachingService.shared
    @ObservedObject var advancedService: AdvancedRunningService
    @ObservedObject var healthKitService: HealthKitService
    
    @State private var showingGoalSelector = false
    @State private var showingFeedbackDetail: PostRunFeedback?
    @State private var hasConfigured = false
    @State private var selectedCalendarMonth: Int = 0
    @State private var selectedCalendarItem: CalendarSelection?
    
    private let primaryColor = Color(hex: "10B981")
    private let secondaryColor = Color(hex: "3B82F6")
    private let warningColor = Color(hex: "F59E0B")
    private let dangerColor = Color(hex: "EF4444")

    private func formatTargetDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d, yyyy"
        formatter.locale = .current
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
    
    var body: some View {
        VStack(spacing: 20) {
            // Active Goal Card
            if let goal = coachingService.activeGoal {
                activeGoalSummary(goal)
            } else {
                setGoalPrompt
            }
            
            // Next Run Recommendation
            if let recommendation = coachingService.nextRunRecommendation {
                nextRunRecommendationCard(recommendation)
            }
            
            // Training Load Status
            trainingLoadCard
            
            // Training Calendar Section
            trainingCalendarSection
            
            // Latest Feedback
            if let feedback = coachingService.latestFeedback {
                latestFeedbackSummary(feedback)
            }
            
            // Weekly Zone Summary
            if let summary = coachingService.weeklyTrainingSummary {
                weeklyZoneSummary(summary)
            }
        }
        .sheet(isPresented: $showingGoalSelector) {
            GoalSelectorSheet(coachingService: coachingService)
        }
        .sheet(item: $showingFeedbackDetail) { feedback in
            FeedbackDetailSheet(feedback: feedback)
        }
        .sheet(item: $selectedCalendarItem) { item in
            TrainingDayDetailSheet(
                day: item.day,
                run: item.run,
                goal: coachingService.activeGoal,
                coachingService: coachingService,
                colorScheme: colorScheme
            )
        }
        .task {
            guard !hasConfigured else { return }
            hasConfigured = true
            coachingService.configure(with: viewContext, advancedService: advancedService)
        }
    }
    
    // MARK: - Training Calendar Section
    private var trainingCalendarSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header with plan summary
            if let plan = coachingService.fullTrainingPlan {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Training Calendar")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        Text("\(plan.daysUntilGoal) days to goal • Week \(plan.currentWeek)/\(plan.totalWeeks)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))

                        Text("Expected to reach goal by \(formatTargetDate(plan.estimatedGoalAchievementDate))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(plan.estimatedGoalAchievementDate > plan.targetRaceDate ? warningColor : primaryColor)
                    }
                    
                    Spacer()
                    
                    // Current phase badge
                    if let currentWeek = plan.weeks.first(where: { $0.isCurrentWeek }) {
                        Text(currentWeek.phase.rawValue)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color(hex: currentWeek.phase.color)))
                    }
                }
                
                // Progress bar
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                        
                        RoundedRectangle(cornerRadius: 3)
                            .fill(primaryColor)
                            .frame(width: geometry.size.width * CGFloat(plan.progressPercentage / 100))
                    }
                }
                .frame(height: 6)
                .padding(.vertical, 4)
                
                // Mini calendar view
                embeddedCalendarView
                
            } else {
                // No plan state
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                    
                    Text("Set a goal to see your training calendar")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private var embeddedCalendarView: some View {
        VStack(spacing: 10) {
            // Month selector
            if !coachingService.calendarMonths.isEmpty {
                HStack {
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedCalendarMonth = max(0, selectedCalendarMonth - 1)
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(selectedCalendarMonth > 0 ? primaryColor : (colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB")))
                    }
                    .disabled(selectedCalendarMonth == 0)
                    
                    Spacer()
                    
                    if selectedCalendarMonth < coachingService.calendarMonths.count {
                        Text(coachingService.calendarMonths[selectedCalendarMonth].monthName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                    
                    Spacer()
                    
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedCalendarMonth = min(coachingService.calendarMonths.count - 1, selectedCalendarMonth + 1)
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(selectedCalendarMonth < coachingService.calendarMonths.count - 1 ? primaryColor : (colorScheme == .dark ? .white.opacity(0.2) : Color(hex: "D1D5DB")))
                    }
                    .disabled(selectedCalendarMonth >= coachingService.calendarMonths.count - 1)
                }
                
                // Weekday headers (use indices because "S" and "T" repeat)
                HStack(spacing: 0) {
                    let labels = ["S", "M", "T", "W", "T", "F", "S"]
                    ForEach(labels.indices, id: \.self) { i in
                        Text(labels[i])
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                            .frame(maxWidth: .infinity)
                    }
                }
                
                // Calendar grid
                if selectedCalendarMonth < coachingService.calendarMonths.count {
                    let month = coachingService.calendarMonths[selectedCalendarMonth]
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                        ForEach(month.days) { day in
                            embeddedCalendarDayCell(day)
                        }
                    }
                }
                
                // Legend
                HStack(spacing: 12) {
                    calendarLegendItem(color: Color(hex: WorkoutClassification.easyBase.color), label: "Easy")
                    calendarLegendItem(color: Color(hex: WorkoutClassification.tempo.color), label: "Tempo")
                    calendarLegendItem(color: Color(hex: WorkoutClassification.intervals.color), label: "Speed")
                    calendarLegendItem(color: Color(hex: WorkoutClassification.longRun.color), label: "Long")
                    calendarLegendItem(color: colorScheme == .dark ? Color.white.opacity(0.3) : Color(hex: "D1D5DB"), label: "Rest")
                }
                .padding(.top, 6)
            }
        }
    }
    
    private func embeddedCalendarDayCell(_ day: CalendarDay) -> some View {
        Button {
            if let trainingDay = day.trainingDay {
                selectedCalendarItem = CalendarSelection(
                    day: trainingDay,
                    run: coachingService.run(for: trainingDay.actualRunId)
                )
            }
        } label: {
            VStack(spacing: 1) {
                Text("\(day.dayNumber)")
                    .font(.system(size: 11, weight: day.isToday ? .bold : .medium))
                    .foregroundColor(embeddedDayNumberColor(day))
                
                if let trainingDay = day.trainingDay {
                    Circle()
                        .fill(trainingDay.isRestDay
                              ? (colorScheme == .dark ? Color.white.opacity(0.2) : Color(hex: "D1D5DB"))
                              : Color(hex: trainingDay.workoutType.color))
                        .frame(width: 5, height: 5)
                } else {
                    Circle()
                        .fill(Color.clear)
                        .frame(width: 5, height: 5)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(embeddedCalendarDayBackground(day))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(day.isToday ? primaryColor : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(day.trainingDay == nil)
    }
    
    private func embeddedDayNumberColor(_ day: CalendarDay) -> Color {
        if day.isToday {
            return primaryColor
        } else if !day.isCurrentMonth {
            return colorScheme == .dark ? .white.opacity(0.15) : Color(hex: "D1D5DB")
        } else {
            return colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151")
        }
    }
    
    private func embeddedCalendarDayBackground(_ day: CalendarDay) -> Color {
        if day.isToday {
            return primaryColor.opacity(0.1)
        } else if day.trainingDay?.isCompleted == true {
            return primaryColor.opacity(0.05)
        } else {
            return Color.clear
        }
    }
    
    private func calendarLegendItem(color: Color, label: String) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
    }
    
    // MARK: - Active Goal Summary
    private func activeGoalSummary(_ goal: RunningTimeGoal) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Active Goal")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    
                    Text("\(goal.goalType.displayName) in \(goal.formattedTargetTime)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                Spacer()
                
                Button {
                    showingGoalSelector = true
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color(hex: goal.goalType.color).opacity(0.15))
                            .frame(width: 44, height: 44)
                        
                        Image(systemName: goal.goalType.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(Color(hex: goal.goalType.color))
                    }
                }
            }
            
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Target Pace")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    
                    Text("\(goal.formattedTargetPace) /km")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(hex: goal.goalType.color))
                }
                
                if let currentBest = goal.currentBestTime {
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Current Best")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                        
                        Text(RunCoachingFormatter.formatDuration(currentBest))
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(hex: goal.goalType.color).opacity(0.3), lineWidth: 1)
        )
    }
    
    // MARK: - Set Goal Prompt
    private var setGoalPrompt: some View {
        Button {
            showingGoalSelector = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(primaryColor.opacity(0.15))
                        .frame(width: 44, height: 44)
                    
                    Image(systemName: "target")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(primaryColor)
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set a Running Goal")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("Get personalized coaching & training plans")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(primaryColor.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Next Run Recommendation
    private func nextRunRecommendationCard(_ recommendation: NextRunRecommendation) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Next Run")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                Spacer()
                
                Text(recommendation.priority.rawValue)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(hex: recommendation.priority.color)))
            }
            
            HStack {
                ZStack {
                    Circle()
                        .fill(Color(hex: recommendation.workoutType.color).opacity(0.15))
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: recommendation.workoutType.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: recommendation.workoutType.color))
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(recommendation.workoutType.rawValue)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text(recommendation.rationale)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        .lineLimit(2)
                }
            }
            
            HStack(spacing: 12) {
                miniMetric(icon: "ruler", value: "\(Int(recommendation.suggestedDistance.lowerBound))-\(Int(recommendation.suggestedDistance.upperBound))km")
                miniMetric(icon: "clock", value: "\(recommendation.suggestedDuration.lowerBound)-\(recommendation.suggestedDuration.upperBound)min")
                miniMetric(icon: "heart.fill", value: "Z\(recommendation.targetHRZone.lowerBound)-\(recommendation.targetHRZone.upperBound)")
                
                Spacer()
                
                Text("\(RunCoachingFormatter.formatPace(recommendation.targetPaceRange.lowerBound))-\(RunCoachingFormatter.formatPace(recommendation.targetPaceRange.upperBound)) /km")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(hex: recommendation.workoutType.color))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(hex: recommendation.workoutType.color).opacity(0.2), lineWidth: 1)
        )
    }
    
    private func miniMetric(icon: String, value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
        }
    }
    
    // MARK: - Training Load Card
    private var trainingLoadCard: some View {
        let risk = coachingService.overtrainingRisk
        let riskColor = risk > 70 ? dangerColor : (risk > 40 ? warningColor : primaryColor)
        let statusText = risk > 70 ? "High Risk" : (risk > 40 ? "Moderate" : "Balanced")
        
        return HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(riskColor.opacity(0.2), lineWidth: 4)
                    .frame(width: 44, height: 44)
                
                Circle()
                    .trim(from: 0, to: risk / 100)
                    .stroke(riskColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 44, height: 44)
                    .rotationEffect(.degrees(-90))
                
                Text("\(Int(risk))")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(riskColor)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text("Training Load")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                Text(statusText)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(riskColor)
            }
            
            Spacer()
            
            if let summary = coachingService.weeklyTrainingSummary {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Int(summary.weeklyTSS)) TSS")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("This Week")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(riskColor.opacity(0.2), lineWidth: 1)
        )
    }
    
    // MARK: - Latest Feedback Summary
    private func latestFeedbackSummary(_ feedback: PostRunFeedback) -> some View {
        Button {
            showingFeedbackDetail = feedback
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color(hex: feedback.classification.color).opacity(0.15))
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: feedback.classification.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: feedback.classification.color))
                }
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("Latest Feedback")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    
                    Text(feedback.insightTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        .lineLimit(1)
                }
                
                Spacer()
                
                VStack(spacing: 2) {
                    Text("\(Int(feedback.performanceScore))")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(feedback.performanceScore >= 70 ? primaryColor : warningColor)
                    
                    Text("Score")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Weekly Zone Summary
    private func weeklyZoneSummary(_ summary: WeeklyTrainingSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Weekly Zone Distribution")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                if summary.highIntensityPercentage > 20 {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(warningColor)
                        
                        Text("\(Int(summary.highIntensityPercentage))% high intensity")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(warningColor)
                    }
                }
            }
            
            // Zone bars
            HStack(spacing: 3) {
                zoneMiniBar(zone: 1, time: summary.zone1Time, total: summary.totalZoneTime, color: "6EE7B7")
                zoneMiniBar(zone: 2, time: summary.zone2Time, total: summary.totalZoneTime, color: "34D399")
                zoneMiniBar(zone: 3, time: summary.zone3Time, total: summary.totalZoneTime, color: "FBBF24")
                zoneMiniBar(zone: 4, time: summary.zone4Time, total: summary.totalZoneTime, color: "F97316")
                zoneMiniBar(zone: 5, time: summary.zone5Time, total: summary.totalZoneTime, color: "EF4444")
            }
            .frame(height: 24)
            
            // Legend
            HStack(spacing: 10) {
                ForEach(1...5, id: \.self) { zone in
                    HStack(spacing: 3) {
                        Circle()
                            .fill(zoneColor(zone))
                            .frame(width: 6, height: 6)
                        
                        Text("Z\(zone)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    private func zoneMiniBar(zone: Int, time: TimeInterval, total: TimeInterval, color: String) -> some View {
        let percentage = total > 0 ? time / total : 0
        
        return VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(hex: color))
                .frame(height: max(4, CGFloat(percentage) * 24))
                .frame(maxHeight: .infinity, alignment: .bottom)
            
            Text("\(Int(percentage * 100))%")
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private func zoneColor(_ zone: Int) -> Color {
        switch zone {
        case 1: return Color(hex: "6EE7B7")
        case 2: return Color(hex: "34D399")
        case 3: return Color(hex: "FBBF24")
        case 4: return Color(hex: "F97316")
        case 5: return Color(hex: "EF4444")
        default: return Color(hex: "9CA3AF")
        }
    }
}

// MARK: - Run Analysis Button for AdvancedRunDetailView
/// Call this to analyze a specific run and get coaching feedback
struct AnalyzeRunButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var coachingService = RunGoalCoachingService.shared
    let run: AdvancedRunData
    @Binding var feedback: PostRunFeedback?
    @State private var isAnalyzing = false
    
    private let primaryColor = Color(hex: "10B981")
    
    var body: some View {
        Button {
            Task {
                isAnalyzing = true
                let result = await coachingService.analyzeRun(run)
                await MainActor.run {
                    feedback = result
                    isAnalyzing = false
                }
            }
        } label: {
            HStack(spacing: 8) {
                if isAnalyzing {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(.white)
                } else {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 14, weight: .semibold))
                }
                
                Text(isAnalyzing ? "Analyzing..." : "Get AI Coaching Feedback")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(primaryColor)
            )
        }
        .disabled(isAnalyzing)
        .buttonStyle(.plain)
    }
}

// MARK: - Training Day Detail Sheet
struct TrainingDayDetailSheet: View {
    let day: TrainingDay
    let run: AdvancedRunData?
    let goal: RunningTimeGoal?
    let coachingService: RunGoalCoachingService
    let colorScheme: ColorScheme
    @Environment(\.dismiss) private var dismiss
    
    private let primaryColor = Color(hex: "10B981")
    @State private var feedback: PostRunFeedback?
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    headerSection
                    
                    // Goal context
                    if let goal {
                        goalContextCard(goal)
                    }
                    
                    // Actual run (if completed)
                    if let run {
                        actualRunCard(run)
                        targetCheckCard(run)
                    }
                    
                    // AI analysis for this run/day (snapshot)
                    if let feedback {
                        aiInsightCard(feedback)
                    } else if run != nil {
                        analyzingPlaceholder
                    }
                    
                    // Workout Summary
                    workoutSummaryCard
                    
                    // Target Metrics
                    if !day.isRestDay {
                        targetMetricsCard
                    }
                    
                    // Workout Structure
                    if !day.isRestDay {
                        workoutStructureCard
                    }
                    
                    // Detailed Instructions
                    instructionsCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .background(
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
            )
            .navigationTitle(day.dayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(primaryColor)
                }
            }
        }
        .task(id: run?.id) {
            guard let run else {
                feedback = nil
                return
            }
            // Generate non-mutating feedback so the global "latest" doesn't get overwritten.
            feedback = coachingService.feedbackSnapshot(for: run)
        }
    }
    
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(day.formattedDate)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                Spacer()
                
                if day.isCompleted {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                        Text("Completed")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(primaryColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(primaryColor.opacity(0.15))
                    )
                } else if day.isToday {
                    HStack(spacing: 4) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 12))
                        Text("Today")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(Color(hex: "F59E0B"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color(hex: "F59E0B").opacity(0.15))
                    )
                }
            }
            
            Text(day.isRestDay ? "Rest Day" : day.workoutType.rawValue)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .padding(.top, 10)
    }
    
    private var workoutSummaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if !day.isRestDay {
                    ZStack {
                        Circle()
                            .fill(Color(hex: day.workoutType.color).opacity(0.15))
                            .frame(width: 50, height: 50)
                        
                        Image(systemName: day.workoutType.icon)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(Color(hex: day.workoutType.color))
                    }
                } else {
                    ZStack {
                        Circle()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "F3F4F6"))
                            .frame(width: 50, height: 50)
                        
                        Image(systemName: "bed.double.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(day.workoutDescription)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    if !day.isRestDay {
                        Text("\(day.targetHRZone.formatted)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                    }
                }
                
                Spacer()
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    day.isRestDay
                        ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04))
                        : Color(hex: day.workoutType.color).opacity(0.3),
                    lineWidth: 1
                )
        )
    }
    
    private var targetMetricsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Target Metrics")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            HStack(spacing: 0) {
                metricItem(
                    icon: "ruler",
                    value: String(format: "%.1f km", day.targetDistance),
                    label: "Distance"
                )
                
                Divider()
                    .frame(height: 40)
                
                metricItem(
                    icon: "clock",
                    value: "\(day.targetDuration) min",
                    label: "Duration"
                )
                
                Divider()
                    .frame(height: 40)
                
                metricItem(
                    icon: "speedometer",
                    value: day.targetPaceRange.formatted,
                    label: "Pace /km"
                )
            }
            
            // Heart Rate Zone
            VStack(alignment: .leading, spacing: 8) {
                Text("Heart Rate Zone")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                
                HStack(spacing: 4) {
                    ForEach(1...5, id: \.self) { zone in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(
                                zone >= day.targetHRZone.min && zone <= day.targetHRZone.max
                                    ? zoneColor(zone)
                                    : (colorScheme == .dark ? Color.white.opacity(0.1) : Color(hex: "E5E7EB"))
                            )
                            .frame(height: 24)
                            .overlay(
                                Text("\(zone)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(
                                        zone >= day.targetHRZone.min && zone <= day.targetHRZone.max
                                            ? .white
                                            : (colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                                    )
                            )
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func metricItem(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(primaryColor)
                
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    private var workoutStructureCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Workout Structure")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            if !day.warmup.isEmpty {
                structureSection(title: "Warm-up", content: day.warmup, icon: "flame.fill", color: Color(hex: "F59E0B"))
            }
            
            if !day.mainSet.isEmpty {
                structureSection(title: "Main Set", content: day.mainSet, icon: "figure.run", color: primaryColor)
            }
            
            if !day.cooldown.isEmpty {
                structureSection(title: "Cool-down", content: day.cooldown, icon: "snowflake", color: Color(hex: "3B82F6"))
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func structureSection(title: String, content: String, icon: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.15))
                    .frame(width: 32, height: 32)
                
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text(content)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    .lineSpacing(4)
            }
        }
        .padding(.vertical, 4)
    }
    
    private var instructionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(day.isRestDay ? "Recovery Tips" : "Coaching Notes")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(day.detailedInstructions)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                .lineSpacing(5)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func zoneColor(_ zone: Int) -> Color {
        switch zone {
        case 1: return Color(hex: "6EE7B7")
        case 2: return Color(hex: "34D399")
        case 3: return Color(hex: "FBBF24")
        case 4: return Color(hex: "F97316")
        case 5: return Color(hex: "EF4444")
        default: return Color.gray
        }
    }

    private func goalContextCard(_ goal: RunningTimeGoal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Goal")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(goal.goalType.displayName) in \(goal.formattedTargetTime)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    Text("Target pace: \(goal.formattedTargetPace) /km")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(Color(hex: goal.goalType.color))
                }
                
                Spacer()
                
                if let date = goal.targetDate {
                    Text(formatDate(date))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "F3F4F6"))
                        )
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(hex: goal.goalType.color).opacity(0.2), lineWidth: 1)
        )
    }

    private func actualRunCard(_ run: AdvancedRunData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Completed Run")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(primaryColor)
            }
            
            HStack(spacing: 0) {
                runMetric(icon: "ruler", value: run.formattedDistance, label: "Distance")
                Divider().frame(height: 40)
                runMetric(icon: "clock", value: RunCoachingFormatter.formatDuration(run.duration), label: "Time")
                Divider().frame(height: 40)
                runMetric(icon: "speedometer", value: "\(RunCoachingFormatter.formatPace(run.pace)) /km", label: "Pace")
            }
            
            if run.avgHeartRate > 0 {
                Text("Avg HR: \(run.avgHeartRate) bpm")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    private func runMetric(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(primaryColor)
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }

    private func targetCheckCard(_ run: AdvancedRunData) -> some View {
        guard !day.isRestDay else { return AnyView(EmptyView()) }
        
        let paceOK = run.pace >= day.targetPaceRange.min && run.pace <= day.targetPaceRange.max
        let distanceOK = day.targetDistance <= 0 ? true : abs(run.distance - day.targetDistance) <= max(0.5, day.targetDistance * 0.2)
        let hit = paceOK && distanceOK
        
        let title = hit ? "Hit the target" : "Off target"
        let color = hit ? primaryColor : Color(hex: "F59E0B")
        
        return AnyView(
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: hit ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(color)
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(color)
                    Spacer()
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text("Planned pace: \(day.targetPaceRange.formatted) /km • Actual: \(RunCoachingFormatter.formatPace(run.pace)) /km")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                    
                    Text("Planned distance: \(String(format: "%.1f", day.targetDistance)) km • Actual: \(String(format: "%.1f", run.distance)) km")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(color.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(color.opacity(0.25), lineWidth: 1)
            )
        )
    }

    private var analyzingPlaceholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AI Analysis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text("Generating insight from your run…")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    private func aiInsightCard(_ feedback: PostRunFeedback) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("AI Insight")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                Text(feedback.classification.rawValue)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(hex: feedback.classification.color)))
            }
            
            Text(feedback.insightTitle)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(primaryColor)
            
            Text(feedback.insightBody)
                .font(.system(size: 13))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.75) : Color(hex: "4B5563"))
                .lineSpacing(4)
            
            if !feedback.keyTakeaways.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(feedback.keyTakeaways.prefix(3), id: \.self) { t in
                        Text("• \(t)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.65) : Color(hex: "6B7280"))
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE, MMM d"
        formatter.locale = .current
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
}

// MARK: - Calendar Selection Wrapper
private struct CalendarSelection: Identifiable {
    let id = UUID()
    let day: TrainingDay
    let run: AdvancedRunData?
}
