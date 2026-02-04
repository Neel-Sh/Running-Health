import SwiftUI
import CoreData

struct SleepDetailView: View {
    let sleepData: HealthMetrics?
    let sleepHistory: [HealthMetrics]

    @StateObject private var sleepEngine = SleepCoachingEngine.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    
    private var totalSleep: Double {
        sleepData?.sleepHours ?? 0
    }
    
    private var remSleep: Double {
        sleepData?.remSleepHours ?? 0
    }
    
    private var deepSleep: Double {
        sleepData?.deepSleepHours ?? 0
    }
    
    private var coreSleep: Double {
        max(0, totalSleep - remSleep - deepSleep)
    }
    
    private var timeInBed: Double {
        sleepData?.timeInBed ?? 0
    }
    
    private var sleepEfficiency: Double {
        let session = timeInBed > 0 ? timeInBed : (sleepData?.sleepSessionDuration ?? 0)
        guard session > 0 else { return 0 }
        return (totalSleep / session) * 100
    }
    
    private var awakeTime: Double {
        max(0, timeInBed - totalSleep)
    }
    
    private var sleepQuality: Int {
        Int(sleepData?.sleepQuality ?? 0)
    }

    private var sleepEfficiencyScore: Int {
        sleepEngine.calculateSleepEfficiencyScore(today: sleepData, history: sleepHistory)
    }
    
    private var sleepQualityText: String {
        switch sleepQuality {
        case 8...10: return "Excellent"
        case 6...7: return "Good"
        case 4...5: return "Fair"
        case 2...3: return "Poor"
        default: return "No data"
        }
    }
    
    private var weeklyAverage: Double {
        guard !sleepHistory.isEmpty else { return 0 }
        return sleepHistory.map { $0.sleepHours }.reduce(0, +) / Double(sleepHistory.count)
    }
    
    // MARK: - Sleep Performance Score (Whoop-style)
    private var performanceScore: Int {
        sleepEngine.sleepPerformanceScore
    }
    
    private var performanceLabel: String {
        switch performanceScore {
        case 85...100: return "Exceptional"
        case 70..<85: return "Great"
        case 55..<70: return "Good"
        case 40..<55: return "Fair"
        default: return "Needs Improvement"
        }
    }
    
    private var performanceColor: Color {
        switch performanceScore {
        case 85...100: return .green
        case 70..<85: return .teal
        case 55..<70: return .blue
        case 40..<55: return .orange
        default: return .red
        }
    }

    private var estimatedSleepCycles: Int {
        if let cycles = sleepData?.sleepCycles, cycles > 0 {
            return Int(cycles)
        }
        guard totalSleep > 0 else { return 0 }
        return max(1, Int((totalSleep / 1.5).rounded()))
    }
    
    private struct PerformanceComponent: Identifiable {
        let id = UUID()
        let title: String
        let icon: String
        let points: Int
        let maxPoints: Int
        let detail: String
        let isOptimal: Bool
        let color: Color
    }
    
    private var performanceBreakdown: [PerformanceComponent] {
        guard totalSleep > 0 else { return [] }
        
        // Duration (40)
        let durationRatio = sleepEngine.personalizedSleepNeed > 0 ? totalSleep / sleepEngine.personalizedSleepNeed : 0
        let durationPoints: Int
        let durationOptimal = durationRatio >= 0.9
        if durationRatio >= 1.0 {
            durationPoints = 40
        } else if durationRatio >= 0.9 {
            durationPoints = 35
        } else if durationRatio >= 0.8 {
            durationPoints = 28
        } else if durationRatio >= 0.7 {
            durationPoints = 20
        } else {
            durationPoints = max(0, Int(durationRatio * 30))
        }
        
        let durationDetail = durationRatio >= 1.0
            ? "Met your sleep need"
            : "\(String(format: "%.1f", max(0, sleepEngine.personalizedSleepNeed - totalSleep)))h short"
        
        // Deep sleep (20)
        let deepPercent = totalSleep > 0 ? (deepSleep / totalSleep) * 100 : 0
        let deepPoints: Int
        let deepOptimal = deepPercent >= 15 && deepPercent <= 25
        if deepPercent >= 15 && deepPercent <= 25 {
            deepPoints = 20
        } else if deepPercent >= 13 || deepPercent <= 28 {
            deepPoints = 15
        } else {
            deepPoints = max(0, Int(10 - abs(17.5 - deepPercent)))
        }
        
        // REM sleep (20)
        let remPercent = totalSleep > 0 ? (remSleep / totalSleep) * 100 : 0
        let remPoints: Int
        let remOptimal = remPercent >= 20 && remPercent <= 25
        if remPercent >= 20 && remPercent <= 25 {
            remPoints = 20
        } else if remPercent >= 18 || remPercent <= 28 {
            remPoints = 15
        } else {
            remPoints = max(0, Int(10 - abs(22.5 - remPercent)))
        }
        
        // Efficiency (10) - time asleep vs session duration
        let efficiencyPoints: Int
        let efficiencyOptimal = sleepEfficiency >= 85
        if sleepEfficiency >= 90 {
            efficiencyPoints = 10
        } else if sleepEfficiency >= 85 {
            efficiencyPoints = 8
        } else if sleepEfficiency >= 80 {
            efficiencyPoints = 6
        } else {
            efficiencyPoints = max(0, Int(sleepEfficiency / 15))
        }
        
        // Consistency (10)
        let consistencyScore = sleepEngine.sleepConsistencyScore
        let consistencyPoints = Int(consistencyScore / 10)
        let consistencyOptimal = consistencyScore >= 70
        
        return [
            PerformanceComponent(
                title: "Duration",
                icon: "moon.zzz.fill",
                points: durationPoints,
                maxPoints: 40,
                detail: durationDetail,
                isOptimal: durationOptimal,
                color: .indigo
            ),
            PerformanceComponent(
                title: "Deep Sleep",
                icon: "bed.double.fill",
                points: deepPoints,
                maxPoints: 20,
                detail: String(format: "%.0f%% of sleep", deepPercent),
                isOptimal: deepOptimal,
                color: .blue
            ),
            PerformanceComponent(
                title: "REM Sleep",
                icon: "brain.head.profile",
                points: remPoints,
                maxPoints: 20,
                detail: String(format: "%.0f%% of sleep", remPercent),
                isOptimal: remOptimal,
                color: .purple
            ),
            PerformanceComponent(
                title: "Efficiency",
                icon: "bolt.circle.fill",
                points: efficiencyPoints,
                maxPoints: 10,
                detail: "\(Int(sleepEfficiency))% efficient",
                isOptimal: efficiencyOptimal,
                color: .green
            ),
            PerformanceComponent(
                title: "Consistency",
                icon: "clock.arrow.circlepath",
                points: consistencyPoints,
                maxPoints: 10,
                detail: "\(Int(consistencyScore)) consistency",
                isOptimal: consistencyOptimal,
                color: .orange
            )
        ]
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                BackgroundGradient()
                    .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        headerCard
                        sleepPerformanceCard
                        sleepPerformanceBreakdownCard
                        sleepQualityDriversCard
                        sleepDebtCard
                        sleepConsistencyCard
                        weeklyTrendCard
                        hypnogramCard
                        sleepStagesCard
                        weeklyHeatmapCard
                        coachingInsightsCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                }
                .onAppear {
                    sleepEngine.refreshAnalytics(with: sleepHistory, todaysMetrics: sleepData)
                }
            }
            .navigationTitle("Sleep Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(.accentColor)
                }
            }
        }
    }
    
    // MARK: - Header Card
    private var headerCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 24)
            
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.indigo.opacity(0.18))
                        .overlay(
                            Image(systemName: "moon.zzz.fill")
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundColor(.indigo)
                        )
                        .frame(width: 56, height: 56)
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(sleepQualityText)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        qualityStars
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Total Sleep")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(String(format: "%.1f", totalSleep))
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                        Text("hours")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                    
                    if totalSleep > 0 {
                        HStack(spacing: 8) {
                            Image(systemName: "clock.fill")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(sleepTimeRange)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .padding(24)
        }
    }
    
    private var qualityStars: some View {
        HStack(spacing: 3) {
            ForEach(0..<5) { index in
                Image(systemName: index < (sleepQuality / 2) ? "star.fill" : "star")
                    .font(.system(size: 12))
                    .foregroundColor(.yellow)
            }
        }
    }
    
    private var sleepTimeRange: String {
        guard let data = sleepData else { return "" }
        let hasBedtime = data.bedtimeHour > 0 || data.bedtimeMinute > 0
        let hasWakeTime = data.wakeHour > 0 || data.wakeMinute > 0
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"

        if hasBedtime && hasWakeTime {
            return "\(data.bedtimeString) - \(data.wakeTimeString)"
        }

        // Use available timing plus duration
        if hasWakeTime, totalSleep > 0 {
            var wakeComponents = DateComponents()
            wakeComponents.hour = Int(data.wakeHour)
            wakeComponents.minute = Int(data.wakeMinute)
            let wakeTime = Calendar.current.date(from: wakeComponents) ?? data.date
            let bedTime = Calendar.current.date(byAdding: .minute, value: -Int(totalSleep * 60), to: wakeTime) ?? wakeTime
            return "\(formatter.string(from: bedTime)) - \(formatter.string(from: wakeTime))"
        }
        if hasBedtime, totalSleep > 0 {
            var bedComponents = DateComponents()
            bedComponents.hour = Int(data.bedtimeHour)
            bedComponents.minute = Int(data.bedtimeMinute)
            let bedTime = Calendar.current.date(from: bedComponents) ?? data.date
            let wakeTime = Calendar.current.date(byAdding: .minute, value: Int(totalSleep * 60), to: bedTime) ?? bedTime
            return "\(formatter.string(from: bedTime)) - \(formatter.string(from: wakeTime))"
        }

        // Fallback: approximate if no recorded bed/wake times
        let calendar = Calendar.current
        let wakeTime = calendar.date(byAdding: .hour, value: 8, to: data.date) ?? data.date
        let bedTime = calendar.date(byAdding: .hour, value: -Int(totalSleep), to: wakeTime) ?? data.date
        return "\(formatter.string(from: bedTime)) - \(formatter.string(from: wakeTime))"
    }
    
    // MARK: - Sleep Score Card
    private var sleepScoreCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sleep Score")
                            .font(.headline)
                            .fontWeight(.semibold)
                        Text("Based on duration and sleep stages")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                
                HStack(spacing: 24) {
                    // Score Circle
                    ZStack {
                        Circle()
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 12)
                            .frame(width: 120, height: 120)
                        
                        Circle()
                            .trim(from: 0, to: CGFloat(performanceScore) / 100)
                            .stroke(performanceColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .frame(width: 120, height: 120)
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 1.0), value: performanceScore)
                        
                        VStack(spacing: 4) {
                            Text("\(performanceScore)")
                                .font(.system(size: 42, weight: .bold, design: .rounded))
                                .foregroundColor(performanceColor)
                            Text(performanceLabel)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    // Score Breakdown
                    VStack(alignment: .leading, spacing: 12) {
                        scoreBreakdownRow(
                            title: "Duration",
                            icon: "clock.fill",
                            color: .blue,
                            isOptimal: totalSleep >= 7 && totalSleep <= 9
                        )
                        
                        scoreBreakdownRow(
                            title: "REM Sleep",
                            icon: "brain.head.profile",
                            color: .purple,
                            isOptimal: (remSleep / max(totalSleep, 0.01)) >= 0.20 && (remSleep / max(totalSleep, 0.01)) <= 0.25
                        )
                        
                        scoreBreakdownRow(
                            title: "Deep Sleep",
                            icon: "bed.double.fill",
                            color: .indigo,
                            isOptimal: (deepSleep / max(totalSleep, 0.01)) >= 0.15 && (deepSleep / max(totalSleep, 0.01)) <= 0.20
                        )
                        
                        scoreBreakdownRow(
                            title: "Core Sleep",
                            icon: "moon.fill",
                            color: .cyan,
                            isOptimal: (coreSleep / max(totalSleep, 0.01)) >= 0.45 && (coreSleep / max(totalSleep, 0.01)) <= 0.55
                        )
                    }
                }
            }
            .padding(20)
        }
    }
    
    private func scoreBreakdownRow(title: String, icon: String, color: Color, isOptimal: Bool) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.opacity(0.15))
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(color)
                )
                .frame(width: 28, height: 28)
            
            Text(title)
                .font(.subheadline)
                .foregroundColor(.primary)
            
            Spacer()
            
            if isOptimal {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.green)
            } else {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.orange)
            }
        }
    }

    // MARK: - Sleep Performance Card (Whoop-style)
    private var sleepPerformanceCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            HStack(spacing: 24) {
                SleepPerformanceRing(
                    sleepHours: totalSleep,
                    sleepNeed: sleepEngine.personalizedSleepNeed,
                    score: sleepEngine.sleepPerformanceScore,
                    size: 130
                )

                VStack(alignment: .leading, spacing: 12) {
                    Text("Sleep Performance")
                        .font(.headline)
                        .fontWeight(.semibold)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Actual")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(String(format: "%.1fh", totalSleep))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }
                        HStack {
                            Text("Need")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(String(format: "%.1fh", sleepEngine.personalizedSleepNeed))
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }
                    }

                    if totalSleep < sleepEngine.personalizedSleepNeed {
                        Text("You're \(String(format: "%.1f", sleepEngine.personalizedSleepNeed - totalSleep))h short")
                            .font(.caption)
                            .foregroundColor(.orange)
                    } else {
                        Text("Target met!")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                    
                    Text(performanceLabel)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(performanceColor)
                }
            }
            .padding(20)
        }
    }

    // MARK: - Sleep Performance Breakdown Card
    private var sleepPerformanceBreakdownCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Performance Breakdown")
                            .font(.headline)
                            .fontWeight(.semibold)
                        Text("How your sleep score is calculated")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(performanceScore)")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundColor(performanceColor)
                        Text(performanceLabel)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                if performanceBreakdown.isEmpty {
                    emptyStateView
                } else {
                    VStack(spacing: 12) {
                        ForEach(performanceBreakdown) { component in
                            performanceRow(component)
                            if component.id != performanceBreakdown.last?.id {
                                Divider().background(Color.primary.opacity(0.08))
                            }
                        }
                    }
                }
                
                Text("Performance combines sleep duration, stages, efficiency, and consistency. Improving one factor can lift your overall score.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(20)
        }
    }
    
    private func performanceRow(_ component: PerformanceComponent) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(component.color.opacity(0.15))
                .overlay(
                    Image(systemName: component.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(component.color)
                )
                .frame(width: 36, height: 36)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(component.title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text(component.detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(component.points)/\(component.maxPoints)")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Image(systemName: component.isOptimal ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundColor(component.isOptimal ? .green : .orange)
            }
        }
    }

    // MARK: - Sleep Quality Drivers Card
    private var sleepQualityDriversCard: some View {
        let latency = sleepData?.sleepOnsetLatency ?? 0
        let awakeMinutes = awakeTime * 60
        let efficiencyStatus = sleepEfficiencyScore >= 7 ? "Strong" : (sleepEfficiencyScore >= 5 ? "Fair" : "Needs work")
        let latencyStatus = latency == 0 ? "No data" : (latency <= 20 ? "On target" : "Delayed")
        let awakeStatus = awakeMinutes <= 30 ? "Minimal" : "Fragmented"
        let cyclesStatus = estimatedSleepCycles >= 4 ? "Healthy" : "Short"
        
        return ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Sleep Quality Drivers")
                        .font(.headline)
                        .fontWeight(.semibold)
                    Spacer()
                }
                
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    driverMetric(
                        title: "Efficiency",
                        value: "\(sleepEfficiencyScore)/10",
                        status: "\(Int(sleepEfficiency))% efficient",
                        icon: "bolt.circle.fill",
                        color: sleepEfficiencyScore >= 7 ? .green : .orange
                    )
                    
                    driverMetric(
                        title: "Sleep Latency",
                        value: latency > 0 ? "\(Int(latency)) min" : "-",
                        status: latencyStatus,
                        icon: "hourglass",
                        color: latency <= 20 && latency > 0 ? .green : .orange
                    )
                    
                    driverMetric(
                        title: "Awake Time",
                        value: awakeMinutes > 0 ? "\(Int(awakeMinutes)) min" : "-",
                        status: awakeStatus,
                        icon: "eye.fill",
                        color: awakeMinutes <= 30 && awakeMinutes > 0 ? .green : .orange
                    )
                    
                    driverMetric(
                        title: "Sleep Cycles",
                        value: estimatedSleepCycles > 0 ? "\(estimatedSleepCycles)" : "-",
                        status: cyclesStatus,
                        icon: "arrow.triangle.2.circlepath",
                        color: estimatedSleepCycles >= 4 ? .green : .orange
                    )
                }
                
                Text("These drivers influence recovery quality. Aim for <=20 min latency, >=85% efficiency, and 4-6 sleep cycles.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(20)
        }
    }
    
    private func driverMetric(title: String, value: String, status: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
            Text(status)
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.12))
        )
    }

    // MARK: - Sleep Debt Card
    private var sleepDebtCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sleep Debt")
                            .font(.headline)
                            .fontWeight(.semibold)
                        Text("30-day cumulative deficit")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(String(format: "%.1fh", sleepEngine.sleepDebtTotal))
                        .font(.title2)
                        .fontWeight(.bold)
                        .foregroundColor(sleepEngine.sleepDebtTotal > 5 ? .orange : .green)
                }

                SleepDebtChart(history: sleepHistory, personalizedNeed: sleepEngine.personalizedSleepNeed)

                if sleepEngine.sleepDebtTotal > 5 {
                    Text("💡 Tip: Add 30 min of sleep per night to recover")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.top, 4)
                }
            }
            .padding(20)
        }
    }

    // MARK: - Sleep Consistency Card
    private var sleepConsistencyCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            HStack(spacing: 24) {
                SleepConsistencyRing(score: sleepEngine.sleepConsistencyScore, size: 100)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Sleep Consistency")
                        .font(.headline)
                        .fontWeight(.semibold)

                    Text(consistencyStatusText)
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    HStack(spacing: 4) {
                        Image(systemName: consistencyIcon)
                            .font(.caption)
                            .foregroundColor(consistencyColor)
                        Text(consistencyAdvice)
                            .font(.caption)
                            .foregroundColor(consistencyColor)
                    }
                }
                Spacer()
            }
            .padding(20)
        }
    }

    private var consistencyStatusText: String {
        switch sleepEngine.sleepConsistencyScore {
        case 85...100: return "Your sleep schedule is very consistent"
        case 70..<85: return "Good consistency, minor variations"
        case 55..<70: return "Some variability in your schedule"
        case 40..<55: return "Inconsistent sleep times"
        default: return "Highly variable sleep schedule"
        }
    }

    private var consistencyIcon: String {
        sleepEngine.sleepConsistencyScore >= 70 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
    }

    private var consistencyColor: Color {
        sleepEngine.sleepConsistencyScore >= 70 ? .green : .orange
    }

    private var consistencyAdvice: String {
        sleepEngine.sleepConsistencyScore >= 70 ? "Keep it up!" : "Try a bedtime alarm"
    }

    // MARK: - Hypnogram Card
    private var hypnogramCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                Text("Sleep Stages Timeline")
                    .font(.headline)
                    .fontWeight(.semibold)

                if totalSleep > 0 {
                    HypnogramView(
                        deepSleepHours: deepSleep,
                        remSleepHours: remSleep,
                        lightSleepHours: coreSleep,
                        awakeTime: sleepData?.awakeTime ?? 0,
                        bedtimeHour: Int(sleepData?.bedtimeHour ?? 22),
                        wakeHour: Int(sleepData?.wakeHour ?? 7)
                    )
                } else {
                    emptyStateView
                }
            }
            .padding(20)
        }
    }

    // MARK: - Weekly Heatmap Card
    private var weeklyHeatmapCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                Text("Weekly Sleep Quality")
                    .font(.headline)
                    .fontWeight(.semibold)

                if !sleepHistory.isEmpty {
                    WeeklyHeatmapView(history: sleepHistory)
                } else {
                    emptyStateView
                }

                HStack {
                    Text("Weekly avg: \(String(format: "%.1f", weeklyAverage))h")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    HStack(spacing: 4) {
                        Circle().fill(.red).frame(width: 6, height: 6)
                        Text("Poor")
                        Circle().fill(.yellow).frame(width: 6, height: 6)
                        Text("Fair")
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text("Good")
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)
                }
            }
            .padding(20)
        }
    }

    // MARK: - Coaching Insights Card
    private var coachingInsightsCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "brain.head.profile")
                        .font(.title3)
                        .foregroundColor(.purple)
                    Text("Sleep Coach")
                        .font(.headline)
                        .fontWeight(.semibold)
                }

                if sleepEngine.currentInsights.isEmpty {
                    Text("Analyzing your sleep patterns...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(sleepEngine.currentInsights.prefix(4)) { insight in
                        SleepInsightCard(insight: insight)
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: - Sleep Stages Card
    private var sleepStagesCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 18) {
                Text("Sleep Stages Breakdown")
                    .font(.headline)
                    .fontWeight(.semibold)

                // Sleep stages visualization
                if totalSleep > 0 {
                    VStack(spacing: 16) {
                        sleepStageBar
                        
                        VStack(spacing: 10) {
                            sleepStageRow(
                                title: "REM",
                                duration: remSleep,
                                percentage: (remSleep / totalSleep) * 100,
                                color: .purple,
                                icon: "brain.head.profile",
                                isOptimal: (remSleep / totalSleep) >= 0.20 && (remSleep / totalSleep) <= 0.25
                            )
                            
                            Divider()
                                .padding(.horizontal, -4)
                            
                            sleepStageRow(
                                title: "Deep",
                                duration: deepSleep,
                                percentage: (deepSleep / totalSleep) * 100,
                                color: .blue,
                                icon: "bed.double.fill",
                                isOptimal: (deepSleep / totalSleep) >= 0.15 && (deepSleep / totalSleep) <= 0.20
                            )
                            
                            Divider()
                                .padding(.horizontal, -4)
                            
                            sleepStageRow(
                                title: "Core",
                                duration: coreSleep,
                                percentage: (coreSleep / totalSleep) * 100,
                                color: .cyan,
                                icon: "moon.fill",
                                isOptimal: (coreSleep / totalSleep) >= 0.45 && (coreSleep / totalSleep) <= 0.55
                            )
                        }
                    }
                } else {
                    emptyStateView
                }
            }
            .padding(20)
        }
    }
    
    private var sleepStageBar: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                if totalSleep > 0 {
                    Rectangle()
                        .fill(Color.purple.opacity(0.8))
                        .frame(width: geometry.size.width * CGFloat(remSleep / totalSleep))
                    
                    Rectangle()
                        .fill(Color.blue.opacity(0.8))
                        .frame(width: geometry.size.width * CGFloat(deepSleep / totalSleep))
                    
                    Rectangle()
                        .fill(Color.cyan.opacity(0.8))
                        .frame(width: geometry.size.width * CGFloat(coreSleep / totalSleep))
                }
            }
            .frame(height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(height: 40)
    }
    
    private func sleepStageRow(title: String, duration: Double, percentage: Double, color: Color, icon: String, isOptimal: Bool) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.15))
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(color)
                )
                .frame(width: 40, height: 40)
            
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    if isOptimal {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.green)
                    }
                }
                Text(String(format: "%.1f hours • %.0f%%", duration, percentage))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                Text("Optimal")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(optimalPercentageText(for: title))
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
    
    private func optimalPercentageText(for stage: String) -> String {
        switch stage {
        case "REM": return "20-25%"
        case "Deep": return "15-20%"
        case "Core": return "45-55%"
        default: return ""
        }
    }
    
    
    // MARK: - Weekly Trend Card
    private var weeklyTrendCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("7-Day Trend")
                        .font(.headline)
                        .fontWeight(.semibold)
                    Spacer()
                    if weeklyAverage > 0 {
                        Text(String(format: "Avg • %.1f h", weeklyAverage))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                if !sleepHistory.isEmpty {
                    SleepTrendChart(sleepHistory: sleepHistory)
                        .frame(height: 180)
                } else {
                    emptyStateView
                }
            }
            .padding(20)
        }
    }
    
    // MARK: - Insights Card
    private var insightsCard: some View {
        ZStack {
            GlassCardBackground(cornerRadius: 20)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "lightbulb.fill")
                        .font(.title3)
                        .foregroundColor(.yellow)
                    Text("Sleep Insights")
                        .font(.headline)
                        .fontWeight(.semibold)
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(sleepInsights, id: \.self) { insight in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundColor(.green)
                            Text(insight)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .padding(20)
        }
    }
    
    private var sleepInsights: [String] {
        var insights: [String] = []
        
        if totalSleep >= 7 && totalSleep <= 9 {
            insights.append("You're getting the recommended 7-9 hours of sleep.")
        } else if totalSleep < 7 {
            insights.append("Try to increase your sleep duration to 7-9 hours for optimal recovery.")
        } else {
            insights.append("Consider if you might be over-sleeping. 7-9 hours is optimal for most adults.")
        }
        
        let remPercentage = totalSleep > 0 ? (remSleep / totalSleep) : 0
        if remPercentage >= 0.20 && remPercentage <= 0.25 {
            insights.append("Your REM sleep is in the optimal range for memory consolidation and learning.")
        } else if remPercentage < 0.20 {
            insights.append("Try to increase REM sleep by maintaining a consistent sleep schedule.")
        }
        
        let deepPercentage = totalSleep > 0 ? (deepSleep / totalSleep) : 0
        if deepPercentage >= 0.15 && deepPercentage <= 0.20 {
            insights.append("Your deep sleep is optimal for physical recovery and immune function.")
        } else if deepPercentage < 0.15 {
            insights.append("Avoid caffeine 6 hours before bed to improve deep sleep quality.")
        }
        
        if sleepEfficiency >= 85 {
            insights.append("Excellent sleep efficiency! You're making good use of your time in bed.")
        } else {
            insights.append("Try going to bed only when sleepy to improve sleep efficiency.")
        }
        
        return insights
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "moon.zzz")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.secondary.opacity(0.5))
            Text("No sleep data available")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}

// MARK: - Sleep Trend Chart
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
        VStack(spacing: 12) {
            // Chart
            GeometryReader { geometry in
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(chartData.enumerated()), id: \.offset) { index, data in
                        VStack(spacing: 6) {
                            ZStack(alignment: .bottom) {
                                // Background bar
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.secondary.opacity(0.1))
                                    .frame(width: barWidth(for: geometry.size.width), height: geometry.size.height * 0.8)
                                
                                // Stacked sleep stages
                                VStack(spacing: 0) {
                                    Spacer()
                                    if data.rem > 0 {
                                        Rectangle()
                                            .fill(Color.purple.opacity(0.8))
                                            .frame(height: barHeight(data.rem, maxHeight: geometry.size.height * 0.8))
                                    }
                                    if data.deep > 0 {
                                        Rectangle()
                                            .fill(Color.blue.opacity(0.8))
                                            .frame(height: barHeight(data.deep, maxHeight: geometry.size.height * 0.8))
                                    }
                                    if data.core > 0 {
                                        Rectangle()
                                            .fill(Color.cyan.opacity(0.8))
                                            .frame(height: barHeight(data.core, maxHeight: geometry.size.height * 0.8))
                                    }
                                }
                                .frame(width: barWidth(for: geometry.size.width))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            
                            Text(dayLabel(for: data.date))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            
            // Legend
            HStack(spacing: 16) {
                legendItem(color: .purple, label: "REM")
                legendItem(color: .blue, label: "Deep")
                legendItem(color: .cyan, label: "Core")
            }
            .font(.caption)
        }
    }
    
    private func barWidth(for totalWidth: CGFloat) -> CGFloat {
        let spacing: CGFloat = 8 * CGFloat(chartData.count - 1)
        return (totalWidth - spacing) / CGFloat(max(chartData.count, 1))
    }
    
    private func barHeight(_ hours: Double, maxHeight: CGFloat) -> CGFloat {
        let maxSleep = 10.0 // Maximum expected sleep hours
        return maxHeight * CGFloat(hours / maxSleep)
    }
    
    private func dayLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "E"
        return formatter.string(from: date)
    }
    
    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Background Gradient
private struct BackgroundGradient: View {
    @Environment(\.colorScheme) private var colorScheme
    
    var body: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.black, Color(white: 0.12)]
                : [Color(white: 0.97), Color(white: 0.92)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
