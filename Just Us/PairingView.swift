//
//  PairingView.swift
//  Shared Stride
//
//  Premium partner pairing screen
//

import SwiftUI
import FirebaseFirestore
import UIKit

struct PairingView: View {
    @State private var partnerUsername = ""
    @State private var myUsername = ""
    @State private var isLoadingMyUsername = false
    @State private var showCopiedToast = false
    @State private var statusMessage = ""
    @State private var animateLogo = false
    @State private var isPairing = false
    @State private var showContent = false
    @State private var pulseRing = false
    @EnvironmentObject var authVM: AuthViewModel
    @EnvironmentObject var appState: AppState
    
    var body: some View {
        ZStack {
            // Premium dark background
            Color.appBackground
                .ignoresSafeArea()
            
            // Animated gradient orbs
            ZStack {
                Circle()
                    .fill(Color.appAccent.opacity(0.15))
                    .frame(width: 300, height: 300)
                    .blur(radius: 80)
                    .offset(x: -100, y: -200)
                    .scaleEffect(animateLogo ? 1.2 : 1.0)
                
                Circle()
                    .fill(Color.partnerColor.opacity(0.1))
                    .frame(width: 250, height: 250)
                    .blur(radius: 60)
                    .offset(x: 120, y: 100)
                    .scaleEffect(animateLogo ? 1.1 : 0.9)
            }
            .animation(
                .easeInOut(duration: 4)
                .repeatForever(autoreverses: true),
                value: animateLogo
            )
            
            ScrollView(showsIndicators: false) {
                VStack(spacing: FitSpacing.xxl) {
                    Spacer().frame(height: FitSpacing.huge)
                    
                    // Animated icon
                    iconSection
                    
                    // Title section
                    titleSection
                    
                    // Input card
                    inputCard
                    
                    Spacer()
                    
                    // Skip & Connect Later button
                    Button {
                        skipPairing()
                    } label: {
                        HStack(spacing: FitSpacing.xs) {
                            Text("Skip & Connect Later")
                                .font(FitTypography.labelMedium)
                            
                            Image(systemName: "arrow.right")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.appAccent)
                        .padding(.horizontal, FitSpacing.lg)
                        .padding(.vertical, FitSpacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                                .fill(Color.appAccent.opacity(0.12))
                        )
                    }
                    .buttonStyle(BounceButtonStyle())
                    
                    // Sign out option
                    Button {
                        authVM.signOut()
                    } label: {
                        Text("Sign Out")
                            .font(FitTypography.labelMedium)
                            .foregroundColor(.appTertiary)
                    }
                    .padding(.bottom, FitSpacing.xxl)
                }
                .padding(.horizontal, FitSpacing.xl)
            }
        }
        .overlay(alignment: .bottom) {
            if showCopiedToast {
                HStack(spacing: FitSpacing.xs) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Username copied")
                        .font(FitTypography.labelMedium)
                }
                .foregroundColor(.fitnessGreen)
                .padding(.horizontal, FitSpacing.lg)
                .padding(.vertical, FitSpacing.sm)
                .background(
                    Capsule()
                        .fill(Color.appCardBackground)
                        .overlay(
                            Capsule()
                                .stroke(Color.fitnessGreen.opacity(0.25), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.25), radius: 14, y: 8)
                )
                .padding(.bottom, 110)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) {
                showContent = true
            }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                animateLogo = true
                pulseRing = true
            }
            
            loadMyUsername()
        }
    }
    
    // MARK: - Icon Section
    
    private var iconSection: some View {
        ZStack {
            // Pulsing rings
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .stroke(
                        Color.appAccent.opacity(0.15 - Double(index) * 0.04),
                        lineWidth: 2
                    )
                    .frame(
                        width: 130 + CGFloat(index * 30),
                        height: 130 + CGFloat(index * 30)
                    )
                    .scaleEffect(pulseRing ? 1.1 : 0.95)
                    .opacity(pulseRing ? 0.3 : 0.8)
                    .animation(
                        .easeInOut(duration: 2)
                        .delay(Double(index) * 0.2)
                        .repeatForever(autoreverses: true),
                        value: pulseRing
                    )
            }
            
            // Main circle
            Circle()
                .fill(Color.appCardBackground)
                .frame(width: 120, height: 120)
                .shadow(color: Color.appAccent.opacity(0.2), radius: 20)
            
            // Inner gradient
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.appAccent.opacity(0.1), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 120, height: 120)
            
            // Two runners
            HStack(spacing: -8) {
                Image(systemName: "figure.run")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundColor(.userColor)
                
                Image(systemName: "figure.run")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundColor(.partnerColor)
            }
            .scaleEffect(animateLogo ? 1.05 : 0.95)
            .animation(
                .easeInOut(duration: 1.2)
                .repeatForever(autoreverses: true),
                value: animateLogo
            )
        }
        .opacity(showContent ? 1 : 0)
        .scaleEffect(showContent ? 1 : 0.8)
    }
    
    // MARK: - Title Section
    
    private var titleSection: some View {
        VStack(spacing: FitSpacing.sm) {
            Text("Find Your Partner")
                .font(FitTypography.displaySmall)
                .foregroundColor(.appPrimary)
            
            Text("Enter their username to start\nrunning together")
                .font(FitTypography.bodyMedium)
                .foregroundColor(.appSecondary)
                .multilineTextAlignment(.center)
        }
        .opacity(showContent ? 1 : 0)
        .offset(y: showContent ? 0 : 20)
        .animation(.easeOut(duration: 0.6).delay(0.2), value: showContent)
    }
    
    // MARK: - Input Card
    
    private var inputCard: some View {
        VStack(spacing: FitSpacing.lg) {
            // My username (copy)
            myUsernameRow
            
            // Username input
            HStack(spacing: FitSpacing.sm) {
                ZStack {
                    Circle()
                        .fill(Color.appSurfaceSecondary)
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: "person.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.appTertiary)
                }
                
                TextField("", text: $partnerUsername, prompt: Text("Partner's username").foregroundColor(.appTertiary))
                    .font(FitTypography.bodyLarge)
                    .foregroundColor(.appPrimary)
                    .autocapitalization(.none)
                    .textContentType(.username)
                    .autocorrectionDisabled()
            }
            .padding(FitSpacing.md)
            .background(Color.appSurfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
            
            // Connect button
            Button {
                pairWithPartner()
            } label: {
                HStack(spacing: FitSpacing.xs) {
                    if isPairing {
                        ProgressView()
                            .tint(Color(hex: "#0A0A0F"))
                            .scaleEffect(0.9)
                    } else {
                        Text("Connect")
                            .font(FitTypography.labelLarge)
                        
                        Image(systemName: "arrow.right")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .foregroundColor(Color(hex: "#0A0A0F"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, FitSpacing.md)
                .background(
                    RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                        .fill(Color.appAccent)
                        .shadow(color: Color.appAccent.opacity(0.4), radius: 12, y: 4)
                )
            }
            .disabled(isPairing || partnerUsername.isEmpty)
            .opacity(partnerUsername.isEmpty ? 0.6 : 1)
            .buttonStyle(BounceButtonStyle())
            
            // Status message
            if !statusMessage.isEmpty {
                statusBadge
            }
        }
        .padding(FitSpacing.xl)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.xxl, style: .continuous)
                .fill(Color.appCardBackground)
                .shadow(color: Color.black.opacity(0.3), radius: 30, y: 15)
        )
        .opacity(showContent ? 1 : 0)
        .offset(y: showContent ? 0 : 30)
        .animation(.easeOut(duration: 0.6).delay(0.3), value: showContent)
    }

    private var myUsernameRow: some View {
        HStack(spacing: FitSpacing.sm) {
            ZStack {
                Circle()
                    .fill(Color.appSurfaceSecondary)
                    .frame(width: 40, height: 40)
                
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.appTertiary)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text("Your username")
                    .font(FitTypography.labelSmall)
                    .foregroundColor(.appTertiary)
                
                if isLoadingMyUsername {
                    Text("Loading…")
                        .font(FitTypography.bodyMedium)
                        .foregroundColor(.appSecondary)
                } else if myUsername.isEmpty {
                    Text("Not set")
                        .font(FitTypography.bodyMedium)
                        .foregroundColor(.appSecondary)
                } else {
                    Text(myUsername)
                        .font(FitTypography.bodyLarge)
                        .foregroundColor(.appPrimary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            Button {
                copyMyUsername()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Copy")
                        .font(FitTypography.labelMedium)
                }
                .foregroundColor(.appAccent)
                .padding(.horizontal, FitSpacing.md)
                .padding(.vertical, FitSpacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                        .fill(Color.appAccent.opacity(0.12))
                )
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))
            .disabled(myUsername.isEmpty || isLoadingMyUsername)
            .opacity((myUsername.isEmpty || isLoadingMyUsername) ? 0.6 : 1)
        }
        .padding(FitSpacing.md)
        .background(Color.appSurfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
    }
    
    // MARK: - Status Badge
    
    private var statusBadge: some View {
        let isSuccess = statusMessage.contains("connected")
        
        return HStack(spacing: FitSpacing.xs) {
            Image(systemName: isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .medium))
            
            Text(statusMessage)
                .font(FitTypography.labelMedium)
        }
        .foregroundColor(isSuccess ? .fitnessGreen : .fitnessRed)
        .padding(.horizontal, FitSpacing.md)
        .padding(.vertical, FitSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                .fill((isSuccess ? Color.fitnessGreen : Color.fitnessRed).opacity(0.1))
        )
        .transition(.scale.combined(with: .opacity))
        .animation(.spring(response: 0.4), value: statusMessage)
    }

    // MARK: - Firestore pairing logic
    
    private func pairWithPartner() {
        guard let myUID = authVM.user?.uid else { return }
        let trimmed = partnerUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "Please enter a username"
            return
        }

        Haptics.impact(.medium)
        isPairing = true
        statusMessage = ""

        let db = Firestore.firestore()

        // Search for the partner by username (case-insensitive via lowercased field, fallback to exact match)
        findPartnerByUsername(trimmed, in: db) { result in
            switch result {
            case .failure(let error):
                isPairing = false
                statusMessage = "Error: \(error.localizedDescription)"
                Haptics.error()

            case .success(let doc):
                guard let doc = doc else {
                    isPairing = false
                    statusMessage = "No user found with that username."
                    Haptics.warning()
                    return
                }

                let partnerUID = doc.documentID

                // Don't let user pair with themselves
                if partnerUID == myUID {
                    isPairing = false
                    statusMessage = "You can't pair with yourself!"
                    Haptics.warning()
                    return
                }

                let myUsernameToUse = self.myUsername

                // Update my document (also write usernameLower for future searches)
                db.collection("users").document(myUID).setData([
                    "partnerUsername": trimmed,
                    "partnerUID": partnerUID,
                    "usernameLower": myUsernameToUse.lowercased()
                ], merge: true)

                // Update partner's document
                db.collection("users").document(partnerUID).setData([
                    "partnerUsername": myUsernameToUse,
                    "partnerUID": myUID
                ], merge: true) { err in
                    isPairing = false

                    if let e = err {
                        statusMessage = "Error: \(e.localizedDescription)"
                        Haptics.error()
                    } else {
                        Haptics.success()
                        statusMessage = "You're now connected! 🏃‍♂️🏃‍♀️"

                        // Update app state with partner UID
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                            appState.partnerUID = partnerUID
                            appState.isPaired = true
                        }
                    }
                }
            }
        }
    }

    /// Searches for a partner by username: tries case-insensitive `usernameLower` first, then falls back to exact `username`.
    private func findPartnerByUsername(_ username: String, in db: Firestore, completion: @escaping (Result<QueryDocumentSnapshot?, Error>) -> Void) {
        // Try case-insensitive field first
        db.collection("users").whereField("usernameLower", isEqualTo: username.lowercased())
            .getDocuments { snapshot, error in
                if let error = error {
                    completion(.failure(error))
                    return
                }
                if let doc = snapshot?.documents.first {
                    completion(.success(doc))
                    return
                }
                // Fallback: try exact match on original username field
                db.collection("users").whereField("username", isEqualTo: username)
                    .getDocuments { snapshot2, error2 in
                        if let error2 = error2 {
                            completion(.failure(error2))
                            return
                        }
                        completion(.success(snapshot2?.documents.first))
                    }
            }
    }

    private func loadMyUsername() {
        guard let myUID = authVM.user?.uid else { return }
        guard !isLoadingMyUsername else { return }
        
        isLoadingMyUsername = true
        
        Firestore.firestore().collection("users").document(myUID).getDocument { doc, _ in
            DispatchQueue.main.async {
                self.myUsername = doc?.data()?["username"] as? String ?? ""
                self.isLoadingMyUsername = false
            }
        }
    }
    
    private func copyMyUsername() {
        guard !myUsername.isEmpty else { return }
        UIPasteboard.general.string = myUsername
        Haptics.success()
        
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            showCopiedToast = true
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation(.easeInOut(duration: 0.2)) {
                showCopiedToast = false
            }
        }
    }
    
    private func skipPairing() {
        Haptics.light()
        
        // Mark as skipped - user can connect later from Profile
        // Don't set partnerUID, but allow access to the app
        // Note: These are now @Published properties with automatic UserDefaults persistence
        appState.partnerUID = nil
        appState.isPaired = true
        
        // Also save explicit skip flag for UI logic
        UserDefaults.standard.set(true, forKey: "skippedPairing")
    }
}

// MARK: - Preview

struct PairingView_Previews: PreviewProvider {
    static var previews: some View {
        PairingView()
            .environmentObject(AuthViewModel())
            .environmentObject(AppState())
    }
}
