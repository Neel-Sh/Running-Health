//
//  RunPhotoModels.swift
//  Just Us
//
//  Models for post-run photo sharing with stats overlay
//

import Foundation
import SwiftUI
import CoreLocation

// MARK: - Run Photo

struct RunPhoto: Identifiable, Codable {
    let id: UUID
    let userId: String
    let username: String
    let userAvatarURL: String
    let photoURL: String
    let thumbnailURL: String?
    
    // Run Stats for Overlay
    let stats: RunPhotoStats
    
    // Metadata
    let caption: String
    let location: String?
    let timestamp: Date
    let likes: Int
    let comments: Int
    
    // Partner interaction
    var likedByPartner: Bool
    
    var formattedDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: timestamp, relativeTo: Date())
    }
    
    var fullDateString: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: timestamp)
    }
}

// MARK: - Run Photo Stats (for overlay)

struct RunPhotoStats: Codable {
    // Core Stats
    let distance: Double // km
    let duration: Double // seconds
    let pace: Double // seconds per km
    
    // Heart Rate
    let avgHeartRate: Int
    let maxHeartRate: Int
    
    // Splits
    let splits: [PhotoRunSplit]
    
    // Optional extras
    let calories: Double?
    let elevationGain: Double?
    let cadence: Double?
    
    // Unit preference
    let useMetric: Bool
    
    // Formatted Strings
    var formattedDistance: String {
        if useMetric {
            return String(format: "%.2f", distance)
        } else {
            let miles = distance * 0.621371
            return String(format: "%.2f", miles)
        }
    }
    
    var distanceUnit: String {
        useMetric ? "KM" : "MI"
    }
    
    var formattedPace: String {
        guard pace > 0 else { return "--:--" }
        let adjustedPace = useMetric ? pace : pace / 0.621371
        let minutes = Int(adjustedPace) / 60
        let seconds = Int(adjustedPace) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var paceUnit: String {
        useMetric ? "/KM" : "/MI"
    }
    
    var formattedDuration: String {
        let hours = Int(duration) / 3600
        let minutes = Int(duration) % 3600 / 60
        let seconds = Int(duration) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var formattedHeartRate: String {
        guard avgHeartRate > 0 else { return "--" }
        return "\(avgHeartRate)"
    }
    
    var formattedCalories: String? {
        guard let cal = calories, cal > 0 else { return nil }
        return "\(Int(cal))"
    }
    
    var formattedElevation: String? {
        guard let elev = elevationGain, elev > 0 else { return nil }
        if useMetric {
            return "\(Int(elev))m"
        } else {
            return "\(Int(elev * 3.28084))ft"
        }
    }
}

// MARK: - Photo Run Split

struct PhotoRunSplit: Codable, Identifiable {
    let id: UUID
    let kilometer: Int // 1, 2, 3, etc.
    let pace: Double // seconds per km
    let heartRate: Int?
    
    var formattedPace: String {
        guard pace > 0 else { return "--:--" }
        let minutes = Int(pace) / 60
        let seconds = Int(pace) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
    
    var isFastest: Bool = false
    var isSlowest: Bool = false
}

// MARK: - Photo Comment

struct PhotoComment: Identifiable, Codable {
    let id: UUID
    let userId: String
    let username: String
    let userAvatarURL: String
    let text: String
    let timestamp: Date
    let emoji: String?
    
    var formattedTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: timestamp, relativeTo: Date())
    }
}

// MARK: - Quick Reactions

enum PhotoReaction: String, CaseIterable, Codable {
    case fire = "🔥"
    case clap = "👏"
    case muscle = "💪"
    case heart = "❤️"
    case star = "⭐️"
    case lightning = "⚡️"
    case trophy = "🏆"
    case runner = "🏃"
    
    var label: String {
        switch self {
        case .fire: return "Fire"
        case .clap: return "Great job"
        case .muscle: return "Strong"
        case .heart: return "Love it"
        case .star: return "Amazing"
        case .lightning: return "Fast"
        case .trophy: return "Champion"
        case .runner: return "Runner"
        }
    }
}

// MARK: - Photo Overlay Style

enum PhotoOverlayStyle: String, CaseIterable, Codable {
    case minimal = "Minimal"
    case classic = "Classic"
    case bold = "Bold"
    case gradient = "Gradient"
    case neon = "Neon"
    
    var accentColor: Color {
        switch self {
        case .minimal: return .white
        case .classic: return Color(hex: "E07A5F")
        case .bold: return Color(hex: "10B981")
        case .gradient: return Color(hex: "8B5CF6")
        case .neon: return Color(hex: "00D4FF")
        }
    }
    
    var backgroundColor: Color {
        switch self {
        case .minimal: return Color.black.opacity(0.4)
        case .classic: return Color.black.opacity(0.6)
        case .bold: return Color(hex: "0A0A0F").opacity(0.85)
        case .gradient: return Color.clear
        case .neon: return Color.black.opacity(0.7)
        }
    }
}

// MARK: - Create Photo Request

struct CreateRunPhotoRequest {
    let image: UIImage
    let runId: UUID?
    let stats: RunPhotoStats
    let caption: String
    let location: String?
    let overlayStyle: PhotoOverlayStyle
}

// MARK: - Sample Data

extension RunPhoto {
    static var sample: RunPhoto {
        RunPhoto(
            id: UUID(),
            userId: "user123",
            username: "Runner",
            userAvatarURL: "",
            photoURL: "",
            thumbnailURL: nil,
            stats: RunPhotoStats(
                distance: 5.12,
                duration: 1560,
                pace: 305,
                avgHeartRate: 156,
                maxHeartRate: 178,
                splits: [
                    PhotoRunSplit(id: UUID(), kilometer: 1, pace: 310, heartRate: 148),
                    PhotoRunSplit(id: UUID(), kilometer: 2, pace: 305, heartRate: 155),
                    PhotoRunSplit(id: UUID(), kilometer: 3, pace: 298, heartRate: 162),
                    PhotoRunSplit(id: UUID(), kilometer: 4, pace: 308, heartRate: 158),
                    PhotoRunSplit(id: UUID(), kilometer: 5, pace: 302, heartRate: 165)
                ],
                calories: 380,
                elevationGain: 45,
                cadence: 172,
                useMetric: true
            ),
            caption: "Morning run feeling great! 🌅",
            location: "Central Park",
            timestamp: Date().addingTimeInterval(-3600),
            likes: 1,
            comments: 2,
            likedByPartner: true
        )
    }
}
