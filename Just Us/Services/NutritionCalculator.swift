import Foundation
import HealthKit

enum NutritionGoalType: String, CaseIterable {
    case fatLoss = "fat_loss"
    case maintenance = "maintenance"
    case muscleGain = "muscle_gain"

    var title: String {
        switch self {
        case .fatLoss: return "Fat Loss"
        case .maintenance: return "Maintain"
        case .muscleGain: return "Muscle Gain"
        }
    }

    var accent: String {
        switch self {
        case .fatLoss: return "F97316"
        case .maintenance: return "3B82F6"
        case .muscleGain: return "10B981"
        }
    }
}

struct NutritionTargets {
    let calories: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let fiber: Double
    let sugarLimit: Double
    let tdee: Double
    let bmr: Double
    let deficitPercent: Double
    let weeklyChangeKg: Double
    let method: String
}

struct NutritionBodyProfile {
    let weightKg: Double
    let heightCm: Double
    let age: Int
    let biologicalSex: HKBiologicalSex
    let bodyFatPercent: Double?
    let leanBodyMassKg: Double?
    let activeCaloriesAvg: Double?
}

enum NutritionCalculator {
    static func targets(
        profile: NutritionBodyProfile,
        goal: NutritionGoalType,
        deficitPercent: Double,
        proteinPerKg: Double,
        fatPerKg: Double
    ) -> NutritionTargets {
        let leanMass = leanMassKg(profile: profile)
        let bmrResult = bmr(profile: profile, leanMassKg: leanMass)
        let tdee = tdeeEstimate(bmr: bmrResult.value, activeCaloriesAvg: profile.activeCaloriesAvg)

        let percent = normalizedPercent(goal: goal, percent: deficitPercent)
        let calorieTarget = calorieTarget(tdee: tdee, goal: goal, percent: percent)

        let proteinTarget = max(0, (leanMass ?? profile.weightKg) * proteinPerKg)
        let fatTarget = max(0, (leanMass ?? profile.weightKg) * fatPerKg)
        let proteinCalories = proteinTarget * 4
        let fatCalories = fatTarget * 9
        let remainingCalories = max(0, calorieTarget - proteinCalories - fatCalories)
        let carbsTarget = remainingCalories / 4

        let fiberTarget = max(15, calorieTarget / 1000 * 14)
        let sugarLimit = max(10, (calorieTarget * 0.10) / 4)

        let weeklyChange = weeklyChangeKg(tdee: tdee, target: calorieTarget)

        return NutritionTargets(
            calories: calorieTarget,
            protein: proteinTarget,
            carbs: carbsTarget,
            fat: fatTarget,
            fiber: fiberTarget,
            sugarLimit: sugarLimit,
            tdee: tdee,
            bmr: bmrResult.value,
            deficitPercent: percent,
            weeklyChangeKg: weeklyChange,
            method: bmrResult.method
        )
    }

    static func recommendedDeficitPercent(bodyFatPercent: Double?) -> Double {
        guard let bf = bodyFatPercent, bf > 0 else {
            return 0.15
        }
        switch bf {
        case 30...:
            return 0.25
        case 25..<30:
            return 0.20
        case 20..<25:
            return 0.17
        case 15..<20:
            return 0.12
        default:
            return 0.10
        }
    }

    static func recommendedProteinPerKg(bodyFatPercent: Double?) -> Double {
        guard let bf = bodyFatPercent, bf > 0 else {
            return 1.8
        }
        if bf >= 25 { return 2.2 }
        if bf >= 18 { return 2.0 }
        return 1.8
    }

    static func recommendedFatPerKg() -> Double {
        0.7
    }

    static func leanMassKg(profile: NutritionBodyProfile) -> Double? {
        if let leanMass = profile.leanBodyMassKg, leanMass > 0 {
            return leanMass
        }
        if let bodyFat = profile.bodyFatPercent, bodyFat > 0 {
            return profile.weightKg * (1.0 - bodyFat / 100.0)
        }
        return nil
    }

    static func weeklyChangeKg(tdee: Double, target: Double) -> Double {
        let dailyDeficit = tdee - target
        return (dailyDeficit * 7) / 7700.0
    }

    private static func normalizedPercent(goal: NutritionGoalType, percent: Double) -> Double {
        let clamped = max(0, min(0.35, percent))
        switch goal {
        case .fatLoss: return clamped
        case .maintenance: return 0
        case .muscleGain: return clamped
        }
    }

    private static func calorieTarget(tdee: Double, goal: NutritionGoalType, percent: Double) -> Double {
        switch goal {
        case .fatLoss:
            return max(1200, tdee * (1.0 - percent))
        case .maintenance:
            return max(1200, tdee)
        case .muscleGain:
            return max(1200, tdee * (1.0 + percent))
        }
    }

    private static func bmr(profile: NutritionBodyProfile, leanMassKg: Double?) -> (value: Double, method: String) {
        if let leanMass = leanMassKg, leanMass > 0 {
            let value = 370 + (21.6 * leanMass)
            return (value, "Katch-McArdle")
        }
        let sexConstant: Double
        switch profile.biologicalSex {
        case .male:
            sexConstant = 5
        case .female:
            sexConstant = -161
        default:
            sexConstant = -78
        }
        let value = 10 * profile.weightKg + 6.25 * profile.heightCm - 5 * Double(profile.age) + sexConstant
        return (value, "Mifflin-St Jeor")
    }

    private static func tdeeEstimate(bmr: Double, activeCaloriesAvg: Double?) -> Double {
        if let active = activeCaloriesAvg, active > 0 {
            return bmr + active
        }
        return bmr * 1.2
    }
}
