//
//  RunPhotoService.swift
//  Just Us
//
//  Service for uploading and fetching post-run photos with Firebase
//

import Foundation
import SwiftUI
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage
import Combine

@MainActor
class RunPhotoService: ObservableObject {
    static let shared = RunPhotoService()
    
    private let db = Firestore.firestore()
    private let storage = Storage.storage().reference()
    
    // MARK: - Published Properties
    
    @Published var myPhotos: [RunPhoto] = []
    @Published var partnerPhotos: [RunPhoto] = []
    @Published var feedPhotos: [RunPhoto] = [] // Combined, sorted by date
    @Published var isLoading = false
    @Published var isUploading = false
    @Published var uploadProgress: Double = 0
    
    // Configuration
    private var coupleId: String = ""
    private var partnerUID: String = ""
    
    private var listeners: [ListenerRegistration] = []
    
    private init() {}
    
    // MARK: - Configuration
    
    func configure(coupleId: String, partnerUID: String) {
        guard !coupleId.isEmpty else { return }
        
        // Only reconfigure if needed
        if self.coupleId != coupleId || self.partnerUID != partnerUID {
            self.coupleId = coupleId
            self.partnerUID = partnerUID
            startListening()
        }
    }
    
    var isConfigured: Bool {
        !coupleId.isEmpty
    }
    
    // MARK: - Upload Photo
    
    func uploadRunPhoto(request: CreateRunPhotoRequest) async throws -> RunPhoto {
        guard let userId = Auth.auth().currentUser?.uid,
              !coupleId.isEmpty else {
            throw RunPhotoError.notAuthenticated
        }
        
        isUploading = true
        uploadProgress = 0
        defer { 
            isUploading = false
            uploadProgress = 0
        }
        
        // 1. Compress image
        guard let imageData = request.image.jpegData(compressionQuality: 0.85) else {
            throw RunPhotoError.imageProcessingFailed
        }
        
        // 2. Generate unique photo ID
        let photoId = UUID()
        let timestamp = Date()
        
        // 3. Upload to Firebase Storage
        let photoPath = "run_photos/\(coupleId)/\(userId)/\(photoId.uuidString).jpg"
        let photoRef = storage.child(photoPath)
        
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        
        // Upload with progress tracking
        _ = try await photoRef.putDataAsync(imageData, metadata: metadata)
        uploadProgress = 0.7
        
        let downloadURL = try await photoRef.downloadURL()
        uploadProgress = 0.85
        
        // 4. Fetch user profile
        let userDoc = try await db.collection("users").document(userId).getDocument()
        let userData = userDoc.data() ?? [:]
        let username = (userData["username"] as? String) ?? 
                       (userData["name"] as? String) ?? 
                       (Auth.auth().currentUser?.email?.components(separatedBy: "@").first ?? "Runner")
        let avatarURL = (userData["avatarURL"] as? String) ?? ""
        
        // 5. Create RunPhoto object
        let runPhoto = RunPhoto(
            id: photoId,
            userId: userId,
            username: username,
            userAvatarURL: avatarURL,
            photoURL: downloadURL.absoluteString,
            thumbnailURL: nil,
            stats: request.stats,
            caption: request.caption,
            location: request.location,
            timestamp: timestamp,
            likes: 0,
            comments: 0,
            likedByPartner: false
        )
        
        // 6. Save to Firestore
        try await savePhotoToFirestore(runPhoto)
        uploadProgress = 1.0
        
        // 7. Add to local array
        myPhotos.insert(runPhoto, at: 0)
        updateFeed()
        
        // Notify partner when a new run photo is posted
        if !partnerUID.isEmpty {
            NotificationManager.shared.sendRunPhotoNotification(
                partnerUID: partnerUID,
                caption: request.caption
            )
        }
        
        Haptics.success()
        return runPhoto
    }
    
    // MARK: - Save to Firestore
    
    private func savePhotoToFirestore(_ photo: RunPhoto) async throws {
        let photoData: [String: Any] = [
            "id": photo.id.uuidString,
            "userId": photo.userId,
            "username": photo.username,
            "userAvatarURL": photo.userAvatarURL,
            "photoURL": photo.photoURL,
            "thumbnailURL": photo.thumbnailURL as Any,
            "caption": photo.caption,
            "location": photo.location as Any,
            "timestamp": Timestamp(date: photo.timestamp),
            "likes": photo.likes,
            "comments": photo.comments,
            "likedByPartner": photo.likedByPartner,
            // Stats
            "stats": [
                "distance": photo.stats.distance,
                "duration": photo.stats.duration,
                "pace": photo.stats.pace,
                "avgHeartRate": photo.stats.avgHeartRate,
                "maxHeartRate": photo.stats.maxHeartRate,
                "calories": photo.stats.calories as Any,
                "elevationGain": photo.stats.elevationGain as Any,
                "cadence": photo.stats.cadence as Any,
                "useMetric": photo.stats.useMetric,
                "splits": photo.stats.splits.map { split in
                    [
                        "id": split.id.uuidString,
                        "kilometer": split.kilometer,
                        "pace": split.pace,
                        "heartRate": split.heartRate as Any
                    ]
                }
            ]
        ]
        
        try await db.collection("couples").document(coupleId)
            .collection("runPhotos")
            .document(photo.id.uuidString)
            .setData(photoData)
    }
    
    // MARK: - Fetch Photos
    
    func fetchPhotos() async {
        guard let userId = Auth.auth().currentUser?.uid,
              !coupleId.isEmpty else { 
            print("⚠️ RunPhotoService: Cannot fetch - not configured or no user")
            return 
        }
        
        // Only show loading if we have no data yet
        let showLoadingIndicator = feedPhotos.isEmpty
        if showLoadingIndicator {
            isLoading = true
        }
        defer { 
            if showLoadingIndicator {
                isLoading = false 
            }
        }
        
        do {
            print("📸 Fetching run photos for couple: \(coupleId)")
            let snapshot = try await db.collection("couples").document(coupleId)
                .collection("runPhotos")
                .order(by: "timestamp", descending: true)
                .limit(to: 50)
                .getDocuments()
            
            var photos: [RunPhoto] = []
            
            for doc in snapshot.documents {
                if let photo = parsePhoto(from: doc) {
                    photos.append(photo)
                }
            }
            
            print("📸 Fetched \(photos.count) photos")
            
            // Separate into mine and partner's
            myPhotos = photos.filter { $0.userId == userId }
            partnerPhotos = photos.filter { $0.userId != userId }
            updateFeed()
            
        } catch {
            print("❌ Error fetching run photos: \(error)")
        }
    }
    
    // MARK: - Like Photo
    
    func toggleLike(photoId: UUID) async {
        guard let userId = Auth.auth().currentUser?.uid,
              !coupleId.isEmpty else { return }
        
        // Find the photo
        guard let index = feedPhotos.firstIndex(where: { $0.id == photoId }) else { return }
        var photo = feedPhotos[index]
        
        // Toggle like
        let wasLiked = photo.likedByPartner
        photo.likedByPartner = !wasLiked
        
        // Update local state
        if let myIndex = myPhotos.firstIndex(where: { $0.id == photoId }) {
            myPhotos[myIndex] = photo
        }
        if let partnerIndex = partnerPhotos.firstIndex(where: { $0.id == photoId }) {
            partnerPhotos[partnerIndex] = photo
        }
        updateFeed()
        
        Haptics.light()
        
        // Update Firestore
        do {
            try await db.collection("couples").document(coupleId)
                .collection("runPhotos")
                .document(photoId.uuidString)
                .updateData([
                    "likedByPartner": !wasLiked,
                    "likes": wasLiked ? FieldValue.increment(Int64(-1)) : FieldValue.increment(Int64(1))
                ])
        } catch {
            print("❌ Error toggling like: \(error)")
            // Revert on error
            photo.likedByPartner = wasLiked
            if let myIndex = myPhotos.firstIndex(where: { $0.id == photoId }) {
                myPhotos[myIndex] = photo
            }
            if let partnerIndex = partnerPhotos.firstIndex(where: { $0.id == photoId }) {
                partnerPhotos[partnerIndex] = photo
            }
            updateFeed()
        }
    }
    
    // MARK: - Delete Photo
    
    func deletePhoto(photoId: UUID) async throws {
        guard let userId = Auth.auth().currentUser?.uid,
              !coupleId.isEmpty else { return }
        
        // Find photo to get storage path
        guard let photo = myPhotos.first(where: { $0.id == photoId }),
              photo.userId == userId else {
            throw RunPhotoError.unauthorized
        }
        
        // Remove from local arrays first (optimistic update)
        myPhotos.removeAll { $0.id == photoId }
        updateFeed()
        
        // Delete from Firestore
        try await db.collection("couples").document(coupleId)
            .collection("runPhotos")
            .document(photoId.uuidString)
            .delete()
        
        // Delete from Storage
        let photoPath = "run_photos/\(coupleId)/\(userId)/\(photoId.uuidString).jpg"
        try? await storage.child(photoPath).delete()
        
        Haptics.success()
    }
    
    // MARK: - Real-time Listener
    
    private func startListening() {
        guard !coupleId.isEmpty else { return }
        
        stopListening()
        
        let listener = db.collection("couples").document(coupleId)
            .collection("runPhotos")
            .order(by: "timestamp", descending: true)
            .limit(to: 50)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let documents = snapshot?.documents else { return }
                
                Task { @MainActor in
                    guard let self = self,
                          let userId = Auth.auth().currentUser?.uid else { return }
                    
                    var photos: [RunPhoto] = []
                    for doc in documents {
                        if let photo = self.parsePhoto(from: doc) {
                            photos.append(photo)
                        }
                    }
                    
                    self.myPhotos = photos.filter { $0.userId == userId }
                    self.partnerPhotos = photos.filter { $0.userId != userId }
                    self.updateFeed()
                }
            }
        
        listeners.append(listener)
    }
    
    func stopListening() {
        listeners.forEach { $0.remove() }
        listeners.removeAll()
    }
    
    // MARK: - Helpers
    
    private func updateFeed() {
        feedPhotos = (myPhotos + partnerPhotos)
            .sorted { $0.timestamp > $1.timestamp }
    }
    
    private func parsePhoto(from doc: QueryDocumentSnapshot) -> RunPhoto? {
        let data = doc.data()
        
        guard let idString = data["id"] as? String,
              let id = UUID(uuidString: idString),
              let userId = data["userId"] as? String,
              let photoURL = data["photoURL"] as? String,
              let timestamp = data["timestamp"] as? Timestamp,
              let statsData = data["stats"] as? [String: Any] else {
            return nil
        }
        
        // Parse stats
        let splitsData = statsData["splits"] as? [[String: Any]] ?? []
        let splits = splitsData.compactMap { splitData -> PhotoRunSplit? in
            guard let idStr = splitData["id"] as? String,
                  let splitId = UUID(uuidString: idStr),
                  let km = splitData["kilometer"] as? Int,
                  let pace = splitData["pace"] as? Double else { return nil }
            return PhotoRunSplit(
                id: splitId,
                kilometer: km,
                pace: pace,
                heartRate: splitData["heartRate"] as? Int
            )
        }
        
        let stats = RunPhotoStats(
            distance: statsData["distance"] as? Double ?? 0,
            duration: statsData["duration"] as? Double ?? 0,
            pace: statsData["pace"] as? Double ?? 0,
            avgHeartRate: statsData["avgHeartRate"] as? Int ?? 0,
            maxHeartRate: statsData["maxHeartRate"] as? Int ?? 0,
            splits: splits,
            calories: statsData["calories"] as? Double,
            elevationGain: statsData["elevationGain"] as? Double,
            cadence: statsData["cadence"] as? Double,
            useMetric: statsData["useMetric"] as? Bool ?? true
        )
        
        return RunPhoto(
            id: id,
            userId: userId,
            username: data["username"] as? String ?? "Runner",
            userAvatarURL: data["userAvatarURL"] as? String ?? "",
            photoURL: photoURL,
            thumbnailURL: data["thumbnailURL"] as? String,
            stats: stats,
            caption: data["caption"] as? String ?? "",
            location: data["location"] as? String,
            timestamp: timestamp.dateValue(),
            likes: data["likes"] as? Int ?? 0,
            comments: data["comments"] as? Int ?? 0,
            likedByPartner: data["likedByPartner"] as? Bool ?? false
        )
    }
    
    // MARK: - Create Stats from Run Data
    
    func createStats(from run: AdvancedRunData, useMetric: Bool = true) -> RunPhotoStats {
        let splits = run.splits.map { split in
            PhotoRunSplit(
                id: UUID(),
                kilometer: split.kilometer,
                pace: split.pace,
                heartRate: split.heartRate > 0 ? split.heartRate : nil
            )
        }
        
        // Calculate avg heart rate from splits if run.avgHeartRate is 0
        let calculatedAvgHR: Int
        if run.avgHeartRate > 0 {
            calculatedAvgHR = run.avgHeartRate
        } else {
            // Try to calculate from splits
            let validSplitsHR = run.splits.filter { $0.heartRate > 0 }
            if !validSplitsHR.isEmpty {
                calculatedAvgHR = validSplitsHR.reduce(0) { $0 + $1.heartRate } / validSplitsHR.count
            } else {
                // Try from heart rate series
                let validSeriesHR = run.heartRateSeries.filter { $0.bpm > 0 }
                if !validSeriesHR.isEmpty {
                    calculatedAvgHR = validSeriesHR.reduce(0) { $0 + $1.bpm } / validSeriesHR.count
                } else {
                    calculatedAvgHR = 0
                }
            }
        }
        
        return RunPhotoStats(
            distance: run.distance,
            duration: run.duration,
            pace: run.pace,
            avgHeartRate: calculatedAvgHR,
            maxHeartRate: run.maxHeartRate,
            splits: splits,
            calories: run.calories,
            elevationGain: run.elevationGain > 0 ? run.elevationGain : nil,
            cadence: run.cadence,
            useMetric: useMetric
        )
    }
}

// MARK: - Errors

enum RunPhotoError: LocalizedError {
    case notAuthenticated
    case imageProcessingFailed
    case uploadFailed
    case unauthorized
    
    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Please sign in to share photos"
        case .imageProcessingFailed:
            return "Failed to process image"
        case .uploadFailed:
            return "Failed to upload photo"
        case .unauthorized:
            return "You can only delete your own photos"
        }
    }
}
