//
//  SubscriptionManager.swift
//  Just Us
//
//  Subscriptions removed.
//  This manager is kept as a compatibility shim so any legacy references continue to compile,
//  while the app behaves as “everything unlocked”.
//

import Foundation

@MainActor
final class SubscriptionManager: ObservableObject {
    static let shared = SubscriptionManager()
    
    /// All features are free.
    @Published private(set) var isPremium: Bool = true

    /// Kept for UI compatibility (unused).
    @Published var errorMessage: String?
    
    private init() {}
}

