//
//  CoupleHealthKitService.swift
//  Just Us
//
//  Service for managing couple-specific health data syncing between partners
//

import Foundation
import HealthKit
import FirebaseFirestore
import FirebaseAuth
import Combine

@MainActor
class CoupleHealthKitService: ObservableObject {
    static let shared = CoupleHealthKitService()
    
    private let healthStore = HKHealthStore()
    private let db = Firestore.firestore()
    
    // MARK: - Published Properties
    
    @Published var partnerHealthData: PartnerHealthSnapshot?
    @Published var coupleHealthSummary: CoupleHealthSummary?
    @Published var isLoading = false
    @Published var lastSyncDate: Date?
    @Published var lastSyncTime: Date?  // Alias for ProfileView compatibility
    @Published var syncError: String?
    
    // Health scores for comparison
    @Published var myHealth = HealthScore()
    @Published var partnerHealth = HealthScore()
    
    // Partner status
    @Published var partnerIsActive = false
    @Published var partnerCurrentActivity: String?
    @Published var partnerLastSeen: Date?
    
    private var listeners: [ListenerRegistration] = []
    private var partnerUID: String = ""
    private var coupleId: String = ""
    
    // Background upload throttling (prevents spamming Firestore when HealthKit delivers frequent updates)
    private let lastUploadKey = "coupleHealth_lastUpload"
    private let uploadThrottleSeconds: TimeInterval = 60 * 15 // 15 minutes
    
    private init() {
        print("💕 CoupleHealthKitService initialized")
    }
    
    // MARK: - Configuration
    
    /// Best-effort lazy configuration using persisted partner UID.
    /// This is important for background launches where UI configuration hasn't run yet.
    private func ensureConfiguredFromDefaultsIfPossible() {
        if !coupleId.isEmpty, !partnerUID.isEmpty { return }
        guard let myUID = Auth.auth().currentUser?.uid else { return }
        
        // AppState persists partner UID under this key.
        // (Keep in sync with `AppState.Keys.partnerUID`.)
        if let storedPartnerUID = UserDefaults.standard.string(forKey: "partnerUID"),
           !storedPartnerUID.isEmpty {
            partnerUID = storedPartnerUID
            coupleId = [myUID, storedPartnerUID].sorted().joined(separator: "_")
        }
    }
    
    private func shouldUploadNow(force: Bool) -> Bool {
        if force { return true }
        guard let last = UserDefaults.standard.object(forKey: lastUploadKey) as? Date else { return true }
        return Date().timeIntervalSince(last) >= uploadThrottleSeconds
    }
    
    func configure(partnerUID: String) {
        self.partnerUID = partnerUID
        
        // Create couple ID from sorted UIDs
        guard let myUID = Auth.auth().currentUser?.uid else { return }
        self.coupleId = [myUID, partnerUID].sorted().joined(separator: "_")
        
        // Start listening for partner updates
        setupPartnerListener()
        
        // Initial sync
        Task {
            await syncPartnerData()
        }
    }
    
    // MARK: - Partner Data Sync
    
    func syncPartnerData() async {
        ensureConfiguredFromDefaultsIfPossible()
        guard !partnerUID.isEmpty else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            // Fetch partner's latest health data
            let doc = try await db.collection("couples").document(coupleId)
                .collection("healthData").document(partnerUID).getDocument()

            if let data = doc.data() {
                partnerHealthData = parseHealthSnapshot(from: data)

                partnerIsActive = partnerHealthData?.isActive ?? false
                partnerCurrentActivity = partnerHealthData?.currentActivity
                partnerLastSeen = partnerHealthData?.lastUpdated
            }

            lastSyncDate = Date()
            lastSyncTime = Date()
            syncError = nil

            // Update partner health score
            if let partner = partnerHealthData {
                partnerHealth = HealthScore(from: partner)
            }

        } catch {
            syncError = error.localizedDescription
            print("❌ Error syncing partner data: \(error)")
        }
    }

    /// Parse Firestore document data into PartnerHealthSnapshot
    private func parseHealthSnapshot(from data: [String: Any]) -> PartnerHealthSnapshot {
        PartnerHealthSnapshot(
            // Activity
            steps: data["steps"] as? Int ?? 0,
            activeCalories: data["activeCalories"] as? Double ?? 0,
            exerciseMinutes: data["exerciseMinutes"] as? Int ?? 0,
            distanceKm: data["distanceKm"] as? Double ?? 0,
            // Heart & Vitals
            restingHeartRate: data["restingHeartRate"] as? Int ?? 0,
            currentHeartRate: data["currentHeartRate"] as? Int ?? 0,
            hrv: data["hrv"] as? Double ?? 0,
            vo2Max: data["vo2Max"] as? Double ?? 0,
            bloodOxygen: data["bloodOxygen"] as? Double ?? 0,
            respiratoryRate: data["respiratoryRate"] as? Double ?? 0,
            // Sleep
            sleepHours: data["sleepHours"] as? Double ?? 0,
            sleepQuality: data["sleepQuality"] as? Int ?? 0,
            deepSleepHours: data["deepSleepHours"] as? Double ?? 0,
            remSleepHours: data["remSleepHours"] as? Double ?? 0,
            sleepEfficiency: data["sleepEfficiency"] as? Double ?? 0,
            coreSleepHours: data["coreSleepHours"] as? Double ?? 0,
            awakeMinutes: data["awakeMinutes"] as? Double ?? 0,
            sleepStartTime: (data["sleepStartTime"] as? Timestamp)?.dateValue(),
            sleepEndTime: (data["sleepEndTime"] as? Timestamp)?.dateValue(),
            // Recovery
            recoveryScore: data["recoveryScore"] as? Double ?? 0,
            readinessScore: data["readinessScore"] as? Double ?? 0,
            energyLevel: data["energyLevel"] as? Int ?? 5,
            stressLevel: data["stressLevel"] as? Int ?? 5,
            // Calculated Scores (from partner's DashboardViewModel)
            overallHealthScore: data["overallHealthScore"] as? Int ?? 0,
            bodyBattery: data["bodyBattery"] as? Int ?? 50,
            calculatedStress: data["calculatedStress"] as? Int ?? 25,
            activityScore: data["activityScore"] as? Int ?? 0,
            sleepScore: data["sleepScore"] as? Int ?? 0,
            heartScore: data["heartScore"] as? Int ?? 0,
            // Body
            bodyWeight: data["bodyWeight"] as? Double,
            bodyFatPercentage: data["bodyFatPercentage"] as? Double,
            // Profile
            gender: data["gender"] as? String,
            // Status
            isActive: data["isActive"] as? Bool ?? false,
            currentActivity: data["currentActivity"] as? String,
            lastUpdated: (data["lastUpdated"] as? Timestamp)?.dateValue() ?? Date()
        )
    }
    
    // MARK: - Upload My Health Data

    /// Comprehensive health data upload with all metrics
    func uploadMyHealthData(
        // Activity
        steps: Int,
        activeCalories: Double,
        exerciseMinutes: Int,
        distanceKm: Double,
        // Heart & Vitals
        restingHeartRate: Int,
        currentHeartRate: Int,
        hrv: Double = 0,
        vo2Max: Double = 0,
        bloodOxygen: Double = 0,
        respiratoryRate: Double = 0,
        // Sleep
        sleepHours: Double,
        sleepQuality: Int = 0,
        deepSleepHours: Double = 0,
        remSleepHours: Double = 0,
        sleepEfficiency: Double = 0,
        coreSleepHours: Double = 0,
        awakeMinutes: Double = 0,
        sleepStartTime: Date? = nil,
        sleepEndTime: Date? = nil,
        // Recovery
        recoveryScore: Double = 0,
        readinessScore: Double = 0,
        energyLevel: Int = 5,
        stressLevel: Int = 5,
        // Calculated Scores (from DashboardViewModel)
        overallHealthScore: Int = 0,
        bodyBattery: Int = 50,
        calculatedStress: Int = 25,
        activityScore: Int = 0,
        sleepScore: Int = 0,
        heartScore: Int = 0,
        // Body (optional)
        bodyWeight: Double? = nil,
        bodyFatPercentage: Double? = nil,
        // Status
        isActive: Bool = false,
        currentActivity: String? = nil
    ) async {
        ensureConfiguredFromDefaultsIfPossible()
        guard let myUID = Auth.auth().currentUser?.uid, !coupleId.isEmpty else { return }

        do {
            var data: [String: Any] = [
                // Activity
                "steps": steps,
                "activeCalories": activeCalories,
                "exerciseMinutes": exerciseMinutes,
                "distanceKm": distanceKm,
                // Heart & Vitals
                "restingHeartRate": restingHeartRate,
                "currentHeartRate": currentHeartRate,
                "hrv": hrv,
                "vo2Max": vo2Max,
                "bloodOxygen": bloodOxygen,
                "respiratoryRate": respiratoryRate,
                // Sleep
                "sleepHours": sleepHours,
                "sleepQuality": sleepQuality,
                "deepSleepHours": deepSleepHours,
                "remSleepHours": remSleepHours,
                "sleepEfficiency": sleepEfficiency,
                "coreSleepHours": coreSleepHours,
                "awakeMinutes": awakeMinutes,
                "sleepStartTime": sleepStartTime.map { Timestamp(date: $0) } as Any,
                "sleepEndTime": sleepEndTime.map { Timestamp(date: $0) } as Any,
                // Recovery & Energy
                "recoveryScore": recoveryScore,
                "readinessScore": readinessScore,
                "energyLevel": energyLevel,
                "stressLevel": stressLevel,
                // Calculated Scores (same as My Health dashboard)
                "overallHealthScore": overallHealthScore,
                "bodyBattery": bodyBattery,
                "calculatedStress": calculatedStress,
                "activityScore": activityScore,
                "sleepScore": sleepScore,
                "heartScore": heartScore,
                // Status
                "isActive": isActive,
                "currentActivity": currentActivity as Any,
                "lastUpdated": FieldValue.serverTimestamp()
            ]

            // Add optional body metrics if available
            if let weight = bodyWeight {
                data["bodyWeight"] = weight
            }
            if let bodyFat = bodyFatPercentage {
                data["bodyFatPercentage"] = bodyFat
            }
            
            // Add gender from user profile
            let genderString = UserProfileManager.shared.genderString.lowercased()
            if genderString != "unknown" {
                data["gender"] = genderString
            }

            try await db.collection("couples").document(coupleId)
                .collection("healthData").document(myUID)
                .setData(data, merge: true)

            // Also update local myHealth for instant UI feedback
            myHealth = HealthScore(
                steps: steps,
                activeCalories: activeCalories,
                sleepHours: sleepHours,
                restingHeartRate: restingHeartRate,
                exerciseMinutes: exerciseMinutes,
                totalDistance: distanceKm,
                sleepQuality: sleepQuality,
                hrv: hrv,
                vo2Max: vo2Max,
                bloodOxygen: bloodOxygen,
                respiratoryRate: respiratoryRate,
                deepSleepHours: deepSleepHours,
                remSleepHours: remSleepHours,
                sleepEfficiency: sleepEfficiency,
                coreSleepHours: coreSleepHours,
                awakeMinutes: awakeMinutes,
                sleepStartTime: sleepStartTime,
                sleepEndTime: sleepEndTime,
                recoveryScore: recoveryScore,
                readinessScore: readinessScore,
                energyLevel: energyLevel,
                stressLevel: stressLevel,
                currentHeartRate: currentHeartRate,
                bodyWeight: bodyWeight ?? 0,
                bodyFatPercentage: bodyFatPercentage ?? 0,
                overallHealthScore: overallHealthScore,
                bodyBattery: bodyBattery,
                calculatedStress: calculatedStress,
                activityScore: activityScore,
                sleepScore: sleepScore,
                heartScore: heartScore
            )

            print("✅ Comprehensive health data uploaded to Firebase")

        } catch {
            print("❌ Error uploading health data: \(error)")
        }
    }
    
    /// Upload calculated scores from DashboardViewModel
    /// Call this after the dashboard has finished calculating scores
    func uploadCalculatedScores(
        overallHealthScore: Int,
        bodyBattery: Int,
        stressLevel: Int,
        activityScore: Int,
        sleepScore: Int,
        heartScore: Int,
        recoveryScore: Int
    ) async {
        ensureConfiguredFromDefaultsIfPossible()
        guard let myUID = Auth.auth().currentUser?.uid, !coupleId.isEmpty else { return }
        
        do {
            let data: [String: Any] = [
                "overallHealthScore": overallHealthScore,
                "bodyBattery": bodyBattery,
                "calculatedStress": stressLevel,
                "activityScore": activityScore,
                "sleepScore": sleepScore,
                "heartScore": heartScore,
                "recoveryScore": Double(recoveryScore),
                "lastUpdated": FieldValue.serverTimestamp()
            ]
            
            try await db.collection("couples").document(coupleId)
                .collection("healthData").document(myUID)
                .setData(data, merge: true)
            
            // Update local state
            myHealth.overallHealthScore = overallHealthScore
            myHealth.bodyBattery = bodyBattery
            myHealth.calculatedStress = stressLevel
            myHealth.activityScore = activityScore
            myHealth.sleepScore = sleepScore
            myHealth.heartScore = heartScore
            myHealth.recoveryScore = Double(recoveryScore)
            
            print("✅ Calculated scores uploaded to Firebase")
        } catch {
            print("❌ Error uploading calculated scores: \(error)")
        }
    }
    
    // MARK: - Automatic Health Sync
    
    /// Fetches current health data from HealthKit and uploads to Firebase for partner to see
    func syncAndUploadMyHealthData() async {
        await syncAndUploadMyHealthData(force: false)
    }
    
    /// Fetches current health data from HealthKit and uploads to Firebase for partner to see.
    /// - Parameter force: bypasses throttle (use for workouts/sleep events).
    func syncAndUploadMyHealthData(force: Bool) async {
        ensureConfiguredFromDefaultsIfPossible()
        guard shouldUploadNow(force: force) else {
            return
        }
        guard !coupleId.isEmpty else {
            print("⚠️ CoupleHealthKitService not configured - cannot sync health data")
            return
        }
        
        print("🔄 Auto-syncing health data to Firebase...")
        
        // Fetch today's activity data
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        
        // Fetch all metrics in parallel
        async let steps = fetchTodaySteps()
        async let calories = fetchTodayCalories()
        async let exercise = fetchTodayExerciseMinutes()
        async let distance = fetchTodayDistance()
        async let heartRate = fetchLatestHeartRate()
        async let restingHR = fetchRestingHeartRate()
        async let hrv = fetchHRV()
        async let vo2Max = fetchVO2Max()
        async let bloodOxygen = fetchBloodOxygen()
        async let respRate = fetchRespiratoryRate()
        async let sleepData = fetchLastNightSleep()
        
        // Await all results
        let (s, c, e, d, hr, rhr, hrvVal, vo2, bo, rr, sleep) = await (
            steps, calories, exercise, distance, heartRate, restingHR,
            hrv, vo2Max, bloodOxygen, respRate, sleepData
        )
        
        // Upload to Firebase - include calculated scores from myHealth so partner sees correct values
        await uploadMyHealthData(
            steps: s,
            activeCalories: c,
            exerciseMinutes: e,
            distanceKm: d,
            restingHeartRate: rhr,
            currentHeartRate: hr,
            hrv: hrvVal,
            vo2Max: vo2,
            bloodOxygen: bo,
            respiratoryRate: rr,
            sleepHours: sleep.hours,
            sleepQuality: sleep.quality,
            deepSleepHours: sleep.deep,
            remSleepHours: sleep.rem,
            sleepEfficiency: sleep.efficiency,
            coreSleepHours: sleep.core,
            awakeMinutes: sleep.awake,
            sleepStartTime: sleep.startTime,
            sleepEndTime: sleep.endTime,
            // Include calculated scores from myHealth (set by DashboardViewModel)
            overallHealthScore: myHealth.effectiveHealthScore,
            bodyBattery: myHealth.effectiveBodyBattery,
            calculatedStress: myHealth.effectiveStress,
            activityScore: myHealth.activityScore,
            sleepScore: myHealth.sleepScore,
            heartScore: myHealth.heartScore
        )
        
        UserDefaults.standard.set(Date(), forKey: lastUploadKey)
    }
    
    // MARK: - HealthKit Fetch Helpers
    
    private func fetchTodaySteps() async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return 0 }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                let steps = stats?.sumQuantity()?.doubleValue(for: .count()) ?? 0
                continuation.resume(returning: Int(steps))
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchTodayCalories() async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else { return 0 }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                let cals = stats?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
                continuation.resume(returning: cals)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchTodayExerciseMinutes() async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .appleExerciseTime) else { return 0 }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                let mins = stats?.sumQuantity()?.doubleValue(for: .minute()) ?? 0
                continuation.resume(returning: Int(mins))
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchTodayDistance() async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) else { return 0 }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                let meters = stats?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
                continuation.resume(returning: meters / 1000)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchLatestHeartRate() async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return 0 }
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: 0)
                    return
                }
                let bpm = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                continuation.resume(returning: Int(bpm))
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchRestingHeartRate() async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .restingHeartRate) else { return 0 }
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: 0)
                    return
                }
                let bpm = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                continuation.resume(returning: Int(bpm))
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchHRV() async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN) else { return 0 }
        
        // Get HRV from the last 24 hours to match today's data
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 10, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                guard let samples = samples as? [HKQuantitySample], !samples.isEmpty else {
                    // Fall back to last 7 days if no data today
                    Task {
                        let fallbackHRV = await self.fetchRecentHRVFallback()
                        continuation.resume(returning: fallbackHRV)
                    }
                    return
                }
                // Average the day's HRV readings
                let avgHRV = samples.map { $0.quantity.doubleValue(for: .secondUnit(with: .milli)) }.reduce(0, +) / Double(samples.count)
                continuation.resume(returning: avgHRV)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchRecentHRVFallback() async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN) else { return 0 }
        
        // Get most recent HRV from last 7 days
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: weekAgo, end: Date(), options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: 1, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: 0)
                    return
                }
                let hrv = sample.quantity.doubleValue(for: .secondUnit(with: .milli))
                continuation.resume(returning: hrv)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchVO2Max() async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .vo2Max) else { return 0 }
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: 0)
                    return
                }
                let vo2 = sample.quantity.doubleValue(for: HKUnit(from: "ml/kg*min"))
                continuation.resume(returning: vo2)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchBloodOxygen() async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .oxygenSaturation) else { return 0 }
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: 0)
                    return
                }
                let oxygen = sample.quantity.doubleValue(for: .percent()) * 100
                continuation.resume(returning: oxygen)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchRespiratoryRate() async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .respiratoryRate) else { return 0 }
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: 0)
                    return
                }
                let rate = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                continuation.resume(returning: rate)
            }
            healthStore.execute(query)
        }
    }
    
    /// Fetch last night's sleep data including wake time
    /// Returns tuple with sleep hours, quality, sleep stages, and bed/wake times
    func fetchLastNightSleep() async -> (hours: Double, quality: Int, deep: Double, rem: Double, efficiency: Double, core: Double, awake: Double, startTime: Date?, endTime: Date?) {
        guard let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            return (0, 0, 0, 0, 0, 0, 0, nil, nil)
        }
        
        // Get last night's sleep (yesterday 6pm to today 12pm)
        let calendar = Calendar.current
        let now = Date()
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let startOfSleepWindow = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: yesterday)!
        let endOfSleepWindow = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)!
        
        let predicate = HKQuery.predicateForSamples(withStart: startOfSleepWindow, end: endOfSleepWindow, options: .strictStartDate)
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: sleepType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sortDescriptor]) { _, samples, _ in
                var coreSeconds: Double = 0 // Light/core sleep
                var deepSeconds: Double = 0
                var remSeconds: Double = 0
                var awakeSeconds: Double = 0
                var inBedSeconds: Double = 0
                var earliestSleepStart: Date?
                var latestSleepEnd: Date?
                
                for sample in (samples as? [HKCategorySample]) ?? [] {
                    let duration = sample.endDate.timeIntervalSince(sample.startDate)
                    
                    if #available(iOS 16.0, *) {
                        switch sample.value {
                        case HKCategoryValueSleepAnalysis.asleepCore.rawValue:
                            coreSeconds += duration
                            // Track sleep start/end times
                            if earliestSleepStart == nil || sample.startDate < earliestSleepStart! {
                                earliestSleepStart = sample.startDate
                            }
                            if latestSleepEnd == nil || sample.endDate > latestSleepEnd! {
                                latestSleepEnd = sample.endDate
                            }
                        case HKCategoryValueSleepAnalysis.asleepDeep.rawValue:
                            deepSeconds += duration
                            if earliestSleepStart == nil || sample.startDate < earliestSleepStart! {
                                earliestSleepStart = sample.startDate
                            }
                            if latestSleepEnd == nil || sample.endDate > latestSleepEnd! {
                                latestSleepEnd = sample.endDate
                            }
                        case HKCategoryValueSleepAnalysis.asleepREM.rawValue:
                            remSeconds += duration
                            if earliestSleepStart == nil || sample.startDate < earliestSleepStart! {
                                earliestSleepStart = sample.startDate
                            }
                            if latestSleepEnd == nil || sample.endDate > latestSleepEnd! {
                                latestSleepEnd = sample.endDate
                            }
                        case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue:
                            coreSeconds += duration
                            if earliestSleepStart == nil || sample.startDate < earliestSleepStart! {
                                earliestSleepStart = sample.startDate
                            }
                            if latestSleepEnd == nil || sample.endDate > latestSleepEnd! {
                                latestSleepEnd = sample.endDate
                            }
                        case HKCategoryValueSleepAnalysis.awake.rawValue:
                            awakeSeconds += duration
                        case HKCategoryValueSleepAnalysis.inBed.rawValue:
                            inBedSeconds += duration
                            // Use inBed for start/end if we don't have sleep data
                            if earliestSleepStart == nil || sample.startDate < earliestSleepStart! {
                                earliestSleepStart = sample.startDate
                            }
                            if latestSleepEnd == nil || sample.endDate > latestSleepEnd! {
                                latestSleepEnd = sample.endDate
                            }
                        default:
                            break
                        }
                    } else {
                        switch sample.value {
                        case HKCategoryValueSleepAnalysis.asleep.rawValue:
                            coreSeconds += duration
                            if earliestSleepStart == nil || sample.startDate < earliestSleepStart! {
                                earliestSleepStart = sample.startDate
                            }
                            if latestSleepEnd == nil || sample.endDate > latestSleepEnd! {
                                latestSleepEnd = sample.endDate
                            }
                        case HKCategoryValueSleepAnalysis.inBed.rawValue:
                            inBedSeconds += duration
                        default:
                            break
                        }
                    }
                }
                
                let totalAsleepSeconds = coreSeconds + deepSeconds + remSeconds
                let hours = totalAsleepSeconds / 3600
                let coreHours = coreSeconds / 3600
                let deepHours = deepSeconds / 3600
                let remHours = remSeconds / 3600
                let awakeMinutes = awakeSeconds / 60
                
                // Calculate efficiency (time asleep / time in bed)
                let totalInBed = max(inBedSeconds, totalAsleepSeconds + awakeSeconds)
                let efficiency = totalInBed > 0 ? (totalAsleepSeconds / totalInBed) * 100 : 0
                
                // Calculate quality score (1-10 based on duration and composition)
                var quality = 5
                if hours >= 7 { quality += 2 }
                else if hours >= 6 { quality += 1 }
                else if hours < 5 { quality -= 2 }
                
                if deepHours >= 1 { quality += 1 }
                if remHours >= 1.5 { quality += 1 }
                if efficiency >= 85 { quality += 1 }
                if awakeMinutes < 30 { quality += 1 }
                
                quality = max(1, min(10, quality))
                
                continuation.resume(returning: (hours, quality, deepHours, remHours, efficiency, coreHours, awakeMinutes, earliestSleepStart, latestSleepEnd))
            }
            healthStore.execute(query)
        }
    }
    
    // MARK: - Real-time Listener

    private func setupPartnerListener() {
        guard !partnerUID.isEmpty, !coupleId.isEmpty else { return }

        // Remove existing listeners
        listeners.forEach { $0.remove() }
        listeners.removeAll()

        // Listen for partner health updates
        let listener = db.collection("couples").document(coupleId)
            .collection("healthData").document(partnerUID)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self = self, let data = snapshot?.data() else { return }

                Task { @MainActor in
                    let parsed = self.parseHealthSnapshot(from: data)
                    self.partnerHealthData = parsed
                    self.partnerHealth = HealthScore(from: parsed)

                    self.partnerIsActive = parsed.isActive
                    self.partnerCurrentActivity = parsed.currentActivity
                    self.partnerLastSeen = parsed.lastUpdated

                    // Update sync timestamps so the UI shows "Synced" status
                    self.lastSyncDate = Date()
                    self.lastSyncTime = Date()
                }
            }

        listeners.append(listener)
    }
    
    // MARK: - Couple Summary
    
    func generateCoupleSummary(myData: PartnerHealthSnapshot) -> CoupleHealthSummary? {
        guard let partnerData = partnerHealthData else { return nil }
        
        return CoupleHealthSummary(
            combinedSteps: myData.steps + partnerData.steps,
            combinedCalories: myData.activeCalories + partnerData.activeCalories,
            combinedDistance: myData.distanceKm + partnerData.distanceKm,
            combinedExerciseMinutes: myData.exerciseMinutes + partnerData.exerciseMinutes,
            averageRestingHR: (myData.restingHeartRate + partnerData.restingHeartRate) / 2,
            averageSleep: (myData.sleepHours + partnerData.sleepHours) / 2,
            syncPercentage: calculateSyncPercentage(myData: myData, partnerData: partnerData)
        )
    }
    
    private func calculateSyncPercentage(myData: PartnerHealthSnapshot, partnerData: PartnerHealthSnapshot) -> Double {
        // Calculate how "in sync" the couple is based on activity levels
        var syncScore = 0.0
        var factors = 0.0
        
        // Steps sync (within 20% of each other)
        if myData.steps > 0 && partnerData.steps > 0 {
            let stepsDiff = abs(Double(myData.steps - partnerData.steps)) / Double(max(myData.steps, partnerData.steps))
            syncScore += max(0, 1 - stepsDiff)
            factors += 1
        }
        
        // Activity level sync
        if myData.isActive == partnerData.isActive {
            syncScore += 1
        } else {
            syncScore += 0.5
        }
        factors += 1
        
        // Sleep sync (within 1 hour)
        if myData.sleepHours > 0 && partnerData.sleepHours > 0 {
            let sleepDiff = abs(myData.sleepHours - partnerData.sleepHours)
            syncScore += max(0, 1 - (sleepDiff / 2))
            factors += 1
        }
        
        return factors > 0 ? (syncScore / factors) * 100 : 0
    }
    
    // MARK: - Full Health Sync
    
    func syncAllHealthData() async {
        isLoading = true
        defer { isLoading = false }
        
        // Sync partner data
        await syncPartnerData()
        
        // Update timestamps
        lastSyncDate = Date()
        lastSyncTime = Date()
        
        print("✅ All health data synced")
    }
    
    // MARK: - Update My Health Score
    
    func updateMyHealthScore(steps: Int, calories: Double, sleep: Double, heartRate: Int, exerciseMinutes: Int) {
        // Preserve existing calculated scores while updating basic metrics
        // This prevents wiping out scores when refreshing basic health data
        var updated = myHealth
        updated.steps = steps
        updated.activeCalories = calories
        updated.sleepHours = sleep
        updated.restingHeartRate = heartRate
        updated.exerciseMinutes = exerciseMinutes
        myHealth = updated
    }
    
    /// Updates myHealth with calculated scores from DashboardViewModel
    /// This ensures the Partner tab shows the same values as My Health dashboard
    func setMyCalculatedScores(
        overallHealthScore: Int,
        bodyBattery: Int,
        stress: Int,
        activityScore: Int,
        sleepScore: Int,
        heartScore: Int
    ) {
        var updated = myHealth
        updated.overallHealthScore = overallHealthScore
        updated.bodyBattery = bodyBattery
        updated.calculatedStress = stress
        updated.activityScore = activityScore
        updated.sleepScore = sleepScore
        updated.heartScore = heartScore
        myHealth = updated
    }
    
    // MARK: - Cleanup
    
    func stopListening() {
        listeners.forEach { $0.remove() }
        listeners.removeAll()
    }
    
    deinit {
        Task { @MainActor in
            self.stopListening()
        }
    }
}

// MARK: - Partner Health Snapshot

struct PartnerHealthSnapshot {
    // Activity
    let steps: Int
    let activeCalories: Double
    let exerciseMinutes: Int
    let distanceKm: Double

    // Heart & Vitals
    let restingHeartRate: Int
    let currentHeartRate: Int
    let hrv: Double
    let vo2Max: Double
    let bloodOxygen: Double
    let respiratoryRate: Double

    // Sleep
    let sleepHours: Double
    let sleepQuality: Int // 1-10
    let deepSleepHours: Double
    let remSleepHours: Double
    let sleepEfficiency: Double // percentage
    let coreSleepHours: Double // Light/core sleep
    let awakeMinutes: Double // Time awake during sleep
    let sleepStartTime: Date? // When sleep started
    let sleepEndTime: Date? // When sleep ended

    // Recovery & Readiness
    let recoveryScore: Double // 0-100
    let readinessScore: Double // 0-100
    let energyLevel: Int // 1-10
    let stressLevel: Int // 1-10
    
    // MARK: - Calculated Scores (from partner's DashboardViewModel)
    let overallHealthScore: Int
    let bodyBattery: Int
    let calculatedStress: Int
    let activityScore: Int
    let sleepScore: Int
    let heartScore: Int

    // Body Composition (optional)
    let bodyWeight: Double?
    let bodyFatPercentage: Double?
    
    // Profile
    let gender: String? // "male" or "female"

    // Status
    let isActive: Bool
    let currentActivity: String?
    let lastUpdated: Date

    var formattedLastSeen: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: lastUpdated, relativeTo: Date())
    }

    // Default initializer with all defaults
    init(
        steps: Int = 0,
        activeCalories: Double = 0,
        exerciseMinutes: Int = 0,
        distanceKm: Double = 0,
        restingHeartRate: Int = 0,
        currentHeartRate: Int = 0,
        hrv: Double = 0,
        vo2Max: Double = 0,
        bloodOxygen: Double = 0,
        respiratoryRate: Double = 0,
        sleepHours: Double = 0,
        sleepQuality: Int = 0,
        deepSleepHours: Double = 0,
        remSleepHours: Double = 0,
        sleepEfficiency: Double = 0,
        coreSleepHours: Double = 0,
        awakeMinutes: Double = 0,
        sleepStartTime: Date? = nil,
        sleepEndTime: Date? = nil,
        recoveryScore: Double = 0,
        readinessScore: Double = 0,
        energyLevel: Int = 5,
        stressLevel: Int = 5,
        // Calculated scores
        overallHealthScore: Int = 0,
        bodyBattery: Int = 50,
        calculatedStress: Int = 25,
        activityScore: Int = 0,
        sleepScore: Int = 0,
        heartScore: Int = 0,
        // Body & Profile
        bodyWeight: Double? = nil,
        bodyFatPercentage: Double? = nil,
        gender: String? = nil,
        isActive: Bool = false,
        currentActivity: String? = nil,
        lastUpdated: Date = Date()
    ) {
        self.steps = steps
        self.activeCalories = activeCalories
        self.exerciseMinutes = exerciseMinutes
        self.distanceKm = distanceKm
        self.restingHeartRate = restingHeartRate
        self.currentHeartRate = currentHeartRate
        self.hrv = hrv
        self.vo2Max = vo2Max
        self.bloodOxygen = bloodOxygen
        self.respiratoryRate = respiratoryRate
        self.sleepHours = sleepHours
        self.sleepQuality = sleepQuality
        self.deepSleepHours = deepSleepHours
        self.remSleepHours = remSleepHours
        self.sleepEfficiency = sleepEfficiency
        self.coreSleepHours = coreSleepHours
        self.awakeMinutes = awakeMinutes
        self.sleepStartTime = sleepStartTime
        self.sleepEndTime = sleepEndTime
        self.recoveryScore = recoveryScore
        self.readinessScore = readinessScore
        self.energyLevel = energyLevel
        self.stressLevel = stressLevel
        self.overallHealthScore = overallHealthScore
        self.bodyBattery = bodyBattery
        self.calculatedStress = calculatedStress
        self.activityScore = activityScore
        self.sleepScore = sleepScore
        self.heartScore = heartScore
        self.bodyWeight = bodyWeight
        self.bodyFatPercentage = bodyFatPercentage
        self.gender = gender
        self.isActive = isActive
        self.currentActivity = currentActivity
        self.lastUpdated = lastUpdated
    }
}

// MARK: - Couple Health Summary

struct CoupleHealthSummary {
    let combinedSteps: Int
    let combinedCalories: Double
    let combinedDistance: Double
    let combinedExerciseMinutes: Int
    let averageRestingHR: Int
    let averageSleep: Double
    let syncPercentage: Double
    
    var formattedSyncPercentage: String {
        String(format: "%.0f%%", syncPercentage)
    }
    
    var syncDescription: String {
        switch syncPercentage {
        case 80...100: return "In Perfect Sync! 💕"
        case 60..<80: return "Great Sync! 👍"
        case 40..<60: return "Good Progress 🎯"
        default: return "Time to Sync Up! 🏃‍♂️"
        }
    }
}

// MARK: - Health Score

struct HealthScore {
    // Activity
    var steps: Int = 0
    var stepCount: Int { steps }  // Alias for compatibility
    var activeCalories: Double = 0
    var exerciseMinutes: Int = 0
    var totalDistance: Double = 0

    // Heart & Vitals
    var restingHeartRate: Int = 0
    var currentHeartRate: Int = 0
    var hrv: Double = 0
    var vo2Max: Double = 0
    var bloodOxygen: Double = 0
    var respiratoryRate: Double = 0

    // Sleep
    var sleepHours: Double = 0
    var sleepQuality: Int = 0 // 1-10
    var deepSleepHours: Double = 0
    var remSleepHours: Double = 0
    var sleepEfficiency: Double = 0
    var coreSleepHours: Double = 0 // Light/core sleep
    var awakeMinutes: Double = 0 // Time awake during sleep
    var sleepStartTime: Date? = nil // When sleep started
    var sleepEndTime: Date? = nil // When sleep ended
    
    // Computed sleep properties
    var lightSleepHours: Double {
        // Light sleep is total minus deep and REM
        max(sleepHours - deepSleepHours - remSleepHours, coreSleepHours)
    }
    
    var formattedSleepStart: String {
        guard let start = sleepStartTime else { return "--:--" }
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: start)
    }
    
    var formattedSleepEnd: String {
        guard let end = sleepEndTime else { return "--:--" }
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: end)
    }
    
    var formattedAwakeTime: String {
        if awakeMinutes < 1 { return "< 1 min" }
        if awakeMinutes < 60 {
            return "\(Int(awakeMinutes)) min"
        }
        let hours = Int(awakeMinutes) / 60
        let mins = Int(awakeMinutes) % 60
        return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
    }

    // Recovery & Energy
    var recoveryScore: Double = 0
    var readinessScore: Double = 0
    var energyLevel: Int = 5
    var stressLevel: Int = 5
    
    // MARK: - Calculated Scores (from DashboardViewModel's WellnessScoring)
    // These are synced from the user's device where the full calculations happen
    // Uses stored values when available, otherwise falls back to simple computed values
    
    /// Stored overall health score from DashboardViewModel (0 = not yet calculated)
    var overallHealthScore: Int = 0
    
    /// Body battery / energy level calculated by WellnessScoring
    var bodyBattery: Int = 50
    
    /// Stress level calculated by WellnessScoring (0-100)
    var calculatedStress: Int = 25
    
    /// Activity sub-score from DashboardViewModel
    var activityScore: Int = 0
    
    /// Sleep sub-score from DashboardViewModel
    var sleepScore: Int = 0
    
    /// Heart/vitals sub-score from DashboardViewModel
    var heartScore: Int = 0

    // Body
    var bodyWeight: Double = 0
    var bodyFatPercentage: Double = 0
    
    // Profile
    var gender: String? = nil
    
    // MARK: - Explicit Initializer
    init(
        steps: Int = 0,
        activeCalories: Double = 0,
        sleepHours: Double = 0,
        restingHeartRate: Int = 0,
        exerciseMinutes: Int = 0,
        totalDistance: Double = 0,
        sleepQuality: Int = 0,
        hrv: Double = 0,
        vo2Max: Double = 0,
        bloodOxygen: Double = 0,
        respiratoryRate: Double = 0,
        deepSleepHours: Double = 0,
        remSleepHours: Double = 0,
        sleepEfficiency: Double = 0,
        coreSleepHours: Double = 0,
        awakeMinutes: Double = 0,
        sleepStartTime: Date? = nil,
        sleepEndTime: Date? = nil,
        recoveryScore: Double = 0,
        readinessScore: Double = 0,
        energyLevel: Int = 5,
        stressLevel: Int = 5,
        currentHeartRate: Int = 0,
        bodyWeight: Double = 0,
        bodyFatPercentage: Double = 0,
        overallHealthScore: Int = 0,
        bodyBattery: Int = 50,
        calculatedStress: Int = 25,
        activityScore: Int = 0,
        sleepScore: Int = 0,
        heartScore: Int = 0,
        gender: String? = nil
    ) {
        self.steps = steps
        self.activeCalories = activeCalories
        self.exerciseMinutes = exerciseMinutes
        self.totalDistance = totalDistance
        self.restingHeartRate = restingHeartRate
        self.currentHeartRate = currentHeartRate
        self.hrv = hrv
        self.vo2Max = vo2Max
        self.bloodOxygen = bloodOxygen
        self.respiratoryRate = respiratoryRate
        self.sleepHours = sleepHours
        self.sleepQuality = sleepQuality
        self.deepSleepHours = deepSleepHours
        self.remSleepHours = remSleepHours
        self.sleepEfficiency = sleepEfficiency
        self.coreSleepHours = coreSleepHours
        self.awakeMinutes = awakeMinutes
        self.sleepStartTime = sleepStartTime
        self.sleepEndTime = sleepEndTime
        self.recoveryScore = recoveryScore
        self.readinessScore = readinessScore
        self.energyLevel = energyLevel
        self.stressLevel = stressLevel
        self.overallHealthScore = overallHealthScore
        self.bodyBattery = bodyBattery
        self.calculatedStress = calculatedStress
        self.activityScore = activityScore
        self.sleepScore = sleepScore
        self.heartScore = heartScore
        self.bodyWeight = bodyWeight
        self.bodyFatPercentage = bodyFatPercentage
        self.gender = gender
    }
    
    var isMale: Bool {
        gender?.lowercased() == "male"
    }
    
    var isFemale: Bool {
        gender?.lowercased() == "female"
    }
    
    /// Returns the stored health score if available, otherwise computes a fallback
    var effectiveHealthScore: Int {
        if overallHealthScore > 0 { return overallHealthScore }
        return computedHealthScore
    }
    
    /// Returns the stored body battery if it looks valid, otherwise returns a fallback
    var effectiveBodyBattery: Int {
        // If body battery is still at default 50 and we have no activity data, calculate a simple estimate
        if bodyBattery == 50 && sleepHours > 0 {
            // Simple fallback based on sleep
            let sleepFactor = min(sleepHours / 8.0, 1.0)
            return Int(40 + sleepFactor * 50)
        }
        return bodyBattery
    }
    
    /// Returns the stored stress if it looks valid, otherwise returns a fallback
    var effectiveStress: Int {
        // If stress is still at default 25 and we have HRV data, use a simple estimate
        if calculatedStress == 25 && hrv > 0 {
            // Lower HRV generally means higher stress
            if hrv < 30 { return 60 }
            if hrv < 50 { return 40 }
            return 25
        }
        return calculatedStress
    }
    
    /// Returns stored activity score if available, otherwise computes fallback
    var effectiveActivityScore: Int {
        if activityScore > 0 { return activityScore }
        return computedActivityScore
    }
    
    /// Returns stored sleep score if available, otherwise computes fallback
    var effectiveSleepScore: Int {
        if sleepScore > 0 { return sleepScore }
        return computedSleepScore
    }
    
    /// Returns stored heart score if available, otherwise computes fallback
    var effectiveHeartScore: Int {
        if heartScore > 0 { return heartScore }
        return computedVitalsScore
    }
    
    /// Alias for effectiveHeartScore - backwards compatibility
    var vitalsScore: Int {
        return effectiveHeartScore
    }

    /// Fallback computed health score when no stored value is available
    private var computedHealthScore: Int {
        var score = 0.0
        var factors = 0.0

        // Steps score (target: 10,000)
        if steps > 0 {
            score += min(Double(steps) / 10000.0, 1.0) * 20
            factors += 20
        }

        // Calories score (target: 500 active)
        if activeCalories > 0 {
            score += min(activeCalories / 500.0, 1.0) * 15
            factors += 15
        }

        // Sleep score (optimal: 7-9 hours)
        if sleepHours > 0 {
            let sleepScore: Double
            if sleepHours >= 7 && sleepHours <= 9 {
                sleepScore = 1.0
            } else if sleepHours >= 6 && sleepHours < 7 {
                sleepScore = 0.8
            } else if sleepHours > 9 && sleepHours <= 10 {
                sleepScore = 0.8
            } else {
                sleepScore = max(0.4, 1.0 - abs(sleepHours - 8) * 0.15)
            }
            score += sleepScore * 20
            factors += 20
        }

        // Heart rate score (optimal: 60-70 resting)
        if restingHeartRate > 0 {
            let hrScore: Double
            if restingHeartRate >= 60 && restingHeartRate <= 70 {
                hrScore = 1.0
            } else if restingHeartRate < 60 {
                hrScore = 0.9 // Athletic
            } else if restingHeartRate <= 80 {
                hrScore = 0.7
            } else {
                hrScore = max(0.3, 1.0 - Double(restingHeartRate - 80) * 0.02)
            }
            score += hrScore * 10
            factors += 10
        }

        // HRV score (optimal: 40-100ms for adults)
        if hrv > 0 {
            let hrvScore: Double
            if hrv >= 40 && hrv <= 100 {
                hrvScore = 1.0
            } else if hrv > 100 {
                hrvScore = 0.9 // Very good
            } else if hrv >= 20 {
                hrvScore = 0.6
            } else {
                hrvScore = 0.4
            }
            score += hrvScore * 10
            factors += 10
        }

        // Exercise minutes score (target: 30 min)
        if exerciseMinutes > 0 {
            score += min(Double(exerciseMinutes) / 30.0, 1.0) * 10
            factors += 10
        }

        // Recovery score contribution
        if recoveryScore > 0 {
            score += (recoveryScore / 100.0) * 15
            factors += 15
        }

        return factors > 0 ? Int((score / factors) * 100) : 0
    }

    // Computed activity sub-score (fallback when no stored value)
    private var computedActivityScore: Int {
        var score = 0.0
        var factors = 0.0

        if steps > 0 {
            score += min(Double(steps) / 10000.0, 1.0) * 40
            factors += 40
        }
        if activeCalories > 0 {
            score += min(activeCalories / 500.0, 1.0) * 30
            factors += 30
        }
        if exerciseMinutes > 0 {
            score += min(Double(exerciseMinutes) / 30.0, 1.0) * 30
            factors += 30
        }

        return factors > 0 ? Int((score / factors) * 100) : 0
    }

    // Computed sleep sub-score (fallback when no stored value)
    private var computedSleepScore: Int {
        var score = 0.0
        var factors = 0.0

        if sleepHours > 0 {
            let durationScore: Double
            if sleepHours >= 7 && sleepHours <= 9 {
                durationScore = 1.0
            } else if sleepHours >= 6 && sleepHours < 7 {
                durationScore = 0.75
            } else if sleepHours > 9 && sleepHours <= 10 {
                durationScore = 0.8
            } else {
                durationScore = max(0.3, 1.0 - abs(sleepHours - 8) * 0.15)
            }
            score += durationScore * 50
            factors += 50
        }

        if sleepQuality > 0 {
            score += (Double(sleepQuality) / 10.0) * 30
            factors += 30
        }

        if sleepEfficiency > 0 {
            score += (sleepEfficiency / 100.0) * 20
            factors += 20
        }

        return factors > 0 ? Int((score / factors) * 100) : 0
    }

    // Computed vitals sub-score (fallback when no stored value)
    private var computedVitalsScore: Int {
        var score = 0.0
        var factors = 0.0

        if restingHeartRate > 0 {
            let hrScore: Double
            if restingHeartRate >= 50 && restingHeartRate <= 70 {
                hrScore = 1.0
            } else if restingHeartRate < 50 {
                hrScore = 0.85
            } else if restingHeartRate <= 85 {
                hrScore = 0.7
            } else {
                hrScore = max(0.3, 1.0 - Double(restingHeartRate - 85) * 0.02)
            }
            score += hrScore * 30
            factors += 30
        }

        if hrv > 0 {
            let hrvScore: Double
            if hrv >= 40 && hrv <= 100 {
                hrvScore = 1.0
            } else if hrv > 100 {
                hrvScore = 0.95
            } else if hrv >= 20 {
                hrvScore = 0.6
            } else {
                hrvScore = 0.4
            }
            score += hrvScore * 30
            factors += 30
        }

        if bloodOxygen > 0 {
            let o2Score = bloodOxygen >= 95 ? 1.0 : (bloodOxygen >= 90 ? 0.7 : 0.4)
            score += o2Score * 20
            factors += 20
        }

        if vo2Max > 0 {
            // Age/sex agnostic rough scoring
            let vo2Score: Double
            if vo2Max >= 45 { vo2Score = 1.0 }
            else if vo2Max >= 35 { vo2Score = 0.8 }
            else if vo2Max >= 25 { vo2Score = 0.6 }
            else { vo2Score = 0.4 }
            score += vo2Score * 20
            factors += 20
        }

        return factors > 0 ? Int((score / factors) * 100) : 0
    }

    init() {}

    init(
        steps: Int = 0,
        activeCalories: Double = 0,
        sleepHours: Double = 0,
        restingHeartRate: Int = 0,
        exerciseMinutes: Int = 0,
        totalDistance: Double = 0,
        sleepQuality: Int = 0,
        hrv: Double = 0,
        vo2Max: Double = 0,
        bloodOxygen: Double = 0,
        respiratoryRate: Double = 0,
        deepSleepHours: Double = 0,
        remSleepHours: Double = 0,
        sleepEfficiency: Double = 0,
        recoveryScore: Double = 0,
        readinessScore: Double = 0,
        energyLevel: Int = 5,
        stressLevel: Int = 5,
        currentHeartRate: Int = 0,
        bodyWeight: Double = 0,
        bodyFatPercentage: Double = 0,
        // Calculated scores from DashboardViewModel
        overallHealthScore: Int = 0,
        bodyBattery: Int = 50,
        calculatedStress: Int = 25,
        activityScore: Int = 0,
        sleepScore: Int = 0,
        heartScore: Int = 0
    ) {
        self.steps = steps
        self.activeCalories = activeCalories
        self.sleepHours = sleepHours
        self.sleepQuality = sleepQuality
        self.restingHeartRate = restingHeartRate
        self.exerciseMinutes = exerciseMinutes
        self.totalDistance = totalDistance
        self.hrv = hrv
        self.vo2Max = vo2Max
        self.bloodOxygen = bloodOxygen
        self.respiratoryRate = respiratoryRate
        self.deepSleepHours = deepSleepHours
        self.remSleepHours = remSleepHours
        self.sleepEfficiency = sleepEfficiency
        self.recoveryScore = recoveryScore
        self.readinessScore = readinessScore
        self.energyLevel = energyLevel
        self.stressLevel = stressLevel
        self.currentHeartRate = currentHeartRate
        self.bodyWeight = bodyWeight
        self.bodyFatPercentage = bodyFatPercentage
        // Calculated scores
        self.overallHealthScore = overallHealthScore
        self.bodyBattery = bodyBattery
        self.calculatedStress = calculatedStress
        self.activityScore = activityScore
        self.sleepScore = sleepScore
        self.heartScore = heartScore
    }

    init(from snapshot: PartnerHealthSnapshot) {
        self.steps = snapshot.steps
        self.activeCalories = snapshot.activeCalories
        self.sleepHours = snapshot.sleepHours
        self.sleepQuality = snapshot.sleepQuality
        self.restingHeartRate = snapshot.restingHeartRate
        self.currentHeartRate = snapshot.currentHeartRate
        self.exerciseMinutes = snapshot.exerciseMinutes
        self.totalDistance = snapshot.distanceKm
        self.hrv = snapshot.hrv
        self.vo2Max = snapshot.vo2Max
        self.bloodOxygen = snapshot.bloodOxygen
        self.respiratoryRate = snapshot.respiratoryRate
        self.deepSleepHours = snapshot.deepSleepHours
        self.remSleepHours = snapshot.remSleepHours
        self.sleepEfficiency = snapshot.sleepEfficiency
        self.coreSleepHours = snapshot.coreSleepHours
        self.awakeMinutes = snapshot.awakeMinutes
        self.sleepStartTime = snapshot.sleepStartTime
        self.sleepEndTime = snapshot.sleepEndTime
        self.recoveryScore = snapshot.recoveryScore
        self.readinessScore = snapshot.readinessScore
        self.energyLevel = snapshot.energyLevel
        self.stressLevel = snapshot.stressLevel
        self.bodyWeight = snapshot.bodyWeight ?? 0
        self.bodyFatPercentage = snapshot.bodyFatPercentage ?? 0
        self.gender = snapshot.gender
        // Calculated scores from partner's device
        self.overallHealthScore = snapshot.overallHealthScore
        self.bodyBattery = snapshot.bodyBattery
        self.calculatedStress = snapshot.calculatedStress
        self.activityScore = snapshot.activityScore
        self.sleepScore = snapshot.sleepScore
        self.heartScore = snapshot.heartScore
    }
}

