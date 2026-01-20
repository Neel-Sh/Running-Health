//
//  PaywallView.swift
//  Just Us
//
//  Subscriptions removed — informational screen (kept for legacy navigation paths)
//

import SwiftUI

struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var authVM: AuthViewModel
    
    /// When true, hides the close button (used when shown as main screen, not sheet)
    var isFullScreen: Bool = false
    
    @State private var animateGradient = false
    @State private var showContent = false
    
    private let features = [
        PaywallFeature(icon: "figure.run.circle.fill", title: "Unlimited Run Tracking", description: "Track all your runs together"),
        PaywallFeature(icon: "heart.circle.fill", title: "Health Sync", description: "Share fitness data with your partner"),
        PaywallFeature(icon: "chart.line.uptrend.xyaxis.circle.fill", title: "Advanced Analytics", description: "Deep insights into your progress"),
        PaywallFeature(icon: "bell.circle.fill", title: "Smart Notifications", description: "Stay connected with partner alerts"),
        PaywallFeature(icon: "trophy.circle.fill", title: "Couple Challenges", description: "Compete and grow together")
    ]
    
    var body: some View {
        ZStack {
            // Animated background
            backgroundGradient
            
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    // Close button
                    closeButton
                    
                    // Hero section
                    heroSection
                        .padding(.top, FitSpacing.lg)
                    
                    // Features list
                    featuresSection
                        .padding(.top, FitSpacing.xxl)
                    
                    // All-free message + CTA
                    freeMessage
                        .padding(.top, FitSpacing.xxl)
                    
                    continueButton
                        .padding(.top, FitSpacing.xl)
                    
                    // Restore & Legal
                    footerSection
                        .padding(.top, FitSpacing.lg)
                    
                    Spacer(minLength: FitSpacing.huge)
                }
                .padding(.horizontal, FitSpacing.lg)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.6)) {
                showContent = true
            }
            withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true)) {
                animateGradient = true
            }
        }
    }
    
    // MARK: - Background
    
    private var backgroundGradient: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            
            // Animated gradient orbs
            GeometryReader { geo in
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.appAccent.opacity(0.3), Color.clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 200
                        )
                    )
                    .frame(width: 400, height: 400)
                    .offset(
                        x: animateGradient ? -50 : 50,
                        y: animateGradient ? -100 : -50
                    )
                    .blur(radius: 60)
                
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.fitnessPink.opacity(0.2), Color.clear],
                            center: .center,
                            startRadius: 0,
                            endRadius: 150
                        )
                    )
                    .frame(width: 300, height: 300)
                    .offset(
                        x: geo.size.width - 100,
                        y: animateGradient ? 300 : 400
                    )
                    .blur(radius: 50)
            }
        }
    }
    
    // MARK: - Close Button
    
    private var closeButton: some View {
        HStack {
            Spacer()
            
            if !isFullScreen {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.appSecondary)
                        .frame(width: 32, height: 32)
                        .background(Color.appCardBackground)
                        .clipShape(Circle())
                }
            }
        }
        .padding(.top, FitSpacing.md)
    }
    
    // MARK: - Hero Section
    
    private var heroSection: some View {
        VStack(spacing: FitSpacing.lg) {
            // Icon
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.appAccent.opacity(0.2), Color.appAccent.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)
                
                HStack(spacing: -8) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(.userColor)
                    
                    Image(systemName: "figure.run")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(.partnerColor)
                }
            }
            .opacity(showContent ? 1 : 0)
            .scaleEffect(showContent ? 1 : 0.8)
            
            VStack(spacing: FitSpacing.sm) {
                Text("Everything is Free")
                    .font(FitTypography.displayMedium)
                    .foregroundColor(.appPrimary)
                
                Text("No subscriptions. No paywalls.")
                    .font(FitTypography.bodyLarge)
                    .foregroundColor(.appSecondary)
            }
            .opacity(showContent ? 1 : 0)
            .offset(y: showContent ? 0 : 20)
        }
        .animation(.easeOut(duration: 0.6).delay(0.1), value: showContent)
    }
    
    // MARK: - Features Section
    
    private var featuresSection: some View {
        VStack(spacing: FitSpacing.md) {
            ForEach(Array(features.enumerated()), id: \.element.id) { index, feature in
                featureRow(feature)
                    .opacity(showContent ? 1 : 0)
                    .offset(x: showContent ? 0 : -30)
                    .animation(.easeOut(duration: 0.4).delay(Double(index) * 0.08 + 0.2), value: showContent)
            }
        }
    }
    
    private func featureRow(_ feature: PaywallFeature) -> some View {
        HStack(spacing: FitSpacing.md) {
            Image(systemName: feature.icon)
                .font(.system(size: 24))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.appAccent, Color.appAccentDark],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 36)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                    .font(FitTypography.labelLarge)
                    .foregroundColor(.appPrimary)
                
                Text(feature.description)
                    .font(FitTypography.bodySmall)
                    .foregroundColor(.appSecondary)
            }
            
            Spacer()
            
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundColor(.fitnessGreen)
        }
        .padding(FitSpacing.md)
        .background(Color.appCardBackground.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
    }
    
    // MARK: - Free Message
    
    private var freeMessage: some View {
        VStack(spacing: FitSpacing.sm) {
            Text("All features in Shared Stride are now available to everyone.")
                .font(FitTypography.bodyMedium)
                .foregroundColor(.appSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, FitSpacing.lg)
        }
        .opacity(showContent ? 1 : 0)
        .animation(.easeOut(duration: 0.5).delay(0.4), value: showContent)
    }
    
    private var continueButton: some View {
        Button {
            Haptics.impact(.medium)
            dismiss()
        } label: {
            Text("Continue")
                .font(FitTypography.labelLarge)
                .foregroundColor(Color(hex: "0A0A0F"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, FitSpacing.lg)
                .background(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .fill(Color.appAccent)
                        .shadow(color: Color.appAccent.opacity(0.4), radius: 20, y: 10)
                )
        }
        .opacity(showContent ? 1 : 0)
        .animation(.easeOut(duration: 0.5).delay(0.5), value: showContent)
    }
    
    // MARK: - Footer Section
    
    private var footerSection: some View {
        VStack(spacing: FitSpacing.lg) {
            // Sign out button (only in full screen mode)
            if isFullScreen {
                Button {
                    authVM.signOut()
                } label: {
                    Text("Sign Out")
                        .font(FitTypography.labelMedium)
                        .foregroundColor(.appTertiary)
                }
            }
            
            // Legal text
            VStack(spacing: FitSpacing.xs) {
                Text("No subscriptions.")
                    .font(FitTypography.labelSmall)
                    .foregroundColor(.appTertiary)
                    .multilineTextAlignment(.center)
                
                Link("Privacy Policy", destination: LegalLinks.privacyPolicy)
                    .font(FitTypography.labelSmall)
                    .foregroundColor(.appAccent)
            }
        }
        .opacity(showContent ? 1 : 0)
        .animation(.easeOut(duration: 0.5).delay(0.6), value: showContent)
    }
}

// MARK: - Feature Model

struct PaywallFeature: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let description: String
}

// MARK: - Preview

#Preview {
    PaywallView()
}
