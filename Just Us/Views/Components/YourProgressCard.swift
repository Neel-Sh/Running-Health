import SwiftUI

// MARK: - Your Progress Card (Compact Design)
/// A consolidated coaching progress card that shows everything in one place
/// with expandable sections to reduce scrolling while preserving all information.
struct YourProgressCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let coachingPlan: WeeklyCoachingPlan
    let goal: RunningTimeGoal?
    let onSetGoal: () -> Void
    
    @State private var expandedSection: ExpandedSection? = nil
    
    enum ExpandedSection: String, CaseIterable {
        case physiology = "Physiology"
        case gates = "Gates"
        case readiness = "Readiness"
    }
    
    private let primaryColor = Color(hex: "10B981")
    private let secondaryColor = Color(hex: "3B82F6")
    private let warningColor = Color(hex: "F59E0B")
    private let heartRed = Color(hex: "EF4444")
    
    private var cardBg: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
    }
    private var primaryText: Color {
        colorScheme == .dark ? .white : Color(hex: "1A1A1A")
    }
    private var secondaryText: Color {
        colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B7280")
    }
    private var tertiaryText: Color {
        colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF")
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // ═══════════════════════════════════════════════════════════════
            // HEADER: Phase + Week + Confidence (Always Visible)
            // ═══════════════════════════════════════════════════════════════
            compactHeader
            
            Divider()
                .background(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                .padding(.horizontal, 16)
            
            // ═══════════════════════════════════════════════════════════════
            // COACH VERDICT: Main message (Always Visible)
            // ═══════════════════════════════════════════════════════════════
            compactCoachVerdict
                .padding(.vertical, 16)
                .padding(.horizontal, 20)
            
            Divider()
                .background(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                .padding(.horizontal, 16)
            
            // ═══════════════════════════════════════════════════════════════
            // QUICK STATS ROW: Volume + Easy% + Push/Hold (Compact)
            // ═══════════════════════════════════════════════════════════════
            quickStatsRow
                .padding(.vertical, 14)
                .padding(.horizontal, 20)
            
            Divider()
                .background(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                .padding(.horizontal, 16)
            
            // ═══════════════════════════════════════════════════════════════
            // EXPANDABLE DETAILS: Physiology, Gates, Readiness
            // ═══════════════════════════════════════════════════════════════
            expandableTabs
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
            
            // Expanded Content
            if let expanded = expandedSection {
                expandedContent(for: expanded)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            
            // ═══════════════════════════════════════════════════════════════
            // NEXT WEEK PREVIEW (Compact Footer)
            // ═══════════════════════════════════════════════════════════════
            if let preview = coachingPlan.nextWeekPreview {
                nextWeekFooter(preview)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(cardBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(hex: coachingPlan.phase.color).opacity(0.4),
                            Color(hex: coachingPlan.phase.color).opacity(0.15)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
        )
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: expandedSection)
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Compact Header
    // ═══════════════════════════════════════════════════════════════════════
    private var compactHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            // Phase badge
            HStack(spacing: 6) {
                Image(systemName: coachingPlan.phase.icon)
                    .font(.system(size: 11, weight: .bold))
                Text(coachingPlan.phase.rawValue)
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundColor(Color(hex: coachingPlan.phase.color))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(Color(hex: coachingPlan.phase.color).opacity(0.15))
            )
            
            // Week progress
            VStack(alignment: .leading, spacing: 2) {
                Text("Week \(coachingPlan.weekNumber)/\(coachingPlan.totalWeeks)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(primaryText)
                
                // Mini progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: coachingPlan.phase.color))
                            .frame(width: geo.size.width * (coachingPlan.progressPercentage / 100))
                    }
                }
                .frame(width: 60, height: 3)
            }
            
            Spacer()
            
            // Goal (if set)
            if let goal = goal {
                HStack(spacing: 4) {
                    Image(systemName: goal.goalType.icon)
                        .font(.system(size: 10))
                    Text(goal.formattedTargetTime)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(secondaryText)
            }
            
            // Confidence indicator
            confidenceMiniBadge
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
    
    private var confidenceMiniBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: coachingPlan.confidenceLevel.icon)
                .font(.system(size: 10, weight: .semibold))
            Text(coachingPlan.confidenceLevel.rawValue.prefix(3))
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundColor(Color(hex: coachingPlan.confidenceLevel.color))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(Color(hex: coachingPlan.confidenceLevel.color).opacity(0.12))
        )
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Compact Coach Verdict
    // ═══════════════════════════════════════════════════════════════════════
    private var compactCoachVerdict: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(coachingPlan.coachVerdict)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(primaryText.opacity(0.9))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            
            Text(coachingPlan.encouragement)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(primaryColor)
        }
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Quick Stats Row
    // ═══════════════════════════════════════════════════════════════════════
    private var quickStatsRow: some View {
        HStack(spacing: 0) {
            // Runs completed
            statCell(
                icon: "figure.run",
                value: "\(coachingPlan.runsCompleted)/\(coachingPlan.runsThisWeek)",
                label: "runs",
                color: primaryColor
            )
            
            miniDivider
            
            // Distance
            statCell(
                icon: "ruler",
                value: String(format: "%.1f", coachingPlan.weeklyVolume.completedDistance),
                label: String(format: "of %.0f km", coachingPlan.weeklyVolume.targetDistance),
                color: secondaryColor
            )
            
            miniDivider
            
            // Easy %
            statCell(
                icon: "heart.fill",
                value: String(format: "%.0f%%", coachingPlan.weeklyVolume.actualEasyPercentage),
                label: "easy",
                color: coachingPlan.weeklyVolume.isEasyEnough ? primaryColor : warningColor
            )
            
            miniDivider
            
            // Push/Hold compact
            VStack(spacing: 4) {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(primaryColor)
                    Text(coachingPlan.whatWePush.prefix(12) + (coachingPlan.whatWePush.count > 12 ? "…" : ""))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(primaryText.opacity(0.8))
                        .lineLimit(1)
                }
                HStack(spacing: 3) {
                    Image(systemName: "hand.raised")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(warningColor)
                    Text(coachingPlan.whatWeHoldBack.prefix(12) + (coachingPlan.whatWeHoldBack.count > 12 ? "…" : ""))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(primaryText.opacity(0.8))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
    
    private func statCell(icon: String, value: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(color)
                Text(value)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(primaryText)
            }
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(tertiaryText)
        }
        .frame(maxWidth: .infinity)
    }
    
    private var miniDivider: some View {
        Rectangle()
            .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05))
            .frame(width: 1, height: 32)
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Expandable Tabs
    // ═══════════════════════════════════════════════════════════════════════
    private var expandableTabs: some View {
        HStack(spacing: 8) {
            // Physiology tab
            expandableTab(
                section: .physiology,
                icon: "waveform.path.ecg",
                label: "HR Zones",
                badge: coachingPlan.physiologicalInsights.isEmpty ? nil : "\(coachingPlan.physiologicalInsights.count)"
            )
            
            // Gates tab
            let passedCount = coachingPlan.progressionGates.filter { $0.isPassed }.count
            expandableTab(
                section: .gates,
                icon: "lock.open.fill",
                label: "Gates",
                badge: "\(passedCount)/\(coachingPlan.progressionGates.count)"
            )
            
            // Readiness tab
            expandableTab(
                section: .readiness,
                icon: coachingPlan.weeklyReadiness.status.icon,
                label: coachingPlan.weeklyReadiness.status.rawValue,
                badge: nil,
                statusColor: Color(hex: coachingPlan.weeklyReadiness.status.color)
            )
        }
    }
    
    private func expandableTab(section: ExpandedSection, icon: String, label: String, badge: String?, statusColor: Color? = nil) -> some View {
        let isSelected = expandedSection == section
        let color = statusColor ?? (isSelected ? primaryColor : secondaryText)
        
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                expandedSection = expandedSection == section ? nil : section
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(color)
                
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isSelected ? primaryText : secondaryText)
                
                if let badge = badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(isSelected ? .white : color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isSelected ? color : color.opacity(0.15))
                        )
                }
                
                Image(systemName: isSelected ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(tertiaryText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected 
                        ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04))
                        : Color.clear
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        isSelected ? color.opacity(0.3) : Color.clear,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Expanded Content
    // ═══════════════════════════════════════════════════════════════════════
    @ViewBuilder
    private func expandedContent(for section: ExpandedSection) -> some View {
        VStack(spacing: 0) {
            switch section {
            case .physiology:
                expandedPhysiology
            case .gates:
                expandedGates
            case .readiness:
                expandedReadiness
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
    
    // MARK: Expanded Physiology
    private var expandedPhysiology: some View {
        VStack(spacing: 10) {
            if !coachingPlan.physiologicalInsights.isEmpty {
                ForEach(coachingPlan.physiologicalInsights) { insight in
                    compactInsightRow(insight)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                        .foregroundColor(tertiaryText)
                    Text("Complete more runs to generate HR insights")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(secondaryText)
                }
                .padding(.vertical, 12)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    private func compactInsightRow(_ insight: PhysiologicalInsight) -> some View {
        HStack(spacing: 10) {
            Image(systemName: insight.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: insight.trend.color))
                .frame(width: 24)
            
            VStack(alignment: .leading, spacing: 1) {
                Text(insight.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(primaryText)
                Text(insight.explanation)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(tertiaryText)
                    .lineLimit(1)
            }
            
            Spacer()
            
            HStack(spacing: 4) {
                Image(systemName: insight.trend.icon)
                    .font(.system(size: 9))
                Text(insight.value)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
            }
            .foregroundColor(Color(hex: insight.trend.color))
        }
        .padding(.vertical, 6)
    }
    
    // MARK: Expanded Gates
    private var expandedGates: some View {
        VStack(spacing: 8) {
            Text("Pass 2+ to unlock quality sessions")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(tertiaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            ForEach(coachingPlan.progressionGates) { gate in
                compactGateRow(gate)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    private func compactGateRow(_ gate: ProgressionGate) -> some View {
        HStack(spacing: 10) {
            // Progress ring
            ZStack {
                Circle()
                    .stroke(Color(hex: gate.color).opacity(0.2), lineWidth: 2.5)
                    .frame(width: 28, height: 28)
                
                Circle()
                    .trim(from: 0, to: gate.progressValue)
                    .stroke(Color(hex: gate.color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .frame(width: 28, height: 28)
                    .rotationEffect(.degrees(-90))
                
                if gate.isPassed {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(hex: gate.color))
                }
            }
            
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(gate.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(primaryText)
                    if gate.isPassed {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 9))
                            .foregroundColor(Color(hex: gate.color))
                    }
                }
                Text(gate.description)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(tertiaryText)
                    .lineLimit(1)
            }
            
            Spacer()
            
            if let metric = gate.metric {
                Text(metric)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(hex: gate.color))
            } else {
                Text("\(Int(gate.progressValue * 100))%")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(hex: gate.color))
            }
        }
        .padding(.vertical, 4)
    }
    
    // MARK: Expanded Readiness
    private var expandedReadiness: some View {
        VStack(spacing: 10) {
            // Explanation
            Text(coachingPlan.weeklyReadiness.explanation)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(secondaryText)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // Trend indicators row
            HStack(spacing: 16) {
                miniTrend(label: "HR Efficiency", trend: coachingPlan.weeklyReadiness.hrEfficiencyTrend)
                miniTrend(label: "Drift", trend: coachingPlan.weeklyReadiness.driftTrend)
                miniTrend(
                    label: "Recovery",
                    value: coachingPlan.weeklyReadiness.recoveryQuality.rawValue,
                    color: coachingPlan.weeklyReadiness.recoveryQuality.color
                )
            }
            .padding(.vertical, 8)
            
            // Action items
            if !coachingPlan.weeklyReadiness.actionItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Focus Areas")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(tertiaryText)
                    
                    ForEach(coachingPlan.weeklyReadiness.actionItems, id: \.self) { item in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(primaryColor)
                                .frame(width: 4, height: 4)
                            Text(item)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(secondaryText)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    private func miniTrend(label: String, trend: TrendDirection) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(tertiaryText)
            HStack(spacing: 2) {
                Image(systemName: trend.icon)
                    .font(.system(size: 9, weight: .bold))
                Text(trend.rawValue)
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundColor(Color(hex: trend.color))
        }
    }
    
    private func miniTrend(label: String, value: String, color: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(tertiaryText)
            Text(value)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Color(hex: color))
        }
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Next Week Footer
    // ═══════════════════════════════════════════════════════════════════════
    private func nextWeekFooter(_ preview: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.right.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(secondaryColor)
            
            Text("Next: ")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(tertiaryText)
            + Text(preview)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            colorScheme == .dark ? Color.white.opacity(0.02) : Color(hex: "F9FAFB")
        )
        .clipShape(
            UnevenRoundedRectangle(
                cornerRadii: .init(topLeading: 0, bottomLeading: 20, bottomTrailing: 20, topTrailing: 0)
            )
        )
    }
}

// MARK: - No Goal State Card (Compact)
struct NoGoalProgressCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let onSetGoal: () -> Void
    
    private let primaryColor = Color(hex: "10B981")
    
    var body: some View {
        HStack(spacing: 16) {
            // Icon
            ZStack {
                Circle()
                    .fill(primaryColor.opacity(0.1))
                    .frame(width: 50, height: 50)
                
                Image(systemName: "target")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(primaryColor)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Set a Running Goal")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("Unlock week-by-week coaching tailored to your physiology")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B7280"))
                    .lineLimit(2)
            }
            
            Spacer()
            
            Button {
                onSetGoal()
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(primaryColor)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(primaryColor.opacity(0.2), lineWidth: 1)
        )
    }
}

// MARK: - Preview Provider
#Preview {
    ScrollView {
        VStack(spacing: 20) {
            // With Goal
            YourProgressCard(
                coachingPlan: WeeklyCoachingPlan(
                    weekNumber: 3,
                    totalWeeks: 8,
                    phase: .baseLightStimulus,
                    weeklyFocus: "Base maintenance + light quality introduction",
                    whatWePush: "One short tempo or strides session",
                    whatWeHoldBack: "Multiple quality sessions—one is enough",
                    confidenceLevel: .medium,
                    progressionGates: [
                        ProgressionGate(name: "HR Efficiency", description: "Same pace at lower HR", isPassed: true, progressValue: 1.0, metric: "↓ 8 bpm", icon: "heart.fill"),
                        ProgressionGate(name: "Drift Control", description: "HR stays stable", isPassed: false, progressValue: 0.6, metric: nil, icon: "waveform.path.ecg"),
                        ProgressionGate(name: "Recovery", description: "Consistent training", isPassed: false, progressValue: 0.4, metric: nil, icon: "arrow.counterclockwise.heart.fill")
                    ],
                    weeklyReadiness: WeeklyReadinessAssessment(
                        status: .good,
                        hrEfficiencyTrend: .improving,
                        driftTrend: .stable,
                        recoveryQuality: .good,
                        volumeCompliance: 0.75,
                        explanation: "Training is on track. Continue the current approach with emphasis on easy running.",
                        actionItems: ["Keep all runs at conversational pace", "Focus on consistency over speed"]
                    ),
                    coachVerdict: "Your aerobic foundation is taking shape. The patience you're showing now is an investment—in 4-6 weeks, today's easy pace will feel noticeably easier.",
                    encouragement: "Patience is paying off. Your body is adapting week by week.",
                    nextWeekPreview: "Another quality session available as fitness improves.",
                    physiologicalInsights: [
                        PhysiologicalInsight(title: "Aerobic Threshold", value: "145 bpm", trend: .stable, explanation: "Your current aerobic ceiling", icon: "heart.fill"),
                        PhysiologicalInsight(title: "Easy Zone", value: "130-150", trend: .stable, explanation: "Target for 80% of training", icon: "gauge.with.dots.needle.bottom.50percent")
                    ],
                    weeklyVolume: WeeklyVolumeTarget(
                        targetDistance: 20,
                        completedDistance: 12.5,
                        targetDuration: 120,
                        completedDuration: 75,
                        easyPercentage: 80,
                        actualEasyPercentage: 85
                    ),
                    runsThisWeek: 4,
                    runsCompleted: 2,
                    qualitySessionsAllowed: 1
                ),
                goal: RunningTimeGoal.preset5K30Min(),
                onSetGoal: {}
            )
            
            // No Goal
            NoGoalProgressCard(onSetGoal: {})
        }
        .padding(20)
    }
    .background(Color(hex: "0A0A0B"))
}
