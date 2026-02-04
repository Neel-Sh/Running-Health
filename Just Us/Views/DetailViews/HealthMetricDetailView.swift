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
    
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                heroCard
                if isBodyComposition {
                    progressSection
                    meaningSection
                } else {
                    trendSection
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

    private var isBodyComposition: Bool {
        switch kind {
        case .bodyComposition, .bodyFat, .bodyWeight, .bodyMassIndex, .leanMass:
            return true
        default:
            return false
        }
    }
    
    private var trendSection: some View {
        ZStack {
            GlassCardBackground()
            VStack(alignment: .leading, spacing: 18) {
                Text("Recent Trend")
                    .font(.headline)
                    .fontWeight(.semibold)
                
                SparklineChart(
                    data: context.trends,
                    lineColor: context.tint,
                    fillGradient: LinearGradient(
                        colors: [context.tint.opacity(0.3), context.tint.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 120)
                
                VStack(alignment: .leading, spacing: 6) {
                    Text("Weekly Average")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(context.weeklyAverage)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                }
            }
            .padding(24)
        }
    }

    // MARK: - Body Composition Progress
    private var progressSection: some View {
        let values = context.trends
        let latest = values.last ?? 0
        let first = values.first ?? latest
        let change = latest - first
        let percentChange = first > 0 ? (change / first) * 100 : 0
        let average7 = average(values.suffix(7))
        let average30 = average(values)
        let volatility = standardDeviation(values)
        
        return ZStack {
            GlassCardBackground()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Progress")
                        .font(.headline)
                        .fontWeight(.semibold)
                    Spacer()
                    if values.count > 1 {
                        Text(progressMomentumText(change: change, percentChange: percentChange))
                            .font(.caption)
                            .foregroundColor(change >= 0 ? .green : .orange)
                    }
                }
                
                if values.count > 1 {
                    BodyCompositionProgressChart(
                        values: values,
                        targetRange: bodyCompositionTargetRange,
                        lineColor: context.tint,
                        averageLineColor: context.tint.opacity(0.45)
                    )
                    .frame(height: 160)
                } else {
                    emptyState
                }
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    progressStat(label: "7-day avg", value: formatMetric(average7))
                    progressStat(label: "30-day avg", value: formatMetric(average30))
                    progressStat(label: "30-day change", value: formatSignedMetric(change, suffix: context.unit))
                    progressStat(label: "Volatility", value: formatMetric(volatility))
                }
                
                if values.count > 1 {
                    Text(progressSummaryText(latest: latest, average30: average30))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(24)
        }
    }
    
    // MARK: - What It Means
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
                                HStack(spacing: 4) {
                                    Image(systemName: delta >= 0 ? "arrow.up.right" : "arrow.down.right")
                                    Text(String(format: "%+.1f%%", delta))
                                }
                                .font(.caption)
                                .foregroundColor(delta >= 0 ? .green : .red)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background((delta >= 0 ? Color.green : Color.red).opacity(0.12))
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
    
    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter
    }

    // MARK: - Body Composition Helpers
    private var bodyCompositionTargetRange: ClosedRange<Double>? {
        switch kind {
        case .bodyMassIndex:
            return 18.5...24.9
        default:
            return nil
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
                status = ("Trending Down", .orange)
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
    
    private func progressStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
    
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
    
    private func progressMomentumText(change: Double, percentChange: Double) -> String {
        if abs(change) < 0.001 {
            return "Stable"
        }
        let direction = change > 0 ? "Up" : "Down"
        if abs(percentChange) >= 1 {
            return "\(direction) \(String(format: "%.1f", abs(percentChange)))% (30d)"
        }
        return "\(direction) \(String(format: "%.2f", abs(change)))"
    }
    
    private func progressSummaryText(latest: Double, average30: Double) -> String {
        guard latest > 0 else { return "Track more days to build a reliable trend." }
        let delta = latest - average30
        if abs(delta) < 0.01 {
            return "Latest is right on your 30-day average."
        }
        let direction = delta > 0 ? "above" : "below"
        return "Latest is \(String(format: "%.2f", abs(delta))) \(context.unit) \(direction) your 30-day average."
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

// MARK: - Body Composition Progress Chart
private struct BodyCompositionProgressChart: View {
    let values: [Double]
    let targetRange: ClosedRange<Double>?
    let lineColor: Color
    let averageLineColor: Color
    
    private var movingAverage: [Double] {
        guard values.count > 2 else { return values }
        let window = min(7, values.count)
        return values.indices.map { index in
            let start = max(0, index - (window - 1))
            let subset = values[start...index]
            let avg = subset.reduce(0, +) / Double(subset.count)
            return avg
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
                    
                    if let last = points.last {
                        Circle()
                            .fill(lineColor)
                            .frame(width: 6, height: 6)
                            .position(last)
                    }
                }
            }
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
