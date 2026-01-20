//
//  DesignSystem.swift
//  Just Us
//
//  Comprehensive design system with colors, typography, spacing, and utilities
//

import SwiftUI
import UIKit

// MARK: - Spacing System

enum FitSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let huge: CGFloat = 48
    static let giant: CGFloat = 64
}

// MARK: - Corner Radius

enum FitRadius {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let full: CGFloat = 100
}

// MARK: - Typography

enum FitTypography {
    // Display
    static let displayLarge = Font.system(size: 40, weight: .bold, design: .rounded)
    static let displayMedium = Font.system(size: 34, weight: .bold, design: .rounded)
    static let displaySmall = Font.system(size: 28, weight: .bold, design: .rounded)
    
    // Headlines
    static let headlineLarge = Font.system(size: 24, weight: .semibold, design: .rounded)
    static let headlineMedium = Font.system(size: 20, weight: .semibold, design: .rounded)
    static let headlineSmall = Font.system(size: 18, weight: .semibold, design: .rounded)
    
    // Body
    static let bodyLarge = Font.system(size: 17, weight: .regular, design: .rounded)
    static let bodyMedium = Font.system(size: 15, weight: .regular, design: .rounded)
    static let bodySmall = Font.system(size: 13, weight: .regular, design: .rounded)
    
    // Labels
    static let labelLarge = Font.system(size: 16, weight: .semibold, design: .rounded)
    static let labelMedium = Font.system(size: 14, weight: .medium, design: .rounded)
    static let labelSmall = Font.system(size: 12, weight: .medium, design: .rounded)
    
    // Numbers
    static let numberLarge = Font.system(size: 48, weight: .bold, design: .rounded)
    static let numberMedium = Font.system(size: 32, weight: .bold, design: .rounded)
    static let numberSmall = Font.system(size: 24, weight: .semibold, design: .rounded)
    
    // Monospace
    static let monoLarge = Font.system(size: 16, weight: .medium, design: .monospaced)
    static let monoMedium = Font.system(size: 14, weight: .medium, design: .monospaced)
    static let monoSmall = Font.system(size: 12, weight: .medium, design: .monospaced)
}

// MARK: - Color Extension for Hex Support

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (1, 1, 1, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

// MARK: - App Color Palette

extension Color {
    // Primary brand colors - Warm coral/terracotta theme
    static let appAccent = Color(hex: "E07A5F")          // Warm coral
    static let appAccentLight = Color(hex: "F4A493")     // Lighter coral
    static let appAccentDark = Color(hex: "C96B52")      // Darker coral
    
    // Backgrounds
    static let appBackground = Color(hex: "0A0A0F")       // Near black
    static let appCardBackground = Color(hex: "1A1A22")   // Dark card
    static let appSurfaceSecondary = Color(hex: "2A2A35") // Secondary surface
    
    // Text colors
    static let appPrimary = Color(hex: "FFFFFF")          // Primary text
    static let appSecondary = Color(hex: "A0A0B0")        // Secondary text
    static let appTertiary = Color(hex: "6A6A7A")         // Tertiary text
    static let appMuted = Color(hex: "4A4A5A")            // Muted text
    
    // Partner/User colors
    static let userColor = Color(hex: "3B82F6")           // Blue for user
    static let partnerColor = Color(hex: "EC4899")        // Pink for partner
    
    // Status colors
    static let fitnessGreen = Color(hex: "10B981")        // Success green
    static let fitnessBlue = Color(hex: "3B82F6")         // Info blue
    static let fitnessPurple = Color(hex: "8B5CF6")       // Purple accent
    static let fitnessOrange = Color(hex: "F59E0B")       // Warning orange
    static let fitnessPink = Color(hex: "EC4899")         // Pink accent
    static let fitnessRed = Color(hex: "EF4444")          // Error red
    static let fitnessTeal = Color(hex: "14B8A6")         // Teal accent
    static let fitnessCyan = Color(hex: "06B6D4")         // Cyan accent
    static let fitnessIndigo = Color(hex: "6366F1")       // Indigo accent
    
    // Semantic colors
    static let success = Color(hex: "10B981")             // Success green
    static let warning = Color(hex: "F59E0B")             // Warning orange
    static let error = Color(hex: "EF4444")               // Error red
    static let info = Color(hex: "3B82F6")                // Info blue
    
    // Activity ring colors
    static let moveRing = Color(hex: "FA114F")            // Move ring red
    static let exerciseRing = Color(hex: "92E82A")        // Exercise ring green
    static let standRing = Color(hex: "00D4FF")           // Stand ring cyan
}

// MARK: - Haptic Feedback Utility

enum Haptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }
    
    static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }
    
    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }
    
    static func success() {
        notification(.success)
    }
    
    static func warning() {
        notification(.warning)
    }
    
    static func error() {
        notification(.error)
    }
    
    static func light() {
        impact(.light)
    }
    
    static func heavy() {
        impact(.heavy)
    }
}

// MARK: - Button Styles

struct BounceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.9 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct ScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.95
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var isEnabled: Bool = true
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FitTypography.labelLarge)
            .foregroundColor(Color(hex: "0A0A0F"))
            .frame(maxWidth: .infinity)
            .padding(.vertical, FitSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                    .fill(Color.appAccent)
                    .shadow(color: Color.appAccent.opacity(isEnabled ? 0.4 : 0), radius: 12, y: 4)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(isEnabled ? 1.0 : 0.6)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FitTypography.labelMedium)
            .foregroundColor(.appPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, FitSpacing.md)
            .background(
                RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                    .fill(Color.appSurfaceSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                    .stroke(Color.white.opacity(0.1), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Icon Styles

struct IconBadge: View {
    let icon: String
    let color: Color
    var size: CGFloat = 44
    var iconSize: CGFloat = 20
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(color.opacity(0.15))
            
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundColor(color)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Animations

extension Animation {
    static let bounceSpring = Animation.spring(response: 0.4, dampingFraction: 0.7)
    static let smoothSpring = Animation.spring(response: 0.5, dampingFraction: 0.8)
    static let fastSpring = Animation.spring(response: 0.3, dampingFraction: 0.6)
    static let gentleEase = Animation.easeInOut(duration: 0.3)
}

// MARK: - View Modifiers

struct CardStyle: ViewModifier {
    var cornerRadius: CGFloat = FitRadius.xl
    @Environment(\.colorScheme) private var colorScheme
    
    func body(content: Content) -> some View {
        content
            .padding(FitSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(colorScheme == .dark ? Color.appCardBackground : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.2), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.3 : 0.08), radius: 20, y: 10)
    }
}

extension View {
    func cardStyle(cornerRadius: CGFloat = FitRadius.xl) -> some View {
        modifier(CardStyle(cornerRadius: cornerRadius))
    }
}

// MARK: - Gradient Presets

enum FitGradients {
    static let accent = LinearGradient(
        colors: [Color.appAccent, Color.appAccentDark],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let user = LinearGradient(
        colors: [Color.userColor.opacity(0.9), Color.userColor.opacity(0.6)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let partner = LinearGradient(
        colors: [Color.partnerColor.opacity(0.9), Color.partnerColor.opacity(0.6)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let health = LinearGradient(
        colors: [Color.fitnessGreen.opacity(0.9), Color.fitnessGreen.opacity(0.6)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let cardDark = LinearGradient(
        colors: [Color.white.opacity(0.06), Color.white.opacity(0.02)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    
    static let cardLight = LinearGradient(
        colors: [Color.white.opacity(0.95), Color.white.opacity(0.85)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Shadow Presets

extension View {
    func cardShadow() -> some View {
        self.shadow(color: Color.black.opacity(0.15), radius: 20, x: 0, y: 10)
    }
    
    func accentGlow(_ color: Color = .appAccent) -> some View {
        self.shadow(color: color.opacity(0.4), radius: 16, x: 0, y: 8)
    }
    
    func subtleShadow() -> some View {
        self.shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 4)
    }
}

// MARK: - Progress Ring Component

struct FitProgressRing: View {
    let progress: Double
    let lineWidth: CGFloat
    let gradient: Gradient
    var showLabel: Bool = true
    
    var body: some View {
        ZStack {
            // Background ring
            Circle()
                .stroke(
                    Color.white.opacity(0.1),
                    lineWidth: lineWidth
                )
            
            // Progress ring
            Circle()
                .trim(from: 0, to: min(progress, 1.0))
                .stroke(
                    AngularGradient(gradient: gradient, center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)
            
            // Label
            if showLabel {
                Text("\(Int(progress * 100))%")
                    .font(FitTypography.labelLarge)
                    .foregroundColor(.appPrimary)
            }
        }
    }
}

// MARK: - Stat Pill Component

struct StatPill: View {
    let label: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        HStack(spacing: FitSpacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(FitTypography.labelSmall)
                    .foregroundColor(.appTertiary)
                
                Text(value)
                    .font(FitTypography.labelMedium)
                    .foregroundColor(.appPrimary)
            }
        }
        .padding(.horizontal, FitSpacing.md)
        .padding(.vertical, FitSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous)
                .fill(Color.appSurfaceSecondary)
        )
    }
}

// MARK: - Sparkline Chart

struct SparklineChart: View {
    let data: [Double]
    var lineColor: Color = .appAccent
    var fillGradient: LinearGradient? = nil
    var lineWidth: CGFloat = 1.5
    var showDots: Bool = false
    
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            
            if data.count > 1 {
                let minValue = data.min() ?? 0
                let maxValue = data.max() ?? 1
                let range = maxValue - minValue
                let normalizedRange = range > 0 ? range : 1
                
                let points = data.enumerated().map { index, value -> CGPoint in
                    let x = width * CGFloat(index) / CGFloat(data.count - 1)
                    let y = height - (height * CGFloat((value - minValue) / normalizedRange))
                    return CGPoint(x: x, y: y)
                }
                
                ZStack {
                    // Fill area
                    if let gradient = fillGradient {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: height))
                            for point in points {
                                path.addLine(to: point)
                            }
                            path.addLine(to: CGPoint(x: width, y: height))
                            path.closeSubpath()
                        }
                        .fill(gradient)
                    }
                    
                    // Line
                    Path { path in
                        path.move(to: points[0])
                        for point in points.dropFirst() {
                            path.addLine(to: point)
                        }
                    }
                    .stroke(lineColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                    
                    // Dots
                    if showDots {
                        ForEach(0..<points.count, id: \.self) { index in
                            Circle()
                                .fill(lineColor)
                                .frame(width: 4, height: 4)
                                .position(points[index])
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Loading View

struct FitLoadingView: View {
    var message: String = "Loading..."
    var color: Color = .appAccent
    var showMessage: Bool = true
    @State private var isAnimating = false
    
    var body: some View {
        VStack(spacing: FitSpacing.lg) {
            ZStack {
                // Pulsing circles
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .stroke(color.opacity(0.2 - Double(index) * 0.05), lineWidth: 2)
                        .frame(width: 50 + CGFloat(index * 20), height: 50 + CGFloat(index * 20))
                        .scaleEffect(isAnimating ? 1.1 : 0.9)
                        .opacity(isAnimating ? 0.3 : 0.8)
                        .animation(
                            .easeInOut(duration: 1.2)
                            .delay(Double(index) * 0.15)
                            .repeatForever(autoreverses: true),
                            value: isAnimating
                        )
                }
                
                // Center spinner
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: color))
                    .scaleEffect(1.2)
            }
            
            if showMessage {
                Text(message)
                    .font(FitTypography.labelMedium)
                    .foregroundColor(.appSecondary)
            }
        }
        .onAppear {
            isAnimating = true
        }
    }
}

// MARK: - Empty State View

struct FitEmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    
    var body: some View {
        VStack(spacing: FitSpacing.lg) {
            Image(systemName: icon)
                .font(.system(size: 48, weight: .light))
                .foregroundColor(.appTertiary)
            
            VStack(spacing: FitSpacing.xs) {
                Text(title)
                    .font(FitTypography.headlineSmall)
                    .foregroundColor(.appPrimary)
                
                Text(message)
                    .font(FitTypography.bodyMedium)
                    .foregroundColor(.appSecondary)
                    .multilineTextAlignment(.center)
            }
            
            if let actionTitle = actionTitle, let action = action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(FitTypography.labelMedium)
                        .foregroundColor(.appAccent)
                }
                .padding(.top, FitSpacing.sm)
            }
        }
        .padding(FitSpacing.xxl)
    }
}

