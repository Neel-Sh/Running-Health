import Foundation
import CoreData

@objc(HealthMetrics)
public class HealthMetrics: NSManagedObject {
    @NSManaged public var id: UUID
    @NSManaged public var date: Date
    @NSManaged public var restingHeartRate: Int16
    @NSManaged public var hrv: Double // Heart Rate Variability
    @NSManaged public var vo2Max: Double
    @NSManaged public var sleepHours: Double
    @NSManaged public var sleepQuality: Int16 // 1-10 scale
    @NSManaged public var deepSleepHours: Double
    @NSManaged public var remSleepHours: Double
    @NSManaged public var timeInBed: Double // Total time in bed for sleep efficiency calculation
    @NSManaged public var awakeTime: Double // Time spent awake during sleep period (hours)
    @NSManaged public var sleepOnsetLatency: Double // Time to fall asleep (minutes)
    @NSManaged public var bedtimeHour: Int16 // Hour went to bed (0-23)
    @NSManaged public var bedtimeMinute: Int16 // Minute went to bed (0-59)
    @NSManaged public var wakeHour: Int16 // Hour woke up (0-23)
    @NSManaged public var wakeMinute: Int16 // Minute woke up (0-59)
    @NSManaged public var sleepDebt: Double // Daily sleep debt (hours below need)
    @NSManaged public var sleepConsistencyScore: Double // 0-100 bedtime regularity
    @NSManaged public var sleepCycles: Int16 // Number of sleep cycles (~90 min each)
    @NSManaged public var overnightHRVAvg: Double // Average HRV during sleep
    @NSManaged public var personalizedSleepNeed: Double // Individual sleep need (hours)
    @NSManaged public var activityStrainLevel: Double // 0-100 activity strain for the day
    @NSManaged public var bloodOxygen: Double // Blood oxygen saturation percentage
    @NSManaged public var respiratoryRate: Double // Breaths per minute
    @NSManaged public var bodyWeight: Double
    @NSManaged public var bodyFatPercentage: Double
    @NSManaged public var bodyMassIndex: Double
    @NSManaged public var leanBodyMass: Double
    @NSManaged public var wristTemperature: Double
    @NSManaged public var hydrationLevel: Double // liters
    @NSManaged public var stressLevel: Int16 // 1-10 scale
    @NSManaged public var energyLevel: Int16 // 1-10 scale
    @NSManaged public var recoveryScore: Double // 0-100
    @NSManaged public var readinessScore: Double // 0-100
    @NSManaged public var stepCount: Int32
    @NSManaged public var activeCalories: Double
    @NSManaged public var totalCalories: Double
    @NSManaged public var totalDistance: Double
    @NSManaged public var activeMinutes: Int16
    @NSManaged public var workoutCount: Int32
    @NSManaged public var isFromHealthKit: Bool
    @NSManaged public var basalCalories: Double
    @NSManaged public var sleepStagesTimeline: Data? // JSON-encoded [{start, end, stage}]
    
    override public func awakeFromInsert() {
        super.awakeFromInsert()
        self.id = UUID()
        self.date = Date()
        self.restingHeartRate = 0
        self.hrv = 0.0
        self.vo2Max = 0.0
        self.sleepHours = 0.0
        self.sleepQuality = 0
        self.deepSleepHours = 0.0
        self.remSleepHours = 0.0
        self.timeInBed = 0.0
        self.awakeTime = 0.0
        self.sleepOnsetLatency = 0.0
        self.bedtimeHour = 0
        self.bedtimeMinute = 0
        self.wakeHour = 0
        self.wakeMinute = 0
        self.sleepDebt = 0.0
        self.sleepConsistencyScore = 0.0
        self.sleepCycles = 0
        self.overnightHRVAvg = 0.0
        self.personalizedSleepNeed = 8.0
        self.activityStrainLevel = 0.0
        self.bloodOxygen = 0.0
        self.respiratoryRate = 0.0
        self.bodyWeight = 0.0
        self.bodyFatPercentage = 0.0
        self.bodyMassIndex = 0.0
        self.leanBodyMass = 0.0
        self.wristTemperature = 0.0
        self.hydrationLevel = 0.0
        self.stressLevel = 0
        self.energyLevel = 0
        self.recoveryScore = 0.0
        self.readinessScore = 0.0
        self.stepCount = 0
        self.activeCalories = 0.0
        self.totalCalories = 0.0
        self.totalDistance = 0.0
        self.activeMinutes = 0
        self.workoutCount = 0
        self.isFromHealthKit = false
        self.basalCalories = 0.0
    }
}

// New model for detailed heart rate readings throughout the day
@objc(HeartRateReading)
public class HeartRateReading: NSManagedObject {
    @NSManaged public var id: UUID
    @NSManaged public var heartRate: Int16
    @NSManaged public var timestamp: Date
    @NSManaged public var isFromHealthKit: Bool
    @NSManaged public var context: String? // "resting", "workout", "active", "recovery"
    
    override public func awakeFromInsert() {
        super.awakeFromInsert()
        self.id = UUID()
        self.timestamp = Date()
        self.heartRate = 0
        self.isFromHealthKit = false
        self.context = "active"
    }
}

extension HealthMetrics {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<HealthMetrics> {
        return NSFetchRequest<HealthMetrics>(entityName: "HealthMetrics")
    }
}

extension HeartRateReading {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<HeartRateReading> {
        return NSFetchRequest<HeartRateReading>(entityName: "HeartRateReading")
    }
}

extension HealthMetrics: Identifiable {
    // Remove the objectID override - NSManagedObject already provides this
}

// MARK: - Computed Properties
extension HealthMetrics {
    var recoveryStatus: String {
        switch recoveryScore {
        case 80...100: return "Excellent"
        case 60...79: return "Good"
        case 40...59: return "Fair"
        case 20...39: return "Poor"
        default: return "Critical"
        }
    }
    
    var recoveryColor: String {
        switch recoveryScore {
        case 80...100: return "green"
        case 60...79: return "blue"
        case 40...59: return "yellow"
        case 20...39: return "orange"
        default: return "red"
        }
    }
    
    var sleepQualityText: String {
        switch sleepQuality {
        case 8...10: return "Excellent"
        case 6...7: return "Good"
        case 4...5: return "Fair"
        case 2...3: return "Poor"
        default: return "Very Poor"
        }
    }
    
    // MARK: - Sleep Computed Properties
    
    /// Total sleep session duration (sleep + awake time during the night)
    /// This is a more reliable metric than timeInBed which may not always be available
    var sleepSessionDuration: Double {
        // If we have bedtime and wake time, calculate from those
        if bedtimeHour > 0 || wakeHour > 0 {
            var bedMinutes = Int(bedtimeHour) * 60 + Int(bedtimeMinute)
            let wakeMinutes = Int(wakeHour) * 60 + Int(wakeMinute)
            
            // Handle crossing midnight (e.g., 11pm to 7am)
            if bedMinutes > wakeMinutes {
                bedMinutes -= 24 * 60
            }
            let duration = Double(wakeMinutes - bedMinutes) / 60.0
            if duration > 0 && duration < 16 { // Sanity check (max 16 hours)
                return duration
            }
        }
        
        // Fallback: use actual sleep + awake time
        let calculatedDuration = sleepHours + awakeTime
        if calculatedDuration > 0 {
            return calculatedDuration
        }
        
        // Last resort: use timeInBed if available
        return timeInBed > 0 ? timeInBed : sleepHours
    }
    
    /// True sleep efficiency: actual sleep time / total sleep session
    /// Uses sleepSessionDuration which is more reliably available than timeInBed
    var sleepEfficiency: Double {
        let session = sleepSessionDuration
        guard session > 0 else { return 0 }
        return min((sleepHours / session) * 100, 100)
    }
    
    /// Light sleep (calculated as total minus deep and REM)
    var lightSleepHours: Double {
        max(0, sleepHours - deepSleepHours - remSleepHours)
    }
    
    /// Sleep latency status (how long to fall asleep)
    var sleepLatencyStatus: String {
        switch sleepOnsetLatency {
        case 0...10: return "Excellent"
        case 11...20: return "Good"
        case 21...30: return "Fair"
        default: return "Poor"
        }
    }
    
    /// Number of times likely woken (estimated from awake time)
    var estimatedWakeups: Int {
        guard awakeTime > 0 else { return 0 }
        // Average wake episode is ~5-10 minutes
        return max(1, Int(awakeTime * 60 / 7.5))
    }
    
    /// Formatted bedtime string (e.g., "10:30 PM")
    var bedtimeString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        if bedtimeHour == 0 && bedtimeMinute == 0 {
            return "--:--"
        }
        var components = DateComponents()
        components.hour = Int(bedtimeHour)
        components.minute = Int(bedtimeMinute)
        guard let date = Calendar.current.date(from: components) else { return "--:--" }
        return formatter.string(from: date)
    }
    
    /// Formatted wake time string (e.g., "6:45 AM")
    var wakeTimeString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        if wakeHour == 0 && wakeMinute == 0 {
            return "--:--"
        }
        var components = DateComponents()
        components.hour = Int(wakeHour)
        components.minute = Int(wakeMinute)
        guard let date = Calendar.current.date(from: components) else { return "--:--" }
        return formatter.string(from: date)
    }
    
    /// Deep sleep percentage of total sleep
    var deepSleepPercent: Double {
        guard sleepHours > 0 else { return 0 }
        return (deepSleepHours / sleepHours) * 100
    }
    
    /// REM sleep percentage of total sleep
    var remSleepPercent: Double {
        guard sleepHours > 0 else { return 0 }
        return (remSleepHours / sleepHours) * 100
    }
    
    /// Light sleep percentage of total sleep
    var lightSleepPercent: Double {
        guard sleepHours > 0 else { return 0 }
        return (lightSleepHours / sleepHours) * 100
    }
    
    /// Awake percentage of sleep session
    var awakePercent: Double {
        let session = sleepSessionDuration
        guard session > 0 else { return 0 }
        return min((awakeTime / session) * 100, 100)
    }

    // MARK: - Body Metrics Computed Properties

    /// BMI status based on WHO classifications
    var bmiStatus: String {
        switch bodyMassIndex {
        case 0: return "No data"
        case 0.1..<18.5: return "Underweight"
        case 18.5..<25: return "Normal"
        case 25..<30: return "Overweight"
        default: return "Obese"
        }
    }

    /// Body fat percentage status (gender-neutral ranges)
    var bodyFatStatus: String {
        switch bodyFatPercentage {
        case 0: return "No data"
        case 0.1...14: return "Athletic"
        case 14.1...20: return "Fit"
        case 20.1...25: return "Average"
        case 25.1...32: return "Above Average"
        default: return "High"
        }
    }

    /// Wrist temperature status (deviation from baseline)
    var wristTemperatureStatus: String {
        // Wrist temperature is typically reported as deviation from baseline
        // Normal range is typically -1 to +1 degrees Celsius
        switch wristTemperature {
        case 0: return "No data"
        case -0.5...0.5: return "Normal"
        case -1.0..<(-0.5): return "Slightly Low"
        case 0.5...1.0: return "Slightly Elevated"
        case ..<(-1.0): return "Low"
        default: return "Elevated"
        }
    }

    // MARK: - Advanced Sleep Analytics Computed Properties

    /// Daily sleep debt (positive = deficit, negative = surplus)
    var dailySleepDebt: Double {
        let need = personalizedSleepNeed > 0 ? personalizedSleepNeed : 8.0
        return max(0, need - sleepHours)
    }

    /// Sleep performance percentage (actual / needed * 100)
    var sleepPerformancePercent: Double {
        let need = personalizedSleepNeed > 0 ? personalizedSleepNeed : 8.0
        guard need > 0 else { return 0 }
        return min((sleepHours / need) * 100, 150) // Cap at 150%
    }

    /// Sleep consistency status text
    var consistencyStatus: String {
        switch sleepConsistencyScore {
        case 85...100: return "Excellent"
        case 70..<85: return "Good"
        case 55..<70: return "Fair"
        case 40..<55: return "Inconsistent"
        default: return "Poor"
        }
    }

    /// Sleep debt severity status
    var sleepDebtStatus: String {
        switch sleepDebt {
        case ..<2: return "Minimal"
        case 2..<5: return "Moderate"
        case 5..<10: return "Significant"
        case 10..<15: return "High"
        default: return "Severe"
        }
    }

    /// Overnight HRV quality compared to typical baseline
    var overnightHRVStatus: String {
        guard overnightHRVAvg > 0, hrv > 0 else { return "No data" }
        let ratio = overnightHRVAvg / hrv
        switch ratio {
        case 1.1...: return "Elevated"
        case 0.9..<1.1: return "Normal"
        case 0.75..<0.9: return "Slightly Low"
        default: return "Low"
        }
    }

    /// Restorative sleep percentage (Deep + REM combined)
    /// Whoop considers 40-50% optimal for recovery
    var restorativeSleepPercent: Double {
        guard sleepHours > 0 else { return 0 }
        return ((deepSleepHours + remSleepHours) / sleepHours) * 100
    }

    /// Decoded sleep stage timeline for hypnogram rendering
    var decodedSleepStages: [SleepStageSegment] {
        guard let data = sleepStagesTimeline else { return [] }
        return (try? JSONDecoder().decode([SleepStageSegment].self, from: data)) ?? []
    }

    /// Activity strain status
    var strainStatus: String {
        switch activityStrainLevel {
        case 80...100: return "Very High"
        case 60..<80: return "High"
        case 40..<60: return "Moderate"
        case 20..<40: return "Light"
        default: return "Minimal"
        }
    }
}

// MARK: - Sleep Stage Segment (for hypnogram timeline)

struct SleepStageSegment: Codable, Identifiable {
    var id: UUID { UUID() }
    let start: Date
    let end: Date
    let stage: String // "awake", "light", "rem", "deep"

    var duration: TimeInterval { end.timeIntervalSince(start) }
    var durationHours: Double { duration / 3600.0 }

    enum CodingKeys: String, CodingKey {
        case start, end, stage
    }
}
