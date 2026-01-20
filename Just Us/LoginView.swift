//
//  LoginView.swift
//  Shared Stride
//
//  Beautiful login and signup experience for couples
//

import SwiftUI
import PhotosUI

struct LoginView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var username = ""
    @State private var isLoginMode = false
    @State private var errorMessage = ""
    @State private var isLoading = false
    
    @State private var selectedItem: PhotosPickerItem?
    @State private var avatarImage: UIImage?
    
    // Animation states
    @State private var showContent = false
    @State private var pulseRings = false
    
    @EnvironmentObject var authVM: AuthViewModel
    @FocusState private var focusedField: Field?
    
    enum Field: String, Hashable {
        case username, email, password
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ZStack {
                    // Premium gradient background
                    backgroundGradient
                    
                    // Floating orbs for depth
                    floatingOrbs
                    
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 18) {
                            brandingSection
                                .opacity(showContent ? 1 : 0)
                                .offset(y: showContent ? 0 : -20)
                            
                            authCard
                                .opacity(showContent ? 1 : 0)
                                .offset(y: showContent ? 0 : 20)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, max(geometry.safeAreaInsets.top + 24, 56))
                        // Extra bottom padding so fields can scroll above the keyboard/home indicator.
                        .padding(.bottom, 180)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .contentShape(Rectangle())
                    .onTapGesture { focusedField = nil }
                }
                .onChange(of: focusedField) { field in
                    guard let field else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(field, anchor: .center)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Hide the footer controls while typing to avoid keyboard/layout fights.
            if focusedField == nil {
                VStack(spacing: 12) {
                    toggleModeButton
                    footerText
                }
                .opacity(showContent ? 1 : 0)
                .padding(.top, 10)
                .padding(.bottom, 10) // extra lift above home indicator
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) {
                showContent = true
            }
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                pulseRings = true
            }
        }
        .onChange(of: authVM.authError) { newError in
            if let error = newError {
                errorMessage = error
                isLoading = false
            }
        }
    }
    
    // MARK: - Background
    
    private var backgroundGradient: some View {
        ZStack {
            // Base gradient - using app's dark theme
            LinearGradient(
                colors: [
                    Color.appBackground,
                    Color(hex: "0D0D12"),
                    Color(hex: "12121A")
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            
            // Subtle mesh gradient effect with coral accent
            RadialGradient(
                colors: [
                    Color.appAccent.opacity(0.12),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 400
            )
            .ignoresSafeArea()
            
            RadialGradient(
                colors: [
                    Color.appAccentLight.opacity(0.08),
                    Color.clear
                ],
                center: .bottomLeading,
                startRadius: 0,
                endRadius: 350
            )
            .ignoresSafeArea()
        }
    }
    
    private var floatingOrbs: some View {
        ZStack {
            Circle()
                .fill(Color.appAccent.opacity(0.06))
                .frame(width: 300, height: 300)
                .blur(radius: 60)
                .offset(x: 150, y: -250)
            
            Circle()
                .fill(Color.appAccentLight.opacity(0.05))
                .frame(width: 250, height: 250)
                .blur(radius: 50)
                .offset(x: -120, y: 350)
        }
    }
    
    // MARK: - Branding Section
    
    private var brandingSection: some View {
        VStack(spacing: 14) {
            // Logo with animated rings
            ZStack {
                // Outer glow - contained within frame
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.appAccent.opacity(0.2), Color.clear],
                            center: .center,
                            startRadius: 15,
                            endRadius: 50
                        )
                    )
                    .frame(width: 100, height: 100)
                    .scaleEffect(pulseRings ? 1.05 : 0.95)
                
                // Activity-style rings
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: ringColors(for: index),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round)
                        )
                        .frame(width: 52 + CGFloat(index * 15), height: 52 + CGFloat(index * 15))
                        .rotationEffect(.degrees(Double(index) * 30))
                        .scaleEffect(pulseRings ? 1.02 : 0.98)
                        .animation(
                            .easeInOut(duration: 1.8)
                            .delay(Double(index) * 0.15)
                            .repeatForever(autoreverses: true),
                            value: pulseRings
                        )
                }
                
                // Center icon
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.appAccent, Color.appAccentDark],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 44, height: 44)
                        .shadow(color: Color.appAccent.opacity(0.5), radius: 10, x: 0, y: 5)
                    
                    // Two runners for couples
                    HStack(spacing: -3) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                        
                        Image(systemName: "figure.run")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white.opacity(0.7))
                    }
                }
            }
            .frame(height: 100)
            
            // App name and tagline
            VStack(spacing: 5) {
                Text("Shared Stride")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                
                Text(isLoginMode ? "Welcome back, let's run!" : "Run together. Grow together.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isLoginMode)
    }
    
    private func ringColors(for index: Int) -> [Color] {
        switch index {
        case 0: return [Color.moveRing, Color.fitnessOrange]
        case 1: return [Color.exerciseRing, Color.fitnessGreen]
        default: return [Color.standRing, Color.fitnessBlue]
        }
    }
    
    // MARK: - Auth Card
    
    private var authCard: some View {
        VStack(spacing: 18) {
            // Avatar picker (signup only)
            if !isLoginMode {
                avatarPicker
                    .transition(.scale.combined(with: .opacity))
                
                // Apple Watch recommendation
                HStack(spacing: 8) {
                    Image(systemName: "applewatch")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.fitnessGreen)
                    
                    Text("Apple Watch recommended for health data")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.appSecondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.fitnessGreen.opacity(0.1))
                )
                .transition(.opacity)
            }
            
            // Input fields
            VStack(spacing: 12) {
                if !isLoginMode {
                    inputField(
                        icon: "person.fill",
                        placeholder: "Username",
                        text: $username,
                        field: .username
                    )
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                
                inputField(
                    icon: "envelope.fill",
                    placeholder: "Email",
                    text: $email,
                    field: .email,
                    keyboardType: .emailAddress
                )
                
                secureInputField(
                    icon: "lock.fill",
                    placeholder: "Password",
                    text: $password,
                    field: .password
                )
            }
            
            // Error message
            if !errorMessage.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                    Text(errorMessage)
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(Color.error)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Color.error.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            
            // Action button
            actionButton
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                .fill(Color.appCardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.1), Color.white.opacity(0.03)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        )
        .shadow(color: Color.black.opacity(0.3), radius: 16, y: 8)
        .padding(.horizontal, 24)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: isLoginMode)
    }
    
    // MARK: - Avatar Picker
    
    private var avatarPicker: some View {
        PhotosPicker(selection: $selectedItem, matching: .images) {
            VStack(spacing: 8) {
                ZStack {
                    // Outer ring
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.appAccent, Color.appAccentLight],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 2.5
                        )
                        .frame(width: 72, height: 72)
                    
                    if let avatarImage {
                        Image(uiImage: avatarImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(Circle())
                    } else {
                        Circle()
                            .fill(Color.white.opacity(0.05))
                            .frame(width: 64, height: 64)
                            .overlay(
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 22))
                                    .foregroundColor(.white.opacity(0.4))
                            )
                    }
                    
                    // Plus badge
                    Circle()
                        .fill(Color.appAccent)
                        .frame(width: 22, height: 22)
                        .overlay(
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                        )
                        .offset(x: 24, y: 24)
                }
                
                Text(avatarImage == nil ? "Add Photo" : "Change Photo")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color.appAccent)
            }
        }
        .onChange(of: selectedItem) { _ in
            loadAvatarImage()
        }
    }
    
    // MARK: - Input Fields
    
    private func inputField(
        icon: String,
        placeholder: String,
        text: Binding<String>,
        field: Field,
        keyboardType: UIKeyboardType = .default
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.appTertiary)
                .frame(width: 20)
            
            TextField("", text: text, prompt: Text(placeholder).foregroundColor(.appMuted))
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.appPrimary)
                .autocapitalization(.none)
                .keyboardType(keyboardType)
                .textContentType(field == .email ? .emailAddress : .username)
                .focused($focusedField, equals: field)
                .submitLabel(field == .password ? .go : .next)
                .onSubmit { focusNext(after: field) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                .fill(Color.appSurfaceSecondary.opacity(focusedField == field ? 1 : 0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                        .stroke(focusedField == field ? Color.appAccent.opacity(0.5) : Color.white.opacity(0.06), lineWidth: 1)
                )
        )
        .animation(.easeInOut(duration: 0.2), value: focusedField)
        .id(field)
    }
    
    private func secureInputField(
        icon: String,
        placeholder: String,
        text: Binding<String>,
        field: Field
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.appTertiary)
                .frame(width: 20)
            
            SecureField("", text: text, prompt: Text(placeholder).foregroundColor(.appMuted))
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.appPrimary)
                .textContentType(.password)
                .focused($focusedField, equals: field)
                .submitLabel(.go)
                .onSubmit { focusNext(after: field) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                .fill(Color.appSurfaceSecondary.opacity(focusedField == field ? 1 : 0.6))
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                        .stroke(focusedField == field ? Color.appAccent.opacity(0.5) : Color.white.opacity(0.06), lineWidth: 1)
                )
        )
        .animation(.easeInOut(duration: 0.2), value: focusedField)
        .id(field)
    }
    
    private func focusNext(after field: Field) {
        switch field {
        case .username:
            focusedField = .email
        case .email:
            focusedField = .password
        case .password:
            focusedField = nil
            handleAuth()
        }
    }
    
    // MARK: - Action Button
    
    private var actionButton: some View {
        Button(action: handleAuth) {
            ZStack {
                // Gradient background - warm coral
                RoundedRectangle(cornerRadius: FitRadius.md, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.appAccent, Color.appAccentDark],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .shadow(color: Color.appAccent.opacity(0.4), radius: 12, x: 0, y: 6)
                
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.0)
                } else {
                    HStack(spacing: 8) {
                        Text(isLoginMode ? "Sign In" : "Create Account")
                            .font(.system(size: 15, weight: .semibold))
                        
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.white)
                }
            }
            .frame(height: 48)
        }
        .disabled(isLoading)
        .buttonStyle(ScaleButtonStyle())
    }
    
    // MARK: - Toggle Mode
    
    private var toggleModeButton: some View {
        Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                isLoginMode.toggle()
                errorMessage = ""
                focusedField = nil
            }
        } label: {
            HStack(spacing: 5) {
                Text(isLoginMode ? "New here?" : "Already have an account?")
                    .foregroundColor(.appSecondary)
                
                Text(isLoginMode ? "Create Account" : "Sign In")
                    .foregroundColor(Color.appAccent)
                    .fontWeight(.semibold)
            }
            .font(.system(size: 13))
        }
    }
    
    // MARK: - Footer
    
    private var footerText: some View {
        VStack(spacing: 4) {
            Text("By continuing, you agree to our")
                .font(.system(size: 11))
                .foregroundColor(.appMuted)
            
            HStack(spacing: 4) {
                Link(destination: LegalLinks.privacyPolicy) {
                    Text("Privacy Policy")
                        .underline()
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.appTertiary)
        }
    }
    
    // MARK: - Actions
    
    private func handleAuth() {
        focusedField = nil
        errorMessage = ""
        
        // Validation
        guard !email.isEmpty else {
            errorMessage = "Please enter your email address"
            return
        }
        guard !password.isEmpty else {
            errorMessage = "Please enter your password"
            return
        }
        guard password.count >= 6 else {
            errorMessage = "Password must be at least 6 characters"
            return
        }
        
        if !isLoginMode {
            guard !username.isEmpty else {
                errorMessage = "Please choose a username"
                return
            }
            guard avatarImage != nil else {
                errorMessage = "Please add a profile photo"
                return
            }
        }
        
        isLoading = true
        
        if isLoginMode {
            authVM.signIn(email: email, password: password)
        } else {
            guard let avatar = avatarImage else { return }
            authVM.signUp(email: email, password: password, username: username, avatar: avatar)
        }
        
        // Reset loading after delay if no response
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            isLoading = false
        }
    }
    
    private func loadAvatarImage() {
        guard let item = selectedItem else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let uiImg = UIImage(data: data) {
                await MainActor.run { avatarImage = uiImg }
            }
        }
    }
}

#Preview {
    LoginView()
        .environmentObject(AuthViewModel())
}
