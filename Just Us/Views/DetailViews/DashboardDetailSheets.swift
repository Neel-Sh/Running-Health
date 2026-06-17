//
//  DashboardDetailSheets.swift
//  HealthAI
//
//  Extracted from SmartDashboardView for better compilation performance
//  and to reduce Thread 1 crashes from massive single-file compilation.
//

import SwiftUI
import CoreData

// MARK: - Dashboard Customization Sheet
struct DashboardCustomizationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    @Binding var showActivityCard: Bool
    @Binding var showSleepCard: Bool
    @Binding var showHeartCard: Bool
    @Binding var showVitalsCard: Bool
    @Binding var showWeeklyCard: Bool
    var showBodyCompositionCard: Binding<Bool>? = nil
    var showPartnerCard: Binding<Bool>? = nil
    var isPaired: Bool = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                List {
                    if isPaired, let partnerBinding = showPartnerCard {
                        Section("Partner") {
                            toggleRow("Partner Sync", icon: "person.2.fill", color: Color(hex: "EC4899"), isOn: partnerBinding)
                        }
                    }
                    
                    Section("Health Cards") {
                        toggleRow("Activity", icon: "figure.walk", color: Color(hex: "FF6B6B"), isOn: $showActivityCard)
                        toggleRow("Sleep", icon: "moon.fill", color: Color(hex: "8B5CF6"), isOn: $showSleepCard)
                        toggleRow("Heart", icon: "heart.fill", color: Color(hex: "EF4444"), isOn: $showHeartCard)
                        toggleRow("Vitals", icon: "lungs.fill", color: Color(hex: "3B82F6"), isOn: $showVitalsCard)
                        if let bodyBinding = showBodyCompositionCard {
                            toggleRow("Body Composition", icon: "figure.arms.open", color: Color(hex: "F97316"), isOn: bodyBinding)
                        }
                        toggleRow("Weekly Overview", icon: "chart.bar.fill", color: Color(hex: "E07A5F"), isOn: $showWeeklyCard)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Customize Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(Color(hex: "10B981"))
                }
            }
        }
    }
    
    private func toggleRow(_ title: String, icon: String, color: Color, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
                    .frame(width: 32, height: 32)
                    .background(color.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                
                Text(title)
                    .font(.system(size: 16, weight: .medium))
            }
        }
        .tint(Color(hex: "10B981"))
    }
}

// MARK: - Partner Health Detail Sheet (Comprehensive)
struct PartnerHealthDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var healthService: CoupleHealthKitService
    @EnvironmentObject var fitnessService: FitnessCoupleService
    @AppStorage("userName") private var userName = ""

    @State private var isLoading = false
    @State private var selectedTab = 0

    private var partnerName: String {
        fitnessService.partnerUsername.isEmpty ? "Partner" : fitnessService.partnerUsername
    }

    private var myDisplayName: String {
        userName.isEmpty ? "You" : userName
    }

    // Cache health data to avoid repeated computed property access
    private var myHealth: HealthScore {
        healthService.myHealth
    }

    private var partnerHealth: HealthScore {
        healthService.partnerHealth
    }

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        // Header
                        partnerHeader

                        // Health Score Hero with sub-scores
                        healthScoreHero

                        // Tab selector for categories
                        categoryTabs

                        // Content based on selected tab
                        switch selectedTab {
                        case 0: activitySection
                        case 1: energyAndStressSection
                        case 2: enhancedSleepSection
                        case 3: vitalsSection
                        default: activitySection
                        }

                        // Live Activity (always shown if active)
                        if fitnessService.partnerFitnessData.isRunning {
                            partnerLiveActivity
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Partner Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(Color(hex: "EC4899"))
                }
            }
            .refreshable {
                isLoading = true
                await healthService.syncAllHealthData()
                isLoading = false
            }
        }
    }

    // MARK: - Partner Header
    private var partnerHeader: some View {
        HStack(spacing: 16) {
            // Overlapping avatars
            HStack(spacing: -14) {
                Circle()
                    .fill(Color.userColor.opacity(0.2))
                    .frame(width: 52, height: 52)
                    .overlay(
                        Text(String(myDisplayName.prefix(1)).uppercased())
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.userColor)
                    )
                    .overlay(
                        Circle()
                            .stroke(colorScheme == .dark ? Color(hex: "0A0A0B") : Color.white, lineWidth: 3)
                    )
                    .zIndex(1)

                Circle()
                    .fill(Color.partnerColor.opacity(0.2))
                    .frame(width: 52, height: 52)
                    .overlay(
                        Text(String(partnerName.prefix(1)).uppercased())
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.partnerColor)
                    )
                    .overlay(
                        Circle()
                            .stroke(colorScheme == .dark ? Color(hex: "0A0A0B") : Color.white, lineWidth: 3)
                    )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("You & \(partnerName)")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(hex: "10B981"))
                        .frame(width: 6, height: 6)
                    Text("Live Sync")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: "10B981"))

                    if let lastSync = healthService.lastSyncTime {
                        Text("• \(lastSync, style: .relative)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer()

            // Sync indicator
            if isLoading {
                ProgressView()
                    .scaleEffect(0.8)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    // MARK: - Health Score Hero
    private var healthScoreHero: some View {
        // Cache all scores upfront to avoid repeated computed property access
        let my = myHealth
        let partner = partnerHealth
        let myScore = my.overallHealthScore
        let partnerScore = partner.overallHealthScore
        let syncScore = max(0, 100 - abs(myScore - partnerScore))

        // Cache sub-scores
        let myActivityScore = my.activityScore
        let mySleepScore = my.sleepScore
        let myVitalsScore = my.vitalsScore
        let partnerActivityScore = partner.activityScore
        let partnerSleepScore = partner.sleepScore
        let partnerVitalsScore = partner.vitalsScore

        return VStack(spacing: 16) {
            // Main scores row
            HStack(spacing: 0) {
                // Your score
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .stroke(Color.userColor.opacity(0.15), lineWidth: 8)
                            .frame(width: 80, height: 80)
                        Circle()
                            .trim(from: 0, to: CGFloat(myScore) / 100)
                            .stroke(Color.userColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .frame(width: 80, height: 80)
                            .rotationEffect(.degrees(-90))
                        Text("\(myScore)")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(.userColor)
                    }
                    Text("You")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)

                // Sync in center
                VStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 20))
                        .foregroundColor(Color(hex: "EC4899"))
                    Text("\(syncScore)%")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color(hex: "EC4899"))
                    Text("sync")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(width: 60)

                // Partner score
                VStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .stroke(Color.partnerColor.opacity(0.15), lineWidth: 8)
                            .frame(width: 80, height: 80)
                        Circle()
                            .trim(from: 0, to: CGFloat(partnerScore) / 100)
                            .stroke(Color.partnerColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .frame(width: 80, height: 80)
                            .rotationEffect(.degrees(-90))
                        Text("\(partnerScore)")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(.partnerColor)
                    }
                    Text(partnerName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }

            // Sub-scores breakdown (using cached values)
            HStack(spacing: 8) {
                subScoreChip(
                    icon: "figure.run",
                    label: "Activity",
                    myScore: myActivityScore,
                    partnerScore: partnerActivityScore,
                    color: Color(hex: "FF6B6B")
                )
                subScoreChip(
                    icon: "moon.fill",
                    label: "Sleep",
                    myScore: mySleepScore,
                    partnerScore: partnerSleepScore,
                    color: Color(hex: "8B5CF6")
                )
                subScoreChip(
                    icon: "heart.fill",
                    label: "Vitals",
                    myScore: myVitalsScore,
                    partnerScore: partnerVitalsScore,
                    color: Color(hex: "EF4444")
                )
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    private func subScoreChip(icon: String, label: String, myScore: Int, partnerScore: Int, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)

            HStack(spacing: 4) {
                Text("\(myScore)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.userColor)
                Text("/")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Text("\(partnerScore)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.partnerColor)
            }

            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }

    // MARK: - Category Tabs
    private var categoryTabs: some View {
        HStack(spacing: 6) {
            tabButton(index: 0, icon: "figure.run", label: "Activity")
            tabButton(index: 1, icon: "bolt.fill", label: "Energy")
            tabButton(index: 2, icon: "moon.fill", label: "Sleep")
            tabButton(index: 3, icon: "heart.fill", label: "Vitals")
        }
    }

    private func tabButton(index: Int, icon: String, label: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedTab = index
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundColor(selectedTab == index ? .white : .secondary)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selectedTab == index ? Color(hex: "EC4899") : (colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.03)))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Activity Section
    private var activitySection: some View {
        VStack(spacing: 16) {
            // Main metrics card
            VStack(spacing: 16) {
                sectionHeader(title: "Today's Activity", icon: "figure.run", color: Color(hex: "FF6B6B"))

                // Main activity metrics grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    metricComparisonCard(
                        icon: "figure.walk",
                        label: "Steps",
                        yourValue: formatNumber(myHealth.steps),
                        partnerValue: formatNumber(partnerHealth.steps),
                        yourWinning: myHealth.steps >= partnerHealth.steps,
                        color: Color(hex: "3B82F6")
                    )

                    metricComparisonCard(
                        icon: "flame.fill",
                        label: "Active Calories",
                        yourValue: "\(Int(myHealth.activeCalories))",
                        partnerValue: "\(Int(partnerHealth.activeCalories))",
                        yourWinning: myHealth.activeCalories >= partnerHealth.activeCalories,
                        color: Color(hex: "FF6B6B")
                    )

                    metricComparisonCard(
                        icon: "map.fill",
                        label: "Distance",
                        yourValue: String(format: "%.1f km", myHealth.totalDistance),
                        partnerValue: String(format: "%.1f km", partnerHealth.totalDistance),
                        yourWinning: myHealth.totalDistance >= partnerHealth.totalDistance,
                        color: Color(hex: "10B981")
                    )

                    metricComparisonCard(
                        icon: "timer",
                        label: "Exercise",
                        yourValue: "\(myHealth.exerciseMinutes) min",
                        partnerValue: "\(partnerHealth.exerciseMinutes) min",
                        yourWinning: myHealth.exerciseMinutes >= partnerHealth.exerciseMinutes,
                        color: Color(hex: "F59E0B")
                    )
                }
                
                // Activity tip
                activityTipView
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
            
            // Challenge suggestion card
            activityChallengeCard
        }
    }
    
    private var activityTipView: some View {
        let (tip, icon) = activityTipContent()
        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(Color(hex: "EC4899"))
            VStack(alignment: .leading, spacing: 2) {
                Text("Activity Insight")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(tip)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "EC4899").opacity(0.08))
        )
    }
    
    private func activityTipContent() -> (String, String) {
        let partnerSteps = partnerHealth.steps
        let mySteps = myHealth.steps
        let partnerExercise = partnerHealth.exerciseMinutes
        
        if partnerSteps > mySteps + 2000 {
            return ("\(partnerName) is crushing it! Challenge them to a step competition 🏆", "trophy.fill")
        } else if mySteps > partnerSteps + 2000 {
            return ("You're ahead! Invite \(partnerName) for a walk together 🚶‍♂️", "figure.walk")
        } else if partnerExercise < 15 {
            return ("Suggest a quick workout together - even 15 min helps!", "figure.run")
        } else {
            return ("Great activity levels! Keep motivating each other 💪", "hand.thumbsup.fill")
        }
    }
    
    private var activityChallengeCard: some View {
        let combinedSteps = myHealth.steps + partnerHealth.steps
        let combinedCalories = Int(myHealth.activeCalories + partnerHealth.activeCalories)
        let targetSteps = 20000
        let progress = min(Double(combinedSteps) / Double(targetSteps), 1.0)
        
        return VStack(spacing: 14) {
            HStack {
                Image(systemName: "figure.2.arms.open")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: "10B981"))
                Text("Couple Challenge")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(hex: "10B981"))
            }
            
            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(hex: "10B981").opacity(0.15))
                    
                    RoundedRectangle(cornerRadius: 6)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "10B981"), Color(hex: "06B6D4")],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 10)
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(formatNumber(combinedSteps)) / \(formatNumber(targetSteps))")
                        .font(.system(size: 14, weight: .bold))
                    Text("Combined steps today")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(combinedCalories)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(Color(hex: "FF6B6B"))
                    Text("Combined calories")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    // MARK: - Vitals Section
    private var vitalsSection: some View {
        VStack(spacing: 16) {
            VStack(spacing: 16) {
                sectionHeader(title: "\(partnerName)'s Vitals", icon: "heart.fill", color: Color(hex: "EF4444"))

                // Vitals grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    vitalCard(
                        icon: "heart.fill",
                        label: "Resting HR",
                        yourValue: myHealth.restingHeartRate,
                        partnerValue: partnerHealth.restingHeartRate,
                        unit: "bpm",
                        lowerIsBetter: true,
                        color: Color(hex: "EF4444")
                    )

                    vitalCard(
                        icon: "waveform.path.ecg",
                        label: "HRV",
                        yourValue: Int(myHealth.hrv),
                        partnerValue: Int(partnerHealth.hrv),
                        unit: "ms",
                        lowerIsBetter: false,
                        color: Color(hex: "8B5CF6")
                    )

                    vitalCard(
                        icon: "lungs.fill",
                        label: "VO2 Max",
                        yourValue: Int(myHealth.vo2Max),
                        partnerValue: Int(partnerHealth.vo2Max),
                        unit: "ml/kg",
                        lowerIsBetter: false,
                        color: Color(hex: "3B82F6")
                    )

                    vitalCard(
                        icon: "drop.fill",
                        label: "Blood O2",
                        yourValue: Int(myHealth.bloodOxygen),
                        partnerValue: Int(partnerHealth.bloodOxygen),
                        unit: "%",
                        lowerIsBetter: false,
                        color: Color(hex: "06B6D4")
                    )
                }

                // Respiratory rate row
                if myHealth.respiratoryRate > 0 || partnerHealth.respiratoryRate > 0 {
                    HStack(spacing: 12) {
                        vitalCard(
                            icon: "wind",
                            label: "Respiratory",
                            yourValue: Int(myHealth.respiratoryRate),
                            partnerValue: Int(partnerHealth.respiratoryRate),
                            unit: "/min",
                            lowerIsBetter: true,
                            color: Color(hex: "14B8A6")
                        )

                        if myHealth.currentHeartRate > 0 || partnerHealth.currentHeartRate > 0 {
                            vitalCard(
                                icon: "heart.circle.fill",
                                label: "Current HR",
                                yourValue: myHealth.currentHeartRate,
                                partnerValue: partnerHealth.currentHeartRate,
                                unit: "bpm",
                                lowerIsBetter: false,
                                color: Color(hex: "F43F5E")
                            )
                        }
                    }
                }
                
                // Vitals insight
                vitalsInsightView
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
            
            // Heart health tips card
            heartHealthTipsCard
        }
    }
    
    private var vitalsInsightView: some View {
        let (message, icon, color) = vitalsInsightContent()
        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(color)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(partnerName)'s Heart Health")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    private func vitalsInsightContent() -> (String, String, Color) {
        let partnerHRV = partnerHealth.hrv
        let partnerRHR = partnerHealth.restingHeartRate
        
        if partnerHRV >= 50 && partnerRHR <= 70 {
            return ("Excellent heart health indicators! 💚", "heart.fill", Color(hex: "10B981"))
        } else if partnerHRV < 30 {
            return ("HRV is low - might be stressed or tired", "exclamationmark.heart.fill", Color(hex: "F59E0B"))
        } else if partnerRHR > 80 {
            return ("Elevated resting heart rate today", "heart.fill", Color(hex: "F59E0B"))
        } else {
            return ("Heart metrics are looking normal", "heart.fill", Color(hex: "3B82F6"))
        }
    }
    
    private var heartHealthTipsCard: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: "EC4899"))
                Text("Ways to Support Heart Health Together")
                    .font(.system(size: 14, weight: .bold))
                Spacer()
            }
            
            VStack(spacing: 10) {
                heartTipRow(icon: "figure.walk", tip: "Take evening walks together")
                heartTipRow(icon: "bed.double.fill", tip: "Maintain consistent sleep schedules")
                heartTipRow(icon: "fork.knife", tip: "Cook heart-healthy meals together")
                heartTipRow(icon: "brain.head.profile", tip: "Practice stress-relief activities")
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func heartTipRow(icon: String, tip: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(hex: "EC4899"))
                .frame(width: 28)
            
            Text(tip)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "4B5563"))
            
            Spacer()
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.02))
        )
    }

    private func vitalCard(icon: String, label: String, yourValue: Int, partnerValue: Int, unit: String, lowerIsBetter: Bool, color: Color) -> some View {
        let yourBetter = lowerIsBetter ? (yourValue <= partnerValue && yourValue > 0) : (yourValue >= partnerValue)
        let partnerBetter = lowerIsBetter ? (partnerValue < yourValue && partnerValue > 0) : (partnerValue > yourValue)

        return VStack(spacing: 10) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
                Spacer()
            }

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 3) {
                        Text("\(yourValue)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.userColor)
                        if yourBetter && yourValue > 0 && partnerValue > 0 {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                    }
                    Circle()
                        .fill(Color.userColor)
                        .frame(width: 4, height: 4)
                }

                Text(unit)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 3) {
                        if partnerBetter && yourValue > 0 && partnerValue > 0 {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                        Text("\(partnerValue)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.partnerColor)
                    }
                    Circle()
                        .fill(Color.partnerColor)
                        .frame(width: 4, height: 4)
                }
            }

            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }

    // MARK: - Sleep Section
    private var sleepSection: some View {
        VStack(spacing: 16) {
            sectionHeader(title: "Last Night's Sleep", icon: "moon.fill", color: Color(hex: "8B5CF6"))

            // Total sleep comparison
            HStack(spacing: 16) {
                sleepCard(
                    label: "You",
                    hours: myHealth.sleepHours,
                    quality: myHealth.sleepQuality,
                    color: .userColor
                )

                sleepCard(
                    label: partnerName,
                    hours: partnerHealth.sleepHours,
                    quality: partnerHealth.sleepQuality,
                    color: .partnerColor
                )
            }

            // Sleep stages breakdown
            if myHealth.deepSleepHours > 0 || partnerHealth.deepSleepHours > 0 {
                VStack(spacing: 12) {
                    Text("Sleep Stages")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 12) {
                        sleepStageCard(
                            icon: "zzz",
                            label: "Deep",
                            yourValue: myHealth.deepSleepHours,
                            partnerValue: partnerHealth.deepSleepHours,
                            color: Color(hex: "6366F1")
                        )

                        sleepStageCard(
                            icon: "brain.head.profile",
                            label: "REM",
                            yourValue: myHealth.remSleepHours,
                            partnerValue: partnerHealth.remSleepHours,
                            color: Color(hex: "EC4899")
                        )

                        if myHealth.sleepEfficiency > 0 || partnerHealth.sleepEfficiency > 0 {
                            sleepEfficiencyCard(
                                yourValue: myHealth.sleepEfficiency,
                                partnerValue: partnerHealth.sleepEfficiency
                            )
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    private func sleepCard(label: String, hours: Double, quality: Int, color: Color) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Text(formatSleep(hours))
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

            // Quality indicator
            HStack(spacing: 3) {
                ForEach(0..<5) { i in
                    Circle()
                        .fill(i < (quality + 1) / 2 ? Color(hex: "8B5CF6") : Color.secondary.opacity(0.2))
                        .frame(width: 6, height: 6)
                }
            }

            Text("Quality: \(quality)/10")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }

    private func sleepStageCard(icon: String, label: String, yourValue: Double, partnerValue: Double, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(color)

            HStack(spacing: 4) {
                Text(formatSleepShort(yourValue))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.userColor)
                Text("/")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                Text(formatSleepShort(partnerValue))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.partnerColor)
            }

            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }

    private func sleepEfficiencyCard(yourValue: Double, partnerValue: Double) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "percent")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: "10B981"))

            HStack(spacing: 4) {
                Text("\(Int(yourValue))%")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.userColor)
                Text("/")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                Text("\(Int(partnerValue))%")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.partnerColor)
            }

            Text("Efficiency")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(hex: "10B981").opacity(0.08))
        )
    }

    // MARK: - Recovery Section
    private var recoverySection: some View {
        VStack(spacing: 16) {
            sectionHeader(title: "Recovery & Readiness", icon: "battery.100.bolt", color: Color(hex: "10B981"))

            // Recovery scores
            HStack(spacing: 16) {
                recoveryScoreCard(
                    label: "You",
                    recovery: myHealth.recoveryScore,
                    readiness: myHealth.readinessScore,
                    energy: myHealth.energyLevel,
                    stress: myHealth.stressLevel,
                    color: .userColor
                )

                recoveryScoreCard(
                    label: partnerName,
                    recovery: partnerHealth.recoveryScore,
                    readiness: partnerHealth.readinessScore,
                    energy: partnerHealth.energyLevel,
                    stress: partnerHealth.stressLevel,
                    color: .partnerColor
                )
            }

            // Energy & Stress comparison
            HStack(spacing: 12) {
                energyStressCard(
                    icon: "bolt.fill",
                    label: "Energy",
                    yourValue: myHealth.energyLevel,
                    partnerValue: partnerHealth.energyLevel,
                    color: Color(hex: "F59E0B")
                )

                energyStressCard(
                    icon: "brain",
                    label: "Stress",
                    yourValue: myHealth.stressLevel,
                    partnerValue: partnerHealth.stressLevel,
                    color: Color(hex: "EF4444"),
                    inverted: true
                )
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    private func recoveryScoreCard(label: String, recovery: Double, readiness: Double, energy: Int, stress: Int, color: Color) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            // Recovery ring
            ZStack {
                Circle()
                    .stroke(color.opacity(0.15), lineWidth: 6)
                    .frame(width: 60, height: 60)
                Circle()
                    .trim(from: 0, to: CGFloat(recovery) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 60, height: 60)
                    .rotationEffect(.degrees(-90))
                Text("\(Int(recovery))")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }

            Text("Recovery")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)

            if readiness > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(readinessColor(readiness))
                    Text("\(Int(readiness))% Ready")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }

    private func energyStressCard(icon: String, label: String, yourValue: Int, partnerValue: Int, color: Color, inverted: Bool = false) -> some View {
        let yourBetter = inverted ? (yourValue <= partnerValue) : (yourValue >= partnerValue)

        return VStack(spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
                Spacer()
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 8) {
                VStack(spacing: 2) {
                    HStack(spacing: 2) {
                        Text("\(yourValue)")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.userColor)
                        if yourBetter {
                            Image(systemName: inverted ? "arrow.down" : "arrow.up")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                    }
                    Text("/10")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                }

                Spacer()

                VStack(spacing: 2) {
                    HStack(spacing: 2) {
                        if !yourBetter {
                            Image(systemName: inverted ? "arrow.down" : "arrow.up")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                        Text("\(partnerValue)")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.partnerColor)
                    }
                    Text("/10")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                }
            }

            // Level bars
            HStack(spacing: 3) {
                ForEach(0..<10) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i < yourValue ? Color.userColor : Color.secondary.opacity(0.15))
                        .frame(height: 4)
                }
            }
            HStack(spacing: 3) {
                ForEach(0..<10) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(i < partnerValue ? Color.partnerColor : Color.secondary.opacity(0.15))
                        .frame(height: 4)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }

    // MARK: - Energy & Stress Section (NEW)
    private var energyAndStressSection: some View {
        let partner = partnerHealth
        let partnerBattery = calculateBatteryLevel(for: partner)
        let partnerStressLevel = partner.stressLevel
        
        return VStack(spacing: 16) {
            // Partner's Body Battery
            VStack(spacing: 16) {
                sectionHeader(title: "\(partnerName)'s Energy", icon: "bolt.fill", color: Color(hex: "F59E0B"))
                
                HStack(spacing: 20) {
                    // Battery visualization
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(batteryColor(partnerBattery).opacity(0.3), lineWidth: 4)
                            .frame(width: 80, height: 44)
                        
                        HStack(spacing: 2) {
                            ForEach(0..<5) { i in
                                let threshold = (i + 1) * 20
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(partnerBattery >= threshold ? batteryColor(partnerBattery) : batteryColor(partnerBattery).opacity(0.15))
                                    .frame(width: 12, height: 32)
                            }
                        }
                        .frame(width: 80, height: 44, alignment: .leading)
                        .padding(.leading, 4)
                        
                        RoundedRectangle(cornerRadius: 2)
                            .fill(batteryColor(partnerBattery).opacity(0.5))
                            .frame(width: 5, height: 18)
                            .offset(x: 44)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .lastTextBaseline, spacing: 4) {
                            Text("\(partnerBattery)")
                                .font(.system(size: 40, weight: .bold, design: .rounded))
                            Text("%")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                        Text(batteryLabel(partnerBattery))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(batteryColor(partnerBattery))
                    }
                    
                    Spacer()
                }
                
                // Energy bar with zones
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        HStack(spacing: 0) {
                            Color(hex: "EF4444").opacity(0.3).frame(width: geo.size.width * 0.2)
                            Color(hex: "F97316").opacity(0.3).frame(width: geo.size.width * 0.2)
                            Color(hex: "F59E0B").opacity(0.3).frame(width: geo.size.width * 0.3)
                            Color(hex: "10B981").opacity(0.3).frame(width: geo.size.width * 0.3)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        
                        RoundedRectangle(cornerRadius: 6)
                            .fill(batteryColor(partnerBattery))
                            .frame(width: max(0, geo.size.width * CGFloat(partnerBattery) / 100))
                    }
                }
                .frame(height: 12)
                
                // How to help tip
                partnerEnergyTip(battery: partnerBattery)
            }
            .padding(20)
            .background(cardBg)
            
            // Partner's Stress Level
            VStack(spacing: 16) {
                sectionHeader(title: "\(partnerName)'s Stress", icon: "brain", color: stressColor(partnerStressLevel))
                
                HStack(spacing: 20) {
                    // Stress gauge
                    ZStack {
                        Circle()
                            .stroke(Color.secondary.opacity(0.1), lineWidth: 8)
                            .frame(width: 80, height: 80)
                        
                        Circle()
                            .trim(from: 0, to: CGFloat(partnerStressLevel) / 10)
                            .stroke(stressColor(partnerStressLevel), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .frame(width: 80, height: 80)
                            .rotationEffect(.degrees(-90))
                        
                        VStack(spacing: 0) {
                            Text("\(partnerStressLevel)")
                                .font(.system(size: 24, weight: .bold))
                            Text("/10")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 6) {
                        Text(stressLabel(partnerStressLevel))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(stressColor(partnerStressLevel))
                        
                        Text(stressDescription(partnerStressLevel))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    
                    Spacer()
                }
                
                // Stress level bars
                HStack(spacing: 3) {
                    ForEach(0..<10) { i in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(i < partnerStressLevel ? stressColor(partnerStressLevel) : Color.secondary.opacity(0.15))
                            .frame(height: 8)
                    }
                }
                
                // How to help tip
                partnerStressTip(stress: partnerStressLevel)
            }
            .padding(20)
            .background(cardBg)
            
            // Comparison card
            VStack(spacing: 14) {
                HStack {
                    Text("You vs \(partnerName)")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                }
                
                HStack(spacing: 16) {
                    comparisonMeter(
                        icon: "bolt.fill",
                        label: "Energy",
                        yourValue: calculateBatteryLevel(for: myHealth),
                        partnerValue: partnerBattery,
                        unit: "%",
                        color: Color(hex: "F59E0B"),
                        higherIsBetter: true
                    )
                    
                    comparisonMeter(
                        icon: "brain",
                        label: "Stress",
                        yourValue: myHealth.stressLevel,
                        partnerValue: partnerStressLevel,
                        unit: "/10",
                        color: Color(hex: "EF4444"),
                        higherIsBetter: false
                    )
                }
            }
            .padding(20)
            .background(cardBg)
        }
    }
    
    // Helper functions for energy/stress section
    private func calculateBatteryLevel(for health: HealthScore) -> Int {
        let sleepFactor = min(health.sleepHours / 8.0, 1.0) * 35
        let activityDrain = min(health.activeCalories / 600.0, 1.0) * 20
        let hrvFactor = health.hrv > 50 ? 15.0 : (health.hrv > 30 ? 10.0 : 5.0)
        let stressDrain = Double(health.stressLevel) * 2
        let recoveryBonus = (health.recoveryScore / 100.0) * 20
        
        let battery = Int(50 + sleepFactor + hrvFactor + recoveryBonus - activityDrain - stressDrain)
        return max(10, min(100, battery))
    }
    
    private func batteryColor(_ level: Int) -> Color {
        switch level {
        case 70...100: return Color(hex: "10B981")
        case 40...69: return Color(hex: "F59E0B")
        case 20...39: return Color(hex: "F97316")
        default: return Color(hex: "EF4444")
        }
    }
    
    private func batteryLabel(_ level: Int) -> String {
        switch level {
        case 80...100: return "Fully Charged"
        case 60...79: return "Good Energy"
        case 40...59: return "Moderate"
        case 20...39: return "Low Energy"
        default: return "Needs Rest"
        }
    }
    
    private func stressColor(_ level: Int) -> Color {
        switch level {
        case 0...3: return Color(hex: "10B981")
        case 4...5: return Color(hex: "3B82F6")
        case 6...7: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }
    
    private func stressLabel(_ level: Int) -> String {
        switch level {
        case 0...2: return "Very Calm"
        case 3...4: return "Relaxed"
        case 5...6: return "Moderate"
        case 7...8: return "Elevated"
        default: return "High Stress"
        }
    }
    
    private func stressDescription(_ level: Int) -> String {
        switch level {
        case 0...2: return "They're feeling very relaxed right now"
        case 3...4: return "Stress levels are well managed"
        case 5...6: return "Some tension, but handling it"
        case 7...8: return "They may be feeling overwhelmed"
        default: return "High stress - could use support"
        }
    }
    
    private func partnerEnergyTip(battery: Int) -> some View {
        let (tip, icon) = energyTipContent(battery: battery)
        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(Color(hex: "EC4899"))
            VStack(alignment: .leading, spacing: 2) {
                Text("How you can help")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(tip)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "EC4899").opacity(0.08))
        )
    }
    
    private func energyTipContent(battery: Int) -> (String, String) {
        switch battery {
        case 80...100:
            return ("Great time for a workout together! 🏃‍♂️", "figure.run")
        case 60...79:
            return ("Suggest a fun activity or light exercise", "heart.fill")
        case 40...59:
            return ("Maybe plan a relaxing evening together", "cup.and.saucer.fill")
        case 20...39:
            return ("Offer to handle some tasks for them", "hand.raised.fill")
        default:
            return ("Encourage rest and handle dinner tonight", "moon.fill")
        }
    }
    
    private func partnerStressTip(stress: Int) -> some View {
        let (tip, icon) = stressTipContent(stress: stress)
        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(Color(hex: "EC4899"))
            VStack(alignment: .leading, spacing: 2) {
                Text("How you can help")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(tip)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "EC4899").opacity(0.08))
        )
    }
    
    private func stressTipContent(stress: Int) -> (String, String) {
        switch stress {
        case 0...3:
            return ("Perfect time for quality time together! 💕", "heart.fill")
        case 4...5:
            return ("Ask about their day - they're open to chat", "bubble.left.and.bubble.right.fill")
        case 6...7:
            return ("Give them some space or offer a massage", "hand.raised.fill")
        default:
            return ("Be extra supportive - listen without fixing", "ear.fill")
        }
    }
    
    private func comparisonMeter(icon: String, label: String, yourValue: Int, partnerValue: Int, unit: String, color: Color, higherIsBetter: Bool) -> some View {
        let yourBetter = higherIsBetter ? yourValue >= partnerValue : yourValue <= partnerValue
        
        return VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
            
            HStack(spacing: 8) {
                VStack(spacing: 2) {
                    HStack(spacing: 2) {
                        Text("\(yourValue)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.userColor)
                        if yourBetter {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                    }
                    Circle().fill(Color.userColor).frame(width: 4, height: 4)
                }
                
                Text(unit)
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                
                VStack(spacing: 2) {
                    HStack(spacing: 2) {
                        if !yourBetter {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                        Text("\(partnerValue)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.partnerColor)
                    }
                    Circle().fill(Color.partnerColor).frame(width: 4, height: 4)
                }
            }
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }
    
    private var cardBg: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
    }
    
    // MARK: - Enhanced Sleep Section
    private var enhancedSleepSection: some View {
        let partner = partnerHealth
        let my = myHealth
        
        return VStack(spacing: 16) {
            // Main sleep comparison
            VStack(spacing: 16) {
                sectionHeader(title: "Last Night's Sleep", icon: "moon.fill", color: Color(hex: "8B5CF6"))
                
                HStack(spacing: 16) {
                    sleepComparisonCard(
                        label: "You",
                        hours: my.sleepHours,
                        quality: my.sleepQuality,
                        color: .userColor
                    )
                    
                    sleepComparisonCard(
                        label: partnerName,
                        hours: partner.sleepHours,
                        quality: partner.sleepQuality,
                        color: .partnerColor
                    )
                }
                
                // Sleep quality insight
                if partner.sleepHours > 0 {
                    sleepQualityInsight(partnerSleep: partner.sleepHours, partnerQuality: partner.sleepQuality)
                }
            }
            .padding(20)
            .background(cardBg)
            
            // Sleep stages breakdown
            if partner.deepSleepHours > 0 || partner.remSleepHours > 0 {
                VStack(spacing: 16) {
                    sectionHeader(title: "Sleep Stages", icon: "chart.bar.fill", color: Color(hex: "6366F1"))
                    
                    // Visual sleep stage bars
                    VStack(spacing: 12) {
                        sleepStageBar(
                            icon: "zzz",
                            label: "Deep Sleep",
                            yourValue: my.deepSleepHours,
                            partnerValue: partner.deepSleepHours,
                            color: Color(hex: "6366F1"),
                            maxValue: 3.0
                        )
                        
                        sleepStageBar(
                            icon: "brain.head.profile",
                            label: "REM Sleep",
                            yourValue: my.remSleepHours,
                            partnerValue: partner.remSleepHours,
                            color: Color(hex: "EC4899"),
                            maxValue: 2.5
                        )
                        
                        if my.sleepEfficiency > 0 || partner.sleepEfficiency > 0 {
                            sleepStageBar(
                                icon: "percent",
                                label: "Efficiency",
                                yourValue: my.sleepEfficiency / 10,
                                partnerValue: partner.sleepEfficiency / 10,
                                color: Color(hex: "10B981"),
                                maxValue: 10.0,
                                isPercentage: true
                            )
                        }
                    }
                    
                    // Partner sleep tip
                    partnerSleepTip(hours: partner.sleepHours, quality: partner.sleepQuality)
                }
                .padding(20)
                .background(cardBg)
            }
            
            // Sleep sync score
            VStack(spacing: 14) {
                HStack {
                    Text("Sleep Sync")
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    let syncScore = calculateSleepSync(my: my, partner: partner)
                    Text("\(syncScore)% aligned")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(syncScore >= 70 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                }
                
                HStack(spacing: 12) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 24))
                        .foregroundColor(Color(hex: "8B5CF6"))
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sleepSyncMessage(my: my, partner: partner))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        Text(sleepSyncTip(my: my, partner: partner))
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                }
            }
            .padding(20)
            .background(cardBg)
        }
    }
    
    private func sleepComparisonCard(label: String, hours: Double, quality: Int, color: Color) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            
            Text(formatSleep(hours))
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            // Quality stars
            HStack(spacing: 3) {
                ForEach(0..<5) { i in
                    Image(systemName: i < (quality + 1) / 2 ? "star.fill" : "star")
                        .font(.system(size: 10))
                        .foregroundColor(i < (quality + 1) / 2 ? Color(hex: "FFD60A") : Color.secondary.opacity(0.3))
                }
            }
            
            Text("Quality: \(quality)/10")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    private func sleepQualityInsight(partnerSleep: Double, partnerQuality: Int) -> some View {
        let (message, icon, color) = sleepInsightContent(hours: partnerSleep, quality: partnerQuality)
        
        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(color)
            
            VStack(alignment: .leading, spacing: 2) {
                Text("\(partnerName)'s Sleep")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.08))
        )
    }
    
    private func sleepInsightContent(hours: Double, quality: Int) -> (String, String, Color) {
        if hours >= 7 && quality >= 7 {
            return ("Had a great night's rest! 🌟", "checkmark.circle.fill", Color(hex: "10B981"))
        } else if hours >= 7 && quality < 7 {
            return ("Slept enough but quality was low", "exclamationmark.circle.fill", Color(hex: "F59E0B"))
        } else if hours < 6 {
            return ("Didn't get enough sleep 😴", "moon.zzz.fill", Color(hex: "EF4444"))
        } else {
            return ("Sleep was okay, room for improvement", "minus.circle.fill", Color(hex: "3B82F6"))
        }
    }
    
    private func sleepStageBar(icon: String, label: String, yourValue: Double, partnerValue: Double, color: Color, maxValue: Double, isPercentage: Bool = false) -> some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                if isPercentage {
                    Text("\(Int(yourValue * 10))% / \(Int(partnerValue * 10))%")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                } else {
                    Text("\(formatSleepShort(yourValue)) / \(formatSleepShort(partnerValue))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                }
            }
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(0.1))
                    
                    // Your bar
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.userColor)
                        .frame(width: max(0, geo.size.width * CGFloat(yourValue / maxValue)))
                    
                    // Partner bar (offset below)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.partnerColor)
                        .frame(width: max(0, geo.size.width * CGFloat(partnerValue / maxValue)))
                        .offset(y: 10)
                }
            }
            .frame(height: 20)
        }
    }
    
    private func partnerSleepTip(hours: Double, quality: Int) -> some View {
        let (tip, icon) = sleepTipContent(hours: hours, quality: quality)
        
        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(Color(hex: "EC4899"))
            VStack(alignment: .leading, spacing: 2) {
                Text("How you can help")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Text(tip)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "EC4899").opacity(0.08))
        )
    }
    
    private func sleepTipContent(hours: Double, quality: Int) -> (String, String) {
        if hours < 6 {
            return ("Encourage an earlier bedtime tonight 🌙", "moon.fill")
        } else if quality < 5 {
            return ("Suggest winding down together before bed", "cup.and.saucer.fill")
        } else if hours < 7 {
            return ("Maybe skip the late-night show tonight", "tv.fill")
        } else {
            return ("Keep up the great sleep routine together! 💤", "heart.fill")
        }
    }
    
    private func calculateSleepSync(my: HealthScore, partner: HealthScore) -> Int {
        guard my.sleepHours > 0 && partner.sleepHours > 0 else { return 50 }
        
        let hoursDiff = abs(my.sleepHours - partner.sleepHours)
        let qualityDiff = abs(my.sleepQuality - partner.sleepQuality)
        
        let hoursSync = max(0, 1.0 - hoursDiff / 3.0)
        let qualitySync = max(0, 1.0 - Double(qualityDiff) / 5.0)
        
        return Int((hoursSync * 0.6 + qualitySync * 0.4) * 100)
    }
    
    private func sleepSyncMessage(my: HealthScore, partner: HealthScore) -> String {
        let diff = abs(my.sleepHours - partner.sleepHours)
        if diff < 0.5 {
            return "You both slept about the same! 🎯"
        } else if my.sleepHours > partner.sleepHours {
            return "You got \(formatSleepShort(diff)) more sleep"
        } else {
            return "\(partnerName) got \(formatSleepShort(diff)) more sleep"
        }
    }
    
    private func sleepSyncTip(my: HealthScore, partner: HealthScore) -> String {
        let syncScore = calculateSleepSync(my: my, partner: partner)
        if syncScore >= 80 {
            return "Your sleep schedules are well aligned! Keep it up."
        } else if syncScore >= 60 {
            return "Try going to bed at the same time more often."
        } else {
            return "Consider syncing your bedtime routine."
        }
    }

    // MARK: - Partner Live Activity
    private var partnerLiveActivity: some View {
        VStack(spacing: 14) {
            HStack {
                // Pulsing indicator
                ZStack {
                    Circle()
                        .fill(Color(hex: "10B981"))
                        .frame(width: 10, height: 10)
                    Circle()
                        .stroke(Color(hex: "10B981").opacity(0.4), lineWidth: 3)
                        .frame(width: 20, height: 20)
                        .scaleEffect(1.2)
                        .opacity(0.6)
                }

                Text("\(partnerName) is running!")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                Image(systemName: "figure.run")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: "10B981"))
            }

            HStack(spacing: 0) {
                liveStatItem(
                    icon: "timer",
                    value: fitnessService.partnerLiveRunStatus.formattedDuration,
                    label: "Time"
                )
                liveStatItem(
                    icon: "map.fill",
                    value: String(format: "%.2f", fitnessService.partnerLiveRunStatus.currentDistance),
                    label: "km"
                )
                liveStatItem(
                    icon: "speedometer",
                    value: fitnessService.partnerLiveRunStatus.formattedPace,
                    label: "/km"
                )
                if fitnessService.partnerLiveRunStatus.currentHeartRate > 0 {
                    liveStatItem(
                        icon: "heart.fill",
                        value: "\(fitnessService.partnerLiveRunStatus.currentHeartRate)",
                        label: "bpm"
                    )
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: "10B981").opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color(hex: "10B981").opacity(0.25), lineWidth: 1)
                )
        )
    }

    // MARK: - Helper Views
    private func sectionHeader(title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Spacer()
        }
    }

    private func metricComparisonCard(icon: String, label: String, yourValue: String, partnerValue: String, yourWinning: Bool, color: Color) -> some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
                Spacer()
            }

            VStack(spacing: 4) {
                HStack(spacing: 3) {
                    Text(yourValue)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.userColor)
                    if yourWinning {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 9))
                            .foregroundColor(Color(hex: "FFD60A"))
                    }
                }

                Text("vs")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)

                HStack(spacing: 3) {
                    Text(partnerValue)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.partnerColor)
                    if !yourWinning {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 9))
                            .foregroundColor(Color(hex: "FFD60A"))
                    }
                }
            }

            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(color.opacity(0.06))
        )
    }

    private func liveStatItem(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: "10B981"))
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers
    private func formatNumber(_ number: Int) -> String {
        if number >= 10000 {
            return String(format: "%.1fk", Double(number) / 1000)
        }
        return number.formatted()
    }

    private func formatSleep(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }

    private func formatSleepShort(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h\(m)" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }

    private func readinessColor(_ score: Double) -> Color {
        switch score {
        case 70...100: return Color(hex: "10B981")
        case 40..<70: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }
}

// MARK: - Sleep Detail Sheet (Enhanced)
struct SleepDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let metrics: HealthMetrics?
    let allMetrics: [HealthMetrics]
    
    private var sleepGoal: Double { 8.0 } // Recommended sleep
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        if let m = metrics, m.sleepHours > 0 {
                            sleepScoreHero(m)
                            sleepScheduleCard(m)
                            sleepStagesCard(m)
                            sleepEfficiencyCard(m)
                            awakeAnalysisCard(m)
                            sleepQualityBreakdownCard(m)
                        }
                        weeklyTrendCard
                        sleepConsistencyCard
                        sleepDebtCard
                        weekdayAnalysisCard
                        sleepInsightsCard
                        sleepTipsCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Sleep Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(Color(hex: "8B5CF6"))
                }
            }
        }
    }
    
    // MARK: - Sleep Score Hero
    private func sleepScoreHero(_ m: HealthMetrics) -> some View {
        let score = Int(m.sleepQuality) * 10
        let scoreLabel = sleepScoreLabel(score)
        
        return VStack(spacing: 16) {
            ZStack {
                // Background ring
                Circle()
                    .stroke(Color(hex: "8B5CF6").opacity(0.15), lineWidth: 16)
                    .frame(width: 140, height: 140)
                
                // Progress ring
                Circle()
                    .trim(from: 0, to: Double(score) / 100)
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: "8B5CF6"), Color(hex: "EC4899")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .frame(width: 140, height: 140)
                    .rotationEffect(.degrees(-90))
                
                VStack(spacing: 2) {
                    Text("\(score)")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text(scoreLabel)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(sleepScoreColor(score))
                }
            }
            
            // Sleep duration
            HStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text(String(format: "%.1f", m.sleepHours))
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("hours slept")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                Rectangle()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 1, height: 40)
                
                VStack(spacing: 4) {
                    Text(String(format: "%.1f", m.sleepSessionDuration))
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("session")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                Rectangle()
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 1, height: 40)
                
                VStack(spacing: 4) {
                    Text("\(Int(m.sleepEfficiency))%")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(m.sleepEfficiency >= 85 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                    Text("efficiency")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    // MARK: - Sleep Schedule Card
    private func sleepScheduleCard(_ m: HealthMetrics) -> some View {
        VStack(spacing: 16) {
            HStack {
                Text("Sleep Schedule")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if m.sleepOnsetLatency > 0 {
                    Text("\(Int(m.sleepOnsetLatency))m to fall asleep")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(m.sleepOnsetLatency <= 20 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill((m.sleepOnsetLatency <= 20 ? Color(hex: "10B981") : Color(hex: "F59E0B")).opacity(0.12))
                        )
                }
            }
            
            HStack(spacing: 0) {
                // Bedtime
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "8B5CF6").opacity(0.12))
                            .frame(width: 56, height: 56)
                        Image(systemName: "moon.fill")
                            .font(.system(size: 24))
                            .foregroundColor(Color(hex: "8B5CF6"))
                    }
                    Text(m.bedtimeString)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("Bedtime")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                
                // Arrow timeline
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(0..<5) { _ in
                            Circle()
                                .fill(Color.secondary.opacity(0.3))
                                .frame(width: 4, height: 4)
                        }
                    }
                    Text(formatDuration(m.sleepSessionDuration))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(width: 80)
                
                // Wake time
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "F59E0B").opacity(0.12))
                            .frame(width: 56, height: 56)
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 24))
                            .foregroundColor(Color(hex: "F59E0B"))
                    }
                    Text(m.wakeTimeString)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("Wake Time")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    // MARK: - Sleep Stages Card (Enhanced)
    private func sleepStagesCard(_ m: HealthMetrics) -> some View {
        let deep = m.deepSleepHours
        let rem = m.remSleepHours
        let light = m.lightSleepHours
        let awake = m.awakeTime
        let total = m.sleepSessionDuration
        
        return VStack(spacing: 16) {
            Text("Sleep Stages")
                .font(.system(size: 17, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // Stage circles
            HStack(spacing: 12) {
                stageCircle("Deep", hours: deep, percent: m.deepSleepPercent, color: Color(hex: "3B82F6"), ideal: "15-25%")
                stageCircle("REM", hours: rem, percent: m.remSleepPercent, color: Color(hex: "8B5CF6"), ideal: "20-25%")
                stageCircle("Light", hours: light, percent: m.lightSleepPercent, color: Color(hex: "06B6D4"), ideal: "50-60%")
                stageCircle("Awake", hours: awake, percent: m.awakePercent, color: Color(hex: "EF4444"), ideal: "<5%")
            }
            
            // Visual bar
            GeometryReader { geo in
                HStack(spacing: 2) {
                    if deep > 0 {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(hex: "3B82F6"))
                            .frame(width: geo.size.width * (deep / total))
                    }
                    if rem > 0 {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(hex: "8B5CF6"))
                            .frame(width: geo.size.width * (rem / total))
                    }
                    if light > 0 {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(hex: "06B6D4"))
                            .frame(width: geo.size.width * (light / total))
                    }
                    if awake > 0 {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(hex: "EF4444").opacity(0.6))
                            .frame(width: geo.size.width * (awake / total))
                    }
                }
            }
            .frame(height: 12)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func stageCircle(_ label: String, hours: Double, percent: Double, color: Color, ideal: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(color.opacity(0.2), lineWidth: 5).frame(width: 52, height: 52)
                Circle().trim(from: 0, to: min(percent / 100, 1.0)).stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round)).frame(width: 52, height: 52).rotationEffect(.degrees(-90))
                Text("\(Int(percent))%")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(color)
            Text(formatDuration(hours))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            Text(ideal)
                .font(.system(size: 9))
                .foregroundColor(.secondary.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Sleep Efficiency Card
    private func sleepEfficiencyCard(_ m: HealthMetrics) -> some View {
        let efficiency = m.sleepEfficiency
        let isGood = efficiency >= 85
        
        return VStack(spacing: 16) {
            HStack {
                Text("Sleep Efficiency")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text(isGood ? "Optimal" : "Needs Improvement")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(isGood ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill((isGood ? Color(hex: "10B981") : Color(hex: "F59E0B")).opacity(0.12)))
            }
            
            HStack(spacing: 20) {
                // Efficiency gauge
                ZStack {
                    Circle()
                        .stroke(Color.secondary.opacity(0.15), lineWidth: 10)
                        .frame(width: 80, height: 80)
                    Circle()
                        .trim(from: 0, to: efficiency / 100)
                        .stroke(
                            isGood ? Color(hex: "10B981") : Color(hex: "F59E0B"),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .frame(width: 80, height: 80)
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(efficiency))%")
                        .font(.system(size: 20, weight: .bold))
                }
                
                VStack(alignment: .leading, spacing: 10) {
                    efficiencyRow("Sleep Session", value: formatDuration(m.sleepSessionDuration), icon: "bed.double.fill")
                    efficiencyRow("Actual Sleep", value: formatDuration(m.sleepHours), icon: "moon.zzz.fill")
                    efficiencyRow("Time Awake", value: formatDuration(m.awakeTime), icon: "eye.fill")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            
            // Efficiency explanation
            VStack(alignment: .leading, spacing: 6) {
                Text("What is Sleep Efficiency?")
                    .font(.system(size: 12, weight: .semibold))
                Text("Sleep efficiency is the ratio of actual sleep to your total sleep session (bedtime to wake time). ≥85% is considered healthy. Lower efficiency may indicate difficulty falling or staying asleep.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func efficiencyRow(_ label: String, value: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(Color(hex: "8B5CF6"))
                .frame(width: 20)
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .semibold))
        }
    }
    
    // MARK: - Awake Analysis Card
    private func awakeAnalysisCard(_ m: HealthMetrics) -> some View {
        let awakeMinutes = m.awakeTime * 60
        let wakeups = m.estimatedWakeups
        let awakePercent = m.awakePercent
        let isGood = awakePercent < 10
        
        return VStack(spacing: 16) {
            HStack {
                Text("Awake Analysis")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Image(systemName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(isGood ? Color(hex: "10B981") : Color(hex: "F59E0B"))
            }
            
            HStack(spacing: 16) {
                awakeMetric(value: formatMinutesShort(awakeMinutes), label: "Total Awake", color: Color(hex: "EF4444"))
                awakeMetric(value: "~\(wakeups)", label: "Est. Wakeups", color: Color(hex: "F59E0B"))
                awakeMetric(value: String(format: "%.1f%%", awakePercent), label: "Of Night", color: Color(hex: "8B5CF6"))
            }
            
            // Guidance
            if !isGood {
                HStack(spacing: 10) {
                    Image(systemName: "lightbulb.fill")
                        .foregroundColor(Color(hex: "F59E0B"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("High Awake Time")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Frequent waking can fragment sleep. Consider limiting fluids before bed and keeping a consistent sleep schedule.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "F59E0B").opacity(0.08)))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func awakeMetric(value: String, label: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.08)))
    }
    
    // MARK: - Sleep Quality Breakdown Card
    private func sleepQualityBreakdownCard(_ m: HealthMetrics) -> some View {
        VStack(spacing: 16) {
            Text("Quality Breakdown")
                .font(.system(size: 17, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
            
            VStack(spacing: 12) {
                qualityFactor("Duration", value: m.sleepHours, target: 7.5, unit: "h", met: m.sleepHours >= 7)
                qualityFactor("Deep Sleep", value: m.deepSleepPercent, target: 20, unit: "%", met: m.deepSleepPercent >= 15)
                qualityFactor("REM Sleep", value: m.remSleepPercent, target: 22, unit: "%", met: m.remSleepPercent >= 18)
                qualityFactor("Efficiency", value: m.sleepEfficiency, target: 85, unit: "%", met: m.sleepEfficiency >= 85)
                qualityFactor("Time Awake", value: m.awakeTime * 60, target: 30, unit: "m", met: m.awakeTime * 60 <= 30, inverse: true)
                if m.sleepOnsetLatency > 0 {
                    qualityFactor("Fall Asleep", value: m.sleepOnsetLatency, target: 20, unit: "m", met: m.sleepOnsetLatency <= 20, inverse: true)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func qualityFactor(_ label: String, value: Double, target: Double, unit: String, met: Bool, inverse: Bool = false) -> some View {
        let progress = inverse ? min(target / max(value, 0.1), 1.0) : min(value / target, 1.0)
        
        return VStack(spacing: 6) {
            HStack {
                Image(systemName: met ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(met ? Color(hex: "10B981") : Color(hex: "EF4444"))
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Text(String(format: "%.0f%@", value, unit))
                    .font(.system(size: 13, weight: .bold))
                Text("/ \(Int(target))\(unit)")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(met ? Color(hex: "10B981") : Color(hex: "EF4444"))
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 6)
        }
    }
    
    // MARK: - Weekly Trend Card
    private var weeklyTrendCard: some View {
        let last7 = Array(allMetrics.filter { $0.sleepHours > 0 }.prefix(7))
        let avg = last7.isEmpty ? 0 : last7.reduce(0.0) { $0 + $1.sleepHours } / Double(last7.count)
        let avgEfficiency = last7.isEmpty ? 0 : last7.reduce(0.0) { $0 + $1.sleepEfficiency } / Double(last7.count)
        
        return VStack(spacing: 16) {
            HStack {
                Text("7-Day Trend")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.1f hrs avg", avg))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: "8B5CF6"))
                    Text(String(format: "%.0f%% efficiency", avgEfficiency))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }
            
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(last7.reversed(), id: \.id) { m in
                    VStack(spacing: 4) {
                        // Stacked bar for sleep stages
                        VStack(spacing: 1) {
                            let total = m.sleepHours
                            let deep = m.deepSleepHours
                            let rem = m.remSleepHours
                            let light = m.lightSleepHours
                            
                            if light > 0 {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color(hex: "06B6D4"))
                                    .frame(height: CGFloat(light / 10 * 60))
                            }
                            if rem > 0 {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color(hex: "8B5CF6"))
                                    .frame(height: CGFloat(rem / 10 * 60))
                            }
                            if deep > 0 {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color(hex: "3B82F6"))
                                    .frame(height: CGFloat(deep / 10 * 60))
                            }
                        }
                        .frame(height: 80, alignment: .bottom)
                        
                        Text(String(format: "%.1f", m.sleepHours))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                        Text(dayAbbr(m.date))
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            
            // Goal line indicator
            HStack {
                Rectangle().fill(Color(hex: "10B981")).frame(height: 1)
                Text("7h goal")
                    .font(.system(size: 9))
                    .foregroundColor(Color(hex: "10B981"))
                Rectangle().fill(Color(hex: "10B981")).frame(height: 1)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    // MARK: - Sleep Consistency Card
    private var sleepConsistencyCard: some View {
        let last7 = Array(allMetrics.filter { $0.sleepHours > 0 }.prefix(7))
        let bedtimes = last7.compactMap { m -> Double? in
            let hour = Double(m.bedtimeHour)
            let minute = Double(m.bedtimeMinute) / 60.0
            // Convert to minutes after 6pm for variance calc
            return hour >= 18 ? (hour - 18) * 60 + minute * 60 : (hour + 6) * 60 + minute * 60
        }
        let wakeTimes = last7.map { Double($0.wakeHour) * 60 + Double($0.wakeMinute) }
        
        let bedtimeVariance = calculateVariance(bedtimes)
        let wakeVariance = calculateVariance(wakeTimes)
        let consistencyScore = max(0, 100 - Int((bedtimeVariance + wakeVariance) / 2))
        
        return VStack(spacing: 16) {
            HStack {
                Text("Sleep Consistency")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text("\(consistencyScore)%")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(consistencyScore >= 80 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
            }
            
            HStack(spacing: 16) {
                consistencyMetric(
                    icon: "moon.fill",
                    label: "Bedtime",
                    variance: bedtimeVariance,
                    color: Color(hex: "8B5CF6")
                )
                consistencyMetric(
                    icon: "sun.max.fill",
                    label: "Wake Time",
                    variance: wakeVariance,
                    color: Color(hex: "F59E0B")
                )
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text("Why Consistency Matters")
                    .font(.system(size: 12, weight: .semibold))
                Text("A consistent sleep schedule helps regulate your circadian rhythm, improving sleep quality and daytime alertness. Aim for ≤30 min variance.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func consistencyMetric(icon: String, label: String, variance: Double, color: Color) -> some View {
        let isGood = variance <= 30
        
        return VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundColor(color)
            Text("±\(Int(variance)) min")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(isGood ? Color(hex: "10B981") : Color(hex: "F59E0B"))
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.08)))
    }
    
    // MARK: - Sleep Debt Card
    private var sleepDebtCard: some View {
        let last7 = Array(allMetrics.filter { $0.sleepHours > 0 }.prefix(7))
        let totalSleep = last7.reduce(0.0) { $0 + $1.sleepHours }
        let targetSleep = Double(last7.count) * sleepGoal
        let debt = max(0, targetSleep - totalSleep)
        let hasDebt = debt > 2
        
        return VStack(spacing: 16) {
            HStack {
                Text("Sleep Debt")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text(hasDebt ? "Behind" : "On Track")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(hasDebt ? Color(hex: "EF4444") : Color(hex: "10B981"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill((hasDebt ? Color(hex: "EF4444") : Color(hex: "10B981")).opacity(0.12)))
            }
            
            HStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text(String(format: "%.1f", debt))
                        .font(.system(size: 36, weight: .bold))
                        .foregroundColor(hasDebt ? Color(hex: "EF4444") : Color(hex: "10B981"))
                    Text("hours behind")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    debtRow("Target (7 days)", value: String(format: "%.0fh", targetSleep))
                    debtRow("Actual Sleep", value: String(format: "%.1fh", totalSleep))
                    debtRow("Daily Average", value: String(format: "%.1fh", totalSleep / max(Double(last7.count), 1)))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            
            if hasDebt {
                HStack(spacing: 10) {
                    Image(systemName: "bed.double.fill")
                        .foregroundColor(Color(hex: "8B5CF6"))
                    Text("To recover: Add \(Int(ceil(debt / 7 * 60))) minutes to each night this week")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "8B5CF6").opacity(0.08)))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func debtRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundColor(.secondary)
            Spacer()
            Text(value).font(.system(size: 12, weight: .semibold))
        }
    }
    
    // MARK: - Weekday Analysis Card
    private var weekdayAnalysisCard: some View {
        let last30 = Array(allMetrics.filter { $0.sleepHours > 0 }.prefix(30))
        var weekdayData: [Int: [Double]] = [:]
        
        for m in last30 {
            let weekday = Calendar.current.component(.weekday, from: m.date)
            if weekdayData[weekday] == nil { weekdayData[weekday] = [] }
            weekdayData[weekday]?.append(m.sleepHours)
        }
        
        let weekdayAverages: [(day: String, avg: Double)] = (1...7).map { weekday in
            let values = weekdayData[weekday] ?? []
            let avg = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
            let dayName = Calendar.current.shortWeekdaySymbols[weekday - 1]
            return (dayName, avg)
        }
        
        let bestDay = weekdayAverages.max(by: { $0.avg < $1.avg })
        let worstDay = weekdayAverages.filter { $0.avg > 0 }.min(by: { $0.avg < $1.avg })
        
        return VStack(spacing: 16) {
            Text("Sleep by Day of Week")
                .font(.system(size: 17, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
            
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(weekdayAverages, id: \.day) { data in
                    VStack(spacing: 4) {
                        let height = data.avg > 0 ? CGFloat(data.avg / 10 * 60) : 4
                        let isBest = data.day == bestDay?.day
                        let isWorst = data.day == worstDay?.day && data.avg > 0
                        
                        RoundedRectangle(cornerRadius: 4)
                            .fill(isBest ? Color(hex: "10B981") : (isWorst ? Color(hex: "EF4444") : Color(hex: "8B5CF6")))
                            .frame(height: max(height, 4))
                        
                        Text(data.day)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(isBest || isWorst ? (isBest ? Color(hex: "10B981") : Color(hex: "EF4444")) : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 70)
            
            HStack(spacing: 20) {
                if let best = bestDay, best.avg > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: "10B981"))
                        Text("Best: \(best.day) (\(String(format: "%.1fh", best.avg)))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                if let worst = worstDay, worst.avg > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: "EF4444"))
                        Text("Needs work: \(worst.day) (\(String(format: "%.1fh", worst.avg)))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    // MARK: - Sleep Insights Card
    private var sleepInsightsCard: some View {
        let insights = generateSleepInsights()
        
        return VStack(spacing: 16) {
            HStack {
                Text("Personalized Insights")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Image(systemName: "sparkles")
                    .foregroundColor(Color(hex: "8B5CF6"))
            }
            
            VStack(spacing: 12) {
                ForEach(insights, id: \.title) { insight in
                    insightRow(insight)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func insightRow(_ insight: SleepInsight) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: insight.icon)
                .font(.system(size: 16))
                .foregroundColor(insight.color)
                .frame(width: 32, height: 32)
                .background(insight.color.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            
            VStack(alignment: .leading, spacing: 4) {
                Text(insight.title)
                    .font(.system(size: 13, weight: .semibold))
                Text(insight.message)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    // MARK: - Sleep Tips Card
    private var sleepTipsCard: some View {
        let tips = generatePersonalizedTips()
        
        return VStack(alignment: .leading, spacing: 16) {
            Text("Tips for Better Sleep")
                .font(.system(size: 17, weight: .bold))
            
            VStack(spacing: 10) {
                ForEach(tips, id: \.self) { tip in
                    HStack(alignment: .top, spacing: 10) {
                        Text(tip.emoji)
                            .font(.system(size: 18))
                        Text(tip.text)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    // MARK: - Helper Functions
    
    private func formatDuration(_ hours: Double) -> String {
        let totalMinutes = Int(hours * 60)
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        if h > 0 && m > 0 {
            return "\(h)h \(m)m"
        } else if h > 0 {
            return "\(h)h"
        } else {
            return "\(m)m"
        }
    }
    
    private func formatMinutesShort(_ minutes: Double) -> String {
        let mins = Int(minutes)
        if mins >= 60 {
            return "\(mins / 60)h \(mins % 60)m"
        }
        return "\(mins)m"
    }
    
    private func dayAbbr(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return String(formatter.string(from: date).prefix(3))
    }
    
    private func sleepScoreLabel(_ score: Int) -> String {
        switch score {
        case 85...100: return "Excellent"
        case 70..<85: return "Good"
        case 50..<70: return "Fair"
        default: return "Poor"
        }
    }
    
    private func sleepScoreColor(_ score: Int) -> Color {
        switch score {
        case 85...100: return Color(hex: "10B981")
        case 70..<85: return Color(hex: "3B82F6")
        case 50..<70: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }
    
    private func calculateVariance(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.map { pow($0 - mean, 2) }.reduce(0, +) / Double(values.count)
        return sqrt(variance)
    }
    
    private struct SleepInsight: Hashable {
        let icon: String
        let title: String
        let message: String
        let color: Color
    }
    
    private func generateSleepInsights() -> [SleepInsight] {
        var insights: [SleepInsight] = []
        
        if let m = metrics {
            // Efficiency insight
            if m.sleepEfficiency < 85 {
                insights.append(SleepInsight(
                    icon: "chart.pie.fill",
                    title: "Low Sleep Efficiency",
                    message: "You're spending \(Int(100 - m.sleepEfficiency))% of your time in bed awake. Try going to bed only when sleepy.",
                    color: Color(hex: "F59E0B")
                ))
            }
            
            // Deep sleep insight
            if m.deepSleepPercent < 15 {
                insights.append(SleepInsight(
                    icon: "waveform.path.ecg",
                    title: "Low Deep Sleep",
                    message: "Deep sleep is crucial for physical recovery. Exercise regularly and avoid alcohol before bed.",
                    color: Color(hex: "3B82F6")
                ))
            }
            
            // REM insight
            if m.remSleepPercent < 18 {
                insights.append(SleepInsight(
                    icon: "brain.head.profile",
                    title: "Low REM Sleep",
                    message: "REM sleep supports memory and learning. Maintain a consistent sleep schedule to improve REM.",
                    color: Color(hex: "8B5CF6")
                ))
            }
            
            // Duration insight
            if m.sleepHours < 7 {
                insights.append(SleepInsight(
                    icon: "clock.fill",
                    title: "Sleep Duration",
                    message: "You got \(String(format: "%.1f", m.sleepHours)) hours. Adults need 7-9 hours. Try going to bed \(Int((7 - m.sleepHours) * 60)) minutes earlier.",
                    color: Color(hex: "EF4444")
                ))
            }
            
            // Awake time insight
            if m.awakeTime > 0.5 {
                insights.append(SleepInsight(
                    icon: "eye.fill",
                    title: "Frequent Waking",
                    message: "You spent \(Int(m.awakeTime * 60)) minutes awake. Limit fluids and keep your room cool and dark.",
                    color: Color(hex: "F59E0B")
                ))
            }
        }
        
        if insights.isEmpty {
            insights.append(SleepInsight(
                icon: "checkmark.seal.fill",
                title: "Great Sleep!",
                message: "Your sleep metrics look healthy. Keep up your good sleep habits!",
                color: Color(hex: "10B981")
            ))
        }
        
        return Array(insights.prefix(4))
    }
    
    private struct SleepTip: Hashable {
        let emoji: String
        let text: String
    }
    
    private func generatePersonalizedTips() -> [SleepTip] {
        var tips: [SleepTip] = []
        
        if let m = metrics {
            if m.sleepOnsetLatency > 20 {
                tips.append(SleepTip(emoji: "🧘", text: "Try relaxation techniques before bed - you're taking \(Int(m.sleepOnsetLatency)) min to fall asleep"))
            }
            if m.awakeTime > 0.5 {
                tips.append(SleepTip(emoji: "🚰", text: "Limit fluids 2 hours before bed to reduce nighttime waking"))
            }
            if m.deepSleepPercent < 15 {
                tips.append(SleepTip(emoji: "🏃", text: "Regular exercise (not before bed) can increase deep sleep"))
            }
        }
        
        // General tips
        tips.append(SleepTip(emoji: "🌡️", text: "Keep your bedroom cool (65-68°F / 18-20°C)"))
        tips.append(SleepTip(emoji: "📵", text: "Put away screens 1 hour before bed"))
        tips.append(SleepTip(emoji: "☕", text: "Avoid caffeine after 2 PM"))
        tips.append(SleepTip(emoji: "🌙", text: "Stick to consistent sleep and wake times"))
        tips.append(SleepTip(emoji: "🍷", text: "Avoid alcohol close to bedtime - it fragments sleep"))
        
        return Array(tips.prefix(5))
    }
}

// MARK: - Vitals Detail Sheet
struct VitalsDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let metrics: HealthMetrics?
    let allMetrics: [HealthMetrics]
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 20) {
                        if let m = metrics {
                            vitalsOverviewCard(m)
                            vitalDetailCard("Blood Oxygen", value: m.bloodOxygen, unit: "%", icon: "drop.fill", color: Color(hex: "3B82F6"), normalRange: "95-100%")
                            vitalDetailCard("Respiratory Rate", value: m.respiratoryRate, unit: "rpm", icon: "wind", color: Color(hex: "06B6D4"), normalRange: "12-20 rpm")
                            vitalDetailCard("VO₂ Max", value: m.vo2Max, unit: "ml/kg/min", icon: "lungs.fill", color: Color(hex: "10B981"), normalRange: "varies by age")
                        }
                        weeklyVitalsTrend
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Vitals Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(Color(hex: "3B82F6"))
                }
            }
        }
    }
    
    private func vitalsOverviewCard(_ m: HealthMetrics) -> some View {
        VStack(spacing: 16) {
            Text("Today's Vitals")
                .font(.system(size: 17, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                vitalTile("SpO₂", value: m.bloodOxygen > 0 ? "\(Int(m.bloodOxygen))%" : "—", color: Color(hex: "3B82F6"))
                vitalTile("Resp", value: m.respiratoryRate > 0 ? "\(Int(m.respiratoryRate))" : "—", color: Color(hex: "06B6D4"))
                vitalTile("VO₂", value: m.vo2Max > 0 ? String(format: "%.0f", m.vo2Max) : "—", color: Color(hex: "10B981"))
                vitalTile("Recovery", value: m.recoveryScore > 0 ? "\(Int(m.recoveryScore))" : "—", color: Color(hex: "8B5CF6"))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func vitalTile(_ label: String, value: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.08)))
    }
    
    private func vitalDetailCard(_ title: String, value: Double, unit: String, icon: String, color: Color, normalRange: String) -> some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                Spacer()
            }
            
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value > 0 ? String(format: "%.0f", value) : "—")
                    .font(.system(size: 32, weight: .bold))
                Text(unit)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
            }
            
            HStack {
                Text("Normal range: \(normalRange)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private var weeklyVitalsTrend: some View {
        let last7 = Array(allMetrics.prefix(7))
        
        return VStack(spacing: 16) {
            Text("7-Day Recovery Trend")
                .font(.system(size: 17, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
            
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(last7.reversed(), id: \.id) { m in
                    VStack(spacing: 4) {
                        let height = CGFloat(m.recoveryScore / 100 * 80)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(m.recoveryScore >= 70 ? Color(hex: "10B981") : Color(hex: "10B981").opacity(0.4))
                            .frame(height: max(height, 4))
                        Text(dayAbbr(m.date)).font(.system(size: 9)).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 100)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func dayAbbr(_ date: Date) -> String {
        String(DateFormatter().weekdaySymbols[Calendar.current.component(.weekday, from: date) - 1].prefix(1))
    }
}

// MARK: - Health Score Detail Sheet
struct HealthScoreDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let sleepScore: Int
    let recoveryScore: Int
    let strainScore: Double
    let metrics: HealthMetrics?
    let allMetrics: [HealthMetrics]

    // Healthspan (optional)
    var healthAge: Double? = nil
    var chronologicalAge: Int = 0
    var healthAgeDelta: Double = 0
    var paceOfAging: Double = 1.0
    var cardiovascularAge: Double = 0
    var bodyCompAgeDelta: Double = 0
    var sleepRecoveryAgeDelta: Double = 0
    var activityAgeDelta: Double = 0

    // MARK: - Colors (match the triple ring card)

    private var sleepColor: Color {
        switch sleepScore {
        case 85...100: return Color(hex: "7DB4F0")
        case 70...84:  return Color(hex: "8BADD4")
        case 50...69:  return Color(hex: "A0A8B8")
        default:       return Color(hex: "6B7280")
        }
    }

    private var recoveryColor: Color {
        switch recoveryScore {
        case 67...100: return Color(hex: "00D26A")
        case 34...66:  return Color(hex: "F5A623")
        default:       return Color(hex: "EF4444")
        }
    }

    private var strainColor: Color {
        switch strainScore {
        case 14.1...21.0: return Color(hex: "3B82F6")
        case 10.1...14.0: return Color(hex: "60A5FA")
        case 5.1...10.0:  return Color(hex: "93C5FD")
        default:          return Color(hex: "BFDBFE")
        }
    }

    // MARK: - Labels

    private var sleepLabel: String {
        switch sleepScore {
        case 85...100: return "Optimal"
        case 70...84:  return "Adequate"
        case 50...69:  return "Fair"
        default:       return "Poor"
        }
    }

    private var recoveryLabel: String {
        switch recoveryScore {
        case 67...100: return "Green"
        case 34...66:  return "Yellow"
        default:       return "Red"
        }
    }

    private var strainLabel: String {
        switch strainScore {
        case 18.1...21.0: return "All Out"
        case 14.1...18.0: return "Overreaching"
        case 10.1...14.0: return "Strenuous"
        case 5.1...10.0:  return "Moderate"
        default:          return "Light"
        }
    }

    // MARK: - Sleep detail metrics

    private var sleepHours: Double { metrics?.sleepHours ?? 0 }
    private var deepPercent: Double { metrics?.deepSleepPercent ?? 0 }
    private var remPercent: Double { metrics?.remSleepPercent ?? 0 }
    private var lightPercent: Double { metrics?.lightSleepPercent ?? 0 }
    private var sleepEfficiency: Double { metrics?.sleepEfficiency ?? 0 }

    // MARK: - Recovery detail metrics

    private var restingHR: Int { Int(metrics?.restingHeartRate ?? 0) }
    private var hrv: Double { metrics?.hrv ?? 0 }
    private var bloodOxygen: Double { metrics?.bloodOxygen ?? 0 }
    private var respiratoryRate: Double { metrics?.respiratoryRate ?? 0 }

    // MARK: - Strain detail metrics

    private var activeCalories: Int { Int(metrics?.activeCalories ?? 0) }
    private var activeMinutes: Int { Int(metrics?.activeMinutes ?? 0) }
    private var steps: Int { Int(metrics?.stepCount ?? 0) }
    private var workoutCount: Int { Int(metrics?.workoutCount ?? 0) }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        heroRingsRow

                        if healthAge != nil {
                            healthspanCard
                        }

                        sleepDetailCard
                        recoveryDetailCard
                        strainDetailCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Daily Overview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(recoveryColor)
                }
            }
        }
    }

    // MARK: - Hero Rings Row

    private var heroRingsRow: some View {
        HStack(spacing: 0) {
            heroRing(value: Double(sleepScore), max: 100, text: "\(sleepScore)%", label: "SLEEP", color: sleepColor)
                .frame(maxWidth: .infinity)
            heroRing(value: Double(recoveryScore), max: 100, text: "\(recoveryScore)%", label: "RECOVERY", color: recoveryColor)
                .frame(maxWidth: .infinity)
            heroRing(value: strainScore, max: 21, text: String(format: "%.1f", strainScore), label: "STRAIN", color: strainColor)
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 28)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    @ViewBuilder
    private func heroRing(value: Double, max: Double, text: String, label: String, color: Color) -> some View {
        let progress = max > 0 ? min(value / max, 1.0) : 0
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.15), lineWidth: 10)
                    .frame(width: 88, height: 88)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .frame(width: 88, height: 88)
                    .rotationEffect(.degrees(-90))
                Text(text)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
        }
    }

    // MARK: - Healthspan Card

    private var ageColor: Color {
        healthAgeDelta <= -3 ? Color(hex: "10B981") :
        healthAgeDelta <= 0 ? Color(hex: "00D26A") :
        healthAgeDelta <= 3 ? Color(hex: "F59E0B") :
        Color(hex: "EF4444")
    }

    private var paceColor: Color {
        paceOfAging <= 0.95 ? Color(hex: "10B981") :
        paceOfAging <= 1.05 ? Color(hex: "F59E0B") :
        Color(hex: "EF4444")
    }

    private var healthspanCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(ageColor)
                    .frame(width: 30, height: 30)
                    .background(ageColor.opacity(0.15))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Healthspan")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                    let absDelta = abs(healthAgeDelta)
                    let direction = healthAgeDelta < -0.1 ? "younger" : (healthAgeDelta > 0.1 ? "older" : "on track")
                    let label = absDelta > 0.1
                        ? String(format: "%.1f years %@", absDelta, direction)
                        : "Right on track"
                    Text(label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(ageColor)
                }

                Spacer()

                // Health age hero number
                if let age = healthAge {
                    Text(String(format: "%.1f", age))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(ageColor)
                }
            }

            Text("Your biological age based on cardiovascular fitness, body composition, sleep quality, and activity levels compared to your chronological age of \(chronologicalAge).")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.55) : Color(hex: "6B6B6B"))
                .lineSpacing(3)

            // Pace of Aging gauge
            VStack(spacing: 8) {
                HStack {
                    Text("PACE OF AGING")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                    Spacer()
                    Text(String(format: "%.1fx", paceOfAging))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(paceColor)
                }

                GeometryReader { geo in
                    let width = geo.size.width
                    let normalized = (paceOfAging - 0.7) / 0.6
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "10B981").opacity(0.25), Color(hex: "F59E0B").opacity(0.25), Color(hex: "EF4444").opacity(0.25)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 6)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 14, height: 14)
                            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                            .offset(x: max(0, min(width - 14, width * max(0, min(1, normalized)) - 7)))
                    }
                }
                .frame(height: 14)

                HStack {
                    Text("Slow")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(Color(hex: "10B981").opacity(0.7))
                    Spacer()
                    Text("1.0x")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.25) : Color(hex: "9CA3AF"))
                    Spacer()
                    Text("Fast")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(Color(hex: "EF4444").opacity(0.7))
                }
            }

            Divider().opacity(0.3)

            // Component breakdown
            VStack(spacing: 10) {
                detailMetricRow(icon: "heart.fill", label: "Cardiovascular", value: String(format: "%.1f yr", cardiovascularAge), color: Color(hex: "EF4444"))
                detailMetricRow(icon: "figure.arms.open", label: "Body Composition", value: String(format: "%+.1f yr", bodyCompAgeDelta), color: Color(hex: "F59E0B"))
                detailMetricRow(icon: "moon.fill", label: "Sleep & Recovery", value: String(format: "%+.1f yr", sleepRecoveryAgeDelta), color: Color(hex: "8B5CF6"))
                detailMetricRow(icon: "flame.fill", label: "Activity", value: String(format: "%+.1f yr", activityAgeDelta), color: Color(hex: "10B981"))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Sleep Detail Card

    private var sleepDetailCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(sleepColor)
                    .frame(width: 30, height: 30)
                    .background(sleepColor.opacity(0.15))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Sleep")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text(sleepLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(sleepColor)
                }

                Spacer()

                Text("\(sleepScore)%")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(sleepColor)
            }

            Text("Based on sleep duration, sleep stages, and efficiency. A score above 85% means you got the restorative sleep your body needed.")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.55) : Color(hex: "6B6B6B"))
                .lineSpacing(3)

            Divider().opacity(0.3)

            VStack(spacing: 10) {
                detailMetricRow(icon: "bed.double.fill", label: "Duration", value: formatSleepDuration(sleepHours), color: sleepColor)
                detailMetricRow(icon: "brain.head.profile", label: "Deep Sleep", value: String(format: "%.0f%%", deepPercent), color: Color(hex: "3B82F6"))
                detailMetricRow(icon: "sparkles", label: "REM Sleep", value: String(format: "%.0f%%", remPercent), color: Color(hex: "8B5CF6"))
                detailMetricRow(icon: "cloud.moon.fill", label: "Light Sleep", value: String(format: "%.0f%%", lightPercent), color: Color(hex: "06B6D4"))
                detailMetricRow(icon: "gauge.with.dots.needle.33percent", label: "Efficiency", value: String(format: "%.0f%%", sleepEfficiency), color: sleepColor)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Recovery Detail Card

    private var recoveryDetailCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.heart.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(recoveryColor)
                    .frame(width: 30, height: 30)
                    .background(recoveryColor.opacity(0.15))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Recovery")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text(recoveryLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(recoveryColor)
                }

                Spacer()

                Text("\(recoveryScore)%")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(recoveryColor)
            }

            Text("Measures how prepared your body is to take on strain. Based on HRV, resting heart rate, sleep quality, and blood oxygen. Green means you're ready to push hard.")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.55) : Color(hex: "6B6B6B"))
                .lineSpacing(3)

            Divider().opacity(0.3)

            VStack(spacing: 10) {
                detailMetricRow(icon: "waveform.path.ecg", label: "HRV", value: String(format: "%.0f ms", hrv), color: Color(hex: "8B5CF6"))
                detailMetricRow(icon: "heart.fill", label: "Resting HR", value: "\(restingHR) bpm", color: Color(hex: "EF4444"))
                if bloodOxygen > 0 {
                    detailMetricRow(icon: "drop.fill", label: "Blood Oxygen", value: String(format: "%.0f%%", bloodOxygen), color: Color(hex: "06B6D4"))
                }
                if respiratoryRate > 0 {
                    detailMetricRow(icon: "lungs.fill", label: "Respiratory Rate", value: String(format: "%.1f rpm", respiratoryRate), color: Color(hex: "14B8A6"))
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Strain Detail Card

    private var strainDetailCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(strainColor)
                    .frame(width: 30, height: 30)
                    .background(strainColor.opacity(0.15))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Strain")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text(strainLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(strainColor)
                }

                Spacer()

                Text(String(format: "%.1f", strainScore))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(strainColor)
            }

            Text("Tracks cardiovascular load on a 0–21 scale. Calculated from activity intensity, workout effort, and heart rate elevation. Higher strain needs more recovery.")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.55) : Color(hex: "6B6B6B"))
                .lineSpacing(3)

            Divider().opacity(0.3)

            // Strain scale bar
            strainScaleBar

            VStack(spacing: 10) {
                detailMetricRow(icon: "flame.fill", label: "Active Calories", value: "\(activeCalories) cal", color: Color(hex: "FF6B6B"))
                detailMetricRow(icon: "timer", label: "Active Minutes", value: "\(activeMinutes) min", color: Color(hex: "F59E0B"))
                detailMetricRow(icon: "figure.walk", label: "Steps", value: formatNumber(steps), color: Color(hex: "3B82F6"))
                if workoutCount > 0 {
                    detailMetricRow(icon: "figure.run", label: "Workouts", value: "\(workoutCount)", color: Color(hex: "10B981"))
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Strain Scale Bar

    private var strainScaleBar: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    // Background gradient bar
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "BFDBFE"), Color(hex: "93C5FD"), Color(hex: "60A5FA"), Color(hex: "3B82F6")],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 8)

                    // Current position indicator
                    let position = min(strainScore / 21.0, 1.0) * width
                    Circle()
                        .fill(Color.white)
                        .frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                        .offset(x: max(0, position - 7))
                }
            }
            .frame(height: 14)

            HStack {
                Text("0").font(.system(size: 10, weight: .medium)).foregroundColor(.secondary)
                Spacer()
                Text("10.5").font(.system(size: 10, weight: .medium)).foregroundColor(.secondary)
                Spacer()
                Text("21").font(.system(size: 10, weight: .medium)).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Helpers

    @ViewBuilder
    private func detailMetricRow(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))

            Spacer()

            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
        .padding(.vertical, 4)
    }

    private func formatSleepDuration(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h 0m" }
        return "\(m)m"
    }

    private func formatNumber(_ num: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: num)) ?? "\(num)"
    }
}

// MARK: - Health Age Detail Sheet
struct HealthAgeDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let healthAge: Double
    let chronologicalAge: Int
    let cardiovascularAge: Double
    let paceOfAging: Double
    let healthAgeDelta: Double
    let bodyCompAgeDelta: Double
    let sleepRecoveryAgeDelta: Double
    let activityAgeDelta: Double
    let metrics: HealthMetrics?
    let allMetrics: [HealthMetrics]

    // MARK: - Colors

    private var primaryColor: Color {
        switch healthAgeDelta {
        case ...(-3): return Color(hex: "10B981")
        case ...0:    return Color(hex: "3B82F6")
        case ...3:    return Color(hex: "F59E0B")
        default:      return Color(hex: "EF4444")
        }
    }

    private var paceColor: Color {
        paceOfAging <= 0.95 ? Color(hex: "10B981") : paceOfAging <= 1.05 ? Color(hex: "F59E0B") : Color(hex: "EF4444")
    }

    // MARK: - Metric helpers

    private var vo2Max: Double { metrics?.vo2Max ?? 0 }
    private var restingHR: Int { Int(metrics?.restingHeartRate ?? 0) }
    private var hrv: Double { metrics?.hrv ?? 0 }
    private var bloodOxygen: Double { metrics?.bloodOxygen ?? 0 }
    private var bmi: Double { metrics?.bodyMassIndex ?? 0 }
    private var bodyFat: Double { metrics?.bodyFatPercentage ?? 0 }
    private var sleepHours: Double { metrics?.sleepHours ?? 0 }
    private var sleepEfficiency: Double { metrics?.sleepEfficiency ?? 0 }
    private var deepSleep: Double { metrics?.deepSleepPercent ?? 0 }
    private var recoveryScore: Double { metrics?.recoveryScore ?? 0 }
    private var activeMinutes: Int { Int(metrics?.activeMinutes ?? 0) }
    private var steps: Int { Int(metrics?.stepCount ?? 0) }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        heroSection
                        paceOfAgingCard
                        cardiovascularCard
                        haBodyCompositionCard
                        sleepRecoveryCard
                        haActivityCard
                        insightsCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Health Age")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(primaryColor)
                }
            }
        }
    }

    // MARK: - Hero Section

    private var heroSection: some View {
        VStack(spacing: 20) {
            let ringProgress = chronologicalAge > 0 && healthAge > 0 ? min(Double(chronologicalAge) / healthAge, 1.5) : 1.0
            ZStack {
                Circle()
                    .stroke(primaryColor.opacity(0.12), lineWidth: 16)
                    .frame(width: 160, height: 160)

                Circle()
                    .trim(from: 0, to: min(ringProgress, 1.0))
                    .stroke(
                        AngularGradient(
                            colors: [primaryColor.opacity(0.4), primaryColor],
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(-90 + 360 * min(ringProgress, 1.0))
                        ),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .frame(width: 160, height: 160)
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 2) {
                    Text(String(format: "%.1f", healthAge))
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("HEALTH AGE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.0)
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
            }

            let absDelta = abs(healthAgeDelta)
            let direction = healthAgeDelta < -0.1 ? "younger" : (healthAgeDelta > 0.1 ? "older" : "on track")
            let badgeText = absDelta > 0.1
                ? String(format: "%.1f years %@", absDelta, direction)
                : "Right on track"

            Text(badgeText)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(primaryColor)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(primaryColor.opacity(0.12))
                .clipShape(Capsule())

            Text("Chronological age: \(chronologicalAge)")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }

    // MARK: - Pace of Aging

    private var paceOfAgingCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Pace of Aging")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Spacer()
                Text(String(format: "%.1fx", paceOfAging))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(paceColor)
            }

            GeometryReader { geo in
                let width = geo.size.width
                let normalized = (paceOfAging - 0.7) / 0.6
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(0..<30, id: \.self) { i in
                            let tickNorm = Double(i) / 29.0
                            let tickColor = tickNorm < 0.4 ? Color(hex: "10B981") : tickNorm < 0.7 ? Color(hex: "F59E0B") : Color(hex: "EF4444")
                            RoundedRectangle(cornerRadius: 1)
                                .fill(tickColor.opacity(0.3))
                                .frame(width: 3, height: 16)
                            if i < 29 { Spacer(minLength: 0) }
                        }
                    }

                    Circle()
                        .fill(Color.white)
                        .frame(width: 18, height: 18)
                        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                        .overlay(Circle().fill(paceColor).frame(width: 10, height: 10))
                        .offset(x: max(0, min(width - 18, width * max(0, min(1, normalized)) - 9)))
                }
            }
            .frame(height: 18)

            HStack {
                HStack(spacing: 4) {
                    Circle().fill(Color(hex: "10B981")).frame(width: 6, height: 6)
                    Text("Slow").font(.system(size: 10, weight: .semibold)).foregroundColor(Color(hex: "10B981"))
                }
                Spacer()
                Text("1.0x").font(.system(size: 10, weight: .bold)).foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                Spacer()
                HStack(spacing: 4) {
                    Text("Fast").font(.system(size: 10, weight: .semibold)).foregroundColor(Color(hex: "EF4444"))
                    Circle().fill(Color(hex: "EF4444")).frame(width: 6, height: 6)
                }
            }

            let paceDescription: String = {
                if paceOfAging <= 0.85 {
                    return "Your biological clock is ticking significantly slower than average. Your habits are adding years to your life."
                } else if paceOfAging <= 0.95 {
                    return "You're aging slower than real time. Keep up your current routines to maintain this advantage."
                } else if paceOfAging <= 1.05 {
                    return "You're aging at a steady, normal pace. Small improvements in sleep or activity could slow things down."
                } else {
                    return "Your pace of aging is elevated. Focus on recovery, sleep quality, and cardiovascular fitness to reverse this trend."
                }
            }()

            Text(paceDescription)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.55) : Color(hex: "6B6B6B"))
                .lineSpacing(3)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Cardiovascular Age

    private var cardiovascularCard: some View {
        let cardioColor = cardiovascularAge < Double(chronologicalAge) - 2 ? Color(hex: "10B981") :
                          cardiovascularAge <= Double(chronologicalAge) + 2 ? Color(hex: "3B82F6") :
                          Color(hex: "EF4444")
        let cardioDelta = cardiovascularAge - Double(chronologicalAge)

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "heart.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(cardioColor)
                    .frame(width: 32, height: 32)
                    .background(cardioColor.opacity(0.12))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Cardiovascular Age")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text(abs(cardioDelta) > 0.5 ? String(format: "%.0f yrs %@", abs(cardioDelta), cardioDelta < 0 ? "younger" : "older") : "On par")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(cardioColor)
                }

                Spacer()

                Text(String(format: "%.0f", cardiovascularAge))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(cardioColor)
            }

            Text("Your heart and lungs' biological age based on aerobic fitness, heart rate variability, resting heart rate, and blood oxygen levels.")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.55) : Color(hex: "6B6B6B"))
                .lineSpacing(3)

            Divider().opacity(0.3)

            VStack(spacing: 10) {
                haMetricRow(icon: "lungs.fill", label: "VO2 Max", value: vo2Max > 0 ? String(format: "%.1f ml/kg/min", vo2Max) : "—", quality: vo2Quality, color: Color(hex: "3B82F6"))
                haMetricRow(icon: "heart.fill", label: "Resting HR", value: restingHR > 0 ? "\(restingHR) bpm" : "—", quality: rhrQuality, color: Color(hex: "EF4444"))
                haMetricRow(icon: "waveform.path.ecg", label: "HRV", value: hrv > 0 ? String(format: "%.0f ms", hrv) : "—", quality: hrvQuality, color: Color(hex: "8B5CF6"))
                haMetricRow(icon: "drop.fill", label: "Blood Oxygen", value: bloodOxygen > 0 ? String(format: "%.0f%%", bloodOxygen) : "—", quality: spo2Quality, color: Color(hex: "06B6D4"))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Body Composition

    private var haBodyCompositionCard: some View {
        let delta = bodyCompAgeDelta
        let bcColor = delta < 0 ? Color(hex: "10B981") : delta == 0 ? Color(hex: "3B82F6") : Color(hex: "F59E0B")

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "figure.arms.open")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(bcColor)
                    .frame(width: 32, height: 32)
                    .background(bcColor.opacity(0.12))
                    .clipShape(Circle())

                Text("Body Composition")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                haImpactBadge(delta: delta)
            }

            VStack(spacing: 10) {
                haMetricRow(icon: "scalemass.fill", label: "BMI", value: bmi > 0 ? String(format: "%.1f", bmi) : "—", quality: bmiQuality, color: Color(hex: "F59E0B"))
                haMetricRow(icon: "percent", label: "Body Fat", value: bodyFat > 0 ? String(format: "%.1f%%", bodyFat) : "—", quality: bodyFatQuality, color: Color(hex: "FF6B6B"))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Sleep & Recovery

    private var sleepRecoveryCard: some View {
        let delta = sleepRecoveryAgeDelta
        let srColor = delta < 0 ? Color(hex: "10B981") : delta == 0 ? Color(hex: "3B82F6") : Color(hex: "F59E0B")

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(srColor)
                    .frame(width: 32, height: 32)
                    .background(srColor.opacity(0.12))
                    .clipShape(Circle())

                Text("Sleep & Recovery")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                haImpactBadge(delta: delta)
            }

            VStack(spacing: 10) {
                haMetricRow(icon: "bed.double.fill", label: "Sleep Duration", value: sleepHours > 0 ? haFormatSleep(sleepHours) : "—", quality: sleepDurationQuality, color: Color(hex: "8B5CF6"))
                haMetricRow(icon: "gauge.with.dots.needle.33percent", label: "Efficiency", value: sleepEfficiency > 0 ? String(format: "%.0f%%", sleepEfficiency) : "—", quality: sleepEfficiencyQuality, color: Color(hex: "7DB4F0"))
                haMetricRow(icon: "brain.head.profile", label: "Deep Sleep", value: deepSleep > 0 ? String(format: "%.0f%%", deepSleep) : "—", quality: deepSleepQuality, color: Color(hex: "3B82F6"))
                haMetricRow(icon: "bolt.heart.fill", label: "Recovery", value: recoveryScore > 0 ? String(format: "%.0f%%", recoveryScore) : "—", quality: recoveryQuality, color: Color(hex: "10B981"))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Activity

    private var haActivityCard: some View {
        let delta = activityAgeDelta
        let aColor = delta < 0 ? Color(hex: "10B981") : delta == 0 ? Color(hex: "3B82F6") : Color(hex: "F59E0B")

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "figure.run")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(aColor)
                    .frame(width: 32, height: 32)
                    .background(aColor.opacity(0.12))
                    .clipShape(Circle())

                Text("Activity")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

                Spacer()

                haImpactBadge(delta: delta)
            }

            VStack(spacing: 10) {
                haMetricRow(icon: "timer", label: "Active Minutes", value: "\(activeMinutes) min", quality: activeMinQuality, color: Color(hex: "F59E0B"))
                haMetricRow(icon: "figure.walk", label: "Steps", value: haFormatNumber(steps), quality: stepsQuality, color: Color(hex: "3B82F6"))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Insights

    private var insightsCard: some View {
        let title: String
        let summary: String

        if healthAgeDelta <= -5 {
            title = "Exceptional Shape"
            summary = "Your Health Age is significantly younger than your chronological age. Your cardiovascular fitness, recovery, and lifestyle habits are all contributing to slower biological aging."
        } else if healthAgeDelta <= -2 {
            title = "Steady and Healthy"
            summary = "You're aging slower than average. Your vitals and lifestyle choices are keeping your biological age below your real age."
        } else if healthAgeDelta <= 2 {
            title = "On Track"
            summary = "Your Health Age is close to your chronological age. You have a solid foundation — small improvements can shift the balance in your favor."
        } else {
            title = "Room to Improve"
            summary = "Your biological age is running ahead of your chronological age. Focusing on your weakest areas can meaningfully bring it down."
        }

        return VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))

            Text(summary)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                .lineSpacing(3)

            Divider().opacity(0.3)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: "F59E0B"))
                    .frame(width: 24, height: 24)
                    .background(Color(hex: "F59E0B").opacity(0.12))
                    .clipShape(Circle())

                Text(haBestTip)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    .lineSpacing(2)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }

    // MARK: - Quality Ratings

    private var vo2Quality: String {
        guard vo2Max > 0 else { return "" }
        let expected = max(25, 50.0 - Double(max(0, chronologicalAge - 25)) * 0.4)
        let ratio = vo2Max / expected
        if ratio >= 1.15 { return "Excellent" } else if ratio >= 1.0 { return "Good" } else if ratio >= 0.85 { return "Average" } else { return "Below Avg" }
    }
    private var rhrQuality: String {
        guard restingHR > 0 else { return "" }
        if restingHR < 60 { return "Excellent" } else if restingHR < 70 { return "Good" } else if restingHR < 80 { return "Average" } else { return "Elevated" }
    }
    private var hrvQuality: String {
        guard hrv > 0 else { return "" }
        let expected = max(20, 70.0 - Double(max(0, chronologicalAge - 20)))
        if hrv > expected * 1.1 { return "Excellent" } else if hrv > expected * 0.9 { return "Good" } else if hrv > expected * 0.7 { return "Average" } else { return "Low" }
    }
    private var spo2Quality: String {
        guard bloodOxygen > 0 else { return "" }
        if bloodOxygen >= 98 { return "Excellent" } else if bloodOxygen >= 96 { return "Good" } else if bloodOxygen >= 94 { return "Average" } else { return "Low" }
    }
    private var bmiQuality: String {
        guard bmi > 0 else { return "" }
        if bmi >= 18.5 && bmi < 25 { return "Normal" } else if bmi >= 25 && bmi < 30 { return "Overweight" } else if bmi >= 30 { return "Obese" } else { return "Underweight" }
    }
    private var bodyFatQuality: String {
        guard bodyFat > 0 else { return "" }
        if bodyFat < 15 { return "Athletic" } else if bodyFat < 20 { return "Fit" } else if bodyFat < 25 { return "Average" } else { return "Above Avg" }
    }
    private var sleepDurationQuality: String {
        guard sleepHours > 0 else { return "" }
        if sleepHours >= 7 && sleepHours <= 9 { return "Optimal" } else if sleepHours >= 6 { return "Fair" } else { return "Poor" }
    }
    private var sleepEfficiencyQuality: String {
        guard sleepEfficiency > 0 else { return "" }
        if sleepEfficiency > 90 { return "Excellent" } else if sleepEfficiency > 85 { return "Good" } else { return "Below Avg" }
    }
    private var deepSleepQuality: String {
        guard deepSleep > 0 else { return "" }
        if deepSleep > 20 { return "Excellent" } else if deepSleep > 15 { return "Good" } else { return "Low" }
    }
    private var recoveryQuality: String {
        guard recoveryScore > 0 else { return "" }
        if recoveryScore > 80 { return "Green" } else if recoveryScore > 60 { return "Yellow" } else { return "Red" }
    }
    private var activeMinQuality: String {
        if activeMinutes > 60 { return "Excellent" } else if activeMinutes > 30 { return "Good" } else if activeMinutes > 15 { return "Fair" } else { return "Low" }
    }
    private var stepsQuality: String {
        if steps > 10000 { return "Excellent" } else if steps > 7000 { return "Good" } else { return "Below Avg" }
    }

    private var haBestTip: String {
        let categories: [(String, Double)] = [
            ("cardio", cardiovascularAge - Double(chronologicalAge)),
            ("body", bodyCompAgeDelta),
            ("sleep", sleepRecoveryAgeDelta),
            ("activity", activityAgeDelta)
        ]
        let worst = categories.max(by: { $0.1 < $1.1 })?.0 ?? "cardio"

        switch worst {
        case "cardio": return "Boost your VO2 Max with zone 2 cardio — sustained efforts at a conversational pace, 3-4 times per week."
        case "body": return "Small changes in nutrition and consistent strength training can improve your body composition over time."
        case "sleep": return "Prioritize 7-9 hours of sleep with a consistent bedtime. Limit screens 1 hour before bed."
        case "activity": return "Aim for at least 30 active minutes daily. Even brisk walks count toward reducing your biological age."
        default: return "Continue your current habits and focus on consistency across all areas."
        }
    }

    // MARK: - Reusable Components

    @ViewBuilder
    private func haMetricRow(icon: String, label: String, value: String, quality: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))

            Spacer()

            if !quality.isEmpty {
                let qColor = haQualityColor(quality)
                Text(quality)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(qColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(qColor.opacity(0.12))
                    .clipShape(Capsule())
            }

            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                .frame(minWidth: 60, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }

    private func haImpactBadge(delta: Double) -> some View {
        let text = delta < -0.5 ? String(format: "%.0f yrs", delta)
                 : delta > 0.5 ? String(format: "+%.0f yrs", delta)
                 : "Neutral"
        let color = delta < -0.5 ? Color(hex: "10B981")
                  : delta > 0.5 ? Color(hex: "EF4444")
                  : Color(hex: "3B82F6")

        return Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }

    private func haQualityColor(_ quality: String) -> Color {
        switch quality {
        case "Excellent", "Optimal", "Athletic", "Green": return Color(hex: "10B981")
        case "Good", "Fit", "Normal": return Color(hex: "3B82F6")
        case "Average", "Fair", "Yellow", "Overweight": return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }

    private func haFormatSleep(_ hours: Double) -> String {
        let h = Int(hours)
        let m = Int((hours - Double(h)) * 60)
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h 0m" }
        return "\(m)m"
    }

    private func haFormatNumber(_ num: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: num)) ?? "\(num)"
    }
}

// MARK: - Activity Detail Sheet (Enhanced Pro Version)
struct ActivityDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var userProfile = UserProfileManager.shared
    
    let metrics: HealthMetrics?
    let allMetrics: [HealthMetrics]
    let workouts: [WorkoutLog]
    
    @State private var selectedWorkout: WorkoutLog?
    @State private var selectedTimeRange: TimeRange = .week
    @State private var selectedActivityHourIndex: Int? = nil
    
    enum TimeRange: String, CaseIterable {
        case week = "7D"
        case month = "30D"
    }
    
    // Goal calculations
    private var stepGoal: Int { userProfile.dailyStepGoal }
    private var calorieGoal: Int { Int(userProfile.dailyCalorieGoal) }
    private var activeMinuteGoal: Int { 30 }
    private var distanceGoal: Double { 5.0 }
    
    private var steps: Int { Int(metrics?.stepCount ?? 0) }
    private var calories: Int { Int(metrics?.activeCalories ?? 0) }
    private var activeMin: Int { Int(metrics?.activeMinutes ?? 0) }
    private var distance: Double { metrics?.totalDistance ?? 0 }
    
    // Calculate streak
    private var currentStreak: Int {
        var streak = 0
        let sortedMetrics = allMetrics.sorted { $0.date > $1.date }
        
        for (index, m) in sortedMetrics.enumerated() {
            if index == 0 && !Calendar.current.isDateInToday(m.date) {
                break
            }
            if m.stepCount >= Int64(stepGoal) {
                streak += 1
            } else if index > 0 {
                break
            }
        }
        return streak
    }
    
    // Personal records
    private var personalRecords: (steps: (value: Int, date: Date?), calories: (value: Int, date: Date?), distance: (value: Double, date: Date?)) {
        let last30 = Array(allMetrics.prefix(30))
        
        let maxSteps = last30.max(by: { $0.stepCount < $1.stepCount })
        let maxCal = last30.max(by: { $0.activeCalories < $1.activeCalories })
        let maxDist = last30.max(by: { $0.totalDistance < $1.totalDistance })
        
        return (
            (Int(maxSteps?.stepCount ?? 0), maxSteps?.date),
            (Int(maxCal?.activeCalories ?? 0), maxCal?.date),
            (maxDist?.totalDistance ?? 0, maxDist?.date)
        )
    }
    
    // Weekly stats
    private var weeklyStats: (avgSteps: Int, totalCalories: Int, totalDistance: Double, avgActiveMin: Int) {
        let last7 = Array(allMetrics.prefix(7))
        guard !last7.isEmpty else { return (0, 0, 0, 0) }
        
        let avgSteps = last7.reduce(0) { $0 + Int($1.stepCount) } / last7.count
        let totalCal = last7.reduce(0) { $0 + Int($1.activeCalories) }
        let totalDist = last7.reduce(0.0) { $0 + $1.totalDistance }
        let avgActive = last7.reduce(0) { $0 + Int($1.activeMinutes) } / last7.count
        
        return (avgSteps, totalCal, totalDist, avgActive)
    }
    
    // Goal progress
    private var goalProgress: (steps: Double, calories: Double, active: Double, distance: Double) {
        return (
            min(Double(steps) / Double(stepGoal), 1.0),
            min(Double(calories) / Double(calorieGoal), 1.0),
            min(Double(activeMin) / Double(activeMinuteGoal), 1.0),
            min(distance / distanceGoal, 1.0)
        )
    }
    
    // TDEE estimation
    private var estimatedTDEE: Int {
        let bmr = 1800 // Base estimate
        let activityMultiplier: Double
        
        if steps > 12000 || activeMin > 60 {
            activityMultiplier = 1.6 // Very active
        } else if steps > 8000 || activeMin > 30 {
            activityMultiplier = 1.4 // Active
        } else if steps > 5000 {
            activityMultiplier = 1.2 // Lightly active
        } else {
            activityMultiplier = 1.1 // Sedentary
        }
        
        return Int(Double(bmr) * activityMultiplier)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        goalProgressCard
                        todaySummaryCard
                        streakAndRecordsCard
                        hourlyActivityCard
                        todaysWorkoutsCard
                        weeklyTrendCard
                        calorieBreakdownCard
                        activityInsightsCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(Color(hex: "FF6B6B"))
                }
            }
            .sheet(item: $selectedWorkout) { workout in
                UnifiedWorkoutDetailSheet(workout: workout, allMetrics: allMetrics)
            }
        }
    }
    
    // MARK: - Goal Progress Card
    private var goalProgressCard: some View {
        let progress = goalProgress
        let overallProgress = (progress.steps + progress.calories + progress.active + progress.distance) / 4
        
        return VStack(spacing: 16) {
            HStack {
                Text("Daily Goals")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text("\(Int(overallProgress * 100))% Complete")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(overallProgress >= 1 ? Color(hex: "10B981") : Color(hex: "F59E0B"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill((overallProgress >= 1 ? Color(hex: "10B981") : Color(hex: "F59E0B")).opacity(0.12)))
            }
            
            // Ring progress visualization
            HStack(spacing: 16) {
                ZStack {
                    // Background rings
                    ForEach(0..<4) { i in
                        Circle()
                            .stroke(ringColor(i).opacity(0.15), lineWidth: 10)
                            .frame(width: CGFloat(120 - i * 22), height: CGFloat(120 - i * 22))
                    }
                    
                    // Progress rings
                    Circle()
                        .trim(from: 0, to: progress.steps)
                        .stroke(Color(hex: "FF6B6B"), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(-90))
                    
                    Circle()
                        .trim(from: 0, to: progress.calories)
                        .stroke(Color(hex: "F59E0B"), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 98, height: 98)
                        .rotationEffect(.degrees(-90))
                    
                    Circle()
                        .trim(from: 0, to: progress.active)
                        .stroke(Color(hex: "3B82F6"), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 76, height: 76)
                        .rotationEffect(.degrees(-90))
                    
                    Circle()
                        .trim(from: 0, to: progress.distance)
                        .stroke(Color(hex: "10B981"), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 54, height: 54)
                        .rotationEffect(.degrees(-90))
                    
                    // Checkmark if all complete
                    if overallProgress >= 1 {
                        Image(systemName: "checkmark")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(Color(hex: "10B981"))
                    }
                }
                
                VStack(alignment: .leading, spacing: 10) {
                    goalRow("Steps", current: steps, goal: stepGoal, color: Color(hex: "FF6B6B"), icon: "figure.walk")
                    goalRow("Calories", current: calories, goal: calorieGoal, color: Color(hex: "F59E0B"), icon: "flame.fill", unit: "kcal")
                    goalRow("Active", current: activeMin, goal: activeMinuteGoal, color: Color(hex: "3B82F6"), icon: "clock.fill", unit: "min")
                    goalRow("Distance", current: Int(distance * 10) / 10, goal: Int(distanceGoal), color: Color(hex: "10B981"), icon: "map.fill", unit: "km", isDouble: true, actualValue: distance)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func ringColor(_ index: Int) -> Color {
        switch index {
        case 0: return Color(hex: "FF6B6B")
        case 1: return Color(hex: "F59E0B")
        case 2: return Color(hex: "3B82F6")
        default: return Color(hex: "10B981")
        }
    }
    
    private func goalRow(_ label: String, current: Int, goal: Int, color: Color, icon: String, unit: String = "", isDouble: Bool = false, actualValue: Double = 0) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
                .frame(width: 55, alignment: .leading)
            
            if isDouble {
                Text(String(format: "%.1f", actualValue))
                    .font(.system(size: 13, weight: .bold))
            } else {
                Text(formatNumber(current))
                    .font(.system(size: 13, weight: .bold))
            }
            Text("/\(formatNumber(goal))\(unit.isEmpty ? "" : " \(unit)")")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            
            Spacer()
            
            if current >= goal {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundColor(Color(hex: "10B981"))
            }
        }
    }
    
    // MARK: - Today Summary Card
    private var todaySummaryCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Today's Activity")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text("Est. TDEE: \(estimatedTDEE) kcal")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Color(hex: "F59E0B"))
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                activityTile("Steps", value: formatNumber(steps), subValue: "of \(formatNumber(stepGoal))", icon: "figure.walk", color: Color(hex: "FF6B6B"), progress: goalProgress.steps)
                activityTile("Calories", value: "\(calories)", subValue: "active kcal", icon: "flame.fill", color: Color(hex: "F59E0B"), progress: goalProgress.calories)
                activityTile("Active Time", value: "\(activeMin)", subValue: "minutes", icon: "clock.fill", color: Color(hex: "3B82F6"), progress: goalProgress.active)
                activityTile("Distance", value: String(format: "%.1f", distance), subValue: "kilometers", icon: "map.fill", color: Color(hex: "10B981"), progress: goalProgress.distance)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func activityTile(_ label: String, value: String, subValue: String, icon: String, color: Color, progress: Double) -> some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
                Spacer()
                if progress >= 1 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: "10B981"))
                }
            }
            
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 22, weight: .bold))
                Spacer()
            }
            
            Text(subValue)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 6)
            
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(color.opacity(0.08)))
    }
    
    // MARK: - Streak & Records Card
    private var streakAndRecordsCard: some View {
        let records = personalRecords
        
        return VStack(spacing: 16) {
            HStack {
                Text("Achievements")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
            }
            
            HStack(spacing: 12) {
                // Streak
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(currentStreak > 0 ? Color(hex: "F59E0B").opacity(0.15) : Color.secondary.opacity(0.1))
                            .frame(width: 56, height: 56)
                        VStack(spacing: 0) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 18))
                                .foregroundColor(currentStreak > 0 ? Color(hex: "F59E0B") : .secondary)
                            Text("\(currentStreak)")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(currentStreak > 0 ? Color(hex: "F59E0B") : .secondary)
                        }
                    }
                    Text("Day Streak")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                
                // Best steps
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "FF6B6B").opacity(0.15))
                            .frame(width: 56, height: 56)
                        VStack(spacing: 0) {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 14))
                                .foregroundColor(Color(hex: "FF6B6B"))
                            Text(formatNumber(records.steps.value))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(hex: "FF6B6B"))
                        }
                    }
                    Text("Best Steps")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                
                // Best calories
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "F59E0B").opacity(0.15))
                            .frame(width: 56, height: 56)
                        VStack(spacing: 0) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 14))
                                .foregroundColor(Color(hex: "F59E0B"))
                            Text("\(records.calories.value)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(hex: "F59E0B"))
                        }
                    }
                    Text("Best Cal")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                
                // Best distance
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "10B981").opacity(0.15))
                            .frame(width: 56, height: 56)
                        VStack(spacing: 0) {
                            Image(systemName: "trophy.fill")
                                .font(.system(size: 14))
                                .foregroundColor(Color(hex: "10B981"))
                            Text(String(format: "%.1f", records.distance.value))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                    }
                    Text("Best km")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            
            // Motivation message
            if currentStreak > 0 {
                HStack(spacing: 10) {
                    Image(systemName: "flame.fill")
                        .foregroundColor(Color(hex: "F59E0B"))
                    Text("You're on fire! \(currentStreak) days hitting your step goal!")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "F59E0B").opacity(0.08)))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    // MARK: - Hourly Activity Card
    private var hourlyActivityCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Hourly Activity")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                if let idx = selectedActivityHourIndex {
                    let hourlyStepsForHeader = generateHourlySteps()
                    let hour = 6 + idx
                    Text("\(formatHour(hour)): ~\(hourlyStepsForHeader[idx]) steps")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "FF6B6B"))
                        .transition(.opacity)
                } else {
                    Text("Steps by Hour")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: selectedActivityHourIndex)

            // Simulated hourly data (would normally come from HealthKit)
            let hourlySteps = generateHourlySteps()
            let maxHourly = max(hourlySteps.max() ?? 1000, 1000)

            GeometryReader { geo in
                let barCount = CGFloat(hourlySteps.count)
                let spacing: CGFloat = 4
                let barWidth = (geo.size.width - spacing * (barCount - 1)) / barCount

                ZStack(alignment: .bottom) {
                    // Bars
                    HStack(alignment: .bottom, spacing: spacing) {
                        ForEach(Array(hourlySteps.enumerated()), id: \.offset) { index, stepCount in
                            let hour = 6 + index
                            let currentHour = Calendar.current.component(.hour, from: Date())
                            let isPast = hour <= currentHour
                            let isCurrent = hour == currentHour
                            let isSelected = selectedActivityHourIndex == index

                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(isSelected ? Color(hex: "FF6B6B") : (isCurrent ? Color(hex: "FF6B6B") : (isPast ? Color(hex: "FF6B6B").opacity(0.6) : Color.secondary.opacity(0.2))))
                                    .frame(width: barWidth, height: max(CGFloat(stepCount) / CGFloat(maxHourly) * 60, 4))
                                    .opacity(selectedActivityHourIndex == nil || isSelected ? 1.0 : 0.4)

                                if index % 3 == 0 {
                                    Text("\(hour)")
                                        .font(.system(size: 8, weight: .medium))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let totalBarWidth = barWidth + spacing
                            let idx = min(max(Int(value.location.x / totalBarWidth), 0), hourlySteps.count - 1)
                            selectedActivityHourIndex = idx
                        }
                        .onEnded { _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                withAnimation { selectedActivityHourIndex = nil }
                            }
                        }
                )
            }
            .frame(height: 80)

            // Peak activity time
            if let peakIndex = hourlySteps.enumerated().max(by: { $0.element < $1.element })?.offset {
                let peakHour = 6 + peakIndex
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                        .foregroundColor(Color(hex: "FF6B6B"))
                    Text("Most active: \(formatHour(peakHour)) with ~\(hourlySteps[peakIndex]) steps")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func generateHourlySteps() -> [Int] {
        // Generate realistic hourly distribution based on total steps
        let totalSteps = steps
        let currentHour = Calendar.current.component(.hour, from: Date())
        let hoursActive = max(currentHour - 6, 1)
        
        // Activity pattern weights (morning commute, lunch, evening)
        let patterns: [Double] = [0.5, 0.6, 0.8, 1.0, 0.7, 0.5, 0.6, 0.9, 0.7, 0.5, 0.4, 0.6, 0.8, 0.9, 0.7, 0.5, 0.3]
        
        var hourlySteps: [Int] = []
        let totalWeight = patterns.prefix(min(hoursActive, patterns.count)).reduce(0, +)
        
        for i in 0..<17 { // 6 AM to 10 PM
            let hour = 6 + i
            if hour <= currentHour {
                let weight = i < patterns.count ? patterns[i] : 0.3
                let hourSteps = Int(Double(totalSteps) * weight / totalWeight)
                hourlySteps.append(hourSteps)
            } else {
                hourlySteps.append(0)
            }
        }
        
        return hourlySteps
    }
    
    // MARK: - Today's Workouts Card
    private var todaysWorkoutsCard: some View {
        let todaysWorkouts = workouts.filter { Calendar.current.isDateInToday($0.timestamp) }
        let totalWorkoutCal = todaysWorkouts.reduce(0) { $0 + Int($1.calories) }
        let totalWorkoutDuration = todaysWorkouts.reduce(0) { $0 + $1.duration }
        
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Today's Workouts")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                if !todaysWorkouts.isEmpty {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(totalWorkoutCal) kcal")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(hex: "F59E0B"))
                        Text(formatDurationLong(totalWorkoutDuration))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            if todaysWorkouts.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "figure.run.circle")
                        .font(.system(size: 28))
                        .foregroundColor(.secondary.opacity(0.5))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No workouts recorded yet")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.secondary)
                        Text("Start a workout to track your activity")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary.opacity(0.7))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 12).fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F8F8FA")))
            } else {
                VStack(spacing: 10) {
                    ForEach(todaysWorkouts) { workout in
                        Button {
                            selectedWorkout = workout
                        } label: {
                            workoutRow(workout)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func workoutRow(_ workout: WorkoutLog) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(workoutColor(for: workout).opacity(0.15))
                    .frame(width: 48, height: 48)
                Image(systemName: workoutIcon(for: workout))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(workoutColor(for: workout))
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.workoutType.capitalized)
                    .font(.system(size: 15, weight: .semibold))
                HStack(spacing: 12) {
                    Label(formatDuration(workout.duration), systemImage: "clock")
                    if workout.distance > 0 {
                        Label(String(format: "%.1f km", workout.distance), systemImage: "map")
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Int(workout.calories))")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Color(hex: "F59E0B"))
                Text("kcal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
            
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F8F8FA")))
    }
    
    // MARK: - Weekly Trend Card
    private var weeklyTrendCard: some View {
        let last7 = Array(allMetrics.prefix(7))
        let stats = weeklyStats
        let avgComparison = steps - stats.avgSteps
        
        return VStack(spacing: 16) {
            HStack {
                Text("Weekly Trend")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Picker("Range", selection: $selectedTimeRange) {
                    ForEach(TimeRange.allCases, id: \.self) { range in
                        Text(range.rawValue).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 100)
            }
            
            // Weekly averages
            HStack(spacing: 12) {
                weekStatBox("Avg Steps", value: formatNumber(stats.avgSteps), icon: "figure.walk", color: Color(hex: "FF6B6B"))
                weekStatBox("Total Cal", value: formatNumber(stats.totalCalories), icon: "flame.fill", color: Color(hex: "F59E0B"))
                weekStatBox("Total Dist", value: String(format: "%.1fkm", stats.totalDistance), icon: "map.fill", color: Color(hex: "10B981"))
            }
            
            // Bar chart
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(last7.reversed(), id: \.id) { m in
                    let isToday = Calendar.current.isDateInToday(m.date)
                    let metGoal = m.stepCount >= Int64(stepGoal)
                    let height = max(CGFloat(m.stepCount) / CGFloat(stepGoal) * 60, 4)
                    
                    VStack(spacing: 4) {
                        if metGoal {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(Color(hex: "10B981"))
                        }
                        
                        RoundedRectangle(cornerRadius: 4)
                            .fill(isToday ? Color(hex: "FF6B6B") : (metGoal ? Color(hex: "10B981").opacity(0.6) : Color(hex: "FF6B6B").opacity(0.4)))
                            .frame(height: min(height, 60))
                        
                        Text(dayAbbr(m.date))
                            .font(.system(size: 9, weight: isToday ? .bold : .medium))
                            .foregroundColor(isToday ? Color(hex: "FF6B6B") : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 90)
            
            // Goal line
            HStack {
                Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
                Text("\(formatNumber(stepGoal)) goal")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.secondary)
                Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
            }
            
            // Today vs average
            HStack(spacing: 10) {
                Image(systemName: avgComparison >= 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                    .foregroundColor(avgComparison >= 0 ? Color(hex: "10B981") : Color(hex: "EF4444"))
                Text("Today: \(avgComparison >= 0 ? "+" : "")\(formatNumber(avgComparison)) steps vs your weekly average")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill((avgComparison >= 0 ? Color(hex: "10B981") : Color(hex: "EF4444")).opacity(0.08)))
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private func weekStatBox(_ title: String, value: String, icon: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundColor(color)
            Text(value)
                .font(.system(size: 14, weight: .bold))
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(color.opacity(0.08)))
    }
    
    // MARK: - Calorie Breakdown Card
    private var calorieBreakdownCard: some View {
        let activeCal = calories
        let restingCal = estimatedTDEE - activeCal
        let totalCal = estimatedTDEE
        
        return VStack(spacing: 16) {
            HStack {
                Text("Energy Expenditure")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text("Est. TDEE")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }
            
            HStack(spacing: 20) {
                // Pie-like visualization
                ZStack {
                    Circle()
                        .stroke(Color.secondary.opacity(0.15), lineWidth: 16)
                        .frame(width: 100, height: 100)
                    
                    Circle()
                        .trim(from: 0, to: CGFloat(restingCal) / CGFloat(totalCal))
                        .stroke(Color(hex: "3B82F6"), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .frame(width: 100, height: 100)
                        .rotationEffect(.degrees(-90))
                    
                    Circle()
                        .trim(from: CGFloat(restingCal) / CGFloat(totalCal), to: 1)
                        .stroke(Color(hex: "F59E0B"), style: StrokeStyle(lineWidth: 16, lineCap: .round))
                        .frame(width: 100, height: 100)
                        .rotationEffect(.degrees(-90))
                    
                    VStack(spacing: 0) {
                        Text("\(totalCal)")
                            .font(.system(size: 22, weight: .bold))
                        Text("kcal")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: "3B82F6")).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Resting Metabolism")
                                .font(.system(size: 12, weight: .medium))
                            Text("~\(restingCal) kcal")
                                .font(.system(size: 14, weight: .bold))
                        }
                    }
                    
                    HStack(spacing: 8) {
                        Circle().fill(Color(hex: "F59E0B")).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Active Calories")
                                .font(.system(size: 12, weight: .medium))
                            Text("\(activeCal) kcal")
                                .font(.system(size: 14, weight: .bold))
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    // MARK: - Activity Insights Card
    private var activityInsightsCard: some View {
        let insights = generateActivityInsights()
        
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Activity Insights")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Image(systemName: "sparkles")
                    .foregroundColor(Color(hex: "8B5CF6"))
            }
            
            VStack(spacing: 10) {
                ForEach(insights, id: \.title) { insight in
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(insight.color.opacity(0.15))
                                .frame(width: 36, height: 36)
                            Image(systemName: insight.icon)
                                .font(.system(size: 14))
                                .foregroundColor(insight.color)
                        }
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text(insight.title)
                                .font(.system(size: 13, weight: .semibold))
                            Text(insight.message)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineSpacing(2)
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white))
    }
    
    private struct ActivityInsight {
        let icon: String
        let title: String
        let message: String
        let color: Color
    }
    
    private func generateActivityInsights() -> [ActivityInsight] {
        var insights: [ActivityInsight] = []
        
        // Goal progress insight
        if steps >= stepGoal {
            insights.append(ActivityInsight(
                icon: "checkmark.seal.fill",
                title: "Goal Achieved!",
                message: "You've hit your step goal. Great job staying active today!",
                color: Color(hex: "10B981")
            ))
        } else {
            let remaining = stepGoal - steps
            let walkTime = remaining / 100 // ~100 steps per minute walking
            insights.append(ActivityInsight(
                icon: "figure.walk",
                title: "\(formatNumber(remaining)) Steps to Go",
                message: "A \(walkTime)-minute walk would help you reach your goal.",
                color: Color(hex: "FF6B6B")
            ))
        }
        
        // Activity level insight
        if activeMin >= 30 {
            insights.append(ActivityInsight(
                icon: "heart.fill",
                title: "WHO Guidelines Met",
                message: "You've exceeded the recommended 30 minutes of daily activity!",
                color: Color(hex: "EF4444")
            ))
        } else if activeMin > 0 {
            insights.append(ActivityInsight(
                icon: "clock.fill",
                title: "\(30 - activeMin) Active Minutes Left",
                message: "Add some movement to meet daily health recommendations.",
                color: Color(hex: "3B82F6")
            ))
        }
        
        // Streak insight
        if currentStreak >= 7 {
            insights.append(ActivityInsight(
                icon: "flame.fill",
                title: "Week Streak!",
                message: "Amazing consistency! You've been active for \(currentStreak) days straight.",
                color: Color(hex: "F59E0B")
            ))
        }
        
        return Array(insights.prefix(3))
    }
    
    // MARK: - Helper Functions
    private func formatNumber(_ number: Int) -> String {
        number >= 1000 ? String(format: "%.1fk", Double(number) / 1000.0) : "\(number)"
    }
    
    private func formatDuration(_ duration: Double) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    private func formatDurationLong(_ duration: Double) -> String {
        let hours = Int(duration) / 3600
        let minutes = Int(duration) % 3600 / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes) min"
    }
    
    private func formatHour(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h a"
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date)
    }
    
    private func dayAbbr(_ date: Date) -> String {
        String(DateFormatter().weekdaySymbols[Calendar.current.component(.weekday, from: date) - 1].prefix(1))
    }
    
    private func workoutColor(for workout: WorkoutLog) -> Color {
        switch workout.workoutType.lowercased() {
        case let t where t.contains("run"): return Color(hex: "E07A5F")
        case let t where t.contains("walk"): return Color(hex: "10B981")
        case let t where t.contains("bike") || t.contains("cycl"): return Color(hex: "3B82F6")
        case let t where t.contains("strength"): return Color(hex: "8B5CF6")
        case let t where t.contains("swim"): return Color(hex: "06B6D4")
        case let t where t.contains("yoga"): return Color(hex: "F472B6")
        default: return Color(hex: "6B7280")
        }
    }
    
    private func workoutIcon(for workout: WorkoutLog) -> String {
        switch workout.workoutType.lowercased() {
        case let t where t.contains("run"): return "figure.run"
        case let t where t.contains("walk"): return "figure.walk"
        case let t where t.contains("bike") || t.contains("cycl"): return "bicycle"
        case let t where t.contains("strength"): return "dumbbell.fill"
        case let t where t.contains("swim"): return "figure.pool.swim"
        case let t where t.contains("yoga"): return "figure.yoga"
        default: return "figure.mixed.cardio"
        }
    }
}

// MARK: - Unified Workout Detail Sheet (Professional Enhanced Version)
struct UnifiedWorkoutDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let workout: WorkoutLog
    let allMetrics: [HealthMetrics]
    
    @State private var selectedTab: WorkoutDetailTab = .summary
    
    enum WorkoutDetailTab: String, CaseIterable {
        case summary = "Summary"
        case hrZones = "HR Zones"
        case splits = "Splits"
        case dynamics = "Dynamics"
    }
    
    private var workoutColor: Color {
        switch workout.workoutType.lowercased() {
        case let t where t.contains("run"): return Color(hex: "10B981")
        case let t where t.contains("walk"): return Color(hex: "34D399")
        case let t where t.contains("bike") || t.contains("cycl"): return Color(hex: "3B82F6")
        case let t where t.contains("strength"): return Color(hex: "8B5CF6")
        default: return Color(hex: "6B7280")
        }
    }
    
    private var workoutIcon: String {
        switch workout.workoutType.lowercased() {
        case let t where t.contains("run"): return "figure.run"
        case let t where t.contains("walk"): return "figure.walk"
        case let t where t.contains("bike") || t.contains("cycl"): return "bicycle"
        case let t where t.contains("strength"): return "dumbbell.fill"
        default: return "figure.mixed.cardio"
        }
    }
    
    private var routePoints: [RoutePoint] {
        RouteCoding.decode(workout.route)
    }
    
    private var hasRoute: Bool {
        routePoints.count >= 2
    }
    
    private var effortLabel: String {
        // Calculate based on HR
        let maxHR = UserProfileManager.shared.maxHeartRate
        let hrPercent = Double(Int(workout.avgHeartRate)) / Double(maxHR)
        switch hrPercent {
        case ..<0.6: return "Recovery"
        case 0.6..<0.7: return "Easy"
        case 0.7..<0.8: return "Moderate"
        case 0.8..<0.9: return "Threshold"
        default: return "Max Effort"
        }
    }
    
    private var effortColor: Color {
        switch effortLabel {
        case "Recovery": return Color(hex: "6EE7B7")
        case "Easy": return Color(hex: "34D399")
        case "Moderate": return Color(hex: "FBBF24")
        case "Threshold": return Color(hex: "F97316")
        case "Max Effort": return Color(hex: "EF4444")
        default: return Color(hex: "6B7280")
        }
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                // Background with optional map
                backgroundLayer
                
                // Content
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        // Hero card with main stats
                        heroCard
                        
                        // Tab selector
                        tabSelector
                        
                        // Tab content
                        tabContent
                        
                        // Shoes & Training Effect (always show)
                        if selectedTab == .summary {
                            shoesCard
                            trainingEffectCard
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, hasRoute ? 220 : 16)
                    .padding(.bottom, 60)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(workoutColor)
                }
            }
        }
    }
    
    // MARK: - Background Layer (Map if available)
    private var backgroundLayer: some View {
        ZStack {
            (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7"))
                .ignoresSafeArea()
            
            if hasRoute {
                VStack {
                    ZStack {
                        // Map placeholder with route visualization
                        RouteMapBackground(routePoints: routePoints, color: workoutColor)
                            .frame(height: 260)
                            .mask(
                                LinearGradient(
                                    colors: [.black, .black, .black.opacity(0.8), .clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        
                        // Gradient overlay for text readability
                        LinearGradient(
                            colors: [
                                Color.clear,
                                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")).opacity(0.7),
                                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7"))
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 260)
                    }
                    Spacer()
                }
                .ignoresSafeArea()
            }
        }
    }
    
    // MARK: - Hero Card
    private var heroCard: some View {
        VStack(spacing: 20) {
            // Icon and distance
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(workoutColor.opacity(0.15))
                        .frame(width: 64, height: 64)
                    Image(systemName: workoutIcon)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(workoutColor)
                }
                
                if workout.distance > 0 {
                    Text(String(format: "%.2f km", workout.distance))
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                }
                
                // Date and effort badge
                HStack(spacing: 12) {
                    Text(workout.timestamp.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                    
                    Text(effortLabel)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(effortColor))
                }
            }
            
            // Key stats row
            HStack(spacing: 0) {
                keyStatItem(formatDuration(workout.duration), label: "Duration")
                
                Divider()
                    .frame(height: 40)
                    .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.08))
                
                if workout.pace > 0 {
                    keyStatItem(formatPace(workout.pace), label: "Pace")
                    
                    Divider()
                        .frame(height: 40)
                        .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.08))
                }
                
                keyStatItem("\(Int(workout.calories))", label: "Calories")
            }
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white)
            )
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
                .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.06), radius: 16, x: 0, y: 4)
        )
    }
    
    private func keyStatItem(_ value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Tab Selector
    private var tabSelector: some View {
        HStack(spacing: 0) {
            ForEach(WorkoutDetailTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 14, weight: selectedTab == tab ? .semibold : .medium))
                        .foregroundColor(selectedTab == tab ? workoutColor : (colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B")))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            selectedTab == tab ?
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(workoutColor.opacity(0.12))
                            : nil
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    // MARK: - Tab Content
    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .summary:
            summaryContent
        case .hrZones:
            hrZonesContent
        case .splits:
            splitsContent
        case .dynamics:
            dynamicsContent
        }
    }
    
    // MARK: - Summary Content
    private var summaryContent: some View {
        VStack(spacing: 16) {
            // Heart Rate Card
            if workout.avgHeartRate > 0 {
                heartRateCard
            }
        }
    }
    
    private var heartRateCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "heart.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "EF4444"))
                
                Text("Heart Rate")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
            }
            
            HStack(spacing: 10) {
                hrStatBox("Avg", value: Int(workout.avgHeartRate), color: Color(hex: "EF4444"))
                hrStatBox("Max", value: workout.maxHeartRate > 0 ? Int(workout.maxHeartRate) : nil, color: Color(hex: "F97316"))
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func hrStatBox(_ label: String, value: Int?, color: Color, unit: String = "bpm") -> some View {
        VStack(spacing: 6) {
            Text(value != nil ? "\(value!)" : "--")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(color.opacity(0.1))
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
    
    // MARK: - HR Zones Content
    private var hrZonesContent: some View {
        VStack(spacing: 16) {
            emptyStateCard(icon: "heart.slash", message: "No heart rate zone data available")
        }
    }
    
    private func zoneRow(_ zone: HeartRateZone) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(zoneColor(zone.zone).opacity(0.15))
                    .frame(width: 44, height: 44)
                Text("Z\(zone.zone)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(zoneColor(zone.zone))
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(zoneName(zone.zone))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text("\(zone.minHR)-\(zone.maxHR) bpm")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                Text(String(format: "%.0f%%", zone.percentage))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(zoneColor(zone.zone))
                Text(formatZoneDuration(zone.duration))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func zoneName(_ zone: Int) -> String {
        switch zone {
        case 1: return "Recovery"
        case 2: return "Aerobic Base"
        case 3: return "Tempo"
        case 4: return "Threshold"
        case 5: return "Anaerobic"
        default: return "Zone \(zone)"
        }
    }
    
    private func formatZoneDuration(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return "\(mins):\(String(format: "%02d", secs))"
    }
    
    // MARK: - Splits Content
    private var splitsContent: some View {
        VStack(spacing: 12) {
            emptyStateCard(icon: "ruler", message: "No split data available")
        }
    }
    
    private func splitRow(index: Int, split: RunSplit) -> some View {
        HStack(spacing: 14) {
            Text("KM \(index)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(workoutColor)
                .frame(width: 50, alignment: .leading)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(formatPace(split.pace))
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                if split.heartRate > 0 {
                    let hr = split.heartRate
                    Text("\(hr) bpm")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
                }
            }
            
            Spacer()
            
            if split.elevationGain > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .bold))
                    Text("\(Int(split.elevationGain))m")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(Color(hex: "F59E0B"))
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    // MARK: - Dynamics Content
    private var dynamicsContent: some View {
        VStack(spacing: 16) {
            emptyStateCard(icon: "waveform.path", message: "No running dynamics available")
        }
    }
    
    private func dynamicMetricTile(_ title: String, value: String, unit: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(color)
            
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                Text(unit)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
            }
            
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    // MARK: - Shoes Card
    private var shoesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "shoe.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "F59E0B"))
                
                Text("Shoes Used")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Button("Edit") {}
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(workoutColor)
            }
            
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: "F59E0B"))
                    .frame(width: 10, height: 10)
                Text("Daily runner")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "F3F4F6"))
            )
            
            Text("This run's \(String(format: "%.2f", workout.distance)) km will be added to the selected shoe(s).")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    // MARK: - Training Effect Card
    private var trainingEffectCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Training Effect")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            HStack(spacing: 20) {
                // Aerobic
                trainingEffectRing(
                    value: 2.0,
                    label: "Aerobic",
                    color: Color(hex: "3B82F6")
                )
                
                // Anaerobic
                trainingEffectRing(
                    value: 1.0,
                    label: "Anaerobic",
                    color: Color(hex: "EF4444")
                )
                
                // Stats column
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Training Stress")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        Spacer()
                        Text("— TSS")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                    
                    HStack {
                        Text("Running Economy")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                        Spacer()
                        Text("—")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func trainingEffectRing(value: Double, label: String, color: Color) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.2), lineWidth: 8)
                    .frame(width: 64, height: 64)
                
                Circle()
                    .trim(from: 0, to: value / 5.0)
                    .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .frame(width: 64, height: 64)
                    .rotationEffect(.degrees(-90))
                
                Text(String(format: "%.1f", value))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(color)
            }
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
    }
    
    private func emptyStateCard(icon: String, message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "D1D5DB"))
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    // MARK: - Helpers
    private func formatDuration(_ duration: Double) -> String {
        let hours = Int(duration) / 3600
        let minutes = Int(duration) % 3600 / 60
        let seconds = Int(duration) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    private func formatPace(_ pace: Double) -> String {
        guard pace > 0 && pace.isFinite else { return "--:--" }
        let paceMinutes = Int(pace) / 60
        let paceSeconds = Int(pace) % 60
        return String(format: "%d:%02d /km", paceMinutes, paceSeconds)
    }
}

// MARK: - Route Map Background
struct RouteMapBackground: View {
    let routePoints: [RoutePoint]
    let color: Color
    @Environment(\.colorScheme) private var colorScheme
    
    // Filter out invalid coordinates
    private var validPoints: [RoutePoint] {
        routePoints.filter { point in
            let lat = point.latitude
            let lon = point.longitude
            // Filter out invalid coordinates (0,0 or out of range)
            guard lat != 0 || lon != 0 else { return false }
            guard lat >= -90 && lat <= 90 else { return false }
            guard lon >= -180 && lon <= 180 else { return false }
            return true
        }
    }
    
    var body: some View {
        GeometryReader { geo in
            if validPoints.count >= 2 {
                let path = createPath(in: geo.size)
                
                ZStack {
                    // Background with subtle grid
                    ZStack {
                        (colorScheme == .dark ? Color(hex: "141414") : Color(hex: "EAEAEA"))
                        
                        // Subtle grid pattern
                        GridPattern(spacing: 24, lineWidth: 0.5, color: colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.05))
                    }
                    
                    // Route path glow
                    path
                        .stroke(color.opacity(0.4), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                        .blur(radius: 6)
                    
                    // Route path
                    path
                        .stroke(
                            LinearGradient(
                                colors: [color, color.opacity(0.7)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                        )
                    
                    // Start marker
                    if let first = normalizedPoints(in: geo.size).first {
                        ZStack {
                            Circle()
                                .fill(Color(hex: "10B981").opacity(0.3))
                                .frame(width: 20, height: 20)
                            Circle()
                                .fill(Color(hex: "10B981"))
                                .frame(width: 10, height: 10)
                        }
                        .position(first)
                    }
                    
                    // End marker
                    if let last = normalizedPoints(in: geo.size).last {
                        ZStack {
                            Circle()
                                .fill(Color(hex: "EF4444").opacity(0.3))
                                .frame(width: 20, height: 20)
                            Circle()
                                .fill(Color(hex: "EF4444"))
                                .frame(width: 10, height: 10)
                        }
                        .position(last)
                    }
                }
            } else {
                // No valid route - show placeholder
                ZStack {
                    (colorScheme == .dark ? Color(hex: "141414") : Color(hex: "EAEAEA"))
                    GridPattern(spacing: 24, lineWidth: 0.5, color: colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.05))
                }
            }
        }
    }
    
    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard validPoints.count >= 2 else { return [] }
        
        let lats = validPoints.map { $0.latitude }
        let lons = validPoints.map { $0.longitude }
        
        let minLat = lats.min() ?? 0
        let maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0
        let maxLon = lons.max() ?? 0
        
        let latRange = max(maxLat - minLat, 0.0001)
        let lonRange = max(maxLon - minLon, 0.0001)
        
        let padding: CGFloat = 40
        let drawWidth = size.width - padding * 2
        let drawHeight = size.height - padding * 2
        
        return validPoints.map { point in
            let x = padding + CGFloat((point.longitude - minLon) / lonRange) * drawWidth
            let y = padding + CGFloat(1 - (point.latitude - minLat) / latRange) * drawHeight
            return CGPoint(x: x, y: y)
        }
    }
    
    private func createPath(in size: CGSize) -> Path {
        let points = normalizedPoints(in: size)
        guard points.count >= 2 else { return Path() }
        
        var path = Path()
        path.move(to: points[0])
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }
}

// MARK: - Grid Pattern for Map Background
struct GridPattern: View {
    let spacing: CGFloat
    let lineWidth: CGFloat
    let color: Color
    
    var body: some View {
        Canvas { context, size in
            // Vertical lines
            var x: CGFloat = 0
            while x <= size.width {
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(path, with: .color(color), lineWidth: lineWidth)
                x += spacing
            }
            
            // Horizontal lines
            var y: CGFloat = 0
            while y <= size.height {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(path, with: .color(color), lineWidth: lineWidth)
                y += spacing
            }
        }
    }
}

// MARK: - Battery Detail Sheet (Enhanced Pro Version)
struct BatteryDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let batteryLevel: Int
    let metrics: HealthMetrics?
    let allMetrics: [HealthMetrics]
    let hourlyTimeline: [(hour: Int, level: Int, label: String)]
    
    @State private var batteryChartSelectedIndex: Int? = nil
    
    init(batteryLevel: Int, metrics: HealthMetrics?, allMetrics: [HealthMetrics], hourlyTimeline: [(hour: Int, level: Int, label: String)] = []) {
        self.batteryLevel = batteryLevel
        self.metrics = metrics
        self.allMetrics = allMetrics
        self.hourlyTimeline = hourlyTimeline
    }
    
    private var batteryColor: Color {
        switch batteryLevel {
        case 70...100: return Color(hex: "10B981")
        case 40...69: return Color(hex: "F59E0B")
        case 20...39: return Color(hex: "F97316")
        default: return Color(hex: "EF4444")
        }
    }
    
    private var batteryLabel: String {
        switch batteryLevel {
        case 80...100: return "Fully Charged"
        case 60...79: return "Good Energy"
        case 40...59: return "Moderate"
        case 20...39: return "Low Energy"
        default: return "Need Recharge"
        }
    }
    
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
            )
            .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.04), radius: 10, x: 0, y: 4)
    }
    
    // Calculate energy expenditure breakdown
    private var energyExpenditure: (sleep: Double, activity: Double, stress: Double, time: Double) {
        let sleepHours = metrics?.sleepHours ?? 7
        let sleepCharge = min(sleepHours / 8.0 * 35, 35)
        
        let activeCal = metrics?.activeCalories ?? 0
        let activityDrain = min(activeCal / 45.0, 25)
        
        let hrv = metrics?.hrv ?? 50
        let stressDrain = hrv < 40 ? 15.0 : (hrv < 55 ? 8.0 : 3.0)
        
        let cal = Calendar.current
        let hour = cal.component(.hour, from: Date())
        let hoursAwake = max(0, hour - 7)
        let timeDrain = Double(hoursAwake) * 3.2
        
        return (sleepCharge, activityDrain, stressDrain, timeDrain)
    }
    
    // Peak energy windows
    private var peakEnergyWindows: [(start: Int, end: Int, quality: String)] {
        guard !hourlyTimeline.isEmpty else {
            return [(9, 11, "Morning Focus"), (14, 16, "Afternoon Peak")]
        }
        
        var windows: [(start: Int, end: Int, quality: String)] = []
        var currentStart: Int? = nil
        var currentQuality = ""
        
        for entry in hourlyTimeline {
            if entry.level >= 70 {
                if currentStart == nil {
                    currentStart = entry.hour
                    currentQuality = entry.level >= 85 ? "Peak Performance" : "High Energy"
                }
            } else {
                if let start = currentStart {
                    windows.append((start, entry.hour - 1, currentQuality))
                    currentStart = nil
                }
            }
        }
        
        if let start = currentStart, let lastHour = hourlyTimeline.last?.hour {
            windows.append((start, lastHour, currentQuality))
        }
        
        return windows.isEmpty ? [(9, 11, "Morning Focus"), (14, 16, "Afternoon Peak")] : windows
    }
    
    // Weekly average
    private var weeklyAverageBattery: Int {
        let last7 = Array(allMetrics.prefix(7))
        guard !last7.isEmpty else { return batteryLevel }
        
        let avgSleep = last7.reduce(0.0) { $0 + $1.sleepHours } / Double(last7.count)
        let avgHRV = last7.filter { $0.hrv > 0 }.map { $0.hrv }.reduce(0, +) / max(Double(last7.filter { $0.hrv > 0 }.count), 1)
        
        let sleepFactor = min(avgSleep / 8.0, 1.0)
        let hrvFactor = avgHRV > 50 ? 1.1 : (avgHRV > 30 ? 1.0 : 0.85)
        
        return Int(70 * sleepFactor * hrvFactor)
    }
    
    // Tomorrow forecast
    private var tomorrowForecast: (level: Int, recommendation: String) {
        let sleepHours = metrics?.sleepHours ?? 7
        let hrv = metrics?.hrv ?? 50
        
        var forecast = 75
        
        if sleepHours < 6 {
            forecast -= 20
        } else if sleepHours >= 8 {
            forecast += 10
        }
        
        if hrv < 30 {
            forecast -= 15
        } else if hrv > 60 {
            forecast += 10
        }
        
        forecast = max(30, min(100, forecast))
        
        let recommendation: String
        if forecast >= 80 {
            recommendation = "Great day ahead! Perfect for challenging tasks."
        } else if forecast >= 60 {
            recommendation = "Solid energy expected. Pace yourself for best results."
        } else if forecast >= 40 {
            recommendation = "Consider lighter activities. Prioritize rest tonight."
        } else {
            recommendation = "Recovery day recommended. Focus on rest and hydration."
        }
        
        return (forecast, recommendation)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        currentStatusCard
                        hourlyChartCard
                        energyBreakdownCard
                        peakWindowsCard
                        factorsCard
                        weeklyComparisonCard
                        tomorrowForecastCard
                        tipsCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Energy Battery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(batteryColor)
                }
            }
        }
    }
    
    // MARK: - Current Status Card
    private var currentStatusCard: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Current Energy")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text(batteryLabel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(batteryColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(batteryColor.opacity(0.15)))
            }
            
            HStack(spacing: 24) {
                // Battery visualization with segments
                ZStack {
                    // Battery body
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(batteryColor.opacity(0.3), lineWidth: 4)
                        .frame(width: 88, height: 48)
                    
                    // Segmented fill
                    HStack(spacing: 3) {
                        ForEach(0..<5) { i in
                            let segmentThreshold = (i + 1) * 20
                            RoundedRectangle(cornerRadius: 4)
                                .fill(batteryLevel >= segmentThreshold ? batteryColor : batteryColor.opacity(0.15))
                                .frame(width: 14, height: 36)
                        }
                    }
                    .padding(.leading, 4)
                    .frame(width: 88, height: 48, alignment: .leading)
                    
                    // Cap
                    RoundedRectangle(cornerRadius: 2)
                        .fill(batteryColor.opacity(0.5))
                        .frame(width: 6, height: 20)
                        .offset(x: 48)
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text("\(batteryLevel)")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                        Text("%")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    Text(estimatedRemaining)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
            }
            
            // Animated progress bar with zones
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    // Zone markers
                    HStack(spacing: 0) {
                        Color(hex: "EF4444").opacity(0.3).frame(width: geo.size.width * 0.2)
                        Color(hex: "F97316").opacity(0.3).frame(width: geo.size.width * 0.2)
                        Color(hex: "F59E0B").opacity(0.3).frame(width: geo.size.width * 0.3)
                        Color(hex: "10B981").opacity(0.3).frame(width: geo.size.width * 0.3)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    
                    // Current level indicator
                    RoundedRectangle(cornerRadius: 8)
                        .fill(
                            LinearGradient(
                                colors: [batteryColor, batteryColor.opacity(0.7)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(0, geo.size.width * CGFloat(batteryLevel) / 100), height: 16)
                }
            }
            .frame(height: 16)
            
            // Zone labels
            HStack {
                Text("Critical").font(.system(size: 9)).foregroundColor(Color(hex: "EF4444"))
                Spacer()
                Text("Low").font(.system(size: 9)).foregroundColor(Color(hex: "F97316"))
                Spacer()
                Text("Moderate").font(.system(size: 9)).foregroundColor(Color(hex: "F59E0B"))
                Spacer()
                Text("Optimal").font(.system(size: 9)).foregroundColor(Color(hex: "10B981"))
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private var estimatedRemaining: String {
        let remainingHours = (batteryLevel * 16) / 100
        if remainingHours > 10 {
            return "~\(remainingHours)h of productive energy"
        } else if remainingHours > 6 {
            return "~\(remainingHours)h remaining • Pace yourself"
        } else if remainingHours > 3 {
            return "~\(remainingHours)h left • Consider a break"
        } else {
            return "Low energy • Recharge recommended"
        }
    }
    
    // MARK: - Hourly Chart Card
    private var hourlyChartCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Today's Energy Flow")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if let peak = hourlyTimeline.max(by: { $0.level < $1.level }) {
                    Text("Peak: \(peak.level)% at \(formatHour(peak.hour))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: "10B981"))
                }
            }
            
            if hourlyTimeline.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 28))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("Chart will populate as the day progresses")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(height: 140)
            } else {
                // Area chart
                GeometryReader { geo in
                    let maxLevel = 100.0
                    let width = geo.size.width
                    let height = geo.size.height
                    let pointSpacing = width / CGFloat(max(hourlyTimeline.count - 1, 1))
                    
                    ZStack {
                        // Grid lines
                        ForEach([25, 50, 75], id: \.self) { line in
                            Path { path in
                                let y = height * (1 - CGFloat(line) / maxLevel)
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: width, y: y))
                            }
                            .stroke(Color.secondary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [4]))
                        }
                        
                        // Area fill
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: height))
                            for (index, entry) in hourlyTimeline.enumerated() {
                                let x = CGFloat(index) * pointSpacing
                                let y = height * (1 - CGFloat(entry.level) / maxLevel)
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                            path.addLine(to: CGPoint(x: CGFloat(hourlyTimeline.count - 1) * pointSpacing, y: height))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [batteryColor.opacity(0.4), batteryColor.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        
                        // Line
                        Path { path in
                            for (index, entry) in hourlyTimeline.enumerated() {
                                let x = CGFloat(index) * pointSpacing
                                let y = height * (1 - CGFloat(entry.level) / maxLevel)
                                if index == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                        }
                        .stroke(batteryColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        
                        // Current point
                        if let last = hourlyTimeline.last {
                            let x = CGFloat(hourlyTimeline.count - 1) * pointSpacing
                            let y = height * (1 - CGFloat(last.level) / maxLevel)
                            Circle()
                                .fill(batteryColor)
                                .frame(width: 10, height: 10)
                                .position(x: x, y: y)
                                .shadow(color: batteryColor.opacity(0.5), radius: 4)
                        }
                        
                        // Scrubber overlay (drag to inspect)
                        if let selectedIndex = batteryChartSelectedIndex, selectedIndex >= 0, selectedIndex < hourlyTimeline.count {
                            let entry = hourlyTimeline[selectedIndex]
                            let x = CGFloat(selectedIndex) * pointSpacing
                            let y = height * (1 - CGFloat(entry.level) / maxLevel)
                            let tooltipX = min(max(x, 70), width - 70)
                            
                            // Crosshair
                            Path { path in
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: height))
                            }
                            .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4]))
                            
                            // Focus dot
                            Circle()
                                .fill(batteryColor)
                                .frame(width: 12, height: 12)
                                .overlay(Circle().stroke(Color.white.opacity(colorScheme == .dark ? 0.5 : 0.8), lineWidth: 2))
                                .position(x: x, y: y)
                            
                            // Tooltip
                            VStack(spacing: 2) {
                                Text(formatHour(entry.hour))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                Text("\(entry.level)% • \(entry.label)")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(colorScheme == .dark ? Color(hex: "0A0A0B").opacity(0.85) : Color.white.opacity(0.95))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.06), lineWidth: 1)
                                    )
                                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.0 : 0.08), radius: 8, x: 0, y: 4)
                            )
                            .position(x: tooltipX, y: 18)
                            .animation(.easeOut(duration: 0.12), value: selectedIndex)
                        }
                    }
                    .contentShape(Rectangle())
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in
                                let x = min(max(0, value.location.x), width)
                                let denom = max(pointSpacing, 1)
                                let rawIndex = Int(round(x / denom))
                                let clamped = min(max(0, rawIndex), hourlyTimeline.count - 1)
                                batteryChartSelectedIndex = clamped
                            }
                    )
                }
                .frame(height: 140)
                
                // Hour labels
                HStack {
                    ForEach(Array(stride(from: 6, through: 22, by: 4)), id: \.self) { hour in
                        Text(formatHourShort(hour))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        if hour < 22 { Spacer() }
                    }
                }
                
                Text("Drag on the chart to see exact time & score")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // MARK: - Energy Breakdown Card
    private var energyBreakdownCard: some View {
        let breakdown = energyExpenditure
        let totalDrain = breakdown.activity + breakdown.stress + breakdown.time
        
        return VStack(spacing: 16) {
            HStack {
                Text("Energy Breakdown")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Image(systemName: "bolt.fill")
                    .foregroundColor(Color(hex: "F59E0B"))
            }
            
            HStack(spacing: 16) {
                // Charging
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "10B981").opacity(0.15))
                            .frame(width: 60, height: 60)
                        VStack(spacing: 2) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 16))
                            Text("+\(Int(breakdown.sleep))%")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundColor(Color(hex: "10B981"))
                    }
                    Text("Sleep Charge")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                
                // Draining
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: "EF4444").opacity(0.15))
                            .frame(width: 60, height: 60)
                        VStack(spacing: 2) {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 16))
                            Text("-\(Int(totalDrain))%")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundColor(Color(hex: "EF4444"))
                    }
                    Text("Total Drain")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            
            // Drain breakdown
            VStack(spacing: 8) {
                breakdownRow("Activity", value: breakdown.activity, icon: "flame.fill", color: Color(hex: "FF6B6B"))
                breakdownRow("Time Awake", value: breakdown.time, icon: "clock.fill", color: Color(hex: "3B82F6"))
                breakdownRow("Stress Impact", value: breakdown.stress, icon: "brain.head.profile", color: Color(hex: "F59E0B"))
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func breakdownRow(_ title: String, value: Double, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(color)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 13, weight: .medium))
            Spacer()
            Text("-\(Int(value))%")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(color)
            
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: geo.size.width * (value / 30))
            }
            .frame(width: 50, height: 6)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.08)))
    }
    
    // MARK: - Peak Windows Card
    private var peakWindowsCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Peak Performance Windows")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Image(systemName: "sparkles")
                    .foregroundColor(Color(hex: "F59E0B"))
            }
            
            if peakEnergyWindows.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                    Text("No peak windows detected yet today")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .padding(16)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(peakEnergyWindows.prefix(3).enumerated()), id: \.offset) { index, window in
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(hex: "10B981").opacity(0.15))
                                    .frame(width: 44, height: 44)
                                Text("\(index + 1)")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(Color(hex: "10B981"))
                            }
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(formatHour(window.start)) - \(formatHour(window.end))")
                                    .font(.system(size: 15, weight: .semibold))
                                Text(window.quality)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Color(hex: "10B981"))
                            }
                            
                            Spacer()
                            
                            Image(systemName: "bolt.fill")
                                .foregroundColor(Color(hex: "F59E0B"))
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F8F8FA")))
                    }
                }
            }
            
            // Recommendation
            HStack(spacing: 10) {
                Image(systemName: "lightbulb.fill")
                    .foregroundColor(Color(hex: "F59E0B"))
                Text("Schedule demanding tasks during peak windows for best results")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "F59E0B").opacity(0.08)))
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // MARK: - Factors Card
    private var factorsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Contributing Factors")
                .font(.system(size: 17, weight: .bold))
            
            VStack(spacing: 12) {
                sleepFactorRow
                activityFactorRow
                hrvFactorRow
                heartRateFactorRow
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private var sleepFactorRow: some View {
        let sleepHours = metrics?.sleepHours ?? 0
        let sleepValue = String(format: "%.1f hrs", sleepHours)
        let sleepImpact = sleepHours >= 7 ? "+Charging" : "-Low Charge"
        let sleepProgress = min(sleepHours / 8.0, 1.0)
        return factorRow("Sleep Quality", value: sleepValue, impact: sleepImpact, progress: sleepProgress, color: Color(hex: "8B5CF6"), icon: "moon.fill")
    }
    
    private var activityFactorRow: some View {
        let activeCal = metrics?.activeCalories ?? 0
        let activityValue = "\(Int(activeCal)) kcal"
        let activityImpact = activeCal > 400 ? "-Heavy" : "-Moderate"
        let activityProgress = min(activeCal / 600.0, 1.0)
        return factorRow("Activity Load", value: activityValue, impact: activityImpact, progress: activityProgress, color: Color(hex: "FF6B6B"), icon: "flame.fill")
    }
    
    private var hrvFactorRow: some View {
        let hrv = metrics?.hrv ?? 0
        let hrvValue = String(format: "%.0f ms", hrv)
        let hrvImpact: String = {
            if hrv > 50 { return "+High" }
            else if hrv > 30 { return "~Normal" }
            else { return "-Low" }
        }()
        let hrvProgress = min(hrv / 70.0, 1.0)
        return factorRow("Recovery (HRV)", value: hrvValue, impact: hrvImpact, progress: hrvProgress, color: Color(hex: "10B981"), icon: "waveform.path.ecg")
    }
    
    private var heartRateFactorRow: some View {
        let rhrRaw = metrics?.restingHeartRate ?? 60
        let rhr = Double(rhrRaw)
        let rhrValue = "\(Int(rhrRaw)) bpm"
        let rhrImpact: String = {
            if rhr < 65 { return "+Recovered" }
            else if rhr < 75 { return "~Normal" }
            else { return "-Elevated" }
        }()
        let rhrProgress = max(0, min(1 - (rhr - 50.0) / 40.0, 1.0))
        return factorRow("Resting HR", value: rhrValue, impact: rhrImpact, progress: rhrProgress, color: Color(hex: "EF4444"), icon: "heart.fill")
    }
    
    private func factorRow(_ title: String, value: String, impact: String, progress: Double, color: Color, icon: String) -> some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundColor(color)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                Spacer()
                Text(value)
                    .font(.system(size: 14, weight: .bold))
                Text(impact)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(impact.hasPrefix("+") ? Color(hex: "10B981") : (impact.hasPrefix("-") ? Color(hex: "EF4444") : Color(hex: "F59E0B")))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill((impact.hasPrefix("+") ? Color(hex: "10B981") : (impact.hasPrefix("-") ? Color(hex: "EF4444") : Color(hex: "F59E0B"))).opacity(0.12)))
            }
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 6)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F8F8FA")))
    }
    
    // MARK: - Weekly Comparison Card
    private var weeklyComparisonCard: some View {
        let last7 = Array(allMetrics.filter { $0.sleepHours > 0 }.prefix(7))
        let avgBattery = weeklyAverageBattery
        let diff = batteryLevel - avgBattery
        
        return VStack(spacing: 16) {
            HStack {
                Text("Weekly Comparison")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                    Text("\(abs(diff))%")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(diff >= 0 ? Color(hex: "10B981") : Color(hex: "EF4444"))
            }
            
            HStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text("\(batteryLevel)%")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(batteryColor)
                    Text("Today")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                VStack(spacing: 4) {
                    Text("vs")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                VStack(spacing: 4) {
                    Text("\(avgBattery)%")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.secondary)
                    Text("7-Day Avg")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            
            // 7-day trend bars
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(last7.reversed(), id: \.id) { m in
                    let isToday = Calendar.current.isDateInToday(m.date)
                    let dayBattery = Int(min(m.sleepHours / 8.0 * 80, 80))
                    
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(isToday ? batteryColor : batteryColor.opacity(0.4))
                            .frame(height: max(CGFloat(dayBattery) * 0.6, 4))
                        
                        Text(dayAbbr(m.date))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(isToday ? batteryColor : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 70)
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // MARK: - Tomorrow Forecast Card
    private var tomorrowForecastCard: some View {
        let forecast = tomorrowForecast
        let forecastColor = forecast.level >= 70 ? Color(hex: "10B981") : (forecast.level >= 50 ? Color(hex: "F59E0B") : Color(hex: "EF4444"))
        
        return VStack(spacing: 16) {
            HStack {
                Text("Tomorrow's Forecast")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Image(systemName: "sparkles")
                    .foregroundColor(forecastColor)
            }
            
            HStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(forecastColor.opacity(0.2), lineWidth: 8)
                        .frame(width: 80, height: 80)
                    Circle()
                        .trim(from: 0, to: CGFloat(forecast.level) / 100)
                        .stroke(forecastColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .frame(width: 80, height: 80)
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(forecast.level)")
                            .font(.system(size: 24, weight: .bold))
                        Text("%")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text("Predicted Energy")
                        .font(.system(size: 14, weight: .semibold))
                    Text(forecast.recommendation)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineSpacing(2)
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // MARK: - Tips Card
    private var tipsCard: some View {
        let personalizedTips = generatePersonalizedTips()
        
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Recharge Strategies")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text("Personalized")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(hex: "8B5CF6"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(hex: "8B5CF6").opacity(0.12)))
            }
            
            VStack(alignment: .leading, spacing: 10) {
                ForEach(personalizedTips, id: \.text) { tip in
                    HStack(alignment: .top, spacing: 12) {
                        Text(tip.emoji)
                            .font(.system(size: 18))
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tip.title)
                                .font(.system(size: 13, weight: .semibold))
                            Text(tip.text)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineSpacing(2)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }
    
    private struct EnergyTip {
        let emoji: String
        let title: String
        let text: String
    }
    
    private func generatePersonalizedTips() -> [EnergyTip] {
        var tips: [EnergyTip] = []
        
        let sleepHours = metrics?.sleepHours ?? 7
        let hrv = metrics?.hrv ?? 50
        let activeCal = metrics?.activeCalories ?? 0
        
        if sleepHours < 7 {
            tips.append(EnergyTip(emoji: "😴", title: "Prioritize Sleep", text: "You got \(String(format: "%.1f", sleepHours))h last night. Aim for 7-8h tonight to boost tomorrow's energy by 15-20%."))
        }
        
        if hrv < 40 {
            tips.append(EnergyTip(emoji: "🧘", title: "Recovery Focus", text: "Your HRV suggests high stress. Try 5 minutes of deep breathing or a short walk to improve recovery."))
        }
        
        if batteryLevel < 40 {
            tips.append(EnergyTip(emoji: "⚡", title: "Quick Recharge", text: "A 10-20 minute power nap can boost alertness without affecting night sleep."))
        }
        
        if activeCal > 400 {
            tips.append(EnergyTip(emoji: "🍎", title: "Fuel Up", text: "High activity today! A protein-rich snack will help sustain energy levels."))
        }
        
        // Always include these general tips
        tips.append(EnergyTip(emoji: "☀️", title: "Morning Light", text: "15 min of morning sunlight helps regulate circadian rhythm and boosts daytime energy."))
        tips.append(EnergyTip(emoji: "💧", title: "Stay Hydrated", text: "Even mild dehydration reduces energy by 20%. Aim for 8 glasses throughout the day."))
        
        return Array(tips.prefix(5))
    }
    
    // MARK: - Helper Functions
    private func formatHour(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h a"
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date)
    }
    
    private func formatHourShort(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "ha"
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date).lowercased()
    }
    
    private func dayAbbr(_ date: Date) -> String {
        String(DateFormatter().weekdaySymbols[Calendar.current.component(.weekday, from: date) - 1].prefix(1))
    }
}

// MARK: - Stress Detail Sheet (Enhanced Pro Version)
struct StressDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    
    let stressLevel: Int
    let metrics: HealthMetrics?
    let allMetrics: [HealthMetrics]
    let heartRateReadings: [HeartRateReading]
    let hourlyTimeline: [(hour: Int, level: Int, label: String)]
    
    @State private var isBreathingActive = false
    @State private var breathPhase: BreathPhase = .inhale
    @State private var breathProgress: CGFloat = 0
    @State private var stressChartSelectedIndex: Int? = nil
    
    init(stressLevel: Int, metrics: HealthMetrics?, allMetrics: [HealthMetrics], heartRateReadings: [HeartRateReading], hourlyTimeline: [(hour: Int, level: Int, label: String)] = []) {
        self.stressLevel = stressLevel
        self.metrics = metrics
        self.allMetrics = allMetrics
        self.heartRateReadings = heartRateReadings
        self.hourlyTimeline = hourlyTimeline
    }
    
    private var stressColor: Color {
        switch stressLevel {
        case 0...25: return Color(hex: "10B981")
        case 26...50: return Color(hex: "3B82F6")
        case 51...70: return Color(hex: "F59E0B")
        case 71...85: return Color(hex: "F97316")
        default: return Color(hex: "EF4444")
        }
    }
    
    private var stressLabel: String {
        switch stressLevel {
        case 0...25: return "Calm"
        case 26...50: return "Relaxed"
        case 51...70: return "Moderate"
        case 71...85: return "Elevated"
        default: return "High Stress"
        }
    }
    
    private var stressIcon: String {
        switch stressLevel {
        case 0...25: return "leaf.fill"
        case 26...50: return "wind"
        case 51...70: return "cloud.fill"
        case 71...85: return "cloud.bolt.fill"
        default: return "bolt.horizontal.fill"
        }
    }
    
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04), lineWidth: 1)
            )
            .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.04), radius: 10, x: 0, y: 4)
    }
    
    // Calculate stress contributors
    private var stressContributors: [(name: String, impact: Int, icon: String, color: Color)] {
        var contributors: [(name: String, impact: Int, icon: String, color: Color)] = []
        
        let hrv = metrics?.hrv ?? 50
        let sleep = metrics?.sleepHours ?? 7
        let rhr = metrics?.restingHeartRate ?? 65
        
        // HRV contribution
        if hrv < 30 {
            contributors.append(("Low HRV", 35, "waveform.path.ecg", Color(hex: "EF4444")))
        } else if hrv < 45 {
            contributors.append(("Below Average HRV", 20, "waveform.path.ecg", Color(hex: "F59E0B")))
        } else {
            contributors.append(("Good HRV", -10, "waveform.path.ecg", Color(hex: "10B981")))
        }
        
        // Sleep contribution
        if sleep < 6 {
            contributors.append(("Poor Sleep", 30, "moon.zzz.fill", Color(hex: "EF4444")))
        } else if sleep < 7 {
            contributors.append(("Light Sleep Debt", 15, "moon.zzz.fill", Color(hex: "F59E0B")))
        } else {
            contributors.append(("Good Sleep", -10, "moon.zzz.fill", Color(hex: "10B981")))
        }
        
        // Resting HR contribution
        if rhr > 75 {
            contributors.append(("Elevated HR", 20, "heart.fill", Color(hex: "EF4444")))
        } else if rhr > 68 {
            contributors.append(("Slightly High HR", 10, "heart.fill", Color(hex: "F59E0B")))
        } else {
            contributors.append(("Optimal HR", -5, "heart.fill", Color(hex: "10B981")))
        }
        
        // Time of day contribution
        let hour = Calendar.current.component(.hour, from: Date())
        if hour >= 14 && hour <= 16 {
            contributors.append(("Afternoon Slump", 10, "sun.max.fill", Color(hex: "F59E0B")))
        }
        
        return contributors.sorted { abs($0.impact) > abs($1.impact) }
    }
    
    // Find calm periods from timeline
    private var calmPeriods: [(start: Int, end: Int, avgLevel: Int)] {
        guard hourlyTimeline.count >= 2 else { return [] }
        
        var periods: [(start: Int, end: Int, avgLevel: Int)] = []
        var currentStart: Int? = nil
        var currentLevels: [Int] = []
        
        for entry in hourlyTimeline {
            if entry.level <= 40 {
                if currentStart == nil {
                    currentStart = entry.hour
                }
                currentLevels.append(entry.level)
            } else {
                if let start = currentStart, !currentLevels.isEmpty {
                    let avg = currentLevels.reduce(0, +) / currentLevels.count
                    periods.append((start, entry.hour - 1, avg))
                    currentStart = nil
                    currentLevels = []
                }
            }
        }
        
        if let start = currentStart, !currentLevels.isEmpty {
            let avg = currentLevels.reduce(0, +) / currentLevels.count
            periods.append((start, hourlyTimeline.last!.hour, avg))
        }
        
        return periods
    }
    
    // Weekly stress trend
    private var weeklyStressTrend: (average: Int, trend: String, change: Int) {
        let last7 = Array(allMetrics.prefix(7))
        guard !last7.isEmpty else { return (stressLevel, "stable", 0) }
        
        // Estimate stress from HRV and sleep
        let avgHRV = last7.filter { $0.hrv > 0 }.map { $0.hrv }.reduce(0, +) / max(Double(last7.filter { $0.hrv > 0 }.count), 1)
        let avgSleep = last7.reduce(0.0) { $0 + $1.sleepHours } / Double(last7.count)
        
        var avgStress = 50
        if avgHRV < 30 { avgStress += 25 }
        else if avgHRV < 45 { avgStress += 10 }
        else if avgHRV > 60 { avgStress -= 10 }
        
        if avgSleep < 6 { avgStress += 20 }
        else if avgSleep < 7 { avgStress += 10 }
        else if avgSleep >= 8 { avgStress -= 10 }
        
        avgStress = max(0, min(100, avgStress))
        
        let change = stressLevel - avgStress
        let trend = change > 10 ? "increasing" : (change < -10 ? "decreasing" : "stable")
        
        return (avgStress, trend, change)
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA")).ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        currentStatusCard
                        hourlyChartCard
                        stressContributorsCard
                        calmPeriodsCard
                        hrvCorrelationCard
                        weeklyTrendCard
                        breathingExerciseCard
                        managementTipsCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Stress Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(stressColor)
                }
            }
        }
    }
    
    // MARK: - Current Status Card
    private var currentStatusCard: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Current Stress Level")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Text(stressLabel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(stressColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(stressColor.opacity(0.15)))
            }
            
            HStack(spacing: 24) {
                // Enhanced stress gauge
                ZStack {
                    // Background arc
                    Circle()
                        .trim(from: 0.2, to: 0.8)
                        .stroke(
                            LinearGradient(
                                colors: [Color(hex: "10B981").opacity(0.2), Color(hex: "F59E0B").opacity(0.2), Color(hex: "EF4444").opacity(0.2)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round)
                        )
                        .frame(width: 110, height: 110)
                        .rotationEffect(.degrees(90))
                    
                    // Progress arc
                    Circle()
                        .trim(from: 0.2, to: 0.2 + (0.6 * CGFloat(stressLevel) / 100))
                        .stroke(stressColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .frame(width: 110, height: 110)
                        .rotationEffect(.degrees(90))
                    
                    VStack(spacing: 4) {
                        Image(systemName: stressIcon)
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(stressColor)
                        Text("\(stressLevel)")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("/ 100")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                
                VStack(alignment: .leading, spacing: 10) {
                    Text(stressDescription)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineSpacing(4)
                    
                    // Quick stats
                    HStack(spacing: 16) {
                        quickStat("HRV", value: "\(Int(metrics?.hrv ?? 0))", unit: "ms")
                        quickStat("RHR", value: "\(Int(metrics?.restingHeartRate ?? 0))", unit: "bpm")
                    }
                }
                
                Spacer()
            }
            
            // Enhanced stress level bar
            VStack(spacing: 8) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        // Zone gradient
                        LinearGradient(
                            colors: [Color(hex: "10B981"), Color(hex: "3B82F6"), Color(hex: "F59E0B"), Color(hex: "EF4444")],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .opacity(0.3)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        
                        // Current level indicator with glow
                        Circle()
                            .fill(stressColor)
                            .frame(width: 18, height: 18)
                            .shadow(color: stressColor.opacity(0.6), radius: 4)
                            .offset(x: max(9, min(geo.size.width - 9, geo.size.width * CGFloat(stressLevel) / 100 - 9)))
                    }
                }
                .frame(height: 14)
                
                HStack {
                    Text("Calm").font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: "10B981"))
                    Spacer()
                    Text("Relaxed").font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: "3B82F6"))
                    Spacer()
                    Text("Moderate").font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: "F59E0B"))
                    Spacer()
                    Text("High").font(.system(size: 9, weight: .medium)).foregroundColor(Color(hex: "EF4444"))
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func quickStat(_ title: String, value: String, unit: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 16, weight: .bold))
                Text(unit)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F8F8FA")))
    }
    
    private var stressDescription: String {
        switch stressLevel {
        case 0...25:
            return "Deep relaxation state. Ideal for creative work and learning."
        case 26...50:
            return "Healthy baseline. Normal alertness without physiological strain."
        case 51...70:
            return "Moderate activation. Consider scheduled breaks to maintain balance."
        case 71...85:
            return "Elevated stress response. Your body signals need for recovery."
        default:
            return "High stress detected. Prioritize immediate relaxation techniques."
        }
    }
    
    // MARK: - Hourly Chart Card
    private var hourlyChartCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Today's Stress Pattern")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if let lowest = hourlyTimeline.min(by: { $0.level < $1.level }) {
                    Text("Calmest: \(formatHour(lowest.hour))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(hex: "10B981"))
                }
            }
            
            if hourlyTimeline.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 28))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("Stress pattern will populate throughout the day")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(height: 160)
            } else {
                // Enhanced area chart with zones
                GeometryReader { geo in
                    let width = geo.size.width
                    let height = geo.size.height
                    let pointSpacing = width / CGFloat(max(hourlyTimeline.count - 1, 1))
                    
                    ZStack {
                        // Stress zone backgrounds
                        VStack(spacing: 0) {
                            Color(hex: "EF4444").opacity(0.05).frame(height: height * 0.25)
                            Color(hex: "F59E0B").opacity(0.05).frame(height: height * 0.25)
                            Color(hex: "3B82F6").opacity(0.05).frame(height: height * 0.25)
                            Color(hex: "10B981").opacity(0.05).frame(height: height * 0.25)
                        }
                        
                        // Grid lines
                        ForEach([25, 50, 75], id: \.self) { line in
                            Path { path in
                                let y = height * (1 - CGFloat(line) / 100)
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: width, y: y))
                            }
                            .stroke(Color.secondary.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [4]))
                        }
                        
                        // Area fill
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: height))
                            for (index, entry) in hourlyTimeline.enumerated() {
                                let x = CGFloat(index) * pointSpacing
                                let y = height * (1 - CGFloat(entry.level) / 100)
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                            path.addLine(to: CGPoint(x: CGFloat(hourlyTimeline.count - 1) * pointSpacing, y: height))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [stressColor.opacity(0.4), stressColor.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        
                        // Line with gradient
                        Path { path in
                            for (index, entry) in hourlyTimeline.enumerated() {
                                let x = CGFloat(index) * pointSpacing
                                let y = height * (1 - CGFloat(entry.level) / 100)
                                if index == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                        }
                        .stroke(
                            LinearGradient(
                                colors: hourlyTimeline.map { colorForLevel($0.level) },
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                        )
                        
                        // Data points for significant changes
                        ForEach(Array(hourlyTimeline.enumerated()), id: \.offset) { index, entry in
                            let x = CGFloat(index) * pointSpacing
                            let y = height * (1 - CGFloat(entry.level) / 100)
                            
                            if isSignificantPoint(at: index) {
                                Circle()
                                    .fill(colorForLevel(entry.level))
                                    .frame(width: 8, height: 8)
                                    .position(x: x, y: y)
                            }
                        }
                        
                        // Current point
                        if let last = hourlyTimeline.last {
                            let x = CGFloat(hourlyTimeline.count - 1) * pointSpacing
                            let y = height * (1 - CGFloat(last.level) / 100)
                            Circle()
                                .fill(colorForLevel(last.level))
                                .frame(width: 12, height: 12)
                                .position(x: x, y: y)
                                .shadow(color: colorForLevel(last.level).opacity(0.5), radius: 4)
                        }
                        
                        // Scrubber overlay (drag to inspect)
                        if let selectedIndex = stressChartSelectedIndex, selectedIndex >= 0, selectedIndex < hourlyTimeline.count {
                            let entry = hourlyTimeline[selectedIndex]
                            let x = CGFloat(selectedIndex) * pointSpacing
                            let y = height * (1 - CGFloat(entry.level) / 100)
                            let c = colorForLevel(entry.level)
                            let tooltipX = min(max(x, 72), width - 72)
                            
                            // Crosshair
                            Path { path in
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: height))
                            }
                            .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4]))
                            
                            // Focus dot
                            Circle()
                                .fill(c)
                                .frame(width: 12, height: 12)
                                .overlay(Circle().stroke(Color.white.opacity(colorScheme == .dark ? 0.5 : 0.8), lineWidth: 2))
                                .position(x: x, y: y)
                            
                            // Tooltip
                            VStack(spacing: 2) {
                                Text(formatHour(entry.hour))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                Text("\(entry.level) • \(entry.label)")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(colorScheme == .dark ? Color(hex: "0A0A0B").opacity(0.85) : Color.white.opacity(0.95))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.06), lineWidth: 1)
                                    )
                                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.0 : 0.08), radius: 8, x: 0, y: 4)
                            )
                            .position(x: tooltipX, y: 18)
                            .animation(.easeOut(duration: 0.12), value: selectedIndex)
                        }
                    }
                    .contentShape(Rectangle())
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { value in
                                let x = min(max(0, value.location.x), width)
                                let denom = max(pointSpacing, 1)
                                let rawIndex = Int(round(x / denom))
                                let clamped = min(max(0, rawIndex), hourlyTimeline.count - 1)
                                stressChartSelectedIndex = clamped
                            }
                    )
                }
                .frame(height: 160)
                
                // Hour labels
                HStack {
                    ForEach(Array(stride(from: 6, through: 22, by: 4)), id: \.self) { hour in
                        Text(formatHourShort(hour))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                        if hour < 22 { Spacer() }
                    }
                }
                
                // Zone labels
                HStack(spacing: 16) {
                    zoneLegend(Color(hex: "10B981"), "Calm")
                    zoneLegend(Color(hex: "3B82F6"), "Relaxed")
                    zoneLegend(Color(hex: "F59E0B"), "Moderate")
                    zoneLegend(Color(hex: "EF4444"), "High")
                }
                .padding(.top, 4)
                
                Text("Drag on the chart to see exact time & level")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func zoneLegend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 9, weight: .medium)).foregroundColor(.secondary)
        }
    }
    
    private func colorForLevel(_ level: Int) -> Color {
        switch level {
        case 0...25: return Color(hex: "10B981")
        case 26...50: return Color(hex: "3B82F6")
        case 51...70: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }
    
    private func isSignificantPoint(at index: Int) -> Bool {
        guard index > 0 && index < hourlyTimeline.count - 1 else { return false }
        let prev = hourlyTimeline[index - 1].level
        let curr = hourlyTimeline[index].level
        let next = hourlyTimeline[index + 1].level
        return abs(curr - prev) > 15 || abs(curr - next) > 15
    }
    
    // MARK: - Stress Contributors Card
    private var stressContributorsCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Stress Contributors")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Image(systemName: "chart.pie.fill")
                    .foregroundColor(stressColor)
            }
            
            VStack(spacing: 10) {
                ForEach(stressContributors, id: \.name) { contributor in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(contributor.color.opacity(0.15))
                                .frame(width: 40, height: 40)
                            Image(systemName: contributor.icon)
                                .font(.system(size: 16))
                                .foregroundColor(contributor.color)
                        }
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text(contributor.name)
                                .font(.system(size: 14, weight: .semibold))
                            
                            GeometryReader { geo in
                                ZStack(alignment: contributor.impact >= 0 ? .leading : .trailing) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.secondary.opacity(0.15))
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(contributor.color)
                                        .frame(width: geo.size.width * CGFloat(abs(contributor.impact)) / 40)
                                }
                            }
                            .frame(height: 6)
                        }
                        
                        Text(contributor.impact >= 0 ? "+\(contributor.impact)%" : "\(contributor.impact)%")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(contributor.color)
                            .frame(width: 50, alignment: .trailing)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F8F8FA")))
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // MARK: - Calm Periods Card
    private var calmPeriodsCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Calm Periods Today")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Image(systemName: "leaf.fill")
                    .foregroundColor(Color(hex: "10B981"))
            }
            
            if calmPeriods.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary.opacity(0.5))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No extended calm periods yet")
                            .font(.system(size: 13, weight: .medium))
                        Text("Take a break to create one!")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(16)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(calmPeriods.enumerated()), id: \.offset) { index, period in
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color(hex: "10B981").opacity(0.15))
                                    .frame(width: 48, height: 48)
                                VStack(spacing: 0) {
                                    Text("\(period.avgLevel)")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(Color(hex: "10B981"))
                                    Text("avg")
                                        .font(.system(size: 9))
                                        .foregroundColor(.secondary)
                                }
                            }
                            
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(formatHour(period.start)) - \(formatHour(period.end))")
                                    .font(.system(size: 15, weight: .semibold))
                                Text(calmPeriodDuration(period.start, period.end))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Color(hex: "10B981"))
                            }
                            
                            Spacer()
                            
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(Color(hex: "10B981"))
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: "10B981").opacity(0.08)))
                    }
                }
            }
            
            // Tip
            HStack(spacing: 10) {
                Image(systemName: "lightbulb.fill")
                    .foregroundColor(Color(hex: "10B981"))
                Text("Scheduling regular calm periods improves overall stress resilience")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "10B981").opacity(0.08)))
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func calmPeriodDuration(_ start: Int, _ end: Int) -> String {
        let duration = end - start + 1
        return duration == 1 ? "1 hour" : "\(duration) hours of calm"
    }
    
    // MARK: - HRV Correlation Card
    private var hrvCorrelationCard: some View {
        let hrv = metrics?.hrv ?? 0
        let hrvStatus: (label: String, color: Color, explanation: String) = {
            if hrv >= 60 {
                return ("Excellent", Color(hex: "10B981"), "High HRV indicates strong parasympathetic activity and stress resilience.")
            } else if hrv >= 45 {
                return ("Good", Color(hex: "3B82F6"), "Your nervous system is well-balanced. Maintain healthy habits.")
            } else if hrv >= 30 {
                return ("Moderate", Color(hex: "F59E0B"), "HRV suggests some stress load. Focus on recovery activities.")
            } else {
                return ("Low", Color(hex: "EF4444"), "Low HRV indicates high sympathetic activity. Prioritize rest and relaxation.")
            }
        }()
        
        return VStack(spacing: 16) {
            HStack {
                Text("HRV & Stress Correlation")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text(hrvStatus.label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(hrvStatus.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(hrvStatus.color.opacity(0.15)))
            }
            
            HStack(spacing: 20) {
                // HRV gauge
                ZStack {
                    Circle()
                        .stroke(hrvStatus.color.opacity(0.2), lineWidth: 10)
                        .frame(width: 80, height: 80)
                    Circle()
                        .trim(from: 0, to: min(hrv / 80, 1))
                        .stroke(hrvStatus.color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .frame(width: 80, height: 80)
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(Int(hrv))")
                            .font(.system(size: 22, weight: .bold))
                        Text("ms")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text(hrvStatus.explanation)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineSpacing(2)
                    
                    // HRV-Stress inverse relationship indicator
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.right")
                            .foregroundColor(Color(hex: "10B981"))
                        Text("HRV")
                            .font(.system(size: 11, weight: .medium))
                        Text("=")
                            .foregroundColor(.secondary)
                        Image(systemName: "arrow.down.right")
                            .foregroundColor(Color(hex: "EF4444"))
                        Text("Stress")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color(hex: "F8F8FA")))
                }
            }
        }
        .padding(20)
        .background(cardBackground)
    }
    
    // MARK: - Weekly Trend Card
    private var weeklyTrendCard: some View {
        let trend = weeklyStressTrend
        let trendColor = trend.trend == "decreasing" ? Color(hex: "10B981") : (trend.trend == "increasing" ? Color(hex: "EF4444") : Color(hex: "3B82F6"))
        let trendIcon = trend.trend == "decreasing" ? "arrow.down.right" : (trend.trend == "increasing" ? "arrow.up.right" : "arrow.right")
        
        return VStack(spacing: 16) {
            HStack {
                Text("Weekly Stress Trend")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: trendIcon)
                        .font(.system(size: 10, weight: .bold))
                    Text(trend.trend.capitalized)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(trendColor)
            }
            
            HStack(spacing: 20) {
                VStack(spacing: 4) {
                    Text("\(stressLevel)")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(stressColor)
                    Text("Today")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                VStack(spacing: 4) {
                    Text("vs")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                VStack(spacing: 4) {
                    Text("\(trend.average)")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(.secondary)
                    Text("7-Day Avg")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                }
                
                if trend.change != 0 {
                    VStack(spacing: 4) {
                        Text(trend.change > 0 ? "+\(trend.change)" : "\(trend.change)")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(trendColor)
                        Text("Change")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            // Interpretation
            HStack(spacing: 10) {
                Image(systemName: trend.trend == "decreasing" ? "checkmark.circle.fill" : (trend.trend == "increasing" ? "exclamationmark.triangle.fill" : "info.circle.fill"))
                    .foregroundColor(trendColor)
                Text(trendInterpretation(trend.trend))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(trendColor.opacity(0.08)))
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func trendInterpretation(_ trend: String) -> String {
        switch trend {
        case "decreasing":
            return "Your stress is trending down. Keep up the good habits!"
        case "increasing":
            return "Stress has been rising. Consider adding more recovery activities."
        default:
            return "Stress levels are stable. Maintain your current routines."
        }
    }
    
    // MARK: - Breathing Exercise Card
    private enum BreathPhase {
        case inhale, hold, exhale
        var instruction: String {
            switch self {
            case .inhale: return "Breathe In"
            case .hold: return "Hold"
            case .exhale: return "Breathe Out"
            }
        }
        var duration: Double {
            switch self {
            case .inhale: return 4
            case .hold: return 7
            case .exhale: return 8
            }
        }
    }
    
    private var breathingExerciseCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Quick Stress Relief")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text("4-7-8 Technique")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: "8B5CF6"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(hex: "8B5CF6").opacity(0.12)))
            }
            
            if isBreathingActive {
                // Active breathing visualization
                VStack(spacing: 16) {
                    ZStack {
                        // Animated circles
                        Circle()
                            .fill(Color(hex: "8B5CF6").opacity(0.1))
                            .frame(width: 120 + breathProgress * 40, height: 120 + breathProgress * 40)
                        
                        Circle()
                            .fill(Color(hex: "8B5CF6").opacity(0.2))
                            .frame(width: 90 + breathProgress * 30, height: 90 + breathProgress * 30)
                        
                        Circle()
                            .fill(Color(hex: "8B5CF6"))
                            .frame(width: 60 + breathProgress * 20, height: 60 + breathProgress * 20)
                        
                        Text(breathPhase.instruction)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .frame(height: 180)
                    
                    Button {
                        isBreathingActive = false
                    } label: {
                        Text("Stop")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: "EF4444"))
                            .padding(.horizontal, 24)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color(hex: "EF4444").opacity(0.12)))
                    }
                }
            } else {
                // Start button
                VStack(spacing: 12) {
                    HStack(spacing: 16) {
                        breathStep("4s", "Inhale", Color(hex: "3B82F6"))
                        Image(systemName: "arrow.right")
                            .foregroundColor(.secondary)
                        breathStep("7s", "Hold", Color(hex: "8B5CF6"))
                        Image(systemName: "arrow.right")
                            .foregroundColor(.secondary)
                        breathStep("8s", "Exhale", Color(hex: "10B981"))
                    }
                    
                    Button {
                        startBreathingExercise()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "lungs.fill")
                            Text("Start Breathing Exercise")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: "8B5CF6"), Color(hex: "3B82F6")],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .clipShape(Capsule())
                    }
                }
            }
            
            Text("The 4-7-8 technique activates your parasympathetic nervous system, reducing stress within minutes.")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .background(cardBackground)
    }
    
    private func breathStep(_ duration: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(duration)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
        }
    }
    
    private func startBreathingExercise() {
        isBreathingActive = true
        breathPhase = .inhale
        breathProgress = 0
        
        // Animate through phases
        withAnimation(.easeInOut(duration: 4)) {
            breathProgress = 1
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            guard isBreathingActive else { return }
            breathPhase = .hold
            withAnimation(.linear(duration: 7)) {
                breathProgress = 0.8
            }
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 11) {
            guard isBreathingActive else { return }
            breathPhase = .exhale
            withAnimation(.easeOut(duration: 8)) {
                breathProgress = 0
            }
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 19) {
            guard isBreathingActive else { return }
            startBreathingExercise() // Loop
        }
    }
    
    // MARK: - Management Tips Card
    private var managementTipsCard: some View {
        let personalizedTips = generatePersonalizedTips()
        
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Stress Management")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Text("Personalized")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(hex: "8B5CF6"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color(hex: "8B5CF6").opacity(0.12)))
            }
            
            VStack(alignment: .leading, spacing: 12) {
                ForEach(personalizedTips, id: \.title) { tip in
                    HStack(alignment: .top, spacing: 12) {
                        Text(tip.emoji)
                            .font(.system(size: 20))
                            .frame(width: 32)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tip.title)
                                .font(.system(size: 14, weight: .semibold))
                            Text(tip.description)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineSpacing(2)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }
    
    private struct StressTip {
        let emoji: String
        let title: String
        let description: String
    }
    
    private func generatePersonalizedTips() -> [StressTip] {
        var tips: [StressTip] = []
        
        let hrv = metrics?.hrv ?? 50
        let sleep = metrics?.sleepHours ?? 7
        let rhr = metrics?.restingHeartRate ?? 65
        
        if stressLevel > 70 {
            tips.append(StressTip(emoji: "🧘", title: "Immediate Relief", description: "Try the 4-7-8 breathing technique above or a 5-minute mindfulness session."))
        }
        
        if hrv < 40 {
            tips.append(StressTip(emoji: "💚", title: "Boost Your HRV", description: "Cold water on your face for 30 seconds can quickly activate your vagus nerve."))
        }
        
        if sleep < 7 {
            tips.append(StressTip(emoji: "😴", title: "Prioritize Sleep", description: "Sleep debt amplifies stress. Aim to add 30 extra minutes tonight."))
        }
        
        if rhr > 70 {
            tips.append(StressTip(emoji: "🚶", title: "Active Recovery", description: "A gentle 15-minute walk can lower heart rate and reduce cortisol."))
        }
        
        // General tips
        tips.append(StressTip(emoji: "🌿", title: "Nature Break", description: "Even 5 minutes outdoors or viewing nature images reduces stress hormones."))
        tips.append(StressTip(emoji: "📵", title: "Digital Detox", description: "Set phone aside for 30 min before bed to improve sleep and reduce mental load."))
        tips.append(StressTip(emoji: "💧", title: "Stay Hydrated", description: "Dehydration increases cortisol. Keep water nearby throughout the day."))
        
        return Array(tips.prefix(5))
    }
    
    // MARK: - Helper Functions
    private func formatHour(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h a"
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date)
    }
    
    private func formatHourShort(_ hour: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "ha"
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return formatter.string(from: date).lowercased()
    }
}

