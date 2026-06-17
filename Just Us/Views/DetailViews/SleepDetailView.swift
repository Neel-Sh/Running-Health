import SwiftUI
import CoreData

struct SleepDetailView: View {
    let sleepData: HealthMetrics?
    let sleepHistory: [HealthMetrics]

    @StateObject private var sleepEngine = SleepCoachingEngine.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    // MARK: - Computed Properties

    private var sortedSleepHistory: [HealthMetrics] {
        sleepHistory.sorted { $0.date > $1.date }
    }

    private var validSleepHistory: [HealthMetrics] {
        sortedSleepHistory.filter { $0.sleepHours > 0 }
    }

    private var activeSleepData: HealthMetrics? {
        if let sleepData, sleepData.sleepHours > 0 {
            return sleepData
        }
        return validSleepHistory.first
    }

    private var analyticsRefreshKey: String {
        let active = activeSleepData
        let activeID = active?.objectID.uriRepresentation().absoluteString ?? "nil"
        let signature = [
            String(format: "%.3f", active?.sleepHours ?? 0),
            String(format: "%.3f", active?.deepSleepHours ?? 0),
            String(format: "%.3f", active?.remSleepHours ?? 0),
            String(format: "%.3f", active?.overnightHRVAvg ?? 0),
            String(format: "%.3f", active?.respiratoryRate ?? 0),
            "\(active?.restingHeartRate ?? 0)"
        ].joined(separator: "|")
        let latestHistory = sortedSleepHistory.first
        let historyID = latestHistory?.objectID.uriRepresentation().absoluteString ?? "none"
        let historySignature = [
            String(format: "%.3f", latestHistory?.sleepHours ?? 0),
            String(format: "%.3f", latestHistory?.overnightHRVAvg ?? 0),
            String(format: "%.3f", latestHistory?.respiratoryRate ?? 0),
            "\(latestHistory?.restingHeartRate ?? 0)"
        ].joined(separator: "|")
        return "\(activeID)|\(signature)|\(sortedSleepHistory.count)|\(historyID)|\(historySignature)"
    }

    private var totalSleep: Double { activeSleepData?.sleepHours ?? 0 }
    private var remSleep: Double { activeSleepData?.remSleepHours ?? 0 }
    private var deepSleep: Double { activeSleepData?.deepSleepHours ?? 0 }
    private var lightSleep: Double { max(0, totalSleep - remSleep - deepSleep) }
    private var timeInBed: Double { activeSleepData?.timeInBed ?? 0 }
    private var awakeTime: Double { max(0, (activeSleepData?.awakeTime ?? 0)) }

    private var sleepEfficiency: Double {
        let session = timeInBed > 0 ? timeInBed : (activeSleepData?.sleepSessionDuration ?? 0)
        guard session > 0 else { return 0 }
        return min((totalSleep / session) * 100, 100)
    }

    private var performanceScore: Int { sleepEngine.sleepPerformanceScore }
    private var performanceLabel: String { sleepEngine.performanceLabel }
    private var performanceColor: Color { sleepEngine.performanceColor }
    private var consistencyScore: Double {
        if sleepEngine.sleepConsistencyScore > 0 {
            return sleepEngine.sleepConsistencyScore
        }
        return max(0, min(100, activeSleepData?.sleepConsistencyScore ?? 0))
    }

    private var estimatedCycles: Int {
        if let cycles = activeSleepData?.sleepCycles, cycles > 0 { return Int(cycles) }
        guard totalSleep > 0 else { return 0 }
        return max(1, Int((totalSleep / 1.5).rounded()))
    }

    private var averages: (deep: Double, rem: Double, light: Double, total: Double, efficiency: Double) {
        sleepEngine.thirtyDayAverages(from: validSleepHistory)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7"))
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        heroHeader
                        if totalSleep > 0 {
                            sleepStressSection
                            sleepStagesSection
                            qualityMetricsGrid
                            biometricsSection
                            sleepHeartRateSection
                            sleepRespiratoryRateSection
                            sleepWristTemperatureSection
                            trendsSection
                            sleepCoachSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 48)
                }
                .task(id: analyticsRefreshKey) {
                    refreshSleepAnalytics()
                }
            }
            .navigationTitle("Sleep Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.accentColor)
                }
            }
        }
    }

    // MARK: - Section 1: Hero Header

    private var heroHeader: some View {
        VStack(spacing: 20) {
            // Performance ring
            SleepPerformanceRing(
                sleepHours: totalSleep,
                sleepNeed: sleepEngine.personalizedSleepNeed,
                score: performanceScore,
                size: 150
            )

            // Duration text
            if totalSleep > 0 {
                VStack(spacing: 6) {
                    Text(formatDuration(totalSleep))
                        .font(.system(size: 32, weight: .bold, design: .rounded))

                    Text("of \(formatDuration(sleepEngine.personalizedSleepNeed)) need")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)

                    HStack(spacing: 6) {
                        Image(systemName: "bed.double.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Text(sleepTimeRange)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 2)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 40, weight: .light))
                        .foregroundColor(.secondary.opacity(0.4))
                    Text("No sleep data available")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 28)
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .background(cardBackground)
    }

    // MARK: - Section 2: Sleep Stress (NEW - Whoop-inspired)

    private var sleepStressSection: some View {
        let stress = sleepEngine.sleepStressAnalysis

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                sectionHeader("Sleep Stress", icon: "waveform.path.ecg")
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: stress.level.icon)
                        .font(.system(size: 13, weight: .semibold))
                    Text(stress.level.rawValue)
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundColor(stress.level.color)
            }

            // Score display
            HStack(spacing: 20) {
                // Stress gauge
                SleepStressGauge(score: stress.score, size: 90)

                VStack(alignment: .leading, spacing: 8) {
                    Text(stress.interpretation)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                }
            }

            // Detailed breakdown text
            if !stress.detailedBreakdown.isEmpty {
                Text(stress.detailedBreakdown)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary.opacity(0.7))
                    .lineLimit(2)
            }

            // Component breakdown
            Divider().background(Color.primary.opacity(0.06))

            VStack(spacing: 10) {
                stressComponentRow("HRV Response", value: stress.hrvComponent, maxValue: 25, icon: "waveform.path.ecg")
                stressComponentRow("Heart Rate", value: stress.rhrComponent, maxValue: 20, icon: "heart.fill")
                stressComponentRow("Breathing", value: stress.respiratoryComponent, maxValue: 12, icon: "lungs.fill")
                stressComponentRow("Temperature", value: stress.temperatureComponent, maxValue: 10, icon: "thermometer.medium")
                stressComponentRow("Disturbances", value: stress.disturbanceComponent, maxValue: 13, icon: "moon.zzz.fill")
                stressComponentRow("Sleep Architecture", value: stress.sleepArchitectureComponent, maxValue: 10, icon: "chart.bar.fill")
                stressComponentRow("Recovery Index", value: stress.recoveryIndexComponent, maxValue: 10, icon: "arrow.counterclockwise.heart.fill")
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    private func stressComponentRow(_ title: String, value: Double, maxValue: Double, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
                .frame(width: 18)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)

            Spacer()

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.1))
                        .frame(height: 6)

                    RoundedRectangle(cornerRadius: 3)
                        .fill(stressBarColor(value: value, maxValue: maxValue))
                        .frame(width: max(0, geo.size.width * CGFloat(value / maxValue)), height: 6)
                }
            }
            .frame(width: 80, height: 6)

            Text(String(format: "%.0f", value))
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(.secondary)
                .frame(width: 24, alignment: .trailing)
        }
    }

    private func stressBarColor(value: Double, maxValue: Double) -> Color {
        let ratio = value / maxValue
        if ratio < 0.3 { return Color(hex: "10B981") }
        if ratio < 0.6 { return Color(hex: "F59E0B") }
        return Color(hex: "EF4444")
    }

    // MARK: - Section 3: Sleep Stages

    private var sleepStagesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Sleep Stages", icon: "chart.bar.fill")

            // Hypnogram
            let stages = activeSleepData?.decodedSleepStages ?? []
            SleepStagesTimelineView(
                segments: stages,
                bedtimeHour: Int(activeSleepData?.bedtimeHour ?? 22),
                wakeHour: Int(activeSleepData?.wakeHour ?? 7)
            )

            // Restorative sleep
            HStack(spacing: 20) {
                RestorativeSleepGauge(
                    percent: sleepEngine.restorativeSleepPercent,
                    size: 100
                )

                VStack(alignment: .leading, spacing: 8) {
                    Text("Deep + REM")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(formatDuration(deepSleep + remSleep))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("Optimal: 40-50%")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            Divider().background(Color.primary.opacity(0.06))

            // Stage breakdown
            VStack(spacing: 8) {
                let avgs = averages
                SleepStageCardRow(
                    stage: "Deep", hours: deepSleep,
                    percent: activeSleepData?.deepSleepPercent ?? 0,
                    avg30Day: avgs.deep,
                    color: Color(hex: "3B82F6"), icon: "bed.double.fill",
                    optimalRange: "15-25%"
                )
                SleepStageCardRow(
                    stage: "REM", hours: remSleep,
                    percent: activeSleepData?.remSleepPercent ?? 0,
                    avg30Day: avgs.rem,
                    color: Color(hex: "8B5CF6"), icon: "brain.head.profile",
                    optimalRange: "20-25%"
                )
                SleepStageCardRow(
                    stage: "Light", hours: lightSleep,
                    percent: activeSleepData?.lightSleepPercent ?? 0,
                    avg30Day: avgs.light,
                    color: Color(hex: "06B6D4"), icon: "moon.fill",
                    optimalRange: "40-60%"
                )

                if awakeTime > 0 {
                    SleepStageCardRow(
                        stage: "Awake", hours: awakeTime,
                        percent: activeSleepData?.awakePercent ?? 0,
                        avg30Day: 0,
                        color: Color(hex: "EF4444"), icon: "eye.fill",
                        optimalRange: "<5%"
                    )
                }
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    // MARK: - Section 4: Quality Metrics (2x2 grid)

    private var qualityMetricsGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Sleep Quality", icon: "gauge.with.dots.needle.33percent")

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                SleepQualityTile(
                    title: "Efficiency",
                    value: "\(Int(sleepEfficiency))%",
                    status: sleepEfficiency >= 90 ? "Excellent" : (sleepEfficiency >= 85 ? "Good" : "Needs work"),
                    icon: "bolt.circle.fill",
                    color: sleepEfficiency >= 85 ? Color(hex: "10B981") : Color(hex: "F59E0B")
                )

                SleepQualityTile(
                    title: "Latency",
                    value: latencyValue,
                    status: latencyStatus,
                    icon: "hourglass",
                    color: latencyColor
                )

                SleepQualityTile(
                    title: "Awake Time",
                    value: awakeTimeValue,
                    status: awakeTime * 60 <= 30 ? "Minimal" : "Fragmented",
                    icon: "eye.fill",
                    color: awakeTime * 60 <= 30 ? Color(hex: "10B981") : Color(hex: "F59E0B")
                )

                SleepQualityTile(
                    title: "Sleep Cycles",
                    value: estimatedCycles > 0 ? "\(estimatedCycles)" : "-",
                    status: estimatedCycles >= 4 ? "Healthy" : "Short",
                    icon: "arrow.triangle.2.circlepath",
                    color: estimatedCycles >= 4 ? Color(hex: "10B981") : Color(hex: "F59E0B")
                )
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    // MARK: - Section 5: Biometrics During Sleep

    private var biometricsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Sleep Biometrics", icon: "heart.text.square.fill")

            let overnightHRV = activeSleepData?.overnightHRVAvg ?? 0
            let rhr = Int(activeSleepData?.restingHeartRate ?? 0)
            let respRate = activeSleepData?.respiratoryRate ?? 0
            let spo2 = activeSleepData?.bloodOxygen ?? 0
            let wristTemp = activeSleepData?.wristTemperature ?? 0

            if overnightHRV > 0 {
                SleepBiometricRow(
                    title: "Overnight HRV",
                    value: "\(Int(overnightHRV)) ms",
                    baseline: hrvBaselineText,
                    icon: "waveform.path.ecg",
                    trend: hrvTrend,
                    isGood: isHRVGood
                )
                Divider().background(Color.primary.opacity(0.06))
            }

            if rhr > 0 {
                SleepBiometricRow(
                    title: "Resting Heart Rate",
                    value: "\(rhr) bpm",
                    baseline: rhrBaselineText,
                    icon: "heart.fill",
                    trend: rhrTrend,
                    isGood: isRHRGood
                )
                Divider().background(Color.primary.opacity(0.06))
            }

            if respRate > 0 {
                SleepBiometricRow(
                    title: "Respiratory Rate",
                    value: String(format: "%.1f br/min", respRate),
                    baseline: respRate >= 12 && respRate <= 16 ? "Normal range" : "Outside normal",
                    icon: "lungs.fill",
                    trend: "stable",
                    isGood: respRate >= 12 && respRate <= 16
                )
                Divider().background(Color.primary.opacity(0.06))
            }

            if spo2 > 0 {
                SleepBiometricRow(
                    title: "Blood Oxygen",
                    value: String(format: "%.0f%%", spo2),
                    baseline: spo2 >= 95 ? "Normal" : "Below normal",
                    icon: "drop.fill",
                    trend: "stable",
                    isGood: spo2 >= 95
                )
                Divider().background(Color.primary.opacity(0.06))
            }

            if wristTemp != 0 {
                SleepBiometricRow(
                    title: "Wrist Temperature",
                    value: String(format: "%+.1f\u{00B0}C", wristTemp),
                    baseline: activeSleepData?.wristTemperatureStatus ?? "",
                    icon: "thermometer.medium",
                    trend: wristTemp > 0.5 ? "up" : (wristTemp < -0.5 ? "down" : "stable"),
                    isGood: abs(wristTemp) <= 0.5
                )
            }

            if overnightHRV == 0 && rhr == 0 && respRate == 0 {
                HStack {
                    Spacer()
                    VStack(spacing: 6) {
                        Image(systemName: "applewatch")
                            .font(.system(size: 20))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("Wear Apple Watch to bed for biometric data")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 16)
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    // MARK: - Section 5b: Heart Rate During Sleep

    private var sleepHeartRateSection: some View {
        SleepHeartRateChart(sleepHistory: validSleepHistory)
            .padding(18)
            .background(cardBackground)
    }

    // MARK: - Section 5c: Respiratory Rate During Sleep

    private var sleepRespiratoryRateSection: some View {
        SleepRespiratoryRateChart(sleepHistory: validSleepHistory)
            .padding(18)
            .background(cardBackground)
    }

    // MARK: - Section 5d: Wrist Temperature During Sleep

    private var sleepWristTemperatureSection: some View {
        SleepWristTemperatureChart(sleepHistory: validSleepHistory)
            .padding(18)
            .background(cardBackground)
    }

    // MARK: - Section 6: Trends

    private var trendsSection: some View {
        VStack(spacing: 20) {
            // 7-day trend
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionHeader("7-Day Trend", icon: "chart.bar.xaxis")
                    Spacer()
                    if weeklyAverage > 0 {
                        Text(String(format: "Avg %.1fh", weeklyAverage))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                    }
                }

                if !validSleepHistory.isEmpty {
                    SleepTrendChart(sleepHistory: validSleepHistory)
                        .frame(height: 160)
                } else {
                    emptyState
                }
            }
            .padding(18)
            .background(cardBackground)

            // Sleep debt
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionHeader("Sleep Debt", icon: "exclamationmark.triangle.fill")
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "%.1fh", sleepEngine.sleepDebtTotal))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(sleepDebtColor)
                        Text(sleepDebtStatusLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(sleepDebtColor)
                    }
                }

                SleepDebtChart(history: validSleepHistory, personalizedNeed: sleepEngine.personalizedSleepNeed)

                // Recovery guidance
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Text(sleepDebtGuidance)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .padding(18)
            .background(cardBackground)

            // Consistency
            HStack(spacing: 20) {
                SleepConsistencyRing(score: consistencyScore, size: 80)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Consistency")
                        .font(.system(size: 16, weight: .semibold))
                    Text(consistencyStatusText)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    HStack(spacing: 5) {
                        Image(systemName: consistencyScore >= 70 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text(consistencyScore >= 70 ? "Keep it up!" : "Try a bedtime alarm")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(consistencyScore >= 70 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                }
                Spacer()
            }
            .padding(18)
            .background(cardBackground)
        }
    }

    // MARK: - Section 7: Sleep Coach

    private var sleepCoachSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Sleep Coach", icon: "brain.head.profile")

            // Recommended bedtime + sleep needed tonight
            if !sleepEngine.recommendedBedtimeString.isEmpty {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "8B5CF6").opacity(0.15))
                            .frame(width: 44, height: 44)
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 20))
                            .foregroundColor(Color(hex: "8B5CF6"))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tonight's Bedtime")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(sleepEngine.recommendedBedtimeString)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Sleep Need")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(String(format: "%.1fh", sleepEngine.sleepNeededTonight))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                        if sleepEngine.sleepNeededTonight > sleepEngine.personalizedSleepNeed {
                            Text("+\(formatDuration(sleepEngine.sleepNeededTonight - sleepEngine.personalizedSleepNeed)) recovery")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(Color(hex: "F59E0B"))
                        }
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(hex: "8B5CF6").opacity(0.06))
                )

                Divider().background(Color.primary.opacity(0.06))
            }

            // Insights
            if sleepEngine.currentInsights.isEmpty {
                Text("Analyzing your sleep patterns...")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
            } else {
                ForEach(sleepEngine.currentInsights.prefix(4)) { insight in
                    SleepInsightCard(insight: insight)
                }
            }

            // Pre-sleep checklist
            Divider().background(Color.primary.opacity(0.06))

            VStack(alignment: .leading, spacing: 10) {
                Text("Pre-Sleep Checklist")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)

                checklistItem("Stop caffeine 10h before bed", icon: "cup.and.saucer.fill")
                checklistItem("Finish meals 3h before bed", icon: "fork.knife")
                checklistItem("Turn off screens 1h before bed", icon: "iphone.slash")
                checklistItem("Cool, dark room (65-68\u{00B0}F)", icon: "thermometer.snowflake")
            }
        }
        .padding(18)
        .background(cardBackground)
    }

    // MARK: - Helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(colorScheme == .dark ? Color(hex: "1A1A1E") : .white)
    }

    private func sectionHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(hex: "8B5CF6"))
            Text(title)
                .font(.system(size: 16, weight: .bold))
        }
    }

    private func checklistItem(_ text: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "moon.zzz")
                .font(.system(size: 30, weight: .light))
                .foregroundColor(.secondary.opacity(0.4))
            Text("No data available")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    // MARK: - Sleep Debt Helpers

    private var sleepDebtColor: Color {
        if sleepEngine.sleepDebtTotal < 1.5 { return Color(hex: "10B981") }
        if sleepEngine.sleepDebtTotal < 4 { return Color(hex: "F59E0B") }
        return Color(hex: "EF4444")
    }

    private var sleepDebtStatusLabel: String {
        if sleepEngine.sleepDebtTotal < 1 { return "Well Rested" }
        if sleepEngine.sleepDebtTotal < 2.5 { return "Mild" }
        if sleepEngine.sleepDebtTotal < 5 { return "Moderate" }
        if sleepEngine.sleepDebtTotal < 8 { return "Significant" }
        return "High"
    }

    private var sleepDebtGuidance: String {
        if sleepEngine.sleepDebtTotal < 1 {
            return "Great job! Your sleep debt is minimal."
        } else if sleepEngine.sleepDebtTotal < 3 {
            return "Add 15-30 min of sleep per night to recover."
        } else if sleepEngine.sleepDebtTotal < 6 {
            return "Go to bed 30-45 min earlier this week to reduce debt."
        } else {
            return "Prioritize sleep recovery. Aim for 30-60 min extra per night."
        }
    }

    // MARK: - Formatting Helpers

    private func formatDuration(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }

    private func refreshSleepAnalytics() {
        sleepEngine.refreshAnalytics(with: sortedSleepHistory, todaysMetrics: activeSleepData)
    }

    private var baselineHistory: [HealthMetrics] {
        guard let activeSleepData else { return validSleepHistory }
        return validSleepHistory.filter { !Calendar.current.isDate($0.date, inSameDayAs: activeSleepData.date) }
    }

    private var sleepTimeRange: String {
        guard let data = activeSleepData else { return "" }
        let hasBedtime = data.bedtimeHour > 0 || data.bedtimeMinute > 0
        let hasWakeTime = data.wakeHour > 0 || data.wakeMinute > 0
        if hasBedtime && hasWakeTime {
            return "\(data.bedtimeString) - \(data.wakeTimeString)"
        }
        if hasWakeTime, totalSleep > 0 {
            var wakeComponents = DateComponents()
            wakeComponents.hour = Int(data.wakeHour)
            wakeComponents.minute = Int(data.wakeMinute)
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            let wakeTime = Calendar.current.date(from: wakeComponents) ?? data.date
            let bedTime = Calendar.current.date(byAdding: .minute, value: -Int(totalSleep * 60), to: wakeTime) ?? wakeTime
            return "\(formatter.string(from: bedTime)) - \(formatter.string(from: wakeTime))"
        }
        return ""
    }

    private var weeklyAverage: Double {
        let recent = validSleepHistory.prefix(7)
        guard !recent.isEmpty else { return 0 }
        return recent.map { $0.sleepHours }.reduce(0, +) / Double(recent.count)
    }

    private var consistencyStatusText: String {
        switch consistencyScore {
        case 85...100: return "Very consistent schedule"
        case 70..<85: return "Good consistency, minor variation"
        case 55..<70: return "Some variability in schedule"
        case 40..<55: return "Inconsistent sleep times"
        default: return "Highly variable schedule"
        }
    }

    // Quality metric helpers
    private var latencyValue: String {
        let latency = activeSleepData?.sleepOnsetLatency ?? 0
        return latency > 0 ? "\(Int(latency)) min" : "-"
    }
    private var latencyStatus: String {
        let latency = activeSleepData?.sleepOnsetLatency ?? 0
        if latency == 0 { return "No data" }
        if latency <= 20 { return "On target" }
        return "Delayed"
    }
    private var latencyColor: Color {
        let latency = activeSleepData?.sleepOnsetLatency ?? 0
        return (latency > 0 && latency <= 20) ? Color(hex: "10B981") : Color(hex: "F59E0B")
    }
    private var awakeTimeValue: String {
        let mins = awakeTime * 60
        return mins > 0 ? "\(Int(mins)) min" : "-"
    }

    // Biometric helpers
    private var hrvBaselineText: String {
        let values = baselineHistory.prefix(7).compactMap { $0.overnightHRVAvg > 0 ? $0.overnightHRVAvg : ($0.hrv > 0 ? $0.hrv : nil) }
        guard !values.isEmpty else { return "" }
        let avg = values.reduce(0, +) / Double(values.count)
        return "Baseline: \(Int(avg)) ms"
    }
    private var rhrBaselineText: String {
        let values = baselineHistory.prefix(7).compactMap { $0.restingHeartRate > 0 ? Double($0.restingHeartRate) : nil }
        guard !values.isEmpty else { return "" }
        let avg = values.reduce(0, +) / Double(values.count)
        return "Baseline: \(Int(avg)) bpm"
    }
    private var hrvTrend: String {
        let currentHRV = activeSleepData?.overnightHRVAvg ?? activeSleepData?.hrv ?? 0
        let values = baselineHistory.prefix(7).compactMap { $0.overnightHRVAvg > 0 ? $0.overnightHRVAvg : ($0.hrv > 0 ? $0.hrv : nil) }
        guard !values.isEmpty, currentHRV > 0 else { return "" }
        let avg = values.reduce(0, +) / Double(values.count)
        if currentHRV > avg * 1.05 { return "up" }
        if currentHRV < avg * 0.95 { return "down" }
        return "stable"
    }
    private var isHRVGood: Bool {
        let currentHRV = activeSleepData?.overnightHRVAvg ?? activeSleepData?.hrv ?? 0
        let values = baselineHistory.prefix(7).compactMap { $0.overnightHRVAvg > 0 ? $0.overnightHRVAvg : ($0.hrv > 0 ? $0.hrv : nil) }
        guard !values.isEmpty, currentHRV > 0 else { return true }
        let avg = values.reduce(0, +) / Double(values.count)
        return currentHRV >= avg * 0.9
    }
    private var rhrTrend: String {
        let currentRHR = Double(activeSleepData?.restingHeartRate ?? 0)
        let values = baselineHistory.prefix(7).compactMap { $0.restingHeartRate > 0 ? Double($0.restingHeartRate) : nil }
        guard !values.isEmpty, currentRHR > 0 else { return "" }
        let avg = values.reduce(0, +) / Double(values.count)
        if currentRHR < avg - 2 { return "down" }
        if currentRHR > avg + 2 { return "up" }
        return "stable"
    }
    private var isRHRGood: Bool {
        let currentRHR = Double(activeSleepData?.restingHeartRate ?? 0)
        let values = baselineHistory.prefix(7).compactMap { $0.restingHeartRate > 0 ? Double($0.restingHeartRate) : nil }
        guard !values.isEmpty, currentRHR > 0 else { return true }
        let avg = values.reduce(0, +) / Double(values.count)
        return currentRHR <= avg + 3
    }
}
