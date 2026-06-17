//
//  AuthViewModel.swift
//  Shared Pace
//
//  Created by Neel Sharma on 6/5/25.
//

import FirebaseAuth
import FirebaseFirestore
import SwiftUI
import FirebaseStorage

class AuthViewModel: ObservableObject {
    @Published var user: User?
    @Published var isAuthenticating = false
    @Published var authError: String?
    
    private var authStateHandle: AuthStateDidChangeListenerHandle?

    init() {
        print("🔐 AuthViewModel initializing...")
        
        // Enable offline persistence for Firebase Auth
        configureAuthPersistence()
        
        // Check for existing user immediately
        let currentUser = Auth.auth().currentUser
        
        // If Firebase Auth doesn't have a user but we have backup data, handle gracefully
        if currentUser == nil {
            checkForKeychainIssuesAndAttemptRecovery()
        }
        
        self.user = currentUser
        
        // Set up persistent auth state listener
        authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] auth, user in
            DispatchQueue.main.async {
                self?.user = user
                self?.isAuthenticating = false
                if user != nil {
                    self?.authError = nil
                    // Save FCM token when user logs in
                    self?.ensureFCMTokenSaved()
                } else {
                    // Check if this is due to keychain issues
                    self?.checkForKeychainIssuesAndAttemptRecovery()
                }
            }
        }
    }
    
    private func checkForKeychainIssuesAndAttemptRecovery() {
        guard let lastLogin = UserDefaults.standard.object(forKey: "lastSuccessfulLogin") as? Date else {
            return
        }
        
        let hoursSinceLogin = Date().timeIntervalSince(lastLogin) / 3600
        
        // If user was logged in recently (within 7 days), this might be a keychain issue
        if hoursSinceLogin < 168 { // 7 days
            authError = "Session expired. Please sign in again."
        }
    }
    
    private func configureAuthPersistence() {
        // Ensure auth persistence is enabled (it's enabled by default, but let's be explicit)
        do {
            // This is actually not needed as Firebase Auth persists by default,
            // but we can ensure we're using the correct settings
            print("🔐 Firebase Auth persistence is enabled by default")
        } catch {
            print("❌ Error configuring auth persistence: \(error)")
        }
    }
    
    deinit {
        if let handle = authStateHandle {
            Auth.auth().removeStateDidChangeListener(handle)
        }
    }

    // Uploads the avatar image to Firebase Storage and returns the download URL.
    private func uploadAvatar(_ image: UIImage, uid: String) async throws -> URL {
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            print("❌ Failed to convert image to JPEG data")
            throw NSError(domain: "ImageConversionError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to convert image to JPEG"])
        }
        
        let ref = Storage.storage().reference()
            .child("avatars")
            .child("\(uid).jpg")

        _ = try await ref.putDataAsync(data, metadata: nil)
        return try await ref.downloadURL()
    }

    func signIn(email: String, password: String) {
        isAuthenticating = true
        authError = nil
        
        Auth.auth().signIn(withEmail: email, password: password) { [weak self] result, error in
            DispatchQueue.main.async {
                self?.isAuthenticating = false
                if let error = error {
                    self?.authError = error.localizedDescription
                    print("❌ Sign in error: \(error.localizedDescription)")
                } else if let user = result?.user {
                    self?.user = user
                    self?.authError = nil
                    
                    // Force save user preferences to ensure persistence
                    self?.saveUserDefaults(for: user)
                    
                    // Verify the user is properly persisted
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        if Auth.auth().currentUser == nil {
                            print("⚠️ User persistence issue detected")
                        }
                    }
                } else {
                    print("❌ Sign in failed - no user returned")
                    self?.authError = "Sign in failed"
                }
            }
        }
    }
    
    private func saveUserDefaults(for user: User) {
        // Save some basic user info to UserDefaults as backup
        UserDefaults.standard.set(user.uid, forKey: "lastKnownUserUID")
        UserDefaults.standard.set(user.email, forKey: "lastKnownUserEmail")
        UserDefaults.standard.set(Date(), forKey: "lastSuccessfulLogin")
        UserDefaults.standard.synchronize()
    }

    func signUp(email: String,
                password: String,
                username: String,
                avatar: UIImage) {
        
        isAuthenticating = true
        authError = nil

        Auth.auth().createUser(withEmail: email, password: password) { [weak self] result, error in
            if let error = error {
                DispatchQueue.main.async {
                    self?.isAuthenticating = false
                    self?.authError = error.localizedDescription
                }
                print("Sign up error: \(error.localizedDescription)")
                return
            }

            guard let user = result?.user else {
                DispatchQueue.main.async {
                    self?.isAuthenticating = false
                    self?.authError = "Failed to create user"
                }
                return
            }

            Task {
                do {
                    // 1️⃣ Upload avatar and get URL
                    let avatarURL = try await self?.uploadAvatar(avatar, uid: user.uid)

                    // 2️⃣ Save user document
                    try await Firestore.firestore()
                        .collection("users")
                        .document(user.uid)
                        .setData([
                            "email": email,
                            "username": username,
                            "usernameLower": username.lowercased(),
                            "avatarURL": avatarURL?.absoluteString ?? "",
                            "partnerUsername": "",
                            "partnerUID": "",
                            "createdAt": FieldValue.serverTimestamp()
                        ])

                    // 3️⃣ Update published user on main thread
                    await MainActor.run { 
                        self?.user = user
                        self?.isAuthenticating = false
                        self?.authError = nil
                    }

                } catch {
                    await MainActor.run {
                        self?.isAuthenticating = false
                        self?.authError = "Failed to save user data"
                    }
                    print("Avatar upload failed: \(error)")
                }
            }
        }
    }

    func signOut() {
        do {
            try Auth.auth().signOut()
            self.user = nil
            self.authError = nil
            
            // Clear user defaults backup
            UserDefaults.standard.removeObject(forKey: "lastKnownUserUID")
            UserDefaults.standard.removeObject(forKey: "lastKnownUserEmail")
            UserDefaults.standard.removeObject(forKey: "lastSuccessfulLogin")
            UserDefaults.standard.synchronize()
            
        } catch {
            self.authError = "Failed to sign out"
            print("❌ Sign out error: \(error.localizedDescription)")
        }
    }
    
    // Add method to check auth persistence status
    func checkAuthPersistenceStatus() {
        print("🔍 Checking auth persistence status...")
        print("🔐 Current Firebase user: \(Auth.auth().currentUser?.uid ?? "nil")")
        print("💾 Last known UID in UserDefaults: \(UserDefaults.standard.string(forKey: "lastKnownUserUID") ?? "nil")")
        
        if let lastLogin = UserDefaults.standard.object(forKey: "lastSuccessfulLogin") as? Date {
            print("⏰ Last successful login: \(lastLogin)")
            print("⏰ Time since last login: \(Date().timeIntervalSince(lastLogin) / 3600) hours")
        }
        
        // Check if Firebase Auth thinks the user should be signed in
        if let currentUser = Auth.auth().currentUser {
            print("✅ Firebase Auth has current user")
            currentUser.reload { error in
                if let error = error {
                    print("⚠️ Error reloading current user: \(error)")
                } else {
                    print("✅ Current user reloaded successfully")
                }
            }
        } else {
            print("❌ No current user in Firebase Auth")
        }
    }

    private func ensureFCMTokenSaved() {
        // Delay to ensure NotificationManager is configured
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            print("🔔 Ensuring FCM token is saved after login...")
            NotificationManager.shared.forceSaveFCMToken()
        }
    }
    
    func deleteAccount() async {
        guard let currentUser = Auth.auth().currentUser else {
            print("❌ No current user to delete")
            await MainActor.run {
                self.authError = "No user logged in"
            }
            return
        }
        
        let uid = currentUser.uid
        print("🗑️ Starting account deletion for user: \(uid)")
        
        await MainActor.run {
            self.isAuthenticating = true
            self.authError = nil
        }
        
        do {
            // 1️⃣ Delete user's Firestore document
            print("🗑️ Deleting Firestore user document...")
            try await Firestore.firestore()
                .collection("users")
                .document(uid)
                .delete()
            print("✅ Firestore user document deleted")
            
            // 2️⃣ Delete user's avatar from Storage
            print("🗑️ Deleting user avatar from Storage...")
            let avatarRef = Storage.storage().reference()
                .child("avatars")
                .child("\(uid).jpg")
            try await avatarRef.delete()
            print("✅ User avatar deleted from Storage")
            
            // 3️⃣ Delete any other user data (photos, moments, etc.)
            print("🗑️ Deleting user's photos...")
            let photosRef = Storage.storage().reference().child("photos/\(uid)")
            // List all photos and delete them
            let listResult = try await photosRef.listAll()
            for item in listResult.items {
                try await item.delete()
            }
            print("✅ User photos deleted from Storage")
            
            // 4️⃣ Delete user's photo diary entries from Firestore
            print("🗑️ Deleting photo diary entries...")
            let photoDiarySnapshot = try await Firestore.firestore()
                .collection("photoDiary")
                .whereField("userID", isEqualTo: uid)
                .getDocuments()
            
            for document in photoDiarySnapshot.documents {
                try await document.reference.delete()
            }
            print("✅ Photo diary entries deleted")
            
            // 5️⃣ Delete user's moments from Firestore
            print("🗑️ Deleting moments...")
            let momentsSnapshot = try await Firestore.firestore()
                .collection("moments")
                .whereField("userID", isEqualTo: uid)
                .getDocuments()
            
            for document in momentsSnapshot.documents {
                try await document.reference.delete()
            }
            print("✅ Moments deleted")
            
            // 6️⃣ Finally, delete the Firebase Auth user
            print("🗑️ Deleting Firebase Auth user...")
            try await currentUser.delete()
            print("✅ Firebase Auth user deleted")
            
            // 7️⃣ Clear local data
            await MainActor.run {
                self.user = nil
                self.isAuthenticating = false
                self.authError = nil
                
                // Clear user defaults backup
                UserDefaults.standard.removeObject(forKey: "lastKnownUserUID")
                UserDefaults.standard.removeObject(forKey: "lastKnownUserEmail") 
                UserDefaults.standard.removeObject(forKey: "lastSuccessfulLogin")
                UserDefaults.standard.removeObject(forKey: "pushEnabled")
                UserDefaults.standard.synchronize()
                
                print("✅ Account deletion completed successfully")
            }
            
        } catch {
            print("❌ Error during account deletion: \(error)")
            await MainActor.run {
                self.isAuthenticating = false
                self.authError = "Failed to delete account: \(error.localizedDescription)"
            }
        }
    }
}
