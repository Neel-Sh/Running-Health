//
//  BodyCompositionTabView.swift
//  Just Us
//
//  Comprehensive body composition tracking tab with graphs, BMI scale,
//  weight loss tools, and detailed metrics.
//

import SwiftUI
import CoreData

// MARK: - Time Range

enum BodyTimeRange: String, CaseIterable, Identifiable {
    case week = "1W"
    case month = "1M"
    case threeMonths = "3M"
    case year = "1Y"
    case all = "All"

    var id: String { rawValue }

    var days: Int {
        switch self {
        case .week: return 7
        case .month: return 30
        case .threeMonths: return 90
        case .year: return 365
        case .all: return 3650
        }
    }
}

// MARK: - BodyCompositionTabView

@MainActor
struct BodyCompositionTabView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var healthKitService: HealthKitService
    @ObservedObject private var userProfile = UserProfileManager.shared

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)],
        animation: .default)
    private var allMetrics: FetchedResults<HealthMetrics>

    @State private var selectedRange: BodyTimeRange = .month
    @State private var selectedMetric: BodyMetricType = .weight
    @State private var showingGoalSheet = false
    @State private var weightGoal: Double = 75.0

    private var todayMetrics: HealthMetrics? {
        allMetrics.first { Calendar.current.isDateInToday($0.date) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 20) {
                        headerSection
                        summaryCards
                        timeRangePicker
                        mainChart
                        bmiScaleCard
                        weightGoalCard
                        bodyFatZonesCard
                        idealWeightCard
                        weeklyTrendCard
                        compositionBreakdownCard
                        tipsCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 120)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Body")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text("Composition & Weight")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            Spacer()
        }
    }

    // MARK: - Summary Cards

    private var summaryCards: some View {
        let weight = todayMetrics?.bodyWeight ?? 0
        let bodyFat = todayMetrics?.bodyFatPercentage ?? 0
        let bmi = todayMetrics?.bodyMassIndex ?? 0
        let leanMass = todayMetrics?.leanBodyMass ?? 0

        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            summaryTile(
                icon: "scalemass.fill",
                title: "Weight",
                value: weight > 0 ? String(format: "%.1f", weight) : "—",
                unit: "kg",
                trend: trendFor(\.bodyWeight),
                color: Color(hex: "3B82F6"),
                metricType: .weight
            )
            summaryTile(
                icon: "percent",
                title: "Body Fat",
                value: bodyFat > 0 ? String(format: "%.1f", bodyFat) : "—",
                unit: "%",
                trend: trendFor(\.bodyFatPercentage),
                color: Color(hex: "F97316"),
                metricType: .bodyFat
            )
            summaryTile(
                icon: "chart.bar.fill",
                title: "BMI",
                value: bmi > 0 ? String(format: "%.1f", bmi) : "—",
                unit: "",
                trend: trendFor(\.bodyMassIndex),
                color: Color(hex: "8B5CF6"),
                metricType: .bmi
            )
            summaryTile(
                icon: "figure.strengthtraining.traditional",
                title: "Lean Mass",
                value: leanMass > 0 ? String(format: "%.1f", leanMass) : "—",
                unit: "kg",
                trend: trendFor(\.leanBodyMass),
                color: Color(hex: "10B981"),
                metricType: .leanMass
            )
        }
    }

    private func summaryTile(icon: String, title: String, value: String, unit: String, trend: Double, color: Color, metricType: BodyMetricType) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { selectedMetric = metricType }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(color)
                    Spacer()
                    if abs(trend) >= 0.1 {
                        trendBadge(trend: trend, isPositiveGood: metricType.isUpGood)
                    }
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

                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(selectedMetric == metricType ? 0.09 : 0.05) : (selectedMetric == metricType ? color.opacity(0.08) : Color.white))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selectedMetric == metricType ? color.opacity(0.4) : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Time Range Picker

    private var timeRangePicker: some View {
        HStack(spacing: 0) {
            ForEach(BodyTimeRange.allCases) { range in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selectedRange = range }
                } label: {
                    Text(range.rawValue)
                        .font(.system(size: 13, weight: selectedRange == range ? .bold : .medium))
                        .foregroundColor(selectedRange == range ? .white : (colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B")))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            selectedRange == range
                                ? Capsule().fill(selectedMetric.color)
                                : Capsule().fill(Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
        )
    }

    // MARK: - Main Chart

    private var mainChart: some View {
        let values = historyValues(for: selectedMetric.keyPath, range: selectedRange)
        let avgValues = movingAverage(of: values, window: min(7, max(2, values.count / 4)))

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(selectedMetric.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                if values.count > 1 {
                    let change = values.last! - values.first!
                    let pct = values.first! > 0 ? (change / values.first!) * 100 : 0
                    Text(String(format: "%+.1f %@ (%+.1f%%)", change, selectedMetric.unit, pct))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(trendColor(change: change, isUpGood: selectedMetric.isUpGood))
                }
            }

            if values.count > 1 {
                BodyChartView(
                    values: values,
                    averageValues: avgValues,
                    lineColor: selectedMetric.color,
                    targetRange: selectedMetric == .bmi ? 18.5...24.9 : nil,
                    goalLine: selectedMetric == .weight && weightGoal > 0 ? weightGoal : nil
                )
                .frame(height: 200)
            } else {
                emptyChart
            }

            // Stats row
            if !values.isEmpty {
                HStack(spacing: 12) {
                    chartStat(label: "Current", value: formatValue(values.last ?? 0))
                    chartStat(label: "Average", value: formatValue(values.reduce(0, +) / Double(values.count)))
                    chartStat(label: "Min", value: formatValue(values.min() ?? 0))
                    chartStat(label: "Max", value: formatValue(values.max() ?? 0))
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    private var emptyChart: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 36, weight: .light))
                .foregroundColor(.secondary.opacity(0.5))
            Text("Not enough data for this range")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 200)
    }

    private func chartStat(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.black.opacity(0.03))
        )
    }

    // MARK: - BMI Scale Card

    private var bmiScaleCard: some View {
        let bmi = todayMetrics?.bodyMassIndex ?? 0

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "8B5CF6"))
                Text("BMI Scale")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                if bmi > 0 {
                    Text(bmiCategory(bmi))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(bmiColor(bmi))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(bmiColor(bmi).opacity(0.15))
                        .clipShape(Capsule())
                }
            }

            if bmi > 0 {
                BMIScaleView(bmi: bmi, colorScheme: colorScheme)
                    .frame(height: 56)

                // Detailed ranges
                VStack(spacing: 8) {
                    bmiRangeRow(label: "Underweight", range: "< 18.5", color: Color(hex: "3B82F6"), isCurrent: bmi < 18.5)
                    bmiRangeRow(label: "Normal", range: "18.5 – 24.9", color: Color(hex: "10B981"), isCurrent: bmi >= 18.5 && bmi < 25)
                    bmiRangeRow(label: "Overweight", range: "25.0 – 29.9", color: Color(hex: "F59E0B"), isCurrent: bmi >= 25 && bmi < 30)
                    bmiRangeRow(label: "Obese", range: "≥ 30.0", color: Color(hex: "EF4444"), isCurrent: bmi >= 30)
                }

                Text("BMI doesn't distinguish muscle from fat. Use alongside body fat % for context.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            } else {
                emptyStateView(text: "No BMI data available")
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    private func bmiRangeRow(label: String, range: String, color: Color, isCurrent: Bool) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
                .font(.system(size: 13, weight: isCurrent ? .bold : .medium))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Spacer()
            Text(range)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            if isCurrent {
                Image(systemName: "arrow.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(color)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isCurrent ? color.opacity(0.1) : Color.clear)
        )
    }

    // MARK: - Weight Goal Card

    private var weightGoalCard: some View {
        let currentWeight = todayMetrics?.bodyWeight ?? 0

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "target")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "E07A5F"))
                Text("Weight Goal")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                Button {
                    showingGoalSheet = true
                } label: {
                    Text("Edit")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: "3B82F6"))
                }
            }

            if currentWeight > 0 {
                let diff = currentWeight - weightGoal
                let progress = weightGoal > 0 ? max(0, min(1, 1 - (abs(diff) / max(abs(currentWeight - weightGoal), 1)))) : 0

                // Progress bar
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Current")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        Spacer()
                        Text("Goal")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }

                    HStack {
                        Text(String(format: "%.1f kg", currentWeight))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Spacer()
                        Text(String(format: "%.1f kg", weightGoal))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(Color(hex: "E07A5F"))
                    }

                    // Visual progress
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(hex: "E07A5F").opacity(0.15))
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(hex: "E07A5F"))
                                .frame(width: geo.size.width * CGFloat(abs(diff) < 0.1 ? 1.0 : max(0.05, 1 - abs(diff) / max(currentWeight - weightGoal + 5, 1))))
                        }
                    }
                    .frame(height: 10)

                    HStack {
                        Text(diff > 0 ? String(format: "%.1f kg to lose", abs(diff)) : (diff < -0.1 ? String(format: "%.1f kg below goal", abs(diff)) : "Goal reached!"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(abs(diff) < 0.5 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                        Spacer()
                        if abs(diff) > 0.5 {
                            let weeklyRate = 0.5 // kg/week
                            let weeksToGoal = abs(diff) / weeklyRate
                            Text(String(format: "~%.0f weeks at 0.5 kg/wk", weeksToGoal))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        }
                    }
                }

                // Caloric info
                let tdee = estimateTDEE(weight: currentWeight)
                VStack(spacing: 8) {
                    HStack {
                        calorieInfoTile(label: "Est. TDEE", value: "\(tdee)", unit: "kcal", color: Color(hex: "F59E0B"))
                        calorieInfoTile(label: "To lose 0.5kg/wk", value: "\(max(1200, tdee - 550))", unit: "kcal", color: Color(hex: "EF4444"))
                        calorieInfoTile(label: "Deficit", value: "550", unit: "kcal/day", color: Color(hex: "8B5CF6"))
                    }
                }
            } else {
                emptyStateView(text: "No weight data available")
            }
        }
        .padding(20)
        .background(cardBackground)
        .sheet(isPresented: $showingGoalSheet) {
            WeightGoalSheet(weightGoal: $weightGoal, currentWeight: todayMetrics?.bodyWeight ?? 0)
                .presentationDetents([.medium])
        }
    }

    private func calorieInfoTile(label: String, value: String, unit: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(color)
            Text(unit)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.1))
        )
    }

    // MARK: - Body Fat Zones Card

    private var bodyFatZonesCard: some View {
        let bodyFat = todayMetrics?.bodyFatPercentage ?? 0
        let isMale = userProfile.biologicalSex == .male || userProfile.biologicalSex == .notSet

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "figure.arms.open")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "F97316"))
                Text("Body Fat Zones")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                Text(isMale ? "Male" : "Female")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }

            if bodyFat > 0 {
                BodyFatZoneBar(bodyFat: bodyFat, isMale: isMale, colorScheme: colorScheme)
                    .frame(height: 40)

                let zones = isMale ? maleBodyFatZones : femaleBodyFatZones
                ForEach(zones, id: \.name) { zone in
                    let inZone = bodyFat >= zone.low && bodyFat < zone.high
                    HStack {
                        Circle().fill(zone.color).frame(width: 8, height: 8)
                        Text(zone.name)
                            .font(.system(size: 13, weight: inZone ? .bold : .medium))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        Spacer()
                        Text(String(format: "%.0f–%.0f%%", zone.low, zone.high))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        if inZone {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(zone.color)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                emptyStateView(text: "No body fat data available")
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    // MARK: - Ideal Weight Card

    private var idealWeightCard: some View {
        let height = userProfile.height ?? 0 // cm
        let currentWeight = todayMetrics?.bodyWeight ?? 0

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "person.fill.checkmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "10B981"))
                Text("Ideal Weight Range")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }

            if height > 0 {
                let heightM = height / 100
                let lowerIdeal = 18.5 * heightM * heightM
                let upperIdeal = 24.9 * heightM * heightM

                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Based on BMI 18.5–24.9")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                        Text(String(format: "%.0f – %.0f kg", lowerIdeal, upperIdeal))
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(Color(hex: "10B981"))
                    }
                    Spacer()
                    if currentWeight > 0 {
                        VStack(alignment: .trailing, spacing: 6) {
                            Text("Current")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                            Text(String(format: "%.1f kg", currentWeight))
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        }
                    }
                }

                if currentWeight > 0 {
                    idealWeightStatusBadge(currentWeight: currentWeight, lowerIdeal: lowerIdeal, upperIdeal: upperIdeal)
                }
            } else {
                emptyStateView(text: "Set your height in Profile for ideal weight range")
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    // MARK: - Weekly Trend Card

    private var weeklyTrendCard: some View {
        let weeks = weeklyAverages(keyPath: selectedMetric.keyPath, weeks: 8)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "calendar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(selectedMetric.color)
                Text("Weekly Averages")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }

            if weeks.count > 1 {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { index, value in
                        let maxVal = weeks.max() ?? 1
                        let minVal = weeks.min() ?? 0
                        let range = max(maxVal - minVal, 0.01)
                        let barHeight = max(8, CGFloat((value - minVal) / range) * 100)
                        let isLatest = index == weeks.count - 1

                        VStack(spacing: 4) {
                            Text(formatValue(value))
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                            RoundedRectangle(cornerRadius: 4)
                                .fill(isLatest ? selectedMetric.color : selectedMetric.color.opacity(0.4))
                                .frame(height: barHeight)
                            Text("W\(index + 1)")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 140)
            } else {
                emptyStateView(text: "Need at least 2 weeks of data")
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    // MARK: - Composition Breakdown Card

    private var compositionBreakdownCard: some View {
        let weight = todayMetrics?.bodyWeight ?? 0
        let bodyFat = todayMetrics?.bodyFatPercentage ?? 0
        let leanMass = todayMetrics?.leanBodyMass ?? 0

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "chart.pie.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "06B6D4"))
                Text("Composition Breakdown")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }

            if weight > 0 && bodyFat > 0 {
                let fatMass = weight * bodyFat / 100
                let estimatedLean = leanMass > 0 ? leanMass : weight - fatMass
                let waterEstimate = estimatedLean * 0.73 // ~73% of lean mass is water
                let boneEstimate = estimatedLean * 0.15  // ~15% of lean mass is bone
                let muscleEstimate = estimatedLean - waterEstimate - boneEstimate

                HStack(spacing: 0) {
                    compositionBar(label: "Fat", value: fatMass, total: weight, color: Color(hex: "F97316"))
                    compositionBar(label: "Muscle", value: muscleEstimate, total: weight, color: Color(hex: "10B981"))
                    compositionBar(label: "Water", value: waterEstimate, total: weight, color: Color(hex: "3B82F6"))
                    compositionBar(label: "Bone", value: boneEstimate, total: weight, color: Color(hex: "8B5CF6"))
                }
                .frame(height: 20)
                .clipShape(Capsule())

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    breakdownRow(label: "Fat Mass", value: fatMass, unit: "kg", percent: bodyFat, color: Color(hex: "F97316"))
                    breakdownRow(label: "Lean Mass", value: estimatedLean, unit: "kg", percent: (estimatedLean / weight) * 100, color: Color(hex: "10B981"))
                    breakdownRow(label: "Est. Muscle", value: muscleEstimate, unit: "kg", percent: (muscleEstimate / weight) * 100, color: Color(hex: "06B6D4"))
                    breakdownRow(label: "Est. Water", value: waterEstimate, unit: "kg", percent: (waterEstimate / weight) * 100, color: Color(hex: "3B82F6"))
                }
            } else {
                emptyStateView(text: "Need weight and body fat data")
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    private func compositionBar(label: String, value: Double, total: Double, color: Color) -> some View {
        let fraction = total > 0 ? CGFloat(value / total) : 0
        return color.frame(maxWidth: .infinity)
            .scaleEffect(x: fraction * 4, anchor: .leading) // approximate proportional
            .clipped()
    }

    private func breakdownRow(label: String, value: Double, unit: String, percent: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                HStack(spacing: 4) {
                    Text(String(format: "%.1f %@", value, unit))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text(String(format: "(%.0f%%)", percent))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(color)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }

    // MARK: - Tips Card

    private var tipsCard: some View {
        let tips = generateTips()

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "F59E0B"))
                Text("Weight Loss Tips")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }

            ForEach(Array(tips.enumerated()), id: \.offset) { _, tip in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: "F59E0B"))
                    Text(tip)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }

    // MARK: - Helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1))
            .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.04), radius: 12, x: 0, y: 4)
    }

    private func idealWeightStatusBadge(currentWeight: Double, lowerIdeal: Double, upperIdeal: Double) -> some View {
        let status: String
        let statusColor: Color
        if currentWeight < lowerIdeal {
            status = String(format: "%.1f kg below ideal range", lowerIdeal - currentWeight)
            statusColor = Color(hex: "3B82F6")
        } else if currentWeight > upperIdeal {
            status = String(format: "%.1f kg above ideal range", currentWeight - upperIdeal)
            statusColor = Color(hex: "F59E0B")
        } else {
            status = "Within ideal range"
            statusColor = Color(hex: "10B981")
        }
        return Text(status)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(statusColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(statusColor.opacity(0.12))
            .clipShape(Capsule())
    }

    private func emptyStateView(text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 28, weight: .light))
                .foregroundColor(.secondary.opacity(0.4))
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private func trendBadge(trend: Double, isPositiveGood: Bool) -> some View {
        let isGood = isPositiveGood ? trend > 0 : trend < 0
        let color = isGood ? Color(hex: "10B981") : Color(hex: "EF4444")
        let icon = trend > 0 ? "arrow.up.right" : "arrow.down.right"

        return HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .bold))
            Text(String(format: "%.1f%%", abs(trend)))
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundColor(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    private func trendColor(change: Double, isUpGood: Bool) -> Color {
        if abs(change) < 0.01 { return .secondary }
        let isGood = isUpGood ? change > 0 : change < 0
        return isGood ? Color(hex: "10B981") : Color(hex: "EF4444")
    }

    private func trendFor(_ keyPath: KeyPath<HealthMetrics, Double>) -> Double {
        let values = historyValues(for: keyPath, range: .month)
        guard let last = values.last, let prev = values.dropLast().last, prev > 0 else { return 0 }
        return ((last - prev) / prev) * 100
    }

    private func historyValues(for keyPath: KeyPath<HealthMetrics, Double>, range: BodyTimeRange) -> [Double] {
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: -range.days, to: Date()) ?? Date()
        let filtered = allMetrics
            .filter { $0.date >= cutoff && $0[keyPath: keyPath] > 0 }
            .sorted { $0.date < $1.date }
        return filtered.map { $0[keyPath: keyPath] }
    }

    private func weeklyAverages(keyPath: KeyPath<HealthMetrics, Double>, weeks: Int) -> [Double] {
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
            if !values.isEmpty {
                results.append(values.reduce(0, +) / Double(values.count))
            }
        }
        return results.reversed()
    }

    private func movingAverage(of values: [Double], window: Int) -> [Double] {
        guard values.count > 2 else { return values }
        let w = max(2, window)
        return values.indices.map { i in
            let start = max(0, i - (w - 1))
            let slice = values[start...i]
            return slice.reduce(0, +) / Double(slice.count)
        }
    }

    private func formatValue(_ value: Double) -> String {
        value >= 100 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }

    private func bmiCategory(_ bmi: Double) -> String {
        switch bmi {
        case ..<18.5: return "Underweight"
        case 18.5..<25: return "Normal"
        case 25..<30: return "Overweight"
        default: return "Obese"
        }
    }

    private func bmiColor(_ bmi: Double) -> Color {
        switch bmi {
        case ..<18.5: return Color(hex: "3B82F6")
        case 18.5..<25: return Color(hex: "10B981")
        case 25..<30: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }

    private func estimateTDEE(weight: Double) -> Int {
        // Harris-Benedict rough estimate
        let age = Double(userProfile.age ?? 30)
        let height = userProfile.height ?? 170
        let isMale = userProfile.biologicalSex == .male || userProfile.biologicalSex == .notSet
        let bmr: Double
        if isMale {
            bmr = 88.362 + (13.397 * weight) + (4.799 * height) - (5.677 * age)
        } else {
            bmr = 447.593 + (9.247 * weight) + (3.098 * height) - (4.330 * age)
        }
        return Int(bmr * 1.55) // moderate activity
    }

    private func generateTips() -> [String] {
        var tips: [String] = []
        let bmi = todayMetrics?.bodyMassIndex ?? 0
        let bodyFat = todayMetrics?.bodyFatPercentage ?? 0

        tips.append("Aim for 0.5–1% of body weight loss per week for sustainable results.")
        tips.append("Strength training preserves muscle mass during a caloric deficit.")
        tips.append("Protein intake of 1.6–2.2g per kg of body weight supports muscle retention.")

        if bmi >= 25 {
            tips.append("A 500 kcal daily deficit yields ~0.5 kg per week of fat loss.")
        }
        if bodyFat > 25 {
            tips.append("Focus on body fat trend rather than weight alone — muscle gain can offset scale changes.")
        }

        tips.append("Weigh yourself at the same time daily and track weekly averages for true trends.")
        tips.append("Sleep 7–9 hours nightly — poor sleep increases hunger hormones and fat storage.")

        return tips
    }

    // Body fat zone definitions
    private var maleBodyFatZones: [(name: String, low: Double, high: Double, color: Color)] {
        [
            ("Essential", 2, 6, Color(hex: "EF4444")),
            ("Athletic", 6, 14, Color(hex: "10B981")),
            ("Fit", 14, 18, Color(hex: "3B82F6")),
            ("Average", 18, 25, Color(hex: "F59E0B")),
            ("Above Avg", 25, 40, Color(hex: "EF4444"))
        ]
    }

    private var femaleBodyFatZones: [(name: String, low: Double, high: Double, color: Color)] {
        [
            ("Essential", 10, 14, Color(hex: "EF4444")),
            ("Athletic", 14, 21, Color(hex: "10B981")),
            ("Fit", 21, 25, Color(hex: "3B82F6")),
            ("Average", 25, 32, Color(hex: "F59E0B")),
            ("Above Avg", 32, 50, Color(hex: "EF4444"))
        ]
    }
}

// MARK: - BodyMetricType

enum BodyMetricType: String, CaseIterable, Identifiable {
    case weight, bodyFat, bmi, leanMass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weight: return "Weight"
        case .bodyFat: return "Body Fat"
        case .bmi: return "BMI"
        case .leanMass: return "Lean Mass"
        }
    }

    var unit: String {
        switch self {
        case .weight: return "kg"
        case .bodyFat: return "%"
        case .bmi: return ""
        case .leanMass: return "kg"
        }
    }

    var color: Color {
        switch self {
        case .weight: return Color(hex: "3B82F6")
        case .bodyFat: return Color(hex: "F97316")
        case .bmi: return Color(hex: "8B5CF6")
        case .leanMass: return Color(hex: "10B981")
        }
    }

    var keyPath: KeyPath<HealthMetrics, Double> {
        switch self {
        case .weight: return \.bodyWeight
        case .bodyFat: return \.bodyFatPercentage
        case .bmi: return \.bodyMassIndex
        case .leanMass: return \.leanBodyMass
        }
    }

    /// Whether an upward trend is good for this metric
    var isUpGood: Bool {
        switch self {
        case .weight: return false   // weight loss goal
        case .bodyFat: return false  // lower is better
        case .bmi: return false      // lower is better (for overweight)
        case .leanMass: return true   // more lean mass is good
        }
    }
}

// MARK: - BMI Scale View

private struct BMIScaleView: View {
    let bmi: Double
    let colorScheme: ColorScheme

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            // BMI range 15-40 mapped to width
            let minBMI: Double = 15
            let maxBMI: Double = 40
            let position = CGFloat((min(max(bmi, minBMI), maxBMI) - minBMI) / (maxBMI - minBMI)) * width

            ZStack(alignment: .leading) {
                // Gradient bar
                HStack(spacing: 0) {
                    Color(hex: "3B82F6").frame(width: width * CGFloat((18.5 - minBMI) / (maxBMI - minBMI)))
                    Color(hex: "10B981").frame(width: width * CGFloat((25 - 18.5) / (maxBMI - minBMI)))
                    Color(hex: "F59E0B").frame(width: width * CGFloat((30 - 25) / (maxBMI - minBMI)))
                    Color(hex: "EF4444").frame(width: width * CGFloat((maxBMI - 30) / (maxBMI - minBMI)))
                }
                .frame(height: 12)
                .clipShape(Capsule())

                // Indicator
                VStack(spacing: 2) {
                    Text(String(format: "%.1f", bmi))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: 10))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                .offset(x: position - 15, y: -8)

                // Labels
                HStack {
                    Text("15")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Spacer()
                    Text("40")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
                .offset(y: 18)
            }
        }
    }
}

// MARK: - Body Fat Zone Bar

private struct BodyFatZoneBar: View {
    let bodyFat: Double
    let isMale: Bool
    let colorScheme: ColorScheme

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let minFat: Double = 0
            let maxFat: Double = isMale ? 40 : 50
            let position = CGFloat((min(max(bodyFat, minFat), maxFat) - minFat) / (maxFat - minFat)) * width

            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if isMale {
                        Color(hex: "EF4444").frame(width: width * 0.15) // essential 0-6
                        Color(hex: "10B981").frame(width: width * 0.20) // athletic 6-14
                        Color(hex: "3B82F6").frame(width: width * 0.10) // fit 14-18
                        Color(hex: "F59E0B").frame(width: width * 0.175) // average 18-25
                        Color(hex: "EF4444").frame(width: width * 0.375) // above 25+
                    } else {
                        Color(hex: "EF4444").frame(width: width * 0.08) // essential 10-14
                        Color(hex: "10B981").frame(width: width * 0.14) // athletic 14-21
                        Color(hex: "3B82F6").frame(width: width * 0.08) // fit 21-25
                        Color(hex: "F59E0B").frame(width: width * 0.14) // average 25-32
                        Color(hex: "EF4444").frame(width: width * 0.56) // above 32+
                    }
                }
                .frame(height: 12)
                .clipShape(Capsule())

                VStack(spacing: 2) {
                    Text(String(format: "%.1f%%", bodyFat))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: 10))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                .offset(x: max(0, min(position - 20, width - 40)), y: -8)
            }
        }
    }
}

// MARK: - Body Chart View

private struct BodyChartView: View {
    let values: [Double]
    let averageValues: [Double]
    let lineColor: Color
    let targetRange: ClosedRange<Double>?
    let goalLine: Double?
    @State private var selectedIndex: Int? = nil

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let allValues = values + (targetRange.map { [$0.lowerBound, $0.upperBound] } ?? []) + (goalLine.map { [$0] } ?? [])
            let minVal = allValues.min() ?? 0
            let maxVal = allValues.max() ?? 1
            let range = max(maxVal - minVal, 0.01)
            let padding: Double = range * 0.1
            let adjMin = minVal - padding
            let adjRange = range + padding * 2

            let points = values.enumerated().map { i, v -> CGPoint in
                let x = width * CGFloat(i) / CGFloat(max(values.count - 1, 1))
                let y = height - (height * CGFloat((v - adjMin) / adjRange))
                return CGPoint(x: x, y: y)
            }

            let avgPoints = averageValues.enumerated().map { i, v -> CGPoint in
                let x = width * CGFloat(i) / CGFloat(max(averageValues.count - 1, 1))
                let y = height - (height * CGFloat((v - adjMin) / adjRange))
                return CGPoint(x: x, y: y)
            }

            ZStack(alignment: .topLeading) {
                // Target range
                if let target = targetRange {
                    let topY = height - (height * CGFloat((target.upperBound - adjMin) / adjRange))
                    let bottomY = height - (height * CGFloat((target.lowerBound - adjMin) / adjRange))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.green.opacity(0.1))
                        .frame(height: max(bottomY - topY, 4))
                        .offset(y: topY)
                }

                // Goal line
                if let goal = goalLine {
                    let goalY = height - (height * CGFloat((goal - adjMin) / adjRange))
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: goalY))
                        path.addLine(to: CGPoint(x: width, y: goalY))
                    }
                    .stroke(Color(hex: "E07A5F"), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                }

                // Fill gradient
                if points.count > 1 {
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

                    // Main line
                    Path { path in
                        path.move(to: points[0])
                        for p in points.dropFirst() { path.addLine(to: p) }
                    }
                    .stroke(lineColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                    // Moving average
                    if avgPoints.count > 1 {
                        Path { path in
                            path.move(to: avgPoints[0])
                            for p in avgPoints.dropFirst() { path.addLine(to: p) }
                        }
                        .stroke(lineColor.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4]))
                    }

                    // Latest dot (hide when scrubbing)
                    if selectedIndex == nil, let last = points.last {
                        Circle()
                            .fill(lineColor)
                            .frame(width: 8, height: 8)
                            .position(last)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 4, height: 4)
                            .position(last)
                    }

                    // Scrubber
                    if let idx = selectedIndex, idx >= 0, idx < points.count {
                        let pt = points[idx]

                        // Vertical indicator line
                        Path { path in
                            path.move(to: CGPoint(x: pt.x, y: 0))
                            path.addLine(to: CGPoint(x: pt.x, y: height))
                        }
                        .stroke(lineColor.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                        // Data point highlight
                        Circle()
                            .fill(lineColor)
                            .frame(width: 10, height: 10)
                            .position(pt)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 5, height: 5)
                            .position(pt)

                        // Value tooltip
                        Text(String(format: "%.1f", values[idx]))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(lineColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(.systemBackground))
                                    .shadow(color: .black.opacity(0.1), radius: 4, y: 2)
                            )
                            .position(x: pt.x, y: max(20, pt.y - 24))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let stepWidth = width / CGFloat(max(values.count - 1, 1))
                        let idx = min(max(Int((value.location.x / stepWidth).rounded()), 0), values.count - 1)
                        selectedIndex = idx
                    }
                    .onEnded { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            withAnimation { selectedIndex = nil }
                        }
                    }
            )
        }
    }
}

// MARK: - Weight Goal Sheet

private struct WeightGoalSheet: View {
    @Binding var weightGoal: Double
    let currentWeight: Double
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("Set Weight Goal")
                        .font(.system(size: 22, weight: .bold))
                    Text("Current: \(String(format: "%.1f kg", currentWeight))")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                VStack(spacing: 12) {
                    Text(String(format: "%.1f kg", weightGoal))
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .foregroundColor(Color(hex: "E07A5F"))

                    Slider(value: $weightGoal, in: 40...150, step: 0.5)
                        .tint(Color(hex: "E07A5F"))
                }

                if currentWeight > 0 {
                    let diff = currentWeight - weightGoal
                    Text(diff > 0 ? String(format: "Lose %.1f kg", diff) : (diff < 0 ? String(format: "Gain %.1f kg", abs(diff)) : "Maintain"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Color(hex: "3B82F6"))
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text("Save Goal")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color(hex: "E07A5F"))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(24)
        }
    }
}
