//
//  LockedFeatureView.swift
//  Just Us
//
//  Subscriptions removed — legacy “locked” screen (kept for safety)
//

import SwiftUI

struct LockedFeatureView: View {
    let feature: String
    let icon: String
    let description: String
    
    @EnvironmentObject var appState: AppState
    @State private var isAnimating = false
    
    var body: some View {
        ZStack {
            Color.appBackground
                .ignoresSafeArea()
            
            // Subtle gradient
            RadialGradient(
                colors: [
                    Color.appAccent.opacity(0.08),
                    Color.clear
                ],
                center: .top,
                startRadius: 0,
                endRadius: 400
            )
            .ignoresSafeArea()
            
            VStack(spacing: FitSpacing.xxl) {
                Spacer()
                
                // Animated icon
                ZStack {
                    // Pulsing rings
                    ForEach(0..<2, id: \.self) { index in
                        Circle()
                            .stroke(
                                Color.appAccent.opacity(0.1 - Double(index) * 0.03),
                                lineWidth: 2
                            )
                            .frame(
                                width: 100 + CGFloat(index * 30),
                                height: 100 + CGFloat(index * 30)
                            )
                            .scaleEffect(isAnimating ? 1.05 : 0.95)
                            .opacity(isAnimating ? 0.5 : 0.8)
                            .animation(
                                .easeInOut(duration: 2)
                                .delay(Double(index) * 0.15)
                                .repeatForever(autoreverses: true),
                                value: isAnimating
                            )
                    }
                    
                    // Icon background
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.appAccent.opacity(0.15), Color.appAccent.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 90, height: 90)
                    
                    // Feature icon with lock overlay
                    ZStack {
                        Image(systemName: icon)
                            .font(.system(size: 36, weight: .medium))
                            .foregroundColor(.appAccent.opacity(0.6))
                        
                        // Lock badge
                        Image(systemName: "lock.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.appAccent)
                            .padding(6)
                            .background(Color.appCardBackground)
                            .clipShape(Circle())
                            .offset(x: 24, y: 24)
                    }
                }
                
                // Text content
                VStack(spacing: FitSpacing.md) {
                    Text(feature)
                        .font(FitTypography.headlineLarge)
                        .foregroundColor(.appPrimary)
                    
                    Text(description)
                        .font(FitTypography.bodyMedium)
                        .foregroundColor(.appSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, FitSpacing.xxl)
                }
                
                Spacer()
                
                // CTA Section
                VStack(spacing: FitSpacing.md) {
                    Button {
                        Haptics.impact(.medium)
                        // Nothing to unlock anymore.
                    } label: {
                        HStack(spacing: FitSpacing.sm) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Continue")
                        }
                        .font(FitTypography.labelLarge)
                        .foregroundColor(Color(hex: "0A0A0F"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FitSpacing.lg)
                        .background(
                            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                                .fill(Color.appAccent)
                                .shadow(color: Color.appAccent.opacity(0.3), radius: 16, y: 8)
                        )
                    }
                    .buttonStyle(ScaleButtonStyle())
                    
                    Text("All features are free.")
                        .font(FitTypography.labelSmall)
                        .foregroundColor(.appTertiary)
                }
                .padding(.horizontal, FitSpacing.xl)
                .padding(.bottom, FitSpacing.huge)
            }
        }
        .onAppear {
            withAnimation {
                isAnimating = true
            }
        }
    }
}

// MARK: - Preset Locked Views

struct LockedPartnerView: View {
    var body: some View {
        LockedFeatureView(
            feature: "Partner Health",
            icon: "person.2.fill",
            description: "See your partner's health data, workouts, and progress. Stay connected and motivated together."
        )
    }
}

struct LockedRunningView: View {
    var body: some View {
        LockedFeatureView(
            feature: "Running",
            icon: "figure.run",
            description: "Track your runs together, set goals, get AI coaching, and see detailed analytics."
        )
    }
}

struct LockedPhotosView: View {
    var body: some View {
        LockedFeatureView(
            feature: "Run Photos",
            icon: "camera.fill",
            description: "Share photos from your runs, create memories together, and celebrate your achievements."
        )
    }
}

// MARK: - Preview

#Preview {
    LockedFeatureView(
        feature: "Partner Health",
        icon: "person.2.fill",
        description: "See your partner's health data, workouts, and progress."
    )
    .environmentObject(AppState())
}
