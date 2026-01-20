//
//  FitnessCoupleModels.swift
//  Shared Pace
//
//  Data models for couple fitness tracking
//

import Foundation
import SwiftUI
import CoreLocation

// MARK: - Running Goals

enum FitnessGoalType: String, CaseIterable, Codable {
    case firstRun = "First Run Together"
    case run5K = "5K Together"
    case run10K = "10K Together"
    case halfMarathon = "Half Marathon"
    case weeklyDistance = "Weekly Distance"
    case dailySteps = "Daily Steps"
    case monthlyChallenge = "Monthly Challenge"
    
    var icon: String {
        switch self {
        case .firstRun: return "figure.run"
        case .run5K: return "5.circle.fill"
        case .run10K: return "10.circle.fill"
        case .halfMarathon: return "medal.fill"
        case .weeklyDistance: return "calendar.badge.plus"
        case .dailySteps: return "figure.walk"
        case .monthlyChallenge: return "trophy.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .firstRun: return .fitnessGreen
        case .run5K: return .fitnessBlue
        case .run10K: return .fitnessPurple
        case .halfMarathon: return .fitnessOrange
        case .weeklyDistance: return .appAccent
        case .dailySteps: return .fitnessBlue
        case .monthlyChallenge: return .fitnessPink
        }
    }
}

// MARK: - Couple Challenge

struct CoupleChallenge: Identifiable, Codable {
    let id: UUID
    let name: String
    let description: String
    let type: ChallengeType
    let targetValue: Double // km, steps, or minutes
    let startDate: Date
    let endDate: Date
    var userProgress: Double
    var partnerProgress: Double
    let icon: String
    let colorHex: String
    
    var color: Color { Color(hex: colorHex) }
    var totalProgress: Double { userProgress + partnerProgress }
    var progressPercentage: Double { min(totalProgress / targetValue, 1.0) }
    var isCompleted: Bool { totalProgress >= targetValue }
    
    var daysRemaining: Int {
        max(0, Calendar.current.dateComponents([.day], from: Date(), to: endDate).day ?? 0)
    }
    
    enum ChallengeType: String, Codable, CaseIterable {
        case combinedDistance = "Combined Distance"
        case combinedSteps = "Combined Steps"
        case combinedWorkouts = "Combined Workouts"
        case raceEachOther = "Race Each Other"
        case syncedRun = "Synced Run"
        
        var icon: String {
            switch self {
            case .combinedDistance: return "arrow.left.and.right"
            case .combinedSteps: return "figure.walk"
            case .combinedWorkouts: return "flame.fill"
            case .raceEachOther: return "bolt.fill"
            case .syncedRun: return "heart.fill"
            }
        }
    }
    
    static var weeklyDistanceChallenge: CoupleChallenge {
        let calendar = Calendar.current
        let startOfWeek = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date()))!
        let endOfWeek = calendar.date(byAdding: .day, value: 6, to: startOfWeek)!
        
        return CoupleChallenge(
            id: UUID(),
            name: "Weekly 50K",
            description: "Run 50km together this week",
            type: .combinedDistance,
            targetValue: 50,
            startDate: startOfWeek,
            endDate: endOfWeek,
            userProgress: 0,
            partnerProgress: 0,
            icon: "figure.run.circle.fill",
            colorHex: "10B981"
        )
    }
}

// MARK: - Partner Fitness Data

struct PartnerFitnessData: Codable {
    // Activity
    var steps: Int = 0
    var distanceKm: Double = 0
    var activeCalories: Double = 0
    var exerciseMinutes: Int = 0
    
    // Heart
    var heartRate: Int = 0
    var restingHeartRate: Int = 0
    
    // Running specific
    var weeklyDistanceKm: Double = 0
    var weeklyRunCount: Int = 0
    var bestPaceSecondsPerKm: Double = 0
    var currentStreak: Int = 0
    
    // Today's workout
    var todayWorkoutType: String?
    var todayWorkoutDuration: Double = 0
    var todayWorkoutDistance: Double = 0
    
    // Status
    var isRunning: Bool = false
    var lastRunDate: Date?
    var lastUpdated: Date?
    
    var isRecent: Bool {
        guard let date = lastUpdated else { return false }
        return Date().timeIntervalSince(date) < 3600
    }
    
    var formattedPace: String {
        guard bestPaceSecondsPerKm > 0 else { return "--:--" }
        let minutes = Int(bestPaceSecondsPerKm) / 60
        let seconds = Int(bestPaceSecondsPerKm) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var lastRunText: String {
        guard let date = lastRunDate else { return "No runs yet" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Partner Run Data (Individual Run)

struct PartnerRunData: Identifiable, Codable {
    var id: String = UUID().uuidString
    var date: Date
    var distanceKm: Double
    var durationSeconds: Double
    var paceSecondsPerKm: Double
    var avgHeartRate: Int
    var maxHeartRate: Int
    var calories: Double
    var elevationGain: Double
    
    var formattedPace: String {
        guard paceSecondsPerKm > 0 else { return "--:--" }
        let minutes = Int(paceSecondsPerKm) / 60
        let seconds = Int(paceSecondsPerKm) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var formattedDuration: String {
        let hours = Int(durationSeconds) / 3600
        let minutes = Int(durationSeconds) % 3600 / 60
        let seconds = Int(durationSeconds) % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var formattedDistance: String {
        String(format: "%.2f km", distanceKm)
    }
    
    init(id: String = UUID().uuidString, date: Date, distanceKm: Double, durationSeconds: Double, paceSecondsPerKm: Double = 0, avgHeartRate: Int = 0, maxHeartRate: Int = 0, calories: Double = 0, elevationGain: Double = 0) {
        self.id = id
        self.date = date
        self.distanceKm = distanceKm
        self.durationSeconds = durationSeconds
        self.paceSecondsPerKm = paceSecondsPerKm > 0 ? paceSecondsPerKm : (distanceKm > 0 ? durationSeconds / distanceKm : 0)
        self.avgHeartRate = avgHeartRate
        self.maxHeartRate = maxHeartRate
        self.calories = calories
        self.elevationGain = elevationGain
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        date = try container.decode(Date.self, forKey: .date)
        distanceKm = try container.decodeIfPresent(Double.self, forKey: .distanceKm) ?? 0
        durationSeconds = try container.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 0
        paceSecondsPerKm = try container.decodeIfPresent(Double.self, forKey: .paceSecondsPerKm) ?? 0
        avgHeartRate = try container.decodeIfPresent(Int.self, forKey: .avgHeartRate) ?? 0
        maxHeartRate = try container.decodeIfPresent(Int.self, forKey: .maxHeartRate) ?? 0
        calories = try container.decodeIfPresent(Double.self, forKey: .calories) ?? 0
        elevationGain = try container.decodeIfPresent(Double.self, forKey: .elevationGain) ?? 0
    }
}

// MARK: - Run Summary

struct CoupleRunSummary: Identifiable {
    let id: UUID
    let date: Date
    let userDistance: Double
    let partnerDistance: Double
    let userPace: Double
    let partnerPace: Double
    let userDuration: Double
    let partnerDuration: Double
    let wasSynced: Bool // Did they run together?
    
    var totalDistance: Double { userDistance + partnerDistance }
    
    var formattedUserPace: String { formatPace(userPace) }
    var formattedPartnerPace: String { formatPace(partnerPace) }
    
    private func formatPace(_ pace: Double) -> String {
        guard pace > 0 else { return "--:--" }
        let minutes = Int(pace) / 60
        let seconds = Int(pace) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Weekly Stats

struct CoupleWeeklyStats {
    let weekStartDate: Date
    
    // User stats
    var userTotalDistance: Double = 0
    var userTotalDuration: Double = 0
    var userRunCount: Int = 0
    var userAveragePace: Double = 0
    var userCaloriesBurned: Double = 0
    
    // Partner stats
    var partnerTotalDistance: Double = 0
    var partnerTotalDuration: Double = 0
    var partnerRunCount: Int = 0
    var partnerAveragePace: Double = 0
    var partnerCaloriesBurned: Double = 0
    
    // Combined
    var combinedDistance: Double { userTotalDistance + partnerTotalDistance }
    var combinedDuration: Double { userTotalDuration + partnerTotalDuration }
    var combinedRunCount: Int { userRunCount + partnerRunCount }
    var combinedCalories: Double { userCaloriesBurned + partnerCaloriesBurned }
    
    // Daily breakdown
    var userDailyDistances: [Double] = Array(repeating: 0, count: 7)
    var partnerDailyDistances: [Double] = Array(repeating: 0, count: 7)
}

// MARK: - Running Personal Record

struct RunningPersonalRecord: Identifiable, Codable {
    let id: UUID
    let distanceName: String
    let distanceKm: Double
    let timeSeconds: Double
    let paceSecondsPerKm: Double
    let date: Date
    let isEstimated: Bool
    
    var formattedTime: String {
        let hours = Int(timeSeconds) / 3600
        let minutes = Int(timeSeconds) % 3600 / 60
        let seconds = Int(timeSeconds) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var formattedPace: String {
        guard paceSecondsPerKm > 0 else { return "--:--" }
        let minutes = Int(paceSecondsPerKm) / 60
        let seconds = Int(paceSecondsPerKm) % 60
        return String(format: "%d:%02d /km", minutes, seconds)
    }
}

// MARK: - Achievement

struct FitnessAchievement: Identifiable, Codable {
    let id: UUID
    let name: String
    let description: String
    let icon: String
    let colorHex: String
    let category: Category
    let requirement: Double
    var currentProgress: Double
    var isUnlocked: Bool
    var unlockedDate: Date?
    let points: Int
    
    var color: Color { Color(hex: colorHex) }
    var progress: Double { min(currentProgress / requirement, 1.0) }
    
    enum Category: String, Codable, CaseIterable {
        case distance = "Distance"
        case consistency = "Consistency"
        case speed = "Speed"
        case couple = "Couple"
        case milestones = "Milestones"
        
        var icon: String {
            switch self {
            case .distance: return "arrow.left.and.right"
            case .consistency: return "flame.fill"
            case .speed: return "bolt.fill"
            case .couple: return "heart.fill"
            case .milestones: return "flag.fill"
            }
        }
    }
}

// MARK: - Live Run Status

struct LiveRunStatus: Codable {
    var isActive: Bool = false
    var startTime: Date?
    var currentDistance: Double = 0 // km
    var currentDuration: Double = 0 // seconds
    var currentPace: Double = 0 // seconds per km
    var currentHeartRate: Int = 0
    var route: [CLLocationCoordinate2D] = []
    
    var formattedPace: String {
        guard currentPace > 0 else { return "--:--" }
        let minutes = Int(currentPace) / 60
        let seconds = Int(currentPace) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var formattedDuration: String {
        let hours = Int(currentDuration) / 3600
        let minutes = Int(currentDuration) % 3600 / 60
        let seconds = Int(currentDuration) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Couple Goal

struct CoupleGoal: Identifiable, Codable {
    let id: UUID
    let name: String
    let description: String
    let type: FitnessGoalType
    let targetValue: Double
    var userProgress: Double
    var partnerProgress: Double
    let startDate: Date
    let targetDate: Date
    let isShared: Bool
    
    var totalProgress: Double { userProgress + partnerProgress }
    var progressPercentage: Double { min(totalProgress / targetValue, 1.0) }
    var isCompleted: Bool { totalProgress >= targetValue }
    
    var daysRemaining: Int {
        max(0, Calendar.current.dateComponents([.day], from: Date(), to: targetDate).day ?? 0)
    }
}

// MARK: - Cheering/Encouragement

struct EncouragementMessage: Identifiable, Codable {
    let id: UUID
    let senderId: String
    let receiverId: String
    let message: String
    let emoji: String
    let timestamp: Date
    let context: Context
    
    enum Context: String, Codable {
        case duringRun = "During Run"
        case afterRun = "After Run"
        case milestone = "Milestone"
        case streak = "Streak"
        case general = "General"
    }
    
    static let quickMessages = [
        ("🔥", "You're on fire!"),
        ("💪", "Keep pushing!"),
        ("🏃", "Go go go!"),
        ("❤️", "So proud of you!"),
        ("⚡️", "Lightning fast!"),
        ("🌟", "You're amazing!"),
        ("👏", "Great job!"),
        ("🎉", "Crushing it!")
    ]
}

// MARK: - CLLocationCoordinate2D Codable

private enum CLLocationCodingKeys: String, CodingKey {
    case latitude, longitude
}

extension CLLocationCoordinate2D: @retroactive Encodable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CLLocationCodingKeys.self)
        try container.encode(latitude, forKey: .latitude)
        try container.encode(longitude, forKey: .longitude)
    }
}

extension CLLocationCoordinate2D: @retroactive Decodable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CLLocationCodingKeys.self)
        let latitude = try container.decode(Double.self, forKey: .latitude)
        let longitude = try container.decode(Double.self, forKey: .longitude)
        self.init(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Default Challenges

extension CoupleChallenge {
    static var defaultChallenges: [CoupleChallenge] {
        let calendar = Calendar.current
        let now = Date()
        let startOfWeek = calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
        let endOfWeek = calendar.date(byAdding: .day, value: 6, to: startOfWeek)!
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let endOfMonth = calendar.date(byAdding: .month, value: 1, to: startOfMonth)!.addingTimeInterval(-1)
        
        return [
            CoupleChallenge(
                id: UUID(),
                name: "Weekly 30K Together",
                description: "Run 30km combined this week",
                type: .combinedDistance,
                targetValue: 30,
                startDate: startOfWeek,
                endDate: endOfWeek,
                userProgress: 0,
                partnerProgress: 0,
                icon: "figure.run.circle.fill",
                colorHex: "10B981"
            ),
            CoupleChallenge(
                id: UUID(),
                name: "Step Champions",
                description: "Hit 100,000 combined steps",
                type: .combinedSteps,
                targetValue: 100000,
                startDate: startOfWeek,
                endDate: endOfWeek,
                userProgress: 0,
                partnerProgress: 0,
                icon: "figure.walk",
                colorHex: "3B82F6"
            ),
            CoupleChallenge(
                id: UUID(),
                name: "Monthly 100K",
                description: "Run 100km together this month",
                type: .combinedDistance,
                targetValue: 100,
                startDate: startOfMonth,
                endDate: endOfMonth,
                userProgress: 0,
                partnerProgress: 0,
                icon: "trophy.fill",
                colorHex: "F59E0B"
            )
        ]
    }
}

// MARK: - Default Achievements

extension FitnessAchievement {
    static var defaultAchievements: [FitnessAchievement] {
        [
            // Distance achievements
            FitnessAchievement(id: UUID(), name: "First Steps Together", description: "Complete your first run as a couple", icon: "figure.run", colorHex: "10B981", category: .milestones, requirement: 1, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 100),
            
            FitnessAchievement(id: UUID(), name: "10K Club", description: "Run 10km combined in a week", icon: "10.circle.fill", colorHex: "3B82F6", category: .distance, requirement: 10, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 200),
            
            FitnessAchievement(id: UUID(), name: "50K Warriors", description: "Run 50km combined in a week", icon: "medal", colorHex: "8B5CF6", category: .distance, requirement: 50, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 500),
            
            FitnessAchievement(id: UUID(), name: "Century Couple", description: "Run 100km combined in a month", icon: "trophy.fill", colorHex: "F59E0B", category: .distance, requirement: 100, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 1000),
            
            // Consistency achievements
            FitnessAchievement(id: UUID(), name: "7-Day Duo", description: "Both run every day for a week", icon: "flame.fill", colorHex: "EF4444", category: .consistency, requirement: 7, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 750),
            
            FitnessAchievement(id: UUID(), name: "Month of Motivation", description: "30 combined runs in a month", icon: "calendar.badge.plus", colorHex: "EC4899", category: .consistency, requirement: 30, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 1500),
            
            // Couple achievements
            FitnessAchievement(id: UUID(), name: "Synced Souls", description: "Complete 5 runs at the same time", icon: "heart.fill", colorHex: "EC4899", category: .couple, requirement: 5, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 500),
            
            FitnessAchievement(id: UUID(), name: "Cheerleader", description: "Send 50 encouragements", icon: "hands.clap.fill", colorHex: "10B981", category: .couple, requirement: 50, currentProgress: 0, isUnlocked: false, unlockedDate: nil, points: 300)
        ]
    }
}
