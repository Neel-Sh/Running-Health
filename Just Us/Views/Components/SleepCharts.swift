import SwiftUI

// MARK: - Real Hypnogram (Sleep Stages Timeline)

/// Renders actual sleep stage transitions over time — Whoop-style
/// X-axis: time (bedtime to wake), Y-axis: 4 levels (Awake, Light, REM, Deep)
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

    private var timeRange: (start: Date, end: Date) {
        guard let first = segments.first, let last = segments.last else {
            return (Date(), Date())
        }
        return (first.start, last.end)
    }

    private var totalDuration: TimeInterval {
        timeRange.end.timeIntervalSince(timeRange.start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if segments.isEmpty {
                fallbackHypnogram
            } else {
                realHypnogram
            }

            // Time labels
            HStack {
                Text(formatTime(timeRange.start))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                if let mid = midTime {
                    Text(formatTime(mid))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                Text(formatTime(timeRange.end))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }

            // Legend
            HStack(spacing: 14) {
                ForEach(stageOrder, id: \.self) { stage in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(stageColors[stage] ?? .gray)
                            .frame(width: 7, height: 7)
                        Text(stageLabels[stage] ?? stage)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    // Real hypnogram with actual stage segments
    private var realHypnogram: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let stageHeight = height / 4.0

            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                let stageIndex = stageOrder.firstIndex(of: segment.stage) ?? 1
                let y = CGFloat(stageIndex) * stageHeight
                let xStart = xPosition(for: segment.start, width: width)
                let segWidth = max(2, xPosition(for: segment.end, width: width) - xStart)

                RoundedRectangle(cornerRadius: 2)
                    .fill(stageColors[segment.stage] ?? .gray)
                    .frame(width: segWidth, height: stageHeight - 2)
                    .position(x: xStart + segWidth / 2, y: y + stageHeight / 2)
            }

            // Y-axis labels
            ForEach(Array(stageOrder.enumerated()), id: \.offset) { index, stage in
                Text(stageLabels[stage] ?? "")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundColor(.secondary.opacity(0.6))
                    .position(x: -2, y: CGFloat(index) * stageHeight + stageHeight / 2)
            }
        }
        .frame(height: 100)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // Fallback proportional bar when no timestamp data
    private var fallbackHypnogram: some View {
        HStack(spacing: 0) {
            Text("No detailed stage data available")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
        }
        .frame(height: 100)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func xPosition(for date: Date, width: CGFloat) -> CGFloat {
        guard totalDuration > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(timeRange.start)
        return CGFloat(elapsed / totalDuration) * width
    }

    private var midTime: Date? {
        guard totalDuration > 3600 else { return nil }
        return timeRange.start.addingTimeInterval(totalDuration / 2)
    }

    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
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

    var body: some View {
        HStack(spacing: 12) {
            // Stage icon
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.15))
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(color)
                )
                .frame(width: 36, height: 36)

            // Info
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(stage)
                        .font(.system(size: 14, weight: .semibold))
                    if isOptimal {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "10B981"))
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
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundColor(color)
                if avg30Day > 0 {
                    let diff = percent - avg30Day
                    HStack(spacing: 2) {
                        Image(systemName: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.system(size: 8, weight: .bold))
                        Text("vs \(String(format: "%.0f%%", avg30Day)) avg")
                            .font(.system(size: 9, weight: .medium))
                    }
                    .foregroundColor(diff >= 0 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                } else {
                    Text(optimalRange)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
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
