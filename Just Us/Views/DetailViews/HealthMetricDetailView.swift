import SwiftUI

struct HealthMetricDetailView: View {
    enum MetricKind: Hashable {
        case heartRate
        case hrv
        case vo2Max
        case sleep
        case bloodOxygen
        case respiratoryRate
        case stress
        case bodyComposition
        case bodyFat
        case bodyWeight
        case bodyMassIndex
        case leanMass
        case hydration

        /// Whether an increase in this metric is considered good
        var isUpGood: Bool {
            switch self {
            case .hrv, .vo2Max, .sleep, .bloodOxygen, .leanMass:
                return true
            case .heartRate, .respiratoryRate, .stress, .bodyFat, .bodyWeight, .bodyMassIndex:
                return false
            case .bodyComposition, .hydration:
                return true // neutral/default
            }
        }

        /// Healthy reference range description
        var referenceInfo: (range: String, description: String)? {
            switch self {
            case .heartRate: return ("50–80 bpm", "A lower resting HR generally indicates better cardiovascular fitness.")
            case .hrv: return ("20–100+ ms", "Higher HRV indicates better autonomic nervous system balance and recovery.")
            case .vo2Max: return ("35–60+ ml/kg/min", "Higher values indicate superior aerobic fitness. Elite athletes can exceed 70.")
            case .bloodOxygen: return ("95–100%", "Normal SpO₂ is 95–100%. Below 92% may warrant medical attention.")
            case .respiratoryRate: return ("12–20 rpm", "Normal resting respiratory rate. Elevated rates can signal illness or stress.")
            case .bodyFat, .bodyComposition: return ("Men 10–20%, Women 18–28%", "Ranges vary by sex, age, and training status.")
            case .bodyWeight: return ("Varies by height", "Focus on weekly averages, not daily fluctuations.")
            case .bodyMassIndex: return ("18.5–24.9", "WHO normal range. Does not distinguish muscle from fat.")
            case .leanMass: return ("Individual", "Targets depend on height, sex, and training history.")
            default: return nil
            }
        }
    }

    struct MetricContext {
        let title: String
        let primaryValue: String
        let unit: String
        let description: String
        let trends: [Double]
        let weeklyAverage: String
        let dailyValues: [DailyMetric]
        let guidance: [String]
        let systemIcon: String
        let tint: Color
        let annotations: [Annotation]
    }

    struct DailyMetric: Identifiable {
        let id = UUID()
        let date: Date
        let value: String
        let delta: Double?
    }

    struct Annotation: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let icon: String
        let color: Color
    }

    var kind: MetricKind
    var context: MetricContext

    @State private var selectedRange: DetailTimeRange = .week

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                heroCard
                timeRangePicker
                enhancedTrendSection
                statsGrid
                if isBodyComposition {
                    meaningSection
                }
                if let ref = kind.referenceInfo {
                    referenceCard(range: ref.range, description: ref.description)
                }
                dailyBreakdown
                insightsSection
            }
            .padding(22)
            .padding(.bottom, 40)
        }
        .background(BackgroundGradient(kind: kind))
        .navigationTitle(context.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Time Range

    private enum DetailTimeRange: String, CaseIterable {
        case week = "1W"
        case month = "1M"
        case year = "1Y"
        case all = "All"

        var pointCount: Int {
            switch self {
            case .week: return 7
            case .month: return 30
            case .year: return 365
            case .all: return 9999
            }
        }
    }

    private var timeRangePicker: some View {
        HStack(spacing: 0) {
            ForEach(DetailTimeRange.allCases, id: \.rawValue) { range in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selectedRange = range }
                } label: {
                    Text(range.rawValue)
                        .font(.system(size: 13, weight: selectedRange == range ? .bold : .medium))
                        .foregroundColor(selectedRange == range ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            selectedRange == range
                                ? Capsule().fill(context.tint)
                                : Capsule().fill(Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            ZStack {
                GlassCardBackground(cornerRadius: 30)
            }
        )
    }

    // MARK: - Hero Card

    private var heroCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 26)
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 14) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(context.tint.opacity(0.15))
                        .overlay(
                            Image(systemName: context.systemIcon)
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundColor(context.tint)
                        )
                        .frame(width: 66, height: 66)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.title)
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                        Text(context.description)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    Text(context.primaryValue)
                        .font(.system(size: 46, weight: .semibold, design: .rounded))
                    Text(context.unit)
                        .font(.title3)
                        .foregroundColor(.secondary)

                    Spacer()

                    // Trend badge
                    if rangeFilteredTrends.count > 1 {
                        let change = overallChange
                        let pct = overallPercentChange
                        let isGood = kind.isUpGood ? change > 0 : change < 0
                        HStack(spacing: 4) {
                            Image(systemName: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                                .font(.system(size: 12, weight: .bold))
                            Text(String(format: "%+.1f%%", pct))
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundColor(abs(pct) < 0.5 ? .secondary : (isGood ? .green : .red))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background((abs(pct) < 0.5 ? Color.secondary : (isGood ? Color.green : Color.red)).opacity(0.12))
                        .clipShape(Capsule())
                    }
                }

                if !context.annotations.isEmpty {
                    HStack(spacing: 14) {
                        ForEach(context.annotations) { annotation in
                            HStack(spacing: 8) {
                                Image(systemName: annotation.icon)
                                    .font(.caption)
                                    .foregroundColor(annotation.color)
                                Text(annotation.title)
                                    .font(.caption)
                                    .foregroundColor(.primary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(annotation.color.opacity(0.12))
                            .clipShape(Capsule())
                        }
                    }
                }
            }
            .padding(26)
        }
    }

    // MARK: - Enhanced Trend Section

    /// Whether the selected range has less data than expected
    private var isDataSparse: Bool {
        let values = rangeFilteredTrends
        let expected = selectedRange.pointCount
        // If we have less than 40% of expected data points, it's sparse
        return expected != 9999 && values.count < max(3, expected * 4 / 10)
    }

    private var enhancedTrendSection: some View {
        let values = rangeFilteredTrends

        return ZStack {
            GlassCardBackground()
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Trend")
                        .font(.headline)
                        .fontWeight(.semibold)
                    Spacer()
                    Text(context.weeklyAverage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if isDataSparse && values.count > 1 {
                    // Show what we have but note it's incomplete
                    collectingDataBanner
                }

                if values.count > 1 {
                    if isBodyComposition {
                        BodyCompositionProgressChart(
                            values: values,
                            targetRange: bodyCompositionTargetRange,
                            lineColor: context.tint,
                            averageLineColor: context.tint.opacity(0.45),
                            unit: context.unit
                        )
                        .frame(height: 180)
                    } else {
                        EnhancedSparklineChart(
                            data: values,
                            lineColor: context.tint,
                            unit: context.unit
                        )
                        .frame(height: 180)
                    }
                } else if values.count <= 1 {
                    collectingDataPlaceholder
                }
            }
            .padding(24)
        }
    }

    private var collectingDataBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.orange)
            Text("Still collecting data for this range — showing \(rangeFilteredTrends.count) days so far")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.1))
        )
    }

    private var collectingDataPlaceholder: some View {
        VStack(spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.secondary.opacity(0.5))
            Text("Still collecting data")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.secondary)
            Text("Wear your Apple Watch and check back as data builds up for this time range.")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary.opacity(0.7))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    // MARK: - Stats Grid

    private var statsGrid: some View {
        let values = rangeFilteredTrends
        guard !values.isEmpty else { return AnyView(EmptyView()) }

        let avg = average(values)
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 0
        let latest = values.last ?? 0
        let volatility = standardDeviation(values)
        let change = values.count > 1 ? latest - values.first! : 0

        return AnyView(
            ZStack {
                GlassCardBackground()
                VStack(alignment: .leading, spacing: 14) {
                    Text("Statistics")
                        .font(.headline)
                        .fontWeight(.semibold)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        statTile(label: "Average", value: formatMetric(avg))
                        statTile(label: "Min", value: formatMetric(minVal))
                        statTile(label: "Max", value: formatMetric(maxVal))
                        statTile(label: "Current", value: formatMetric(latest))
                        statTile(label: "Change", value: formatSignedMetric(change, suffix: context.unit))
                        statTile(label: "Volatility", value: formatMetric(volatility))
                    }
                }
                .padding(24)
            }
        )
    }

    private func statTile(label: String, value: String) -> some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    // MARK: - Reference Card

    private func referenceCard(range: String, description: String) -> some View {
        ZStack {
            GlassCardBackground()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "info.circle.fill")
                        .foregroundColor(context.tint)
                    Text("Reference Range")
                        .font(.headline)
                        .fontWeight(.semibold)
                }

                HStack {
                    Text(range)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(context.tint)
                    Spacer()
                    if let latest = context.trends.last, latest > 0 {
                        Text("You: \(formatMetric(latest))")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                    }
                }

                Text(description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .padding(24)
        }
    }

    // MARK: - Meaning Section (Body Comp)

    private var isBodyComposition: Bool {
        switch kind {
        case .bodyComposition, .bodyFat, .bodyWeight, .bodyMassIndex, .leanMass:
            return true
        default:
            return false
        }
    }

    private var meaningSection: some View {
        let meaning = bodyMetricMeaning
        return ZStack {
            GlassCardBackground()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("What It Means")
                        .font(.headline)
                        .fontWeight(.semibold)
                    Spacer()
                    statusBadge(label: meaning.status, color: meaning.statusColor)
                }

                if let range = meaning.referenceRange {
                    Text(range)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Text(meaning.description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(meaning.takeaways, id: \.self) { takeaway in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(context.tint)
                            Text(takeaway)
                                .font(.subheadline)
                                .foregroundColor(.primary)
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    // MARK: - Daily Breakdown (with context-aware arrow colors)

    private var dailyBreakdown: some View {
        ZStack {
            GlassCardBackground()
            VStack(alignment: .leading, spacing: 16) {
                Text("Daily Breakdown")
                    .font(.headline)
                    .fontWeight(.semibold)

                VStack(spacing: 12) {
                    ForEach(context.dailyValues) { daily in
                        HStack {
                            Text(dateFormatter.string(from: daily.date))
                                .font(.subheadline)
                            Spacer()
                            Text(daily.value)
                                .font(.headline)
                            if let delta = daily.delta {
                                let isGood = kind.isUpGood ? delta >= 0 : delta < 0
                                let deltaColor: Color = abs(delta) < 0.5 ? .secondary : (isGood ? .green : .red)
                                HStack(spacing: 4) {
                                    Image(systemName: delta >= 0 ? "arrow.up.right" : "arrow.down.right")
                                    Text(String(format: "%+.1f%%", delta))
                                }
                                .font(.caption)
                                .foregroundColor(deltaColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(deltaColor.opacity(0.12))
                                .clipShape(Capsule())
                            }
                        }
                        .padding(.vertical, 6)

                        if daily.id != context.dailyValues.last?.id {
                            Divider().background(Color.primary.opacity(0.1))
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    // MARK: - Insights

    private var insightsSection: some View {
        ZStack {
            GlassCardBackground()
            VStack(alignment: .leading, spacing: 16) {
                Text("Guidance")
                    .font(.headline)
                    .fontWeight(.semibold)

                ForEach(Array(context.guidance.enumerated()), id: \.offset) { index, insight in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(context.tint)
                        Text(insight)
                            .font(.subheadline)
                            .multilineTextAlignment(.leading)
                    }
                    if index != context.guidance.count - 1 {
                        Divider().background(Color.primary.opacity(0.1))
                    }
                }
            }
            .padding(24)
        }
    }

    // MARK: - Computed Properties

    private var rangeFilteredTrends: [Double] {
        let all = context.trends
        let limit = selectedRange.pointCount
        if all.count <= limit { return all }
        return Array(all.suffix(limit))
    }

    private var overallChange: Double {
        let values = rangeFilteredTrends
        guard let last = values.last, let first = values.first else { return 0 }
        return last - first
    }

    private var overallPercentChange: Double {
        let values = rangeFilteredTrends
        guard let last = values.last, let first = values.first, first > 0 else { return 0 }
        return ((last - first) / first) * 100
    }

    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter
    }

    // MARK: - Body Composition Helpers

    private var bodyCompositionTargetRange: ClosedRange<Double>? {
        switch kind {
        case .bodyMassIndex: return 18.5...24.9
        default: return nil
        }
    }

    private struct BodyMetricMeaning {
        let description: String
        let referenceRange: String?
        let takeaways: [String]
        let status: String
        let statusColor: Color
    }

    private var bodyMetricMeaning: BodyMetricMeaning {
        let latest = context.trends.last ?? 0
        let first = context.trends.first ?? latest
        let change = latest - first
        let percentChange = first > 0 ? (change / first) * 100 : 0

        switch kind {
        case .bodyFat, .bodyComposition:
            let status: (String, Color)
            switch latest {
            case 0: status = ("No data", .secondary)
            case 0.1...14: status = ("Athletic", .green)
            case 14.1...20: status = ("Fit", .blue)
            case 20.1...25: status = ("Average", .orange)
            case 25.1...32: status = ("Above Avg", .orange)
            default: status = ("High", .red)
            }
            return BodyMetricMeaning(
                description: "Body fat percentage estimates the proportion of fat mass in your body. It is influenced by training, nutrition, hydration, and measurement method.",
                referenceRange: "Reference ranges vary by sex and age. Common adult ranges: men ~10-20%, women ~18-28%.",
                takeaways: [
                    "Track under consistent conditions to reduce hydration-driven swings.",
                    "Preserve lean mass with resistance training and adequate protein.",
                    "Sustainable fat loss trends often move ~0.3-0.7% per week."
                ],
                status: status.0,
                statusColor: status.1
            )
        case .bodyWeight:
            let status: (String, Color)
            if abs(percentChange) < 0.3 {
                status = ("Stable", .blue)
            } else if percentChange > 0 {
                status = ("Trending Up", .orange)
            } else {
                status = ("Trending Down", .green)
            }
            return BodyMetricMeaning(
                description: "Body weight reflects water, glycogen, food intake, and body tissue. Daily fluctuations are normal, so focus on weekly averages.",
                referenceRange: "A sustainable change is often ~0.25-0.75% of body weight per week, depending on goals.",
                takeaways: [
                    "Weigh at the same time daily for the cleanest trend signal.",
                    "Weekly averages are more meaningful than single-day changes.",
                    "Short-term spikes usually reflect hydration or higher sodium intake."
                ],
                status: status.0,
                statusColor: status.1
            )
        case .bodyMassIndex:
            let status: (String, Color)
            switch latest {
            case 0: status = ("No data", .secondary)
            case ..<18.5: status = ("Underweight", .orange)
            case 18.5..<25: status = ("Normal", .green)
            case 25..<30: status = ("Overweight", .orange)
            default: status = ("Obese", .red)
            }
            return BodyMetricMeaning(
                description: "BMI is a screening metric based on height and weight. It does not distinguish muscle from fat, so consider it alongside body fat and waist measures.",
                referenceRange: "WHO reference: 18.5-24.9 normal, 25-29.9 overweight, >=30 obese.",
                takeaways: [
                    "Muscular individuals may register higher BMI without excess fat.",
                    "Combine BMI with body fat to interpret health risks more accurately.",
                    "Small BMI shifts can reflect meaningful weight changes."
                ],
                status: status.0,
                statusColor: status.1
            )
        case .leanMass:
            let status: (String, Color)
            if abs(percentChange) < 0.2 {
                status = ("Stable", .blue)
            } else if percentChange > 0 {
                status = ("Increasing", .green)
            } else {
                status = ("Decreasing", .orange)
            }
            return BodyMetricMeaning(
                description: "Lean mass includes muscle, bone, organs, and water. Maintaining or increasing lean mass supports strength, metabolism, and recovery.",
                referenceRange: "Lean mass targets are individual and depend on height, sex, and training history.",
                takeaways: [
                    "Strength training and adequate protein help preserve lean mass.",
                    "Rapid drops often reflect dehydration or reduced glycogen.",
                    "Pair lean mass with body fat trend to interpret composition shifts."
                ],
                status: status.0,
                statusColor: status.1
            )
        default:
            return BodyMetricMeaning(
                description: "Track this metric over time for clearer signals.",
                referenceRange: nil,
                takeaways: [],
                status: "No data",
                statusColor: .secondary
            )
        }
    }

    // MARK: - UI Helpers

    private func statusBadge(label: String, color: Color) -> some View {
        Text(label)
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.15))
            .foregroundColor(color)
            .clipShape(Capsule())
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 36, weight: .light))
                .foregroundColor(.secondary.opacity(0.6))
            Text("No trend data yet")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private func formatMetric(_ value: Double) -> String {
        guard value > 0 else { return "-" }
        if context.unit.isEmpty {
            return String(format: "%.1f", value)
        }
        return String(format: "%.1f %@", value, context.unit)
    }

    private func formatSignedMetric(_ value: Double, suffix: String) -> String {
        guard value != 0 else { return "0 \(suffix)" }
        let sign = value > 0 ? "+" : "-"
        if suffix.isEmpty {
            return "\(sign)\(String(format: "%.2f", abs(value)))"
        }
        return "\(sign)\(String(format: "%.2f", abs(value))) \(suffix)"
    }

    private func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    private func average(_ values: ArraySlice<Double>) -> Double {
        average(Array(values))
    }

    private func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let avg = average(values)
        let variance = values.map { pow($0 - avg, 2) }.reduce(0, +) / Double(values.count)
        return sqrt(variance)
    }
}

// MARK: - Enhanced Sparkline Chart (bigger, with fill)

private struct EnhancedSparklineChart: View {
    let data: [Double]
    let lineColor: Color
    var unit: String = ""

    @State private var scrubIndex: Int? = nil

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            guard data.count > 1 else {
                return AnyView(EmptyView())
            }

            let minVal = data.min()!
            let maxVal = data.max()!
            let range = max(maxVal - minVal, 0.01)
            let padding = range * 0.1
            let adjMin = minVal - padding
            let adjRange = range + padding * 2

            let points = data.enumerated().map { i, v -> CGPoint in
                let x = width * CGFloat(i) / CGFloat(data.count - 1)
                let y = height - (height * CGFloat((v - adjMin) / adjRange))
                return CGPoint(x: x, y: y)
            }

            return AnyView(
                ZStack {
                    // Fill
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: height))
                        path.addLine(to: points[0])
                        for p in points.dropFirst() { path.addLine(to: p) }
                        path.addLine(to: CGPoint(x: points.last!.x, y: height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [lineColor.opacity(0.3), lineColor.opacity(0.02)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )

                    // Line
                    Path { path in
                        path.move(to: points[0])
                        for p in points.dropFirst() { path.addLine(to: p) }
                    }
                    .stroke(lineColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                    // Moving average
                    let window = min(7, max(2, data.count / 4))
                    let avgData: [Double] = data.indices.map { i in
                        let start = max(0, i - (window - 1))
                        let slice = data[start...i]
                        return slice.reduce(0, +) / Double(slice.count)
                    }
                    let avgPoints = avgData.enumerated().map { i, v -> CGPoint in
                        let x = width * CGFloat(i) / CGFloat(avgData.count - 1)
                        let y = height - (height * CGFloat((v - adjMin) / adjRange))
                        return CGPoint(x: x, y: y)
                    }
                    Path { path in
                        path.move(to: avgPoints[0])
                        for p in avgPoints.dropFirst() { path.addLine(to: p) }
                    }
                    .stroke(lineColor.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4]))

                    // Scrub indicator
                    if let idx = scrubIndex, idx >= 0, idx < points.count {
                        let pt = points[idx]
                        // Vertical rule
                        Path { path in
                            path.move(to: CGPoint(x: pt.x, y: 0))
                            path.addLine(to: CGPoint(x: pt.x, y: height))
                        }
                        .stroke(lineColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

                        // Dot on line
                        Circle()
                            .fill(lineColor)
                            .frame(width: 10, height: 10)
                            .position(pt)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 5, height: 5)
                            .position(pt)

                        // Value tooltip
                        let label = unit.isEmpty
                            ? String(format: "%.1f", data[idx])
                            : String(format: "%.1f %@", data[idx], unit)
                        Text(label)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(lineColor.cornerRadius(6))
                            .position(x: pt.x, y: max(pt.y - 22, 14))
                    }

                    // Latest dot (only when not scrubbing)
                    if scrubIndex == nil, let last = points.last {
                        Circle()
                            .fill(lineColor)
                            .frame(width: 8, height: 8)
                            .position(last)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 4, height: 4)
                            .position(last)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let fraction = value.location.x / width
                            let idx = Int(round(fraction * CGFloat(data.count - 1)))
                            scrubIndex = min(max(idx, 0), data.count - 1)
                        }
                        .onEnded { _ in
                            scrubIndex = nil
                        }
                )
            )
        }
    }
}

// MARK: - Body Composition Progress Chart

private struct BodyCompositionProgressChart: View {
    let values: [Double]
    let targetRange: ClosedRange<Double>?
    let lineColor: Color
    let averageLineColor: Color
    var unit: String = ""

    @State private var scrubIndex: Int? = nil

    private var movingAverage: [Double] {
        guard values.count > 2 else { return values }
        let window = min(7, values.count)
        return values.indices.map { index in
            let start = max(0, index - (window - 1))
            let subset = values[start...index]
            return subset.reduce(0, +) / Double(subset.count)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let minValue = min(values.min() ?? 0, targetRange?.lowerBound ?? values.min() ?? 0)
            let maxValue = max(values.max() ?? 1, targetRange?.upperBound ?? values.max() ?? 1)
            let range = max(maxValue - minValue, 0.01)

            let points = values.enumerated().map { index, value -> CGPoint in
                let x = width * CGFloat(index) / CGFloat(max(values.count - 1, 1))
                let y = height - (height * CGFloat((value - minValue) / range))
                return CGPoint(x: x, y: y)
            }

            let averagePoints = movingAverage.enumerated().map { index, value -> CGPoint in
                let x = width * CGFloat(index) / CGFloat(max(movingAverage.count - 1, 1))
                let y = height - (height * CGFloat((value - minValue) / range))
                return CGPoint(x: x, y: y)
            }

            ZStack(alignment: .topLeading) {
                if let targetRange {
                    let topY = height - (height * CGFloat((targetRange.upperBound - minValue) / range))
                    let bottomY = height - (height * CGFloat((targetRange.lowerBound - minValue) / range))
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.green.opacity(0.12))
                        .frame(height: max(bottomY - topY, 6))
                        .offset(y: topY)
                }

                if points.count > 1 {
                    // Fill
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: height))
                        path.addLine(to: points[0])
                        for p in points.dropFirst() { path.addLine(to: p) }
                        path.addLine(to: CGPoint(x: points.last!.x, y: height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [lineColor.opacity(0.25), lineColor.opacity(0.02)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )

                    Path { path in
                        path.move(to: points[0])
                        for point in points.dropFirst() {
                            path.addLine(to: point)
                        }
                    }
                    .stroke(lineColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                    Path { path in
                        path.move(to: averagePoints[0])
                        for point in averagePoints.dropFirst() {
                            path.addLine(to: point)
                        }
                    }
                    .stroke(averageLineColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [4, 4]))

                    // Scrub indicator
                    if let idx = scrubIndex, idx >= 0, idx < points.count {
                        let pt = points[idx]
                        Path { path in
                            path.move(to: CGPoint(x: pt.x, y: 0))
                            path.addLine(to: CGPoint(x: pt.x, y: height))
                        }
                        .stroke(lineColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

                        Circle()
                            .fill(lineColor)
                            .frame(width: 10, height: 10)
                            .position(pt)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 5, height: 5)
                            .position(pt)

                        let label = unit.isEmpty
                            ? String(format: "%.1f", values[idx])
                            : String(format: "%.1f %@", values[idx], unit)
                        Text(label)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(lineColor.cornerRadius(6))
                            .position(x: pt.x, y: max(pt.y - 22, 14))
                    }

                    // Latest dot (only when not scrubbing)
                    if scrubIndex == nil, let last = points.last {
                        Circle()
                            .fill(lineColor)
                            .frame(width: 8, height: 8)
                            .position(last)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 4, height: 4)
                            .position(last)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = value.location.x / width
                        let idx = Int(round(fraction * CGFloat(values.count - 1)))
                        scrubIndex = min(max(idx, 0), values.count - 1)
                    }
                    .onEnded { _ in
                        scrubIndex = nil
                    }
            )
        }
    }
}

private struct BackgroundGradient: View {
    @Environment(\.colorScheme) private var colorScheme
    var kind: HealthMetricDetailView.MetricKind

    var body: some View {
        LinearGradient(
            colors: gradientColors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var gradientColors: [Color] {
        if colorScheme == .dark {
            switch kind {
            case .heartRate: return [Color.black, Color(white: 0.12)]
            case .hrv: return [Color.black, Color(white: 0.1)]
            case .vo2Max: return [Color.black, Color(white: 0.08)]
            case .sleep: return [Color.black, Color(white: 0.06)]
            case .bloodOxygen: return [Color.black, Color(white: 0.1)]
            case .respiratoryRate: return [Color.black, Color(white: 0.09)]
            case .stress: return [Color.black, Color(white: 0.1)]
            case .bodyComposition, .bodyFat, .bodyWeight, .bodyMassIndex, .leanMass: return [Color.black, Color(white: 0.08)]
            case .hydration: return [Color.black, Color(white: 0.09)]
            }
        } else {
            switch kind {
            case .heartRate: return [Color(white: 0.98), Color(white: 0.93)]
            case .hrv: return [Color(white: 0.98), Color(white: 0.92)]
            case .vo2Max: return [Color(white: 0.98), Color(white: 0.92)]
            case .sleep: return [Color(white: 0.98), Color(white: 0.94)]
            case .bloodOxygen: return [Color(white: 0.98), Color(white: 0.92)]
            case .respiratoryRate: return [Color(white: 0.98), Color(white: 0.93)]
            case .stress: return [Color(white: 0.98), Color(white: 0.93)]
            case .bodyComposition, .bodyFat, .bodyWeight, .bodyMassIndex, .leanMass: return [Color(white: 0.98), Color(white: 0.92)]
            case .hydration: return [Color(white: 0.98), Color(white: 0.93)]
            }
        }
    }
}
