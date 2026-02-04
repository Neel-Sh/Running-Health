import SwiftUI

// MARK: - Hypnogram View (Sleep Stages Timeline)

/// A visual representation of sleep stages throughout the night
struct HypnogramView: View {
    let deepSleepHours: Double
    let remSleepHours: Double
    let lightSleepHours: Double
    let awakeTime: Double
    let bedtimeHour: Int
    let wakeHour: Int

    private var totalDuration: Double {
        deepSleepHours + remSleepHours + lightSleepHours + awakeTime
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Stage bars
            GeometryReader { geometry in
                let width = geometry.size.width

                HStack(spacing: 0) {
                    // Awake segments (distributed)
                    if awakeTime > 0 && totalDuration > 0 {
                        let awakeWidth = (awakeTime / totalDuration) * width * 0.3
                        stageBar(color: .red.opacity(0.7), width: awakeWidth)
                    }

                    // Light sleep
                    if lightSleepHours > 0 && totalDuration > 0 {
                        let lightWidth = (lightSleepHours / totalDuration) * width
                        stageBar(color: .cyan.opacity(0.7), width: lightWidth)
                    }

                    // REM segments (distributed)
                    if remSleepHours > 0 && totalDuration > 0 {
                        let remWidth = (remSleepHours / totalDuration) * width
                        stageBar(color: .purple.opacity(0.8), width: remWidth)
                    }

                    // Deep sleep
                    if deepSleepHours > 0 && totalDuration > 0 {
                        let deepWidth = (deepSleepHours / totalDuration) * width
                        stageBar(color: .blue.opacity(0.9), width: deepWidth)
                    }
                }
            }
            .frame(height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Time labels
            HStack {
                Text(formatHour(bedtimeHour))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                Text(formatHour(wakeHour))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            // Legend
            HStack(spacing: 16) {
                legendItem(color: .red.opacity(0.7), label: "Awake")
                legendItem(color: .cyan.opacity(0.7), label: "Light")
                legendItem(color: .purple.opacity(0.8), label: "REM")
                legendItem(color: .blue.opacity(0.9), label: "Deep")
            }
            .font(.caption2)
        }
    }

    private func stageBar(color: Color, width: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: max(width, 2))
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .foregroundColor(.secondary)
        }
    }

    private func formatHour(_ hour: Int) -> String {
        let adjustedHour = hour % 24
        if adjustedHour == 0 { return "12 AM" }
        if adjustedHour < 12 { return "\(adjustedHour) AM" }
        if adjustedHour == 12 { return "12 PM" }
        return "\(adjustedHour - 12) PM"
    }
}

// MARK: - Sleep Debt Chart

/// Area chart showing 30-day sleep debt accumulation
struct SleepDebtChart: View {
    let history: [HealthMetrics]
    let personalizedNeed: Double

    private var debtData: [Double] {
        var cumulativeDebt: Double = 0
        var data: [Double] = []

        let sortedHistory = history.sorted { $0.date < $1.date }
        for metric in sortedHistory.suffix(30) {
            let need = metric.personalizedSleepNeed > 0 ? metric.personalizedSleepNeed : personalizedNeed
            let dailyDebt = max(0, need - metric.sleepHours)
            cumulativeDebt = max(0, cumulativeDebt + dailyDebt - (metric.sleepHours > need ? (metric.sleepHours - need) * 0.5 : 0))
            data.append(cumulativeDebt)
        }

        return data
    }

    private var maxDebt: Double {
        max(debtData.max() ?? 0, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height

                ZStack {
                    // Background grid
                    VStack(spacing: height / 4) {
                        ForEach(0..<5) { _ in
                            Divider()
                                .background(Color.secondary.opacity(0.2))
                        }
                    }

                    // Area fill
                    if !debtData.isEmpty {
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
                                colors: [.orange.opacity(0.4), .orange.opacity(0.1)],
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
                        .stroke(Color.orange, lineWidth: 2)
                    }
                }
            }
            .frame(height: 80)

            // X-axis labels
            HStack {
                Text("30 days ago")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                Text("Today")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Weekly Heatmap View

/// 7-day grid showing sleep quality with color intensity
struct WeeklyHeatmapView: View {
    let history: [HealthMetrics]

    private var weekData: [(day: String, quality: Int, hours: Double)] {
        let calendar = Calendar.current
        let sortedHistory = history.sorted { $0.date > $1.date }
        let last7Days = Array(sortedHistory.prefix(7))

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "EEE"

        return last7Days.reversed().map { metric in
            let dayName = dayFormatter.string(from: metric.date)
            let quality = Int(metric.sleepQuality)
            return (dayName, quality, metric.sleepHours)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(weekData.enumerated()), id: \.offset) { index, data in
                VStack(spacing: 6) {
                    // Quality indicator
                    RoundedRectangle(cornerRadius: 8)
                        .fill(colorForQuality(data.quality))
                        .frame(width: 36, height: 50)
                        .overlay(
                            Text(String(format: "%.1f", data.hours))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white)
                        )

                    // Day label
                    Text(data.day)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func colorForQuality(_ quality: Int) -> Color {
        switch quality {
        case 8...10: return .green
        case 6...7: return .blue
        case 4...5: return .yellow
        case 2...3: return .orange
        default: return .red
        }
    }
}

// MARK: - Sleep Consistency Ring

/// Circular progress showing sleep consistency score
struct SleepConsistencyRing: View {
    let score: Double
    let size: CGFloat

    private var progress: Double {
        min(max(score / 100.0, 0), 1)
    }

    private var color: Color {
        switch score {
        case 85...100: return .green
        case 70..<85: return .blue
        case 55..<70: return .yellow
        case 40..<55: return .orange
        default: return .red
        }
    }

    var body: some View {
        ZStack {
            // Background ring
            Circle()
                .stroke(Color.secondary.opacity(0.2), lineWidth: 8)

            // Progress ring
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    AngularGradient(
                        colors: [color.opacity(0.5), color],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * progress)
                    ),
                    style: StrokeStyle(lineWidth: 8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6), value: progress)

            // Score text
            VStack(spacing: 2) {
                Text("\(Int(score))")
                    .font(.system(size: size * 0.25, weight: .bold, design: .rounded))
                Text("Consistency")
                    .font(.system(size: size * 0.08))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Sleep Performance Ring

/// Circular progress showing sleep performance (actual vs need)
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

    private var color: Color {
        switch progress {
        case 1.0...: return .green
        case 0.85..<1.0: return .blue
        case 0.70..<0.85: return .yellow
        case 0.50..<0.70: return .orange
        default: return .red
        }
    }

    var body: some View {
        ZStack {
            // Background ring
            Circle()
                .stroke(Color.secondary.opacity(0.2), lineWidth: 10)

            // Progress ring
            Circle()
                .trim(from: 0, to: displayProgress)
                .stroke(
                    AngularGradient(
                        colors: [color.opacity(0.5), color],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * displayProgress)
                    ),
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6), value: displayProgress)

            // Center content
            VStack(spacing: 4) {
                Text("\(score)")
                    .font(.system(size: size * 0.3, weight: .bold, design: .rounded))

                Text("\(Int(progress * 100))%")
                    .font(.system(size: size * 0.12, weight: .semibold))
                    .foregroundColor(color)

                Text("of \(String(format: "%.1f", sleepNeed))h need")
                    .font(.system(size: size * 0.08))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Sleep Insight Card

/// Card displaying a sleep insight with icon and message
struct SleepInsightCard: View {
    let insight: SleepInsight

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Icon
            ZStack {
                Circle()
                    .fill(insight.type.color.opacity(0.15))
                    .frame(width: 36, height: 36)

                Image(systemName: insight.type.icon)
                    .font(.system(size: 16))
                    .foregroundColor(insight.type.color)
            }

            // Content
            VStack(alignment: .leading, spacing: 4) {
                Text(insight.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)

                Text(insight.message)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.systemBackground).opacity(0.5))
        )
    }
}

// MARK: - Previews

#Preview("Hypnogram") {
    HypnogramView(
        deepSleepHours: 1.5,
        remSleepHours: 2.0,
        lightSleepHours: 3.5,
        awakeTime: 0.5,
        bedtimeHour: 22,
        wakeHour: 6
    )
    .padding()
    .background(Color.black)
}

#Preview("Sleep Performance Ring") {
    SleepPerformanceRing(
        sleepHours: 7.2,
        sleepNeed: 8.0,
        score: 85,
        size: 150
    )
    .padding()
}

#Preview("Consistency Ring") {
    SleepConsistencyRing(score: 78, size: 120)
        .padding()
}
