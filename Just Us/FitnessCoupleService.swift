//
//  FitnessCoupleService.swift
//  Shared Pace
//
//  Service for syncing fitness data between partners
//

import Foundation
import SwiftUI
import HealthKit
import Combine
import FirebaseFirestore
import FirebaseAuth

@MainActor
class FitnessCoupleService: ObservableObject {
    static let shared = FitnessCoupleService()
    
    private let healthStore = HKHealthStore()
    private let db = Firestore.firestore()
    
    // MARK: - Published Properties
    
    // My data
    @Published var myFitnessData = PartnerFitnessData()
    @Published var myWeeklyStats: CoupleWeeklyStats?
    @Published var myRecentRuns: [CoupleRunSummary] = []
    @Published var myPersonalRecords: [RunningPersonalRecord] = []
    @Published var myLiveRunStatus = LiveRunStatus()
    
    // Partner data
    @Published var partnerFitnessData = PartnerFitnessData()
    @Published var partnerRecentRuns: [PartnerRunData] = []
    // Profile (partner)
    @Published var partnerUsername: String = "Partner"
    @Published var partnerAvatarURL: String = ""
    // Legacy aliases (kept for existing UI/notifications)
    @Published var partnerName: String = "Partner"
    @Published var partnerAvatar: String = ""
    @Published var partnerLiveRunStatus = LiveRunStatus()
    
    // Profile (me)
    @Published var myUsername: String = "You"
    @Published var myAvatarURL: String = ""

    // Couple data
    @Published var activeChallenges: [CoupleChallenge] = CoupleChallenge.defaultChallenges
    @Published var achievements: [FitnessAchievement] = FitnessAchievement.defaultAchievements
    @Published var coupleGoals: [CoupleGoal] = []
    @Published var weeklyStats: CoupleWeeklyStats?
    @Published var encouragements: [EncouragementMessage] = []
    
    // State
    @Published var isLoading = false
    @Published var authorizationStatus: HKAuthorizationStatus = .notDetermined
    @Published var partnerUID: String = ""
    @Published var coupleId: String = ""
    
    private var listeners: [ListenerRegistration] = []
    
    private init() {
        loadCachedData()
    }
    
    // MARK: - HealthKit Authorization
    
    func requestHealthKitAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            print("❌ HealthKit is not available")
            return
        }
        
        let typesToRead: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKObjectType.quantityType(forIdentifier: .heartRate)!,
            HKObjectType.quantityType(forIdentifier: .restingHeartRate)!,
            HKObjectType.quantityType(forIdentifier: .vo2Max)!,
            HKObjectType.quantityType(forIdentifier: .stepCount)!,
            HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)!,
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!,
            HKObjectType.quantityType(forIdentifier: .appleExerciseTime)!,
            HKObjectType.quantityType(forIdentifier: .runningStrideLength)!,
            HKObjectType.quantityType(forIdentifier: .runningGroundContactTime)!,
            HKObjectType.quantityType(forIdentifier: .runningPower)!,
            HKObjectType.quantityType(forIdentifier: .runningSpeed)!
        ]
        
        do {
            try await healthStore.requestAuthorization(toShare: [], read: typesToRead)
            await checkAuthorizationStatus()
        } catch {
            print("❌ HealthKit authorization error: \(error.localizedDescription)")
        }
    }
    
    private func checkAuthorizationStatus() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            authorizationStatus = .notDetermined
            return
        }
        
        let types: Set = [
            HKQuantityType(.stepCount),
            HKQuantityType(.distanceWalkingRunning)
        ]
        
        do {
            _ = try await healthStore.preferredUnits(for: types)
            authorizationStatus = .sharingAuthorized
        } catch {
            if let hkError = error as? HKError, hkError.code == .errorAuthorizationDenied {
                authorizationStatus = .sharingDenied
            } else {
                authorizationStatus = .notDetermined
            }
        }
    }
    
    // MARK: - Data Sync
    
    func syncAllData() async {
        isLoading = true
        defer { isLoading = false }
        
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.fetchTodayActivity() }
            group.addTask { await self.fetchWeeklyStats() }
            group.addTask { await self.fetchRecentRuns() }
            group.addTask { await self.fetchPersonalRecords() }
        }
        
        // Upload my data to Firebase for partner
        await uploadMyFitnessData()
        
        // Fetch partner data
        await fetchPartnerData()
    }
    
    // MARK: - Today's Activity
    
    private func fetchTodayActivity() async {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: Date())
        
        async let steps = fetchSteps(from: startOfDay, to: Date())
        async let distance = fetchDistance(from: startOfDay, to: Date())
        async let calories = fetchActiveCalories(from: startOfDay, to: Date())
        async let exercise = fetchExerciseMinutes(from: startOfDay, to: Date())
        async let heartRate = fetchLatestHeartRate()
        
        let (s, d, c, e, h) = await (steps, distance, calories, exercise, heartRate)
        
        myFitnessData.steps = s
        myFitnessData.distanceKm = d
        myFitnessData.activeCalories = c
        myFitnessData.exerciseMinutes = e
        myFitnessData.heartRate = h
        myFitnessData.lastUpdated = Date()
    }
    
    // MARK: - HealthKit Queries
    
    private func fetchSteps(from start: Date, to end: Date) async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return 0 }
        
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                let steps = statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0
                continuation.resume(returning: Int(steps))
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchDistance(from start: Date, to end: Date) async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) else { return 0 }
        
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                let meters = statistics?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
                continuation.resume(returning: meters / 1000)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchActiveCalories(from start: Date, to end: Date) async -> Double {
        guard let type = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else { return 0 }
        
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                let cals = statistics?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
                continuation.resume(returning: cals)
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchExerciseMinutes(from start: Date, to end: Date) async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .appleExerciseTime) else { return 0 }
        
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                let mins = statistics?.sumQuantity()?.doubleValue(for: .minute()) ?? 0
                continuation.resume(returning: Int(mins))
            }
            healthStore.execute(query)
        }
    }
    
    private func fetchLatestHeartRate() async -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return 0 }
        
        let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, _ in
                if let sample = samples?.first as? HKQuantitySample {
                    let hr = sample.quantity.doubleValue(for: .count().unitDivided(by: .minute()))
                    continuation.resume(returning: Int(hr))
                } else {
                    continuation.resume(returning: 0)
                }
            }
            healthStore.execute(query)
        }
    }
    
    // MARK: - Weekly Stats
    
    private func fetchWeeklyStats() async {
        let calendar = Calendar.current
        let now = Date()
        
        guard let weekStart = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) else { return }
        
        var stats = CoupleWeeklyStats(weekStartDate: weekStart)
        
        // Fetch workouts for the week
        let workoutType = HKObjectType.workoutType()
        let predicate = HKQuery.predicateForSamples(withStart: weekStart, end: now, options: .strictStartDate)
        
        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: workoutType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            healthStore.execute(query)
        }
        
        // Filter running workouts
        let runs = workouts.filter { $0.workoutActivityType == .running }
        
        stats.userRunCount = runs.count
        stats.userTotalDistance = runs.reduce(0) { $0 + ($1.totalDistance?.doubleValue(for: .meter()) ?? 0) / 1000 }
        stats.userTotalDuration = runs.reduce(0) { $0 + $1.duration }
        stats.userCaloriesBurned = runs.reduce(0) { $0 + ($1.totalEnergyBurned?.doubleValue(for: .kilocalorie()) ?? 0) }
        
        if stats.userTotalDistance > 0 {
            stats.userAveragePace = stats.userTotalDuration / stats.userTotalDistance
        }
        
        // Daily breakdown
        for run in runs {
            let dayIndex = calendar.dateComponents([.day], from: weekStart, to: run.startDate).day ?? 0
            if dayIndex >= 0 && dayIndex < 7 {
                stats.userDailyDistances[dayIndex] += (run.totalDistance?.doubleValue(for: .meter()) ?? 0) / 1000
            }
        }
        
        myFitnessData.weeklyDistanceKm = stats.userTotalDistance
        myFitnessData.weeklyRunCount = stats.userRunCount
        weeklyStats = stats
    }
    
    // MARK: - Recent Runs
    
    private func fetchRecentRuns() async {
        let calendar = Calendar.current
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        
        let workoutType = HKObjectType.workoutType()
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: thirtyDaysAgo, end: Date(), options: .strictStartDate),
            HKQuery.predicateForWorkouts(with: .running)
        ])
        
        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: workoutType,
                predicate: predicate,
                limit: 20,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
            ) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            healthStore.execute(query)
        }
        
        myRecentRuns = workouts.map { workout in
            let distance = (workout.totalDistance?.doubleValue(for: .meter()) ?? 0) / 1000
            let duration = workout.duration
            let pace = distance > 0 ? duration / distance : 0
            
            return CoupleRunSummary(
                id: workout.uuid,
                date: workout.startDate,
                userDistance: distance,
                partnerDistance: 0,
                userPace: pace,
                partnerPace: 0,
                userDuration: duration,
                partnerDuration: 0,
                wasSynced: false
            )
        }
        
        // Update best pace
        if let bestRun = myRecentRuns.filter({ $0.userDistance >= 1 }).min(by: { $0.userPace < $1.userPace }) {
            myFitnessData.bestPaceSecondsPerKm = bestRun.userPace
        }
        
        myFitnessData.lastRunDate = myRecentRuns.first?.date
    }
    
    // MARK: - Personal Records
    
    private func fetchPersonalRecords() async {
        // Calculate PRs from recent runs
        var records: [RunningPersonalRecord] = []
        
        let distances: [(String, Double)] = [
            ("1K", 1.0),
            ("5K", 5.0),
            ("10K", 10.0),
            ("Half Marathon", 21.1),
            ("Marathon", 42.2)
        ]
        
        for (name, targetDistance) in distances {
            let qualifyingRuns = myRecentRuns.filter { run in
                run.userDistance >= targetDistance * 0.95 && run.userDistance <= targetDistance * 1.05
            }
            
            if let fastest = qualifyingRuns.min(by: { $0.userDuration < $1.userDuration }) {
                let time = (fastest.userDuration / fastest.userDistance) * targetDistance
                records.append(RunningPersonalRecord(
                    id: UUID(),
                    distanceName: name,
                    distanceKm: targetDistance,
                    timeSeconds: time,
                    paceSecondsPerKm: fastest.userPace,
                    date: fastest.date,
                    isEstimated: false
                ))
            }
        }
        
        myPersonalRecords = records
    }
    
    // MARK: - Firebase Sync
    
    private func uploadMyFitnessData() async {
        guard let userId = Auth.auth().currentUser?.uid, !coupleId.isEmpty else { return }
        
        do {
            // Include daily distances for the chart
            let dailyDistances = weeklyStats?.userDailyDistances ?? Array(repeating: 0.0, count: 7)
            
            // Convert recent runs to dictionaries for Firebase
            let recentRunsData = myRecentRuns.prefix(10).map { run -> [String: Any] in
                return [
                    "id": run.id.uuidString,
                    "date": Timestamp(date: run.date),
                    "distanceKm": run.userDistance,
                    "durationSeconds": run.userDuration,
                    "paceSecondsPerKm": run.userPace,
                    "avgHeartRate": 0,
                    "maxHeartRate": 0,
                    "calories": 0.0,
                    "elevationGain": 0.0
                ]
            }
            
            let data: [String: Any] = [
                "steps": myFitnessData.steps,
                "distanceKm": myFitnessData.distanceKm,
                "activeCalories": myFitnessData.activeCalories,
                "exerciseMinutes": myFitnessData.exerciseMinutes,
                "heartRate": myFitnessData.heartRate,
                "weeklyDistanceKm": myFitnessData.weeklyDistanceKm,
                "weeklyRunCount": myFitnessData.weeklyRunCount,
                "bestPaceSecondsPerKm": myFitnessData.bestPaceSecondsPerKm,
                "dailyDistances": dailyDistances,
                "recentRuns": recentRunsData,
                "lastRunDate": myFitnessData.lastRunDate as Any,
                "lastUpdated": FieldValue.serverTimestamp()
            ]
            
            try await db.collection("couples").document(coupleId)
                .collection("fitnessData").document(userId)
                .setData(data, merge: true)
        } catch {
            print("❌ Error uploading fitness data: \(error)")
        }
    }
    
    /// Upload a single run with full details to Firebase for partner visibility
    func uploadRunForPartner(_ run: AdvancedRunData) async {
        guard let userId = Auth.auth().currentUser?.uid, !coupleId.isEmpty else { return }
        
        do {
            let runData: [String: Any] = [
                "userId": userId,
                "date": Timestamp(date: run.date),
                "distanceKm": run.distance,
                "durationSeconds": run.duration,
                "paceSecondsPerKm": run.pace,
                "avgHeartRate": run.avgHeartRate,
                "maxHeartRate": run.maxHeartRate,
                "calories": run.calories,
                "elevationGain": run.elevationGain
            ]
            
            try await db.collection("couples").document(coupleId)
                .collection("runs")
                .document(run.id.uuidString)
                .setData(runData, merge: true)
            
            print("✅ Uploaded run for partner: \(run.id)")
            
            // Notify partner about completed run
            if !partnerUID.isEmpty {
                NotificationManager.shared.sendRunCompleteNotification(
                    partnerUID: partnerUID,
                    distance: run.distance,
                    duration: run.duration,
                    pace: run.pace
                )
            }
        } catch {
            print("❌ Error uploading run: \(error)")
        }
    }
    
    private func fetchPartnerData() async {
        guard !partnerUID.isEmpty, !coupleId.isEmpty else { return }
        
        do {
            // Fetch partner profile
            let profileDoc = try await db.collection("users").document(partnerUID).getDocument()
            if let data = profileDoc.data() {
                let username = (data["username"] as? String)
                    ?? (data["name"] as? String)
                    ?? "Partner"
                partnerUsername = username.isEmpty ? "Partner" : username
                
                // Prefer avatarURL, but support older key `avatar`
                let avatar = (data["avatarURL"] as? String)
                    ?? (data["avatar"] as? String)
                    ?? ""
                partnerAvatarURL = avatar
                
                // Keep legacy aliases in sync
                partnerName = partnerUsername
                partnerAvatar = partnerAvatarURL
            }
            
            // Fetch partner fitness data
            let fitnessDoc = try await db.collection("couples").document(coupleId)
                .collection("fitnessData").document(partnerUID).getDocument()
            
            if let data = fitnessDoc.data() {
                partnerFitnessData.steps = data["steps"] as? Int ?? 0
                partnerFitnessData.distanceKm = data["distanceKm"] as? Double ?? 0
                partnerFitnessData.activeCalories = data["activeCalories"] as? Double ?? 0
                partnerFitnessData.exerciseMinutes = data["exerciseMinutes"] as? Int ?? 0
                partnerFitnessData.heartRate = data["heartRate"] as? Int ?? 0
                partnerFitnessData.weeklyDistanceKm = data["weeklyDistanceKm"] as? Double ?? 0
                partnerFitnessData.weeklyRunCount = data["weeklyRunCount"] as? Int ?? 0
                partnerFitnessData.bestPaceSecondsPerKm = data["bestPaceSecondsPerKm"] as? Double ?? 0
                
                if let timestamp = data["lastRunDate"] as? Timestamp {
                    partnerFitnessData.lastRunDate = timestamp.dateValue()
                }
                if let timestamp = data["lastUpdated"] as? Timestamp {
                    partnerFitnessData.lastUpdated = timestamp.dateValue()
                }
                
                // Update weekly stats with partner data including daily distances
                if var stats = weeklyStats {
                    stats.partnerTotalDistance = partnerFitnessData.weeklyDistanceKm
                    stats.partnerRunCount = partnerFitnessData.weeklyRunCount
                    
                    // Get partner's daily distances from Firebase data
                    if let dailyDistances = data["dailyDistances"] as? [Double], dailyDistances.count == 7 {
                        stats.partnerDailyDistances = dailyDistances
                    }
                    
                    weeklyStats = stats
                }
            }
            
            // Fetch partner's recent runs
            await fetchPartnerRecentRuns()
            
            // Update challenge progress
            updateChallengeProgress()
        } catch {
            print("❌ Error fetching partner data: \(error)")
        }
    }
    
    // MARK: - Partner Recent Runs
    
    private func fetchPartnerRecentRuns() async {
        guard !partnerUID.isEmpty, !coupleId.isEmpty else { return }
        
        do {
            // Fetch partner's recent runs from their runs collection
            let runsSnapshot = try await db.collection("couples").document(coupleId)
                .collection("runs")
                .whereField("userId", isEqualTo: partnerUID)
                .order(by: "date", descending: true)
                .limit(to: 10)
                .getDocuments()
            
            var runs: [PartnerRunData] = []
            
            for doc in runsSnapshot.documents {
                let data = doc.data()
                
                guard let timestamp = data["date"] as? Timestamp else { continue }
                
                let run = PartnerRunData(
                    id: doc.documentID,
                    date: timestamp.dateValue(),
                    distanceKm: data["distanceKm"] as? Double ?? 0,
                    durationSeconds: data["durationSeconds"] as? Double ?? 0,
                    paceSecondsPerKm: data["paceSecondsPerKm"] as? Double ?? 0,
                    avgHeartRate: data["avgHeartRate"] as? Int ?? 0,
                    maxHeartRate: data["maxHeartRate"] as? Int ?? 0,
                    calories: data["calories"] as? Double ?? 0,
                    elevationGain: data["elevationGain"] as? Double ?? 0
                )
                runs.append(run)
            }
            
            partnerRecentRuns = runs
            print("📊 Fetched \(runs.count) partner runs")
            
        } catch {
            print("⚠️ Error fetching partner runs: \(error.localizedDescription)")
            // Fallback: try to build from recentRuns data in fitness document
            await fetchPartnerRunsFromFitnessData()
        }
    }
    
    /// Fallback method to get partner runs from the fitness data document
    private func fetchPartnerRunsFromFitnessData() async {
        guard !partnerUID.isEmpty, !coupleId.isEmpty else { return }
        
        do {
            let fitnessDoc = try await db.collection("couples").document(coupleId)
                .collection("fitnessData").document(partnerUID).getDocument()
            
            guard let data = fitnessDoc.data(),
                  let recentRunsData = data["recentRuns"] as? [[String: Any]] else {
                return
            }
            
            var runs: [PartnerRunData] = []
            
            for runData in recentRunsData {
                guard let timestamp = runData["date"] as? Timestamp else { continue }
                
                let run = PartnerRunData(
                    id: runData["id"] as? String ?? UUID().uuidString,
                    date: timestamp.dateValue(),
                    distanceKm: runData["distanceKm"] as? Double ?? 0,
                    durationSeconds: runData["durationSeconds"] as? Double ?? 0,
                    paceSecondsPerKm: runData["paceSecondsPerKm"] as? Double ?? 0,
                    avgHeartRate: runData["avgHeartRate"] as? Int ?? 0,
                    maxHeartRate: runData["maxHeartRate"] as? Int ?? 0,
                    calories: runData["calories"] as? Double ?? 0,
                    elevationGain: runData["elevationGain"] as? Double ?? 0
                )
                runs.append(run)
            }
            
            partnerRecentRuns = runs.sorted { $0.date > $1.date }
            
        } catch {
            print("⚠️ Error fetching partner runs from fitness data: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Challenges
    
    private func updateChallengeProgress() {
        for i in 0..<activeChallenges.count {
            switch activeChallenges[i].type {
            case .combinedDistance:
                activeChallenges[i].userProgress = myFitnessData.weeklyDistanceKm
                activeChallenges[i].partnerProgress = partnerFitnessData.weeklyDistanceKm
            case .combinedSteps:
                activeChallenges[i].userProgress = Double(myFitnessData.steps)
                activeChallenges[i].partnerProgress = Double(partnerFitnessData.steps)
            case .combinedWorkouts:
                activeChallenges[i].userProgress = Double(myFitnessData.weeklyRunCount)
                activeChallenges[i].partnerProgress = Double(partnerFitnessData.weeklyRunCount)
            default:
                break
            }
        }
    }
    
    // MARK: - Encouragements
    
    func sendEncouragement(message: String, emoji: String, context: EncouragementMessage.Context = .general) async {
        guard let userId = Auth.auth().currentUser?.uid, !partnerUID.isEmpty, !coupleId.isEmpty else { return }
        
        let encouragement = EncouragementMessage(
            id: UUID(),
            senderId: userId,
            receiverId: partnerUID,
            message: message,
            emoji: emoji,
            timestamp: Date(),
            context: context
        )
        
        do {
            try await db.collection("couples").document(coupleId)
                .collection("encouragements")
                .document(encouragement.id.uuidString)
                .setData([
                    "senderId": encouragement.senderId,
                    "receiverId": encouragement.receiverId,
                    "message": encouragement.message,
                    "emoji": encouragement.emoji,
                    "timestamp": FieldValue.serverTimestamp(),
                    "context": encouragement.context.rawValue
                ])
            
            Haptics.success()
        } catch {
            print("❌ Error sending encouragement: \(error)")
        }
    }
    
    // MARK: - Real-time Listeners
    
    func startListening() {
        guard !coupleId.isEmpty, !partnerUID.isEmpty else { return }
        
        // Listen for partner fitness updates
        let fitnessListener = db.collection("couples").document(coupleId)
            .collection("fitnessData").document(partnerUID)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let data = snapshot?.data() else { return }
                
                Task { @MainActor in
                    self?.partnerFitnessData.steps = data["steps"] as? Int ?? 0
                    self?.partnerFitnessData.distanceKm = data["distanceKm"] as? Double ?? 0
                    self?.partnerFitnessData.heartRate = data["heartRate"] as? Int ?? 0
                    self?.partnerFitnessData.isRunning = data["isRunning"] as? Bool ?? false
                    self?.partnerFitnessData.weeklyDistanceKm = data["weeklyDistanceKm"] as? Double ?? 0
                    self?.partnerFitnessData.weeklyRunCount = data["weeklyRunCount"] as? Int ?? 0
                    
                    // Update weekly stats with partner's daily distances for the chart
                    if var stats = self?.weeklyStats {
                        stats.partnerTotalDistance = data["weeklyDistanceKm"] as? Double ?? 0
                        stats.partnerRunCount = data["weeklyRunCount"] as? Int ?? 0
                        if let dailyDistances = data["dailyDistances"] as? [Double], dailyDistances.count == 7 {
                            stats.partnerDailyDistances = dailyDistances
                        }
                        self?.weeklyStats = stats
                    }
                    
                    self?.updateChallengeProgress()
                }
            }
        listeners.append(fitnessListener)
        
        // Listen for encouragements
        let encouragementListener = db.collection("couples").document(coupleId)
            .collection("encouragements")
            .order(by: "timestamp", descending: true)
            .limit(to: 20)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let documents = snapshot?.documents else { return }
                
                Task { @MainActor in
                    self?.encouragements = documents.compactMap { doc in
                        let data = doc.data()
                        guard let senderId = data["senderId"] as? String,
                              let receiverId = data["receiverId"] as? String,
                              let message = data["message"] as? String,
                              let emoji = data["emoji"] as? String,
                              let timestamp = data["timestamp"] as? Timestamp,
                              let contextStr = data["context"] as? String,
                              let context = EncouragementMessage.Context(rawValue: contextStr)
                        else { return nil }
                        
                        return EncouragementMessage(
                            id: UUID(uuidString: doc.documentID) ?? UUID(),
                            senderId: senderId,
                            receiverId: receiverId,
                            message: message,
                            emoji: emoji,
                            timestamp: timestamp.dateValue(),
                            context: context
                        )
                    }
                }
            }
        listeners.append(encouragementListener)
    }
    
    func stopListening() {
        listeners.forEach { $0.remove() }
        listeners.removeAll()
    }
    
    // MARK: - Configuration
    
    func configure(coupleId: String, partnerUID: String) {
        self.coupleId = coupleId
        self.partnerUID = partnerUID
        startListening()
        
        Task {
            await refreshMyProfile()
            await syncAllData()
        }
    }

    // MARK: - Profile
    
    private func refreshMyProfile() async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        do {
            let doc = try await db.collection("users").document(uid).getDocument()
            let data = doc.data() ?? [:]
            
            if let username = data["username"] as? String, !username.isEmpty {
                myUsername = username
            } else if let email = Auth.auth().currentUser?.email, !email.isEmpty {
                myUsername = email.components(separatedBy: "@").first ?? "You"
            } else {
                myUsername = "You"
            }
            
            // Prefer avatarURL, but support older key `avatar`
            myAvatarURL = (data["avatarURL"] as? String)
                ?? (data["avatar"] as? String)
                ?? ""
        } catch {
            // Best-effort only
            if let email = Auth.auth().currentUser?.email, !email.isEmpty {
                myUsername = email.components(separatedBy: "@").first ?? "You"
            }
        }
    }
    
    // MARK: - Caching
    
    private func loadCachedData() {
        // Load cached data from UserDefaults
        if let data = UserDefaults.standard.data(forKey: "myFitnessData"),
           let decoded = try? JSONDecoder().decode(PartnerFitnessData.self, from: data) {
            myFitnessData = decoded
        }
    }
    
    func saveCachedData() {
        if let encoded = try? JSONEncoder().encode(myFitnessData) {
            UserDefaults.standard.set(encoded, forKey: "myFitnessData")
        }
    }
    
    // MARK: - Helpers
    
    static func formatPace(_ secondsPerKm: Double) -> String {
        guard secondsPerKm > 0 else { return "--:--" }
        let minutes = Int(secondsPerKm) / 60
        let seconds = Int(secondsPerKm) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    static func formatDuration(_ seconds: Double) -> String {
        let hours = Int(seconds) / 3600
        let minutes = Int(seconds) % 3600 / 60
        let secs = Int(seconds) % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
    
    static func formatDistance(_ km: Double) -> String {
        if km >= 1 {
            return String(format: "%.1f km", km)
        }
        return String(format: "%.0f m", km * 1000)
    }
}

