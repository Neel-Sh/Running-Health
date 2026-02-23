import SwiftUI
import CoreData
import HealthKit
import UIKit

// MARK: - Nutrition View

struct NutritionView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var userProfile = UserProfileManager.shared

    // Goal Settings
    @AppStorage("nutrition_target_weight") private var targetWeight: Double = 0
    @AppStorage("nutrition_goal_type") private var goalTypeRaw = NutritionGoalType.fatLoss.rawValue
    @AppStorage("nutrition_weekly_change") private var weeklyChangeRate: Double = 0.5 // kg per week
    @AppStorage("creatine_daily_target") private var creatineDailyTarget: Double = 5.0

    @State private var showingAddSheet = false
    @State private var addMode: NutritionAddMode = .describe
    @State private var showingGoalSheet = false
    @State private var showingAdvancedSettings = false
    @State private var showAIError = false
    @State private var aiErrorMessage = ""

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \NutritionEntry.createdAt, ascending: false)],
        predicate: NSPredicate(format: "createdAt >= %@", Calendar.current.startOfDay(for: Date()) as NSDate),
        animation: .default
    )
    private var todaysEntries: FetchedResults<NutritionEntry>

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)],
        predicate: NSPredicate(format: "date >= %@", Calendar.current.date(byAdding: .day, value: -13, to: Date())! as NSDate),
        animation: .default
    )
    private var recentMetrics: FetchedResults<HealthMetrics>

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \SupplementEntry.createdAt, ascending: false)],
        predicate: NSPredicate(format: "createdAt >= %@ AND name == %@", Calendar.current.startOfDay(for: Date()) as NSDate, "Creatine"),
        animation: .default
    )
    private var todaysCreatine: FetchedResults<SupplementEntry>

    // MARK: - Computed Properties

    private var goalType: NutritionGoalType {
        NutritionGoalType(rawValue: goalTypeRaw) ?? .fatLoss
    }

    private var currentWeight: Double {
        if let weight = userProfile.weight, weight > 0 { return weight }
        if let metrics = recentMetrics.first, metrics.bodyWeight > 0 { return metrics.bodyWeight }
        return 0
    }

    private var bodyFatPercent: Double? {
        let recent = recentMetrics.compactMap { $0.bodyFatPercentage > 0 ? $0.bodyFatPercentage : nil }
        return recent.first
    }

    private var leanMassKg: Double? {
        if let metrics = recentMetrics.first, metrics.leanBodyMass > 0 {
            return metrics.leanBodyMass
        }
        guard currentWeight > 0, let bf = bodyFatPercent else { return nil }
        return currentWeight * (1.0 - bf / 100.0)
    }

    private var avgActiveCalories: Double {
        let last7 = recentMetrics.prefix(7).map { $0.activeCalories }.filter { $0 > 0 }
        guard !last7.isEmpty else { return 300 } // Default estimate
        return last7.reduce(0, +) / Double(last7.count)
    }

    private var todaysActiveCalories: Double {
        recentMetrics.first?.activeCalories ?? 0
    }

    private var todaysBasalCalories: Double {
        if let bmr = calculatedTargets?.bmr, bmr > 0 {
            return bmr
        }
        return recentMetrics.first?.basalCalories ?? 0
    }

    private var todaysTDEE: Double {
        todaysBasalCalories + todaysActiveCalories
    }

    private var todaysDeficit: Double {
        todaysTDEE - totals.calories
    }

    // Body composition prediction helpers
    private var predictedWeeklyFatChangeKg: Double {
        // 7700 kcal = 1 kg of fat
        // Use actual deficit if available, otherwise use planned deficit
        let dailyDeficit = todaysDeficit > 0 ? todaysDeficit : (calculatedTargets?.tdee ?? 2000) - (calculatedTargets?.calories ?? 2000)
        return (dailyDeficit * 7) / 7700.0
    }

    private var predictedDailyFatChangeGrams: Double {
        // Convert daily deficit to grams of fat
        return (todaysDeficit / 7700.0) * 1000
    }

    private var predictedBodyFatIn4Weeks: Double? {
        guard let currentBF = bodyFatPercent, currentWeight > 0 else { return nil }

        // Calculate fat mass change over 4 weeks
        let fatMassLost = predictedWeeklyFatChangeKg * 4
        let currentFatMass = currentWeight * (currentBF / 100.0)
        let newFatMass = max(0, currentFatMass - fatMassLost)

        // Assume small muscle gain during deficit (if lifting) or loss
        let muscleChange: Double = goalType == .muscleGain ? 0.5 : (goalType == .fatLoss ? -0.2 : 0)
        let newWeight = currentWeight - fatMassLost + muscleChange

        guard newWeight > 0 else { return nil }
        return (newFatMass / newWeight) * 100
    }

    private var predictedWeightIn4Weeks: Double {
        guard currentWeight > 0 else { return 0 }
        let totalChange = predictedWeeklyFatChangeKg * 4
        // For muscle gain, add estimated muscle
        let muscleGain = goalType == .muscleGain ? 0.5 : 0
        return currentWeight - totalChange + muscleGain
    }

    private var calculatedTargets: NutritionTargets? {
        guard currentWeight > 0,
              let height = userProfile.height, height > 0,
              let age = userProfile.age else { return nil }

        let profile = NutritionBodyProfile(
            weightKg: currentWeight,
            heightCm: height,
            age: age,
            biologicalSex: userProfile.biologicalSex,
            bodyFatPercent: bodyFatPercent,
            leanBodyMassKg: leanMassKg,
            activeCaloriesAvg: avgActiveCalories
        )

        // Calculate deficit/surplus based on weekly change rate
        let weeklyDeficitCal = weeklyChangeRate * 7700 / 7 // calories per day
        let tdee = estimatedTDEE(profile: profile)
        let deficitPercent = weeklyDeficitCal / tdee

        return NutritionCalculator.targets(
            profile: profile,
            goal: goalType,
            deficitPercent: deficitPercent,
            proteinPerKg: NutritionCalculator.recommendedProteinPerKg(bodyFatPercent: bodyFatPercent),
            fatPerKg: NutritionCalculator.recommendedFatPerKg()
        )
    }

    private func estimatedTDEE(profile: NutritionBodyProfile) -> Double {
        let bmr: Double
        if let leanMass = profile.leanBodyMassKg, leanMass > 0 {
            bmr = 370 + (21.6 * leanMass)
        } else {
            let sexConstant: Double = profile.biologicalSex == .male ? 5 : (profile.biologicalSex == .female ? -161 : -78)
            bmr = 10 * profile.weightKg + 6.25 * profile.heightCm - 5 * Double(profile.age) + sexConstant
        }
        return bmr + (profile.activeCaloriesAvg ?? 300)
    }

    private var totals: (calories: Double, protein: Double, carbs: Double, fat: Double) {
        let calories = todaysEntries.reduce(0) { $0 + $1.calories }
        let protein = todaysEntries.reduce(0) { $0 + $1.protein }
        let carbs = todaysEntries.reduce(0) { $0 + $1.carbs }
        let fat = todaysEntries.reduce(0) { $0 + $1.fat }
        return (calories, protein, carbs, fat)
    }

    private var weightToLose: Double {
        guard targetWeight > 0, currentWeight > 0 else { return 0 }
        return currentWeight - targetWeight
    }

    private var weeksToGoal: Int {
        guard weeklyChangeRate > 0, abs(weightToLose) > 0 else { return 0 }
        return Int(ceil(abs(weightToLose) / weeklyChangeRate))
    }

    // MARK: - Colors

    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")
    }

    private var cardBackground: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
    }

    private var textPrimary: Color {
        colorScheme == .dark ? .white : Color(hex: "1A1A1A")
    }

    private var textSecondary: Color {
        colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563")
    }

    private var textTertiary: Color {
        colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF")
    }

    private var accentColor: Color { Color(hex: "6366F1") }
    private var successColor: Color { Color(hex: "10B981") }
    private var warningColor: Color { Color(hex: "F59E0B") }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    goalCard
                    dailyTargetsCard
                    todaysProgressCard
                    logFoodCard
                    quickAddCard
                    if !todaysEntries.isEmpty {
                        foodLogCard
                    }
                    creatineCard
                    advancedSettingsCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 100)
            }
            .background(backgroundColor.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Nutrition")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(textPrimary)
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                NutritionAddFoodSheet(mode: addMode, onSave: addEntry)
            }
            .sheet(isPresented: $showingGoalSheet) {
                GoalSetupSheet(
                    currentWeight: currentWeight,
                    targetWeight: $targetWeight,
                    goalType: $goalTypeRaw,
                    weeklyChange: $weeklyChangeRate
                )
            }
            .alert("Error", isPresented: $showAIError) {
                Button("OK") { }
            } message: {
                Text(aiErrorMessage)
            }
            .onAppear {
                // Auto-set target weight if not set
                if targetWeight <= 0 && currentWeight > 0 {
                    targetWeight = currentWeight
                }
            }
        }
    }

    // MARK: - Goal Card

    private var goalCard: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("My Goal")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(textTertiary)
                        .textCase(.uppercase)
                        .tracking(0.5)

                    Text(goalType.title)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(textPrimary)
                }

                Spacer()

                Button {
                    showingGoalSheet = true
                } label: {
                    Text("Edit")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(accentColor)
                }
            }

            if currentWeight > 0 && targetWeight > 0 {
                HStack(spacing: 0) {
                    // Current Weight
                    VStack(spacing: 4) {
                        Text("Current")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(textTertiary)
                        Text(String(format: "%.1f", currentWeight))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundColor(textPrimary)
                        Text("kg")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(textSecondary)
                    }
                    .frame(maxWidth: .infinity)

                    // Arrow
                    VStack(spacing: 4) {
                        Image(systemName: goalType == .muscleGain ? "arrow.up.right" : (goalType == .fatLoss ? "arrow.down.right" : "arrow.right"))
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(goalTypeColor)
                        if weeksToGoal > 0 {
                            Text("\(weeksToGoal) weeks")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(textTertiary)
                        }
                    }
                    .frame(width: 80)

                    // Target Weight
                    VStack(spacing: 4) {
                        Text("Target")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(textTertiary)
                        Text(String(format: "%.1f", targetWeight))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundColor(goalTypeColor)
                        Text("kg")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.vertical, 16)
                .background(goalTypeColor.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Button {
                    showingGoalSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "target")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Set Your Weight Goal")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            // Body composition info
            if let bf = bodyFatPercent, let lean = leanMassKg {
                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Image(systemName: "percent")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(warningColor)
                        Text("Body Fat: \(String(format: "%.1f", bf))%")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(textSecondary)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(successColor)
                        Text("Lean Mass: \(String(format: "%.1f", lean)) kg")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(textSecondary)
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var goalTypeColor: Color {
        switch goalType {
        case .fatLoss: return Color(hex: "EF4444")
        case .maintenance: return Color(hex: "3B82F6")
        case .muscleGain: return successColor
        }
    }

    // MARK: - Daily Targets Card

    private var dailyTargetsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Daily Targets")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(textTertiary)
                    .textCase(.uppercase)
                    .tracking(0.5)

                Spacer()

                if calculatedTargets != nil {
                    Text("Adjusted for activity")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(successColor)
                }
            }

            if let targets = calculatedTargets {
                // Show activity bonus if user burned more than expected
                let activityBonus = adjustedCalorieTarget - targets.calories
                if activityBonus > 50 {
                    HStack(spacing: 6) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 11))
                            .foregroundColor(Color(hex: "F97316"))
                        Text("+\(Int(activityBonus)) kcal from today's activity")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color(hex: "F97316"))
                        Spacer()
                    }
                    .padding(10)
                    .background(Color(hex: "F97316").opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    targetTile(
                        icon: "flame.fill",
                        label: "Calories",
                        value: "\(Int(adjustedCalorieTarget))",
                        unit: "kcal",
                        color: Color(hex: "F97316")
                    )
                    targetTile(
                        icon: "bolt.fill",
                        label: "Protein",
                        value: "\(Int(targets.protein))",
                        unit: "g",
                        color: successColor
                    )
                    targetTile(
                        icon: "leaf.fill",
                        label: "Carbs",
                        value: "\(Int(targets.carbs))",
                        unit: "g",
                        color: Color(hex: "3B82F6")
                    )
                    targetTile(
                        icon: "drop.fill",
                        label: "Fat",
                        value: "\(Int(targets.fat))",
                        unit: "g",
                        color: warningColor
                    )
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.badge.questionmark")
                        .font(.system(size: 32))
                        .foregroundColor(textTertiary)

                    Text("Complete your profile to see personalized targets")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(textSecondary)
                        .multilineTextAlignment(.center)

                    Text("We need your age, height, and weight from Settings")
                        .font(.system(size: 12))
                        .foregroundColor(textTertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func targetTile(icon: String, label: String, value: String, unit: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.15))
                    .frame(width: 40, height: 40)

                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(value)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(textPrimary)
                    Text(unit)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(textTertiary)
                }

                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(textTertiary)
            }

            Spacer()
        }
        .padding(14)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(color.opacity(0.2), lineWidth: 1)
        )
    }

    // MARK: - Today's Progress Card

    // Smart adjusted target: accounts for actual activity burned today
    // If you burned more than expected, you can eat more and still hit your deficit goal
    private var adjustedCalorieTarget: Double {
        let baseTarget = calculatedTargets?.calories ?? 2000
        let plannedTDEE = calculatedTargets?.tdee ?? 2000
        let plannedDeficit = plannedTDEE - baseTarget

        // Adjusted target = actual TDEE - planned deficit
        // This allows eating more on active days while maintaining the same deficit
        return max(1200, todaysTDEE - plannedDeficit)
    }

    private var todaysProgressCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Today's Progress")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(textTertiary)
                    .textCase(.uppercase)
                    .tracking(0.5)

                Spacer()

                Text("\(todaysEntries.count) items logged")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(textTertiary)
            }

            // Use adjusted target that accounts for activity
            let effectiveTarget = adjustedCalorieTarget
            let calorieProgress = min(totals.calories / effectiveTarget, 1.5)

            // Main progress ring
            HStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(accentColor.opacity(0.15), lineWidth: 12)
                        .frame(width: 100, height: 100)

                    Circle()
                        .trim(from: 0, to: min(calorieProgress, 1.0))
                        .stroke(
                            calorieProgress > 1.0 ? Color(hex: "EF4444") : accentColor,
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .frame(width: 100, height: 100)
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 2) {
                        Text("\(Int(totals.calories))")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundColor(textPrimary)
                        Text("of \(Int(effectiveTarget))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(textTertiary)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    macroProgressBar(
                        label: "Protein",
                        current: totals.protein,
                        target: calculatedTargets?.protein ?? 150,
                        color: successColor
                    )
                    macroProgressBar(
                        label: "Carbs",
                        current: totals.carbs,
                        target: calculatedTargets?.carbs ?? 200,
                        color: Color(hex: "3B82F6")
                    )
                    macroProgressBar(
                        label: "Fat",
                        current: totals.fat,
                        target: calculatedTargets?.fat ?? 65,
                        color: warningColor
                    )
                }
            }

            // Smart remaining calories - based on actual deficit, not static target
            let remaining = effectiveTarget - totals.calories
            let inDeficit = todaysDeficit > 0

            // Primary status: Are you in a deficit? (the real goal)
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: inDeficit ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(inDeficit ? successColor : Color(hex: "EF4444"))

                    Text(inDeficit ? "On track! \(Int(todaysDeficit)) kcal deficit" : "In surplus by \(Int(abs(todaysDeficit))) kcal")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(inDeficit ? successColor : Color(hex: "EF4444"))

                    Spacer()
                }

                // Secondary: How much can you still eat
                if remaining > 0 {
                    HStack {
                        Image(systemName: "fork.knife")
                            .font(.system(size: 11))
                            .foregroundColor(accentColor)

                        Text("You can eat \(Int(remaining)) more kcal and stay on target")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(textSecondary)

                        Spacer()
                    }
                }
            }
            .padding(12)
            .background((inDeficit ? successColor : Color(hex: "EF4444")).opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            // MARK: - Energy Balance Section
            energyBalanceSection

            // MARK: - Body Composition Predictions
            bodyCompositionPredictionsSection
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Energy Balance Section

    private var energyBalanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider().opacity(0.3).padding(.vertical, 4)

            HStack {
                Text("Energy Balance")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(textTertiary)
                    .textCase(.uppercase)
                    .tracking(0.5)

                Spacer()

                let deficitColor = todaysDeficit > 0 ? successColor : Color(hex: "EF4444")
                Text(todaysDeficit >= 0 ? "\(Int(todaysDeficit)) kcal deficit" : "\(Int(abs(todaysDeficit))) kcal surplus")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(deficitColor)
            }

            // Energy flow visualization
            HStack(spacing: 0) {
                // Burned (TDEE)
                VStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 14))
                        .foregroundColor(Color(hex: "F97316"))
                    Text("\(Int(todaysTDEE))")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(textPrimary)
                    Text("Burned")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(textTertiary)
                }
                .frame(maxWidth: .infinity)

                // Minus sign
                Text("-")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(textTertiary)

                // Consumed
                VStack(spacing: 4) {
                    Image(systemName: "fork.knife")
                        .font(.system(size: 14))
                        .foregroundColor(Color(hex: "3B82F6"))
                    Text("\(Int(totals.calories))")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(textPrimary)
                    Text("Eaten")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(textTertiary)
                }
                .frame(maxWidth: .infinity)

                // Equals sign
                Text("=")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(textTertiary)

                // Net deficit/surplus
                VStack(spacing: 4) {
                    Image(systemName: todaysDeficit >= 0 ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(todaysDeficit >= 0 ? successColor : Color(hex: "EF4444"))
                    Text("\(Int(abs(todaysDeficit)))")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(todaysDeficit >= 0 ? successColor : Color(hex: "EF4444"))
                    Text(todaysDeficit >= 0 ? "Deficit" : "Surplus")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(textTertiary)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 12)
            .background(backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Activity breakdown
            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Image(systemName: "bed.double.fill")
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "8B5CF6"))
                    Text("BMR: \(Int(todaysBasalCalories))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(textSecondary)
                }

                HStack(spacing: 6) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "F97316"))
                    Text("Activity: \(Int(todaysActiveCalories))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(textSecondary)
                }

                Spacer()
            }
        }
    }

    // MARK: - Body Composition Predictions Section

    private var bodyCompositionPredictionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider().opacity(0.3).padding(.vertical, 4)

            Text("Predictions")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)

            // Daily fat change
            let dailyFatGrams = abs(predictedDailyFatChangeGrams)
            let isBurning = todaysDeficit > 0

            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill((isBurning ? Color(hex: "F97316") : successColor).opacity(0.15))
                        .frame(width: 40, height: 40)

                    Image(systemName: isBurning ? "flame.fill" : "plus.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(isBurning ? Color(hex: "F97316") : successColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(isBurning ? "Burning Fat Today" : "Storing Fat Today")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(textPrimary)

                    Text("~\(Int(dailyFatGrams))g of fat \(isBurning ? "burned" : "stored") based on current deficit")
                        .font(.system(size: 11))
                        .foregroundColor(textSecondary)
                }

                Spacer()
            }
            .padding(12)
            .background(backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // 4-week predictions grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                // Weekly fat change
                predictionTile(
                    icon: goalType == .fatLoss ? "arrow.down.right" : "arrow.up.right",
                    title: "Weekly Change",
                    value: String(format: "%.2f kg", abs(predictedWeeklyFatChangeKg)),
                    subtitle: goalType == .fatLoss ? "fat loss" : (goalType == .muscleGain ? "weight gain" : "maintenance"),
                    color: goalType == .fatLoss ? Color(hex: "F97316") : successColor
                )

                // Predicted weight in 4 weeks
                predictionTile(
                    icon: "scalemass.fill",
                    title: "Weight (4 wks)",
                    value: String(format: "%.1f kg", predictedWeightIn4Weeks),
                    subtitle: "predicted",
                    color: accentColor
                )

                // Predicted body fat in 4 weeks
                if let predictedBF = predictedBodyFatIn4Weeks, let currentBF = bodyFatPercent {
                    let bfChange = currentBF - predictedBF
                    predictionTile(
                        icon: "percent",
                        title: "Body Fat (4 wks)",
                        value: String(format: "%.1f%%", predictedBF),
                        subtitle: bfChange > 0 ? "-\(String(format: "%.1f", bfChange))% from now" : "projected",
                        color: Color(hex: "EF4444")
                    )

                    // Muscle retention/gain
                    let muscleChange = goalType == .muscleGain ? 0.5 : (goalType == .fatLoss ? -0.2 : 0)
                    predictionTile(
                        icon: "figure.strengthtraining.traditional",
                        title: "Lean Mass",
                        value: muscleChange >= 0 ? "+\(String(format: "%.1f", muscleChange)) kg" : "\(String(format: "%.1f", muscleChange)) kg",
                        subtitle: "4-week estimate",
                        color: successColor
                    )
                } else {
                    // Placeholder tiles if no body fat data
                    predictionTile(
                        icon: "percent",
                        title: "Body Fat",
                        value: "--",
                        subtitle: "needs body fat data",
                        color: Color(hex: "EF4444")
                    )

                    predictionTile(
                        icon: "figure.strengthtraining.traditional",
                        title: "Lean Mass",
                        value: "--",
                        subtitle: "needs body fat data",
                        color: successColor
                    )
                }
            }

            // Insight message
            if todaysDeficit > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: 12))
                        .foregroundColor(warningColor)

                    Text(insightMessage)
                        .font(.system(size: 12))
                        .foregroundColor(textSecondary)
                        .lineLimit(2)
                }
                .padding(10)
                .background(warningColor.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private var insightMessage: String {
        let weeklyLoss = predictedWeeklyFatChangeKg

        if weeklyLoss > 1.0 {
            return "Large deficit detected. Consider eating more to preserve muscle mass."
        } else if weeklyLoss > 0.7 {
            return "Aggressive cut. Great for short-term, ensure adequate protein."
        } else if weeklyLoss > 0.4 {
            return "Optimal deficit for fat loss while preserving muscle."
        } else if weeklyLoss > 0 {
            return "Conservative approach. Slower but sustainable progress."
        } else {
            return "Currently in surplus. Good for muscle building phases."
        }
    }

    private func predictionTile(icon: String, title: String, value: String, subtitle: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(textTertiary)
            }

            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(textPrimary)

            Text(subtitle)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(color.opacity(0.15), lineWidth: 1)
        )
    }

    private func macroProgressBar(label: String, current: Double, target: Double, color: Color) -> some View {
        let progress = target > 0 ? min(current / target, 1.5) : 0

        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(textSecondary)
                Spacer()
                Text("\(Int(current))/\(Int(target))g")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(textPrimary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(color.opacity(0.15))
                        .frame(height: 6)

                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(progress > 1.0 ? Color(hex: "EF4444") : color)
                        .frame(width: geo.size.width * min(progress, 1.0), height: 6)
                }
            }
            .frame(height: 6)
        }
    }

    // MARK: - Log Food Card

    // MARK: - Logging Actions

    private var logFoodCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Log Food")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)

            HStack(spacing: 12) {
                actionButton(title: "Scan", subtitle: "Camera", icon: "camera.viewfinder", color: Color(hex: "F97316")) {
                    addMode = .photo
                    showingAddSheet = true
                }

                actionButton(title: "Describe", subtitle: "Text", icon: "text.bubble", color: Color(hex: "3B82F6")) {
                    addMode = .describe
                    showingAddSheet = true
                }

                actionButton(title: "Manual", subtitle: "Custom", icon: "square.and.pencil", color: successColor) {
                    addMode = .manual
                    showingAddSheet = true
                }
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Quick Add Section

    private var quickAddCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Quick Add")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(QuickAddFood.defaults) { food in
                    Button {
                        addQuickFood(food)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: food.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(Color(hex: food.color))
                                .frame(width: 32, height: 32)
                                .background(Color(hex: food.color).opacity(0.15))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(food.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(textPrimary)
                                    .lineLimit(1)
                                Text("\(Int(food.calories)) kcal • \(Int(food.protein))g P")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(textTertiary)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(backgroundColor)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(ScaleButtonStyle())
                }
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func actionButton(title: String, subtitle: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(textPrimary)
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    // MARK: - Food Log Card

    private var foodLogCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Today's Food")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(textTertiary)
                    .textCase(.uppercase)
                    .tracking(0.5)

                Spacer()

                Text("\(Int(totals.calories)) kcal")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(accentColor)
            }

            ForEach(todaysEntries.prefix(5)) { entry in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.displayName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(textPrimary)
                            .lineLimit(1)

                        Text(entry.mealLabel)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(textTertiary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Int(entry.calories)) kcal")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(textPrimary)

                        Text("P\(Int(entry.protein)) C\(Int(entry.carbs)) F\(Int(entry.fat))")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(textTertiary)
                    }
                }
                .padding(.vertical, 8)

                if entry != todaysEntries.prefix(5).last {
                    Divider().opacity(0.3)
                }
            }

            if todaysEntries.count > 5 {
                Text("+ \(todaysEntries.count - 5) more items")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(textTertiary)
                    .padding(.top, 4)
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Creatine Card

    private var creatineCard: some View {
        let totalToday = todaysCreatine.reduce(0) { $0 + $1.doseGrams }
        let progress = creatineDailyTarget > 0 ? min(totalToday / creatineDailyTarget, 1.0) : 0
        let isComplete = totalToday >= creatineDailyTarget

        return VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(hex: "8B5CF6").opacity(0.15))
                            .frame(width: 32, height: 32)

                        Image(systemName: "pill.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: "8B5CF6"))
                    }

                    Text("Creatine")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textPrimary)
                }

                Spacer()

                if isComplete {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                        Text("Done")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(successColor)
                } else {
                    Text("\(Int(totalToday))/\(Int(creatineDailyTarget))g")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(Color(hex: "8B5CF6"))
                }
            }

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(hex: "8B5CF6").opacity(0.15))
                        .frame(height: 8)

                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(hex: "8B5CF6"))
                        .frame(width: geo.size.width * progress, height: 8)
                }
            }
            .frame(height: 8)

            // Quick log buttons
            HStack(spacing: 10) {
                creatineQuickButton(grams: 3)
                creatineQuickButton(grams: 5)

                Spacer()

                // Target adjustment
                Menu {
                    ForEach([3, 5, 10, 15, 20], id: \.self) { target in
                        Button {
                            creatineDailyTarget = Double(target)
                            Haptics.selection()
                        } label: {
                            HStack {
                                Text("\(target)g daily")
                                if Int(creatineDailyTarget) == target {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11))
                        Text("Target")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(textTertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(backgroundColor)
                    .clipShape(Capsule())
                }
            }

            // Today's log (if any)
            if !todaysCreatine.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(todaysCreatine.prefix(3)) { entry in
                        HStack {
                            Text("\(Int(entry.doseGrams))g")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(textPrimary)

                            Spacer()

                            Text(entry.createdAt, style: .time)
                                .font(.system(size: 11))
                                .foregroundColor(textTertiary)

                            Button {
                                deleteCreatineEntry(entry)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(textTertiary)
                                    .frame(width: 20, height: 20)
                                    .background(backgroundColor)
                                    .clipShape(Circle())
                            }
                        }
                    }
                }
                .padding(10)
                .background(backgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func creatineQuickButton(grams: Int) -> some View {
        Button {
            logCreatine(grams: Double(grams))
        } label: {
            Text("+\(grams)g")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color(hex: "8B5CF6"))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(hex: "8B5CF6").opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private func logCreatine(grams: Double) {
        let entry = SupplementEntry(context: viewContext)
        entry.name = "Creatine"
        entry.doseGrams = grams
        entry.unit = "g"
        saveContext()
        Haptics.success()
    }

    private func deleteCreatineEntry(_ entry: SupplementEntry) {
        viewContext.delete(entry)
        saveContext()
        Haptics.selection()
    }

    // MARK: - Advanced Settings Card

    private var advancedSettingsCard: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.35)) {
                    showingAdvancedSettings.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(textTertiary)

                    Text("Advanced Settings")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(textSecondary)

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(textTertiary)
                        .rotationEffect(.degrees(showingAdvancedSettings ? 90 : 0))
                }
                .padding(16)
            }

            if showingAdvancedSettings {
                VStack(alignment: .leading, spacing: 16) {
                    Divider().opacity(0.3)

                    if let targets = calculatedTargets {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Calculation Details")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(textTertiary)

                            HStack {
                                Text("BMR")
                                    .font(.system(size: 13))
                                    .foregroundColor(textSecondary)
                                Spacer()
                                Text("\(Int(targets.bmr)) kcal")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(textPrimary)
                            }

                            HStack {
                                Text("TDEE")
                                    .font(.system(size: 13))
                                    .foregroundColor(textSecondary)
                                Spacer()
                                Text("\(Int(targets.tdee)) kcal")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(textPrimary)
                            }

                            HStack {
                                Text("Method")
                                    .font(.system(size: 13))
                                    .foregroundColor(textSecondary)
                                Spacer()
                                Text(targets.method)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(textPrimary)
                            }

                            HStack {
                                Text("Fiber Target")
                                    .font(.system(size: 13))
                                    .foregroundColor(textSecondary)
                                Spacer()
                                Text("\(Int(targets.fiber)) g")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(textPrimary)
                            }

                            HStack {
                                Text("Sugar Limit")
                                    .font(.system(size: 13))
                                    .foregroundColor(textSecondary)
                                Spacer()
                                Text("\(Int(targets.sugarLimit)) g")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(textPrimary)
                            }
                        }
                    }

                    Text("Targets are calculated using your body composition, activity level, and goal. They update automatically as your data changes.")
                        .font(.system(size: 11))
                        .foregroundColor(textTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Actions

    private func addQuickFood(_ food: QuickAddFood) {
        let entry = NutritionEntry(context: viewContext)
        entry.name = food.name
        entry.serving = food.serving
        entry.calories = food.calories
        entry.protein = food.protein
        entry.carbs = food.carbs
        entry.fat = food.fat
        entry.fiber = food.fiber
        entry.sugar = food.sugar
        entry.sodium = food.sodium
        entry.mealType = food.mealType.rawValue
        entry.source = "quick_add"
        entry.confidence = 1.0
        saveContext()
        Haptics.selection()
    }

    private func addEntry(_ draft: FoodDraft) {
        let entry = NutritionEntry(context: viewContext)
        entry.name = draft.name
        entry.serving = draft.serving
        entry.calories = draft.calories
        entry.protein = draft.protein
        entry.carbs = draft.carbs
        entry.fat = draft.fat
        entry.fiber = draft.fiber
        entry.sugar = draft.sugar
        entry.sodium = draft.sodium
        entry.mealType = draft.mealType.rawValue
        entry.source = draft.source
        entry.confidence = draft.confidence
        entry.notes = draft.notes
        saveContext()
    }

    private func saveContext() {
        do {
            try viewContext.save()
        } catch {
            aiErrorMessage = "Failed to save."
            showAIError = true
        }
    }
}

// MARK: - Goal Setup Sheet

private struct GoalSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let currentWeight: Double
    @Binding var targetWeight: Double
    @Binding var goalType: String
    @Binding var weeklyChange: Double

    @State private var localTarget: Double = 0
    @State private var localGoal: String = ""
    @State private var localWeekly: Double = 0.5

    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")
    }

    private var cardBackground: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
    }

    private var textPrimary: Color {
        colorScheme == .dark ? .white : Color(hex: "1A1A1A")
    }

    private var textSecondary: Color {
        colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563")
    }

    private var textTertiary: Color {
        colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF")
    }

    private var accentColor: Color { Color(hex: "6366F1") }

    private var weightDifference: Double {
        localTarget - currentWeight
    }

    private var estimatedWeeks: Int {
        guard localWeekly > 0, abs(weightDifference) > 0 else { return 0 }
        return Int(ceil(abs(weightDifference) / localWeekly))
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // Goal Type Selection
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What's your goal?")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(textTertiary)
                            .textCase(.uppercase)
                            .tracking(0.5)

                        VStack(spacing: 8) {
                            goalOption(
                                title: "Lose Fat",
                                subtitle: "Calorie deficit to lose weight",
                                icon: "flame.fill",
                                color: Color(hex: "EF4444"),
                                isSelected: localGoal == NutritionGoalType.fatLoss.rawValue
                            ) {
                                localGoal = NutritionGoalType.fatLoss.rawValue
                                Haptics.selection()
                            }

                            goalOption(
                                title: "Maintain Weight",
                                subtitle: "Stay at your current weight",
                                icon: "equal.circle.fill",
                                color: Color(hex: "3B82F6"),
                                isSelected: localGoal == NutritionGoalType.maintenance.rawValue
                            ) {
                                localGoal = NutritionGoalType.maintenance.rawValue
                                localTarget = currentWeight
                                Haptics.selection()
                            }

                            goalOption(
                                title: "Build Muscle",
                                subtitle: "Calorie surplus to gain muscle",
                                icon: "figure.strengthtraining.traditional",
                                color: Color(hex: "10B981"),
                                isSelected: localGoal == NutritionGoalType.muscleGain.rawValue
                            ) {
                                localGoal = NutritionGoalType.muscleGain.rawValue
                                Haptics.selection()
                            }
                        }
                    }

                    // Target Weight
                    if localGoal != NutritionGoalType.maintenance.rawValue {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Target Weight")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(textTertiary)
                                .textCase(.uppercase)
                                .tracking(0.5)

                            VStack(spacing: 16) {
                                HStack {
                                    Text("Current: \(String(format: "%.1f", currentWeight)) kg")
                                        .font(.system(size: 14))
                                        .foregroundColor(textSecondary)

                                    Spacer()

                                    Text("Target: \(String(format: "%.1f", localTarget)) kg")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(accentColor)
                                }

                                HStack(spacing: 16) {
                                    Button {
                                        if localTarget > 40 { localTarget -= 0.5 }
                                        Haptics.selection()
                                    } label: {
                                        Image(systemName: "minus")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(accentColor)
                                            .frame(width: 44, height: 44)
                                            .background(accentColor.opacity(0.1))
                                            .clipShape(Circle())
                                    }

                                    Text("\(String(format: "%.1f", localTarget)) kg")
                                        .font(.system(size: 32, weight: .bold, design: .rounded))
                                        .foregroundColor(textPrimary)
                                        .frame(maxWidth: .infinity)

                                    Button {
                                        if localTarget < 200 { localTarget += 0.5 }
                                        Haptics.selection()
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(accentColor)
                                            .frame(width: 44, height: 44)
                                            .background(accentColor.opacity(0.1))
                                            .clipShape(Circle())
                                    }
                                }

                                Slider(value: $localTarget, in: 40...200, step: 0.5)
                                    .tint(accentColor)
                            }
                            .padding(20)
                            .background(cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        // Weekly Change Rate
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Weekly Change Rate")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(textTertiary)
                                .textCase(.uppercase)
                                .tracking(0.5)

                            VStack(spacing: 12) {
                                HStack {
                                    Text("\(String(format: "%.1f", localWeekly)) kg/week")
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .foregroundColor(textPrimary)

                                    Spacer()

                                    Text(rateDescription)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(rateColor)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(rateColor.opacity(0.1))
                                        .clipShape(Capsule())
                                }

                                Slider(value: $localWeekly, in: 0.25...1.0, step: 0.25)
                                    .tint(rateColor)

                                HStack {
                                    Text("Slow")
                                        .font(.system(size: 11))
                                        .foregroundColor(textTertiary)
                                    Spacer()
                                    Text("Aggressive")
                                        .font(.system(size: 11))
                                        .foregroundColor(textTertiary)
                                }
                            }
                            .padding(20)
                            .background(cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        // Estimate
                        if estimatedWeeks > 0 {
                            HStack {
                                Image(systemName: "calendar")
                                    .font(.system(size: 14))
                                    .foregroundColor(accentColor)

                                Text("Estimated time to goal: ")
                                    .font(.system(size: 14))
                                    .foregroundColor(textSecondary)

                                Text("\(estimatedWeeks) weeks")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(accentColor)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity)
                            .background(accentColor.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                    Spacer(minLength: 40)
                }
                .padding(20)
            }
            .background(backgroundColor.ignoresSafeArea())
            .navigationTitle("Set Your Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        targetWeight = localTarget
                        goalType = localGoal
                        weeklyChange = localWeekly
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(accentColor)
                }
            }
            .onAppear {
                localTarget = targetWeight > 0 ? targetWeight : currentWeight
                localGoal = goalType
                localWeekly = weeklyChange
            }
        }
    }

    private var rateDescription: String {
        switch localWeekly {
        case 0.25: return "Very Safe"
        case 0.5: return "Recommended"
        case 0.75: return "Moderate"
        default: return "Aggressive"
        }
    }

    private var rateColor: Color {
        switch localWeekly {
        case 0.25: return Color(hex: "10B981")
        case 0.5: return Color(hex: "3B82F6")
        case 0.75: return Color(hex: "F59E0B")
        default: return Color(hex: "EF4444")
        }
    }

    private func goalOption(title: String, subtitle: String, icon: String, color: Color, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(color.opacity(0.15))
                        .frame(width: 44, height: 44)

                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(color)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(textPrimary)

                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(textTertiary)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundColor(isSelected ? accentColor : textTertiary)
            }
            .padding(14)
            .background(isSelected ? accentColor.opacity(0.08) : cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? accentColor.opacity(0.3) : Color.clear, lineWidth: 2)
            )
        }
    }
}

// MARK: - Add Food Sheet

private enum NutritionAddMode {
    case photo
    case describe
    case manual
}

private struct NutritionAddFoodSheet: View {
    let mode: NutritionAddMode
    let onSave: (FoodDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var draft = FoodDraft()
    @State private var descriptionText = ""
    @State private var selectedImage: UIImage?
    @State private var isAnalyzing = false
    @State private var analysisComplete = false
    @State private var showImagePicker = false
    @State private var imageSource: UIImagePickerController.SourceType = .camera
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showEditSection = false

    private var cardBackground: Color {
        colorScheme == .dark ? Color.white.opacity(0.05) : Color.white
    }

    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7")
    }

    private var textPrimary: Color {
        colorScheme == .dark ? .white : Color(hex: "1A1A1A")
    }

    private var textSecondary: Color {
        colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563")
    }

    private var textTertiary: Color {
        colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "9CA3AF")
    }

    private var accentColor: Color { Color(hex: "6366F1") }
    private var successColor: Color { Color(hex: "10B981") }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    if mode == .photo {
                        photoSection
                    }

                    if mode == .describe {
                        descriptionSection
                    }

                    // Show results after AI analysis or for manual mode
                    if analysisComplete || mode == .manual {
                        analysisResultSection
                    }

                    // Expandable edit section
                    if (analysisComplete || mode == .manual) && showEditSection {
                        nutritionEditorSection
                    }
                }
                .padding(20)
            }
            .background(backgroundColor.ignoresSafeArea())
            .navigationTitle(mode == .manual ? "Add Food" : (mode == .photo ? "Scan Food" : "Describe Food"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveEntry()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(canSave ? accentColor : textTertiary)
                    .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showImagePicker) {
                ImagePicker(sourceType: imageSource, selectedImage: $selectedImage)
            }
            .onChange(of: selectedImage) { newImage in
                // Auto-analyze when photo is taken/selected
                if newImage != nil && mode == .photo {
                    Task { await analyzeFood() }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") { }
            } message: {
                Text(errorMessage)
            }
            .onAppear {
                // For manual mode, show edit section immediately
                if mode == .manual {
                    showEditSection = true
                }
                // Auto-open camera for photo mode
                if mode == .photo {
                    let cameraAvailable = UIImagePickerController.isSourceTypeAvailable(.camera)
                    imageSource = cameraAvailable ? .camera : .photoLibrary
                    showImagePicker = true
                }
            }
        }
    }

    private var canSave: Bool {
        draft.calories > 0 || draft.protein > 0 || draft.carbs > 0 || draft.fat > 0
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Photo preview with analyzing overlay
            ZStack {
                if let image = selectedImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 200)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(cardBackground)
                        .frame(height: 200)
                        .overlay(
                            VStack(spacing: 12) {
                                Image(systemName: "camera.viewfinder")
                                    .font(.system(size: 36))
                                    .foregroundColor(textTertiary)
                                Text("Take a photo of your food")
                                    .font(.system(size: 14))
                                    .foregroundColor(textSecondary)
                            }
                        )
                }

                // Analyzing overlay
                if isAnalyzing {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.6))
                        .frame(height: 200)
                        .overlay(
                            VStack(spacing: 12) {
                                ProgressView()
                                    .scaleEffect(1.2)
                                    .tint(.white)
                                Text("Analyzing your food...")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.white)
                            }
                        )
                }
            }

            // Retake button (only show if not analyzing)
            if selectedImage != nil && !isAnalyzing {
                HStack(spacing: 12) {
                    Button {
                        let cameraAvailable = UIImagePickerController.isSourceTypeAvailable(.camera)
                        imageSource = cameraAvailable ? .camera : .photoLibrary
                        showImagePicker = true
                    } label: {
                        HStack {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                            Text("Retake")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                        )
                    }
                }
            }

            // Initial camera/library buttons (only when no image)
            if selectedImage == nil {
                HStack(spacing: 12) {
                    let cameraAvailable = UIImagePickerController.isSourceTypeAvailable(.camera)

                    Button {
                        imageSource = .camera
                        showImagePicker = true
                    } label: {
                        HStack {
                            Image(systemName: "camera")
                            Text("Camera")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(!cameraAvailable)
                    .opacity(cameraAvailable ? 1 : 0.5)

                    Button {
                        imageSource = .photoLibrary
                        showImagePicker = true
                    } label: {
                        HStack {
                            Image(systemName: "photo")
                            Text("Library")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(accentColor.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // Analysis result card - shown after AI completes
    private var analysisResultSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header with success indicator
            HStack {
                if draft.confidence > 0 {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(successColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.name.isEmpty ? "Food" : draft.name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(textPrimary)

                    if !draft.serving.isEmpty {
                        Text(draft.serving)
                            .font(.system(size: 13))
                            .foregroundColor(textSecondary)
                    }
                }

                Spacer()

                if draft.confidence > 0 {
                    Text("\(Int(draft.confidence * 100))% confident")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(successColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(successColor.opacity(0.1))
                        .clipShape(Capsule())
                }
            }

            // Macro summary
            HStack(spacing: 0) {
                macroSummaryItem(value: Int(draft.calories), label: "kcal", color: Color(hex: "F97316"))
                macroSummaryItem(value: Int(draft.protein), label: "protein", color: successColor)
                macroSummaryItem(value: Int(draft.carbs), label: "carbs", color: Color(hex: "3B82F6"))
                macroSummaryItem(value: Int(draft.fat), label: "fat", color: Color(hex: "F59E0B"))
            }
            .padding(.vertical, 12)
            .background(backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Edit button
            Button {
                withAnimation(.spring(response: 0.3)) {
                    showEditSection.toggle()
                }
            } label: {
                HStack {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .semibold))
                    Text(showEditSection ? "Hide Details" : "Edit Details")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(showEditSection ? 90 : 0))
                }
                .foregroundColor(textSecondary)
                .padding(12)
                .background(backgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func macroSummaryItem(value: Int, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(textTertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var descriptionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Describe your food")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)

            TextEditor(text: $descriptionText)
                .frame(height: 100)
                .padding(12)
                .background(backgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    Group {
                        if descriptionText.isEmpty {
                            Text("e.g., \"Large bowl of chicken fried rice with vegetables\"")
                                .font(.system(size: 14))
                                .foregroundColor(textTertiary)
                                .padding(16)
                        }
                    },
                    alignment: .topLeading
                )

            analyzeButton
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var analyzeButton: some View {
        Button {
            Task { await analyzeFood() }
        } label: {
            HStack(spacing: 8) {
                if isAnalyzing {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(0.9)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(isAnalyzing ? "Analyzing..." : "Analyze with AI")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(isAnalyzing ? accentColor.opacity(0.7) : accentColor)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .disabled(isAnalyzing)
    }

    private var nutritionEditorSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Nutrition Info")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(textTertiary)
                .textCase(.uppercase)
                .tracking(0.5)

            VStack(spacing: 12) {
                inputField(label: "Food name", text: $draft.name, placeholder: "e.g., Chicken Salad")
                inputField(label: "Serving size", text: $draft.serving, placeholder: "e.g., 1 bowl, 200g")

                Picker("Meal", selection: $draft.mealType) {
                    ForEach(MealType.allCases, id: \.self) { meal in
                        Text(meal.title).tag(meal)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().opacity(0.3)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                numberField(label: "Calories", value: $draft.calories, unit: "kcal", color: Color(hex: "F97316"))
                numberField(label: "Protein", value: $draft.protein, unit: "g", color: Color(hex: "10B981"))
                numberField(label: "Carbs", value: $draft.carbs, unit: "g", color: Color(hex: "3B82F6"))
                numberField(label: "Fat", value: $draft.fat, unit: "g", color: Color(hex: "F59E0B"))
            }

            if draft.confidence > 0 {
                HStack {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                    Text("AI confidence: \(Int(draft.confidence * 100))%")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(accentColor)
                .padding(.top, 4)
            }
        }
        .padding(20)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func inputField(label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(textTertiary)

            TextField(placeholder, text: text)
                .font(.system(size: 15))
                .padding(12)
                .background(backgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func numberField(label: String, value: Binding<Double>, unit: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(textTertiary)
                Spacer()
                Text(unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(color)
            }

            TextField("0", value: value, format: .number)
                .keyboardType(.decimalPad)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .padding(12)
                .background(color.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(color.opacity(0.2), lineWidth: 1)
                )
        }
    }

    private func analyzeFood() async {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        analysisComplete = false
        do {
            let estimate = try await NutritionAIService.shared.analyze(
                description: descriptionText,
                image: selectedImage
            )
            await MainActor.run {
                draft.apply(estimate: estimate)
                isAnalyzing = false
                analysisComplete = true
                Haptics.success()
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                showError = true
                isAnalyzing = false
            }
        }
    }

    private func saveEntry() {
        guard canSave else { return }
        onSave(draft)
        dismiss()
    }
}

// MARK: - Supporting Models

private struct QuickAddFood: Identifiable {
    let id = UUID()
    let name: String
    let serving: String
    let calories: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let fiber: Double
    let sugar: Double
    let sodium: Double
    let icon: String
    let color: String
    let mealType: MealType

    static let defaults: [QuickAddFood] = [
        QuickAddFood(name: "Protein Shake", serving: "1 scoop", calories: 120, protein: 24, carbs: 3, fat: 2, fiber: 1, sugar: 2, sodium: 160, icon: "bolt.fill", color: "3B82F6", mealType: .snack),
        QuickAddFood(name: "Greek Yogurt", serving: "1 cup", calories: 130, protein: 22, carbs: 9, fat: 2, fiber: 0, sugar: 5, sodium: 60, icon: "cup.and.saucer", color: "10B981", mealType: .breakfast),
        QuickAddFood(name: "Chicken Breast", serving: "100g", calories: 165, protein: 31, carbs: 0, fat: 3.6, fiber: 0, sugar: 0, sodium: 74, icon: "flame", color: "F59E0B", mealType: .lunch),
        QuickAddFood(name: "Banana", serving: "1 medium", calories: 105, protein: 1.3, carbs: 27, fat: 0.4, fiber: 3.1, sugar: 14, sodium: 1, icon: "leaf.circle", color: "FACC15", mealType: .snack),
        QuickAddFood(name: "Oatmeal", serving: "1 bowl", calories: 150, protein: 5, carbs: 27, fat: 3, fiber: 4, sugar: 1, sodium: 0, icon: "leaf", color: "F97316", mealType: .breakfast),
        QuickAddFood(name: "Eggs", serving: "2 large", calories: 140, protein: 12, carbs: 1, fat: 10, fiber: 0, sugar: 0, sodium: 140, icon: "oval.fill", color: "EAB308", mealType: .breakfast),
        QuickAddFood(name: "Brown Rice", serving: "1 cup", calories: 215, protein: 5, carbs: 45, fat: 1.8, fiber: 3.5, sugar: 0.7, sodium: 10, icon: "square.grid.2x2", color: "A16207", mealType: .dinner),
        QuickAddFood(name: "Almonds", serving: "1 oz", calories: 164, protein: 6, carbs: 6, fat: 14, fiber: 3.5, sugar: 1, sodium: 1, icon: "circle.grid.cross", color: "8B5CF6", mealType: .snack)
    ]
}

private enum MealType: String, CaseIterable {
    case breakfast
    case lunch
    case dinner
    case snack

    var title: String {
        rawValue.capitalized
    }
}

private struct FoodDraft {
    var name: String = ""
    var serving: String = ""
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fiber: Double = 0
    var sugar: Double = 0
    var sodium: Double = 0
    var mealType: MealType = .snack
    var source: String = "manual"
    var confidence: Double = 0
    var notes: String = ""

    mutating func apply(estimate: NutritionEstimate) {
        name = estimate.name
        serving = estimate.serving
        calories = estimate.calories
        protein = estimate.protein
        carbs = estimate.carbs
        fat = estimate.fat
        fiber = estimate.fiber
        sugar = estimate.sugar
        sodium = estimate.sodium
        confidence = estimate.confidence
        notes = estimate.notes
        source = "ai"
    }
}
