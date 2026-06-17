import SwiftUI

// MARK: - Real Hypnogram (Sleep Stages Timeline)

/// Clean step-chart hypnogram — colored bars at each stage level only, no overlapping fills
struct SleepStagesTimelineView: View {
    let segments: [SleepStageSegment]
    let bedtimeHour: Int
    let wakeHour: Int

    private let stageOrder: [String] = ["awake", "light", "rem", "deep"]
    private let stageColors: [String: Color] = [
        "awake": Color(hex: "EF4444"),
        "light": Color(hex: "06B6D4"),
        "rem": Color(hex: "8B5CF6"),
        "deep": Color(hex: "3B82F6")
    ]
    private let stageLabels: [String: String] = [
        "awake": "Awake",
        "light": "Light",
        "rem": "REM",
        "deep": "Deep"
    ]

    private var sortedSegments: [SleepStageSegment] {
        segments.sorted { $0.start < $1.start }
    }

    private var timeRange: (start: Date, end: Date) {
        guard let first = sortedSegments.first, let last = sortedSegments.last else {
            return (Date(), Date())
        }
        return (first.start, last.end)
    }

    private var totalDuration: TimeInterval {
        timeRange.end.timeIntervalSince(timeRange.start)
    }

    /// Spaced-out time markers — every 2 hours to avoid overlap
    private var timeMarkers: [Date] {
        guard totalDuration > 0 else { return [] }
        let calendar = Calendar.current
        var markers: [Date] = []
        var current = calendar.nextDate(
            after: timeRange.start,
            matching: DateComponents(minute: 0),
            matchingPolicy: .nextTime
        ) ?? timeRange.start

        // Use 2-hour intervals for sessions > 6h, else 1-hour
        let stepHours = totalDuration > 6 * 3600 ? 2 : 1
        while current < timeRange.end {
            markers.append(current)
            current = calendar.date(byAdding: .hour, value: stepHours, to: current)
                ?? current.addingTimeInterval(Double(stepHours) * 3600)
        }
        return markers
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if segments.isEmpty {
                fallbackHypnogram
            } else {
                // Y-axis labels + chart
                HStack(alignment: .top, spacing: 4) {
                    // Y-axis labels
                    VStack(alignment: .trailing, spacing: 0) {
                        ForEach(Array(stageOrder.enumerated()), id: \.offset) { _, stage in
                            Text(stageLabels[stage] ?? "")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(stageColors[stage]?.opacity(0.7) ?? .secondary)
                                .frame(height: 28)
                        }
                    }
                    .frame(width: 34)

                    realHypnogram
                }

                // Time axis
                HStack {
                    Spacer().frame(width: 38)
                    timeLabelsRow
                }
            }
        }
    }

    // Clean hypnogram — simple colored bars at each level
    private var realHypnogram: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let rowH = h / 4.0

            ZStack {
                // Faint row separators
                ForEach(1..<4, id: \.self) { i in
                    Path { p in
                        let y = CGFloat(i) * rowH
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.07), lineWidth: 0.5)
                }

                // Stage bars — one colored rectangle per segment, sitting in its row
                ForEach(Array(sortedSegments.enumerated()), id: \.offset) { _, seg in
                    let row = stageOrder.firstIndex(of: seg.stage) ?? 1
                    let x0 = xPos(seg.start, w: w)
                    let x1 = xPos(seg.end, w: w)
                    let segW = max(1.5, x1 - x0)
                    let color = stageColors[seg.stage] ?? .gray
                    let barH: CGFloat = rowH - 6  // inset within row

                    RoundedRectangle(cornerRadius: 2.5)
                        .fill(color.opacity(0.75))
                        .frame(width: segW, height: barH)
                        .position(
                            x: x0 + segW / 2,
                            y: CGFloat(row) * rowH + rowH / 2
                        )
                }
            }
        }
        .frame(height: 112)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.04))
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // Time labels — start, spaced markers, end
    private var timeLabelsRow: some View {
        HStack {
            Text(fmtTime(timeRange.start))
            Spacer()
            ForEach(Array(timeMarkers.enumerated()), id: \.offset) { _, marker in
                Text(fmtTime(marker))
                Spacer()
            }
            Text(fmtTime(timeRange.end))
        }
        .font(.system(size: 9, weight: .medium))
        .foregroundColor(.secondary.opacity(0.65))
        .padding(.top, 2)
    }

    // Fallback
    private var fallbackHypnogram: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 24, weight: .light))
                .foregroundColor(.secondary.opacity(0.3))
            Text("No detailed stage timeline available")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 112)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.04))
        )
    }

    // Helpers
    private func xPos(_ date: Date, w: CGFloat) -> CGFloat {
        guard totalDuration > 0 else { return 0 }
        return CGFloat(date.timeIntervalSince(timeRange.start) / totalDuration) * w
    }

    private func fmtTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }
}

// MARK: - Sleep Stress Gauge (Whoop-inspired)

struct SleepStressGauge: View {
    let score: Int // 0-100 (lower = better)
    let size: CGFloat

    private let arcStart: Double = 0.18
    private let arcEnd: Double = 0.82

    private var level: SleepStressAnalysis.StressLevel {
        SleepStressAnalysis.levelFrom(score: score)
    }

    private var progress: Double {
        min(max(Double(score) / 100.0, 0.0), 1.0)
    }

    private var arcSpan: Double {
        arcEnd - arcStart
    }

    private var lineWidth: CGFloat {
        max(7, size * 0.085)
    }

    var body: some View {
        ZStack {
            // Background arc
            Circle()
                .trim(from: arcStart, to: arcEnd)
                .stroke(
                    Color.secondary.opacity(0.16),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            // Progress arc
            Circle()
                .trim(from: arcStart, to: arcStart + progress * arcSpan)
                .stroke(
                    level.color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6), value: progress)

            VStack(spacing: 2) {
                Text("\(score)")
                    .font(.system(size: size * 0.26, weight: .bold, design: .rounded))
                    .foregroundColor(level.color)
                Text("Stress")
                    .font(.system(size: size * 0.1, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .offset(y: size * 0.02)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Sleep Stage Card Row

struct SleepStageCardRow: View {
    let stage: String
    let hours: Double
    let percent: Double
    let avg30Day: Double // 30-day average percentage
    let color: Color
    let icon: String
    let optimalRange: String

    private var isOptimal: Bool {
        switch stage {
        case "Deep": return percent >= 15 && percent <= 25
        case "REM": return percent >= 20 && percent <= 25
        case "Light": return percent >= 40 && percent <= 60
        default: return false
        }
    }

    private var optimalLow: Double {
        switch stage {
        case "Deep": return 15
        case "REM": return 20
        case "Light": return 40
        default: return 0
        }
    }

    private var optimalHigh: Double {
        switch stage {
        case "Deep": return 25
        case "REM": return 25
        case "Light": return 60
        default: return 100
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                // Stage icon
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.12))
                    .overlay(
                        Image(systemName: icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(color)
                    )
                    .frame(width: 36, height: 36)

                // Info
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(stage)
                            .font(.system(size: 14, weight: .bold))
                        if isOptimal {
                            Text("Optimal")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(Color(hex: "10B981"))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(Color(hex: "10B981").opacity(0.12))
                                )
                        }
                    }
                    Text(formatHours(hours))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }

                Spacer()

                // Percentage + comparison
                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(format: "%.0f%%", percent))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(color)
                    if avg30Day > 0 {
                        let diff = percent - avg30Day
                        HStack(spacing: 2) {
                            Image(systemName: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                                .font(.system(size: 8, weight: .bold))
                            Text("vs \(String(format: "%.0f%%", avg30Day)) avg")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundColor(diff >= 0 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                    } else {
                        Text(optimalRange)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }

            // Progress bar showing where percentage falls relative to optimal range
            if stage != "Awake" {
                GeometryReader { geo in
                    let width = geo.size.width
                    ZStack(alignment: .leading) {
                        // Background track
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.secondary.opacity(0.08))
                            .frame(height: 5)

                        // Optimal range indicator
                        let rangeStart = CGFloat(optimalLow / 100.0) * width
                        let rangeWidth = CGFloat((optimalHigh - optimalLow) / 100.0) * width
                        RoundedRectangle(cornerRadius: 3)
                            .fill(color.opacity(0.15))
                            .frame(width: rangeWidth, height: 5)
                            .offset(x: rangeStart)

                        // Current value indicator
                        let position = min(CGFloat(percent / 100.0) * width, width - 3)
                        Circle()
                            .fill(color)
                            .frame(width: 9, height: 9)
                            .offset(x: position - 4.5)
                    }
                }
                .frame(height: 9)
            }
        }
        .padding(.vertical, 6)
    }

    private func formatHours(_ h: Double) -> String {
        let hours = Int(h)
        let mins = Int((h - Double(hours)) * 60)
        if hours > 0 && mins > 0 { return "\(hours)h \(mins)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(mins)m"
    }
}

// MARK: - Restorative Sleep Gauge

struct RestorativeSleepGauge: View {
    let percent: Double // 0-100
    let size: CGFloat

    private let arcStart: Double = 0.18
    private let arcEnd: Double = 0.82

    private var clampedPercent: Double {
        min(max(percent, 0), 100)
    }

    private var arcSpan: Double {
        arcEnd - arcStart
    }

    private var lineWidth: CGFloat {
        max(7, size * 0.085)
    }

    private var gaugeColor: Color {
        if clampedPercent >= 40 && clampedPercent <= 50 { return Color(hex: "10B981") }
        if clampedPercent >= 30 && clampedPercent <= 55 { return Color(hex: "F59E0B") }
        return Color(hex: "EF4444")
    }

    private var status: String {
        if clampedPercent >= 40 && clampedPercent <= 50 { return "Optimal" }
        if clampedPercent >= 30 { return "Adequate" }
        return "Low"
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Background arc
                Circle()
                    .trim(from: arcStart, to: arcEnd)
                    .stroke(
                        Color.secondary.opacity(0.16),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                // Progress arc
                Circle()
                    .trim(from: arcStart, to: arcStart + (clampedPercent / 100.0) * arcSpan)
                    .stroke(gaugeColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.6), value: clampedPercent)

                VStack(spacing: 2) {
                    Text(String(format: "%.0f%%", clampedPercent))
                        .font(.system(size: size * 0.22, weight: .bold, design: .rounded))
                    Text("Restorative")
                        .font(.system(size: size * 0.09, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .offset(y: size * 0.02)
            }
            .frame(width: size, height: size)

            Text(status)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(gaugeColor)
        }
    }
}

// MARK: - Sleep Performance Ring

struct SleepPerformanceRing: View {
    let sleepHours: Double
    let sleepNeed: Double
    let score: Int
    let size: CGFloat

    private var progress: Double {
        guard sleepNeed > 0 else { return 0 }
        return min(sleepHours / sleepNeed, 1.5)
    }

    private var displayProgress: Double {
        min(progress, 1.0)
    }

    private var recoveryColor: SleepRecoveryColor {
        SleepRecoveryColor.from(score: score)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.15), lineWidth: size * 0.08)

            Circle()
                .trim(from: 0, to: displayProgress)
                .stroke(
                    recoveryColor.color,
                    style: StrokeStyle(lineWidth: size * 0.08, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6), value: displayProgress)

            VStack(spacing: 2) {
                Text("\(score)")
                    .font(.system(size: size * 0.3, weight: .bold, design: .rounded))
                    .foregroundColor(recoveryColor.color)
                Text(SleepRecoveryColor.from(score: score).label)
                    .font(.system(size: size * 0.1, weight: .semibold))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Sleep Consistency Ring

struct SleepConsistencyRing: View {
    let score: Double
    let size: CGFloat

    private var progress: Double {
        min(max(score / 100.0, 0), 1)
    }

    private var color: Color {
        switch score {
        case 85...100: return Color(hex: "10B981")
        case 70..<85: return Color(hex: "3B82F6")
        case 55..<70: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.15), lineWidth: 7)

            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6), value: progress)

            VStack(spacing: 2) {
                Text("\(Int(score))")
                    .font(.system(size: size * 0.28, weight: .bold, design: .rounded))
                Text("Consistency")
                    .font(.system(size: size * 0.09))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Sleep Debt Chart (Improved rolling 14-day visualization)

struct SleepDebtChart: View {
    let history: [HealthMetrics]
    let personalizedNeed: Double

    private var debtData: [Double] {
        var runningDebt: Double = 0
        var data: [Double] = []

        let sortedHistory = history.sorted { $0.date < $1.date }
        for metric in sortedHistory.suffix(14) {
            let need = metric.personalizedSleepNeed > 0 ? metric.personalizedSleepNeed : personalizedNeed
            let actual = metric.sleepHours
            let difference = need - actual

            if difference > 0 {
                runningDebt += difference
            } else {
                runningDebt -= abs(difference) * 0.5
            }
            runningDebt *= 0.95
            runningDebt = min(max(runningDebt, 0), 20.0)
            data.append(runningDebt)
        }

        return data
    }

    private var maxDebt: Double {
        max(debtData.max() ?? 0, 1)
    }

    private var lineColor: Color {
        let current = debtData.last ?? 0
        if current < 1.5 { return Color(hex: "10B981") }
        if current < 4 { return Color(hex: "F59E0B") }
        return Color(hex: "EF4444")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height

                ZStack {
                    // Grid lines
                    ForEach(0..<4, id: \.self) { i in
                        let y = height * CGFloat(i) / 3.0
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: width, y: y))
                        }
                        .stroke(Color.secondary.opacity(0.08), lineWidth: 0.5)
                    }

                    if !debtData.isEmpty {
                        // Fill
                        Path { path in
                            let stepWidth = width / CGFloat(max(debtData.count - 1, 1))
                            path.move(to: CGPoint(x: 0, y: height))
                            for (index, value) in debtData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat(value / maxDebt) * height)
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                            path.addLine(to: CGPoint(x: width, y: height))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [lineColor.opacity(0.25), lineColor.opacity(0.03)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Line
                        Path { path in
                            let stepWidth = width / CGFloat(max(debtData.count - 1, 1))
                            for (index, value) in debtData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat(value / maxDebt) * height)
                                if index == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                        }
                        .stroke(lineColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                        // Current value dot
                        if let last = debtData.last {
                            let x = width
                            let y = height - (CGFloat(last / maxDebt) * height)
                            Circle()
                                .fill(lineColor)
                                .frame(width: 7, height: 7)
                                .position(x: x, y: y)
                        }
                    }
                }
            }
            .frame(height: 90)

            HStack {
                Text("14 days ago")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text("Today")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Sleep Trend Chart (7-day stacked bar)

struct SleepTrendChart: View {
    let sleepHistory: [HealthMetrics]

    private var chartData: [(date: Date, total: Double, rem: Double, deep: Double, core: Double)] {
        sleepHistory.suffix(7).map { metrics in
            let rem = metrics.remSleepHours
            let deep = metrics.deepSleepHours
            let total = metrics.sleepHours
            let core = max(0, total - rem - deep)
            return (metrics.date, total, rem, deep, core)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geometry in
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(chartData.enumerated()), id: \.offset) { _, data in
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.secondary.opacity(0.08))
                                    .frame(width: barWidth(for: geometry.size.width), height: geometry.size.height * 0.85)

                                VStack(spacing: 0) {
                                    Spacer()
                                    if data.rem > 0 {
                                        Rectangle()
                                            .fill(Color(hex: "8B5CF6"))
                                            .frame(height: barHeight(data.rem, maxHeight: geometry.size.height * 0.85))
                                    }
                                    if data.deep > 0 {
                                        Rectangle()
                                            .fill(Color(hex: "3B82F6"))
                                            .frame(height: barHeight(data.deep, maxHeight: geometry.size.height * 0.85))
                                    }
                                    if data.core > 0 {
                                        Rectangle()
                                            .fill(Color(hex: "06B6D4"))
                                            .frame(height: barHeight(data.core, maxHeight: geometry.size.height * 0.85))
                                    }
                                }
                                .frame(width: barWidth(for: geometry.size.width))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }

                            Text(dayLabel(for: data.date))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                legendItem(color: Color(hex: "8B5CF6"), label: "REM")
                legendItem(color: Color(hex: "3B82F6"), label: "Deep")
                legendItem(color: Color(hex: "06B6D4"), label: "Light")
            }
            .font(.system(size: 10))
        }
    }

    private func barWidth(for totalWidth: CGFloat) -> CGFloat {
        let spacing: CGFloat = 6 * CGFloat(max(chartData.count - 1, 1))
        return (totalWidth - spacing) / CGFloat(max(chartData.count, 1))
    }

    private func barHeight(_ hours: Double, maxHeight: CGFloat) -> CGFloat {
        maxHeight * CGFloat(hours / 10.0)
    }

    private func dayLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "E"
        return formatter.string(from: date)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).foregroundColor(.secondary)
        }
    }
}

// MARK: - Sleep Insight Card

struct SleepInsightCard: View {
    let insight: SleepInsight

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(insight.type.color.opacity(0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: insight.type.icon)
                    .font(.system(size: 15))
                    .foregroundColor(insight.type.color)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(insight.title)
                    .font(.system(size: 13, weight: .bold))
                Text(insight.message)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(1)
            }

            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.systemBackground).opacity(0.5))
        )
    }
}

// MARK: - Quality Metric Tile (2x2 grid)

struct SleepQualityTile: View {
    let title: String
    let value: String
    let status: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
            Text(status)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(0.07))
        )
    }
}

// MARK: - Biometric Row

struct SleepBiometricRow: View {
    let title: String
    let value: String
    let baseline: String
    let icon: String
    let trend: String // "up", "down", "stable"
    let isGood: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(isGood ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                if !baseline.isEmpty {
                    Text(baseline)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            HStack(spacing: 5) {
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                if !trend.isEmpty {
                    Image(systemName: trend == "up" ? "arrow.up.right" : (trend == "down" ? "arrow.down.right" : "minus"))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(isGood ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                }
            }
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Heart Rate During Sleep Chart

struct SleepHeartRateChart: View {
    let sleepHistory: [HealthMetrics]
    @State private var selectedIndex: Int? = nil

    private var chartData: [(date: Date, hr: Int)] {
        sleepHistory
            .filter { $0.restingHeartRate > 0 && $0.sleepHours > 0 }
            .sorted { $0.date < $1.date }
            .suffix(14)
            .map { (date: $0.date, hr: Int($0.restingHeartRate)) }
    }

    private var minHR: Int {
        max(0, (chartData.map(\.hr).min() ?? 50) - 5)
    }

    private var maxHR: Int {
        (chartData.map(\.hr).max() ?? 80) + 5
    }

    private var avgHR: Double {
        guard !chartData.isEmpty else { return 0 }
        return Double(chartData.map(\.hr).reduce(0, +)) / Double(chartData.count)
    }

    private var hrRange: Int {
        max(maxHR - minHR, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color(hex: "EF4444"))
                    Text("Heart Rate During Sleep")
                        .font(.system(size: 14, weight: .bold))
                }
                Spacer()
                if let idx = selectedIndex, idx < chartData.count {
                    Text("\(chartData[idx].hr) bpm \u{00B7} \(fullDateLabel(chartData[idx].date))")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "EF4444"))
                        .transition(.opacity)
                } else if avgHR > 0 {
                    Text("Avg \(Int(avgHR)) bpm")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: selectedIndex)

            if chartData.count >= 2 {
                GeometryReader { geo in
                    let width = geo.size.width
                    let height = geo.size.height

                    ZStack {
                        // Grid lines
                        ForEach(0..<4, id: \.self) { i in
                            let y = height * CGFloat(i) / 3.0
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: width, y: y))
                            }
                            .stroke(Color.secondary.opacity(0.08), lineWidth: 0.5)
                        }

                        // Average line
                        let avgY = height - (CGFloat(avgHR - Double(minHR)) / CGFloat(hrRange)) * height
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: avgY))
                            path.addLine(to: CGPoint(x: width, y: avgY))
                        }
                        .stroke(Color(hex: "EF4444").opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        // Fill gradient
                        Path { path in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            path.move(to: CGPoint(x: 0, y: height))
                            for (index, data) in chartData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat(data.hr - minHR) / CGFloat(hrRange)) * height
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                            path.addLine(to: CGPoint(x: CGFloat(chartData.count - 1) * stepWidth, y: height))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "EF4444").opacity(0.2), Color(hex: "EF4444").opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Line
                        Path { path in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            for (index, data) in chartData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat(data.hr - minHR) / CGFloat(hrRange)) * height
                                if index == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                        }
                        .stroke(Color(hex: "EF4444"), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                        // Data point dots
                        ForEach(Array(chartData.enumerated()), id: \.offset) { index, data in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            let x = CGFloat(index) * stepWidth
                            let y = height - (CGFloat(data.hr - minHR) / CGFloat(hrRange)) * height
                            Circle()
                                .fill(Color(hex: "EF4444"))
                                .frame(width: selectedIndex == index ? 9 : 5, height: selectedIndex == index ? 9 : 5)
                                .position(x: x, y: y)
                                .animation(.easeInOut(duration: 0.15), value: selectedIndex)
                        }

                        // Scrubber indicator line
                        if let idx = selectedIndex, idx < chartData.count {
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            let x = CGFloat(idx) * stepWidth
                            Path { path in
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: height))
                            }
                            .stroke(Color(hex: "EF4444").opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                                let idx = min(max(Int((value.location.x / stepWidth).rounded()), 0), chartData.count - 1)
                                selectedIndex = idx
                            }
                            .onEnded { _ in
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    withAnimation { selectedIndex = nil }
                                }
                            }
                    )
                }
                .frame(height: 120)

                // X-axis labels
                HStack {
                    if let first = chartData.first {
                        Text(shortDateLabel(first.date))
                    }
                    Spacer()
                    if let last = chartData.last {
                        Text(shortDateLabel(last.date))
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)

                // Y-axis range
                HStack {
                    Text("\(minHR) bpm")
                    Spacer()
                    Text("\(maxHR) bpm")
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary.opacity(0.6))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "heart.slash")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(.secondary.opacity(0.3))
                    Text("Not enough heart rate data yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.6))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
            }
        }
    }

    private func shortDateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }

    private func fullDateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f.string(from: date)
    }
}

// MARK: - Respiratory Rate During Sleep Chart

struct SleepRespiratoryRateChart: View {
    let sleepHistory: [HealthMetrics]
    @State private var selectedIndex: Int? = nil

    private var chartData: [(date: Date, rate: Double)] {
        sleepHistory
            .filter { $0.respiratoryRate > 0 && $0.sleepHours > 0 }
            .sorted { $0.date < $1.date }
            .suffix(14)
            .map { (date: $0.date, rate: $0.respiratoryRate) }
    }

    private var minRate: Double {
        max(0, (chartData.map(\.rate).min() ?? 12) - 1)
    }

    private var maxRate: Double {
        (chartData.map(\.rate).max() ?? 18) + 1
    }

    private var avgRate: Double {
        guard !chartData.isEmpty else { return 0 }
        return chartData.map(\.rate).reduce(0, +) / Double(chartData.count)
    }

    private var rateRange: Double {
        max(maxRate - minRate, 0.1)
    }

    // Normal range: 12-20 breaths/min during sleep
    private let normalLow: Double = 12
    private let normalHigh: Double = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "lungs.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color(hex: "06B6D4"))
                    Text("Respiratory Rate During Sleep")
                        .font(.system(size: 14, weight: .bold))
                }
                Spacer()
                if let idx = selectedIndex, idx < chartData.count {
                    Text(String(format: "%.1f br/min \u{00B7} %@", chartData[idx].rate, fullDateLabel(chartData[idx].date)))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "06B6D4"))
                        .transition(.opacity)
                } else if avgRate > 0 {
                    Text(String(format: "Avg %.1f br/min", avgRate))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: selectedIndex)

            if chartData.count >= 2 {
                GeometryReader { geo in
                    let width = geo.size.width
                    let height = geo.size.height

                    ZStack {
                        // Grid lines
                        ForEach(0..<4, id: \.self) { i in
                            let y = height * CGFloat(i) / 3.0
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: width, y: y))
                            }
                            .stroke(Color.secondary.opacity(0.08), lineWidth: 0.5)
                        }

                        // Normal range band
                        let normalLowY = height - (CGFloat((normalLow - minRate) / rateRange)) * height
                        let normalHighY = height - (CGFloat((normalHigh - minRate) / rateRange)) * height
                        let clampedLowY = min(max(normalHighY, 0), height)
                        let clampedHighY = min(max(normalLowY, 0), height)
                        Rectangle()
                            .fill(Color(hex: "10B981").opacity(0.06))
                            .frame(height: max(0, clampedHighY - clampedLowY))
                            .offset(y: clampedLowY)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                        // Average line
                        let avgY = height - (CGFloat((avgRate - minRate) / rateRange)) * height
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: avgY))
                            path.addLine(to: CGPoint(x: width, y: avgY))
                        }
                        .stroke(Color(hex: "06B6D4").opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        // Fill gradient
                        Path { path in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            path.move(to: CGPoint(x: 0, y: height))
                            for (index, data) in chartData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat((data.rate - minRate) / rateRange)) * height
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                            path.addLine(to: CGPoint(x: CGFloat(chartData.count - 1) * stepWidth, y: height))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "06B6D4").opacity(0.2), Color(hex: "06B6D4").opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Line
                        Path { path in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            for (index, data) in chartData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat((data.rate - minRate) / rateRange)) * height
                                if index == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                        }
                        .stroke(Color(hex: "06B6D4"), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                        // Data point dots
                        ForEach(Array(chartData.enumerated()), id: \.offset) { index, data in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            let x = CGFloat(index) * stepWidth
                            let y = height - (CGFloat((data.rate - minRate) / rateRange)) * height
                            Circle()
                                .fill(Color(hex: "06B6D4"))
                                .frame(width: selectedIndex == index ? 9 : 5, height: selectedIndex == index ? 9 : 5)
                                .position(x: x, y: y)
                                .animation(.easeInOut(duration: 0.15), value: selectedIndex)
                        }

                        // Scrubber indicator line
                        if let idx = selectedIndex, idx < chartData.count {
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            let x = CGFloat(idx) * stepWidth
                            Path { path in
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: height))
                            }
                            .stroke(Color(hex: "06B6D4").opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                                let idx = min(max(Int((value.location.x / stepWidth).rounded()), 0), chartData.count - 1)
                                selectedIndex = idx
                            }
                            .onEnded { _ in
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    withAnimation { selectedIndex = nil }
                                }
                            }
                    )
                }
                .frame(height: 120)

                // X-axis labels
                HStack {
                    if let first = chartData.first {
                        Text(shortDateLabel(first.date))
                    }
                    Spacer()
                    if let last = chartData.last {
                        Text(shortDateLabel(last.date))
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)

                // Range + normal label
                HStack {
                    Text(String(format: "%.0f br/min", minRate))
                    Spacer()
                    Text("Normal: 12-16")
                        .foregroundColor(Color(hex: "10B981"))
                    Spacer()
                    Text(String(format: "%.0f br/min", maxRate))
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary.opacity(0.6))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "lungs")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(.secondary.opacity(0.3))
                    Text("Not enough respiratory data yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.6))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
            }
        }
    }

    private func shortDateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }

    private func fullDateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f.string(from: date)
    }
}

// MARK: - Wrist Temperature During Sleep Chart

struct SleepWristTemperatureChart: View {
    let sleepHistory: [HealthMetrics]
    @State private var selectedIndex: Int? = nil

    private var chartData: [(date: Date, temp: Double)] {
        sleepHistory
            .filter { $0.wristTemperature != 0 && $0.sleepHours > 0 }
            .sorted { $0.date < $1.date }
            .suffix(14)
            .map { (date: $0.date, temp: $0.wristTemperature) }
    }

    private var minTemp: Double {
        (chartData.map(\.temp).min() ?? -1.0) - 0.3
    }

    private var maxTemp: Double {
        (chartData.map(\.temp).max() ?? 1.0) + 0.3
    }

    private var avgTemp: Double {
        guard !chartData.isEmpty else { return 0 }
        return chartData.map(\.temp).reduce(0, +) / Double(chartData.count)
    }

    private var tempRange: Double {
        max(maxTemp - minTemp, 0.1)
    }

    private let accentColor = Color(hex: "F59E0B")

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(accentColor)
                    Text("Wrist Temperature")
                        .font(.system(size: 14, weight: .bold))
                }
                Spacer()
                if let idx = selectedIndex, idx < chartData.count {
                    Text(String(format: "%+.2f\u{00B0}C \u{00B7} %@", chartData[idx].temp, fullDateLabel(chartData[idx].date)))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(accentColor)
                        .transition(.opacity)
                } else if !chartData.isEmpty {
                    Text(String(format: "Avg %+.2f\u{00B0}C", avgTemp))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: selectedIndex)

            if chartData.count >= 2 {
                GeometryReader { geo in
                    let width = geo.size.width
                    let height = geo.size.height

                    ZStack {
                        // Grid lines
                        ForEach(0..<4, id: \.self) { i in
                            let y = height * CGFloat(i) / 3.0
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: width, y: y))
                            }
                            .stroke(Color.secondary.opacity(0.08), lineWidth: 0.5)
                        }

                        // Normal range band (-0.5 to +0.5)
                        let normalLowY = height - (CGFloat((0.5 - minTemp) / tempRange)) * height
                        let normalHighY = height - (CGFloat((-0.5 - minTemp) / tempRange)) * height
                        let clampedTopY = min(max(normalLowY, 0), height)
                        let clampedBottomY = min(max(normalHighY, 0), height)
                        Rectangle()
                            .fill(Color(hex: "10B981").opacity(0.06))
                            .frame(height: max(0, clampedBottomY - clampedTopY))
                            .offset(y: clampedTopY)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                        // Zero baseline
                        let zeroY = height - (CGFloat((0 - minTemp) / tempRange)) * height
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: zeroY))
                            path.addLine(to: CGPoint(x: width, y: zeroY))
                        }
                        .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        // Fill gradient
                        Path { path in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            path.move(to: CGPoint(x: 0, y: zeroY))
                            for (index, data) in chartData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat((data.temp - minTemp) / tempRange)) * height
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                            path.addLine(to: CGPoint(x: CGFloat(chartData.count - 1) * stepWidth, y: zeroY))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.2), accentColor.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Line
                        Path { path in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            for (index, data) in chartData.enumerated() {
                                let x = CGFloat(index) * stepWidth
                                let y = height - (CGFloat((data.temp - minTemp) / tempRange)) * height
                                if index == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                        }
                        .stroke(accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                        // Data point dots with color coding
                        ForEach(Array(chartData.enumerated()), id: \.offset) { index, data in
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            let x = CGFloat(index) * stepWidth
                            let y = height - (CGFloat((data.temp - minTemp) / tempRange)) * height
                            let dotColor = abs(data.temp) <= 0.5 ? Color(hex: "10B981") : (abs(data.temp) <= 1.0 ? accentColor : Color(hex: "EF4444"))
                            Circle()
                                .fill(dotColor)
                                .frame(width: selectedIndex == index ? 10 : 6, height: selectedIndex == index ? 10 : 6)
                                .position(x: x, y: y)
                                .animation(.easeInOut(duration: 0.15), value: selectedIndex)
                        }

                        // Scrubber indicator line
                        if let idx = selectedIndex, idx < chartData.count {
                            let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                            let x = CGFloat(idx) * stepWidth
                            Path { path in
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: height))
                            }
                            .stroke(accentColor.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let stepWidth = width / CGFloat(max(chartData.count - 1, 1))
                                let idx = min(max(Int((value.location.x / stepWidth).rounded()), 0), chartData.count - 1)
                                selectedIndex = idx
                            }
                            .onEnded { _ in
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    withAnimation { selectedIndex = nil }
                                }
                            }
                    )
                }
                .frame(height: 120)

                // X-axis labels
                HStack {
                    if let first = chartData.first {
                        Text(shortDateLabel(first.date))
                    }
                    Spacer()
                    if let last = chartData.last {
                        Text(shortDateLabel(last.date))
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)

                // Range + normal label
                HStack {
                    Text(String(format: "%+.1f\u{00B0}C", minTemp))
                    Spacer()
                    Text("Normal: \u{00B1}0.5\u{00B0}C")
                        .foregroundColor(Color(hex: "10B981"))
                    Spacer()
                    Text(String(format: "%+.1f\u{00B0}C", maxTemp))
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary.opacity(0.6))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "thermometer")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(.secondary.opacity(0.3))
                    Text("Not enough wrist temperature data yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.6))
                    Text("Wear Apple Watch to bed for temperature tracking")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.4))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
            }
        }
    }

    private func shortDateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }

    private func fullDateLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f.string(from: date)
    }
}
