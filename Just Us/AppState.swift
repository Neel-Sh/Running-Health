//
//  AppState.swift
//  Shared Pace
//
//  Manages global session state for the app.
//

import Foundation
import Combine

/// Shared object that tracks whether the signed‑in user has completed pairing.
final class AppState: ObservableObject {
    
    // MARK: - Persistence Keys
    private enum Keys {
        static let isPaired = "appState_isPaired"
        static let partnerUID = "partnerUID"
    }
    
    /// `false` → show PairingView; `true` → show MainTabView.
    /// Persisted to UserDefaults for app restart continuity.
    @Published var isPaired: Bool {
        didSet {
            UserDefaults.standard.set(isPaired, forKey: Keys.isPaired)
        }
    }
    
    /// Partner's UID - stored for service configuration.
    /// Persisted to UserDefaults for app restart continuity.
    /// Using @Published so SwiftUI observes changes and updates UI (like showing Partner tab).
    @Published var partnerUID: String? {
        didSet {
            UserDefaults.standard.set(partnerUID, forKey: Keys.partnerUID)
        }
    }
    
    /// All features are free — keep this for UI that conditionally renders “premium” areas.
    @Published var isPremium: Bool = true
    
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        // Load persisted pairing state immediately for fast UI
        self.isPaired = UserDefaults.standard.bool(forKey: Keys.isPaired)
        self.partnerUID = UserDefaults.standard.string(forKey: Keys.partnerUID)
        
        // Premium is always enabled (subscriptions removed).
        isPremium = true
    }
    
    /// Call this to present the paywall
    func presentPaywall() {
        // Subscriptions removed — nothing to present.
    }
    
    /// Check if a premium feature can be accessed
    func requirePremium(for feature: String = "") -> Bool {
        true
    }
    
    /// Clears all pairing data (used on sign out)
    func clearPairingData() {
        isPaired = false
        partnerUID = nil
    }
}
