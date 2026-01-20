//
//  RunPhotoFeedView.swift
//  Just Us
//
//  Post-run photo sharing feed with professional stats overlays
//

import SwiftUI
import PhotosUI
import FirebaseAuth

struct RunPhotoFeedView: View {
    @StateObject private var photoService = RunPhotoService.shared
    @EnvironmentObject var fitnessCoupleService: FitnessCoupleService
    @EnvironmentObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    
    @State private var showingCreateSheet = false
    @State private var showingPhotoDetail: RunPhoto?
    @State private var selectedFilter: PhotoFilter = .all
    
    enum PhotoFilter: String, CaseIterable {
        case all = "All"
        case mine = "Mine"
        case partner = "Partner"
    }
    
    var filteredPhotos: [RunPhoto] {
        switch selectedFilter {
        case .all: return photoService.feedPhotos
        case .mine: return photoService.myPhotos
        case .partner: return photoService.partnerPhotos
        }
    }
    
    // Adaptive colors for light/dark mode
    private var backgroundColor: Color {
        colorScheme == .dark ? Color.appBackground : Color(hex: "F5F5F7")
    }
    
    private var cardBackgroundColor: Color {
        colorScheme == .dark ? Color.appCardBackground : Color.white
    }
    
    private var primaryTextColor: Color {
        colorScheme == .dark ? Color.appPrimary : Color(hex: "1A1A1A")
    }
    
    private var secondaryTextColor: Color {
        colorScheme == .dark ? Color.appSecondary : Color(hex: "6B7280")
    }
    
    private var tertiaryTextColor: Color {
        colorScheme == .dark ? Color.appTertiary : Color(hex: "9CA3AF")
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundColor.ignoresSafeArea()
                
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Custom Header matching other pages
                        headerSection
                        
                        if photoService.isLoading && photoService.feedPhotos.isEmpty {
                            loadingView
                                .frame(maxHeight: .infinity)
                                .padding(.top, 100)
                        } else if filteredPhotos.isEmpty {
                            emptyStateView
                                .padding(.top, 40)
                        } else {
                            photoFeedContent
                        }
                    }
                    .padding(.bottom, 120)
                }
                .refreshable {
                    await photoService.fetchPhotos()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingCreateSheet) {
                CreateRunPhotoSheet()
                    .environmentObject(fitnessCoupleService)
            }
            .sheet(item: $showingPhotoDetail) { photo in
                RunPhotoDetailView(photo: photo)
            }
            .task {
                // Configure service and fetch photos
                configureService()
                await photoService.fetchPhotos()
            }
        }
    }
    
    // MARK: - Header Section
    
    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Run Photos")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(primaryTextColor)
                
                Text("Share your running moments")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundColor(secondaryTextColor)
            }
            
            Spacer()
            
            Button {
                showingCreateSheet = true
                Haptics.light()
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.appAccent, Color.appAccentDark],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        }
        .padding(.horizontal, FitSpacing.lg)
        .padding(.top, FitSpacing.lg)
        .padding(.bottom, FitSpacing.md)
    }
    
    // MARK: - Photo Feed Content
    
    private var photoFeedContent: some View {
        LazyVStack(spacing: FitSpacing.lg) {
            // Filter Picker
            filterPicker
                .padding(.horizontal, FitSpacing.lg)
            
            // Photo Cards
            ForEach(filteredPhotos) { photo in
                RunPhotoCard(photo: photo, colorScheme: colorScheme) {
                    showingPhotoDetail = photo
                } onLike: {
                    Task {
                        await photoService.toggleLike(photoId: photo.id)
                    }
                }
                .padding(.horizontal, FitSpacing.lg)
            }
        }
        .padding(.top, FitSpacing.md)
    }
    
    // MARK: - Filter Picker
    
    private var filterPicker: some View {
        HStack(spacing: FitSpacing.xs) {
            ForEach(PhotoFilter.allCases, id: \.self) { filter in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        selectedFilter = filter
                    }
                    Haptics.selection()
                } label: {
                    Text(filter.rawValue)
                        .font(FitTypography.labelMedium)
                        .foregroundColor(selectedFilter == filter ? Color.white : secondaryTextColor)
                        .padding(.horizontal, FitSpacing.md)
                        .padding(.vertical, FitSpacing.sm)
                        .background(
                            Capsule()
                                .fill(selectedFilter == filter ? Color.appAccent : cardBackgroundColor)
                        )
                        .overlay(
                            Capsule()
                                .stroke(colorScheme == .light && selectedFilter != filter ? Color.black.opacity(0.08) : Color.clear, lineWidth: 1)
                        )
                }
            }
            
            Spacer()
        }
    }
    
    // MARK: - Empty State
    
    private var emptyStateView: some View {
        VStack(spacing: FitSpacing.xl) {
            Image(systemName: "camera.fill")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.appAccent.opacity(0.6), Color.appAccent.opacity(0.3)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            
            VStack(spacing: FitSpacing.sm) {
                Text("Share Your Runs")
                    .font(FitTypography.headlineMedium)
                    .foregroundColor(primaryTextColor)
                
                Text("Capture your post-run moments with\nprofessional stats overlays")
                    .font(FitTypography.bodyMedium)
                    .foregroundColor(secondaryTextColor)
                    .multilineTextAlignment(.center)
            }
            
            Button {
                showingCreateSheet = true
                Haptics.light()
            } label: {
                HStack(spacing: FitSpacing.sm) {
                    Image(systemName: "plus.circle.fill")
                    Text("Create First Photo")
                }
                .font(FitTypography.labelLarge)
                .foregroundColor(.white)
                .padding(.horizontal, FitSpacing.xl)
                .padding(.vertical, FitSpacing.md)
                .background(
                    Capsule()
                        .fill(Color.appAccent)
                        .shadow(color: Color.appAccent.opacity(0.4), radius: 12, y: 4)
                )
            }
            .buttonStyle(BounceButtonStyle())
        }
        .padding(FitSpacing.xxl)
    }
    
    // MARK: - Loading View
    
    private var loadingView: some View {
        VStack(spacing: FitSpacing.lg) {
            FitLoadingView(message: "Loading photos...", showMessage: true)
        }
    }
    
    // MARK: - Configure Service
    
    private func configureService() {
        guard let partnerUID = appState.partnerUID,
              let userId = Auth.auth().currentUser?.uid else {
            print("⚠️ RunPhotoFeedView: Cannot configure - no partner or user")
            return
        }
        let coupleId = [userId, partnerUID].sorted().joined(separator: "_")
        photoService.configure(coupleId: coupleId, partnerUID: partnerUID)
    }
}

// MARK: - Run Photo Card

struct RunPhotoCard: View {
    let photo: RunPhoto
    let colorScheme: ColorScheme
    let onTap: () -> Void
    let onLike: () -> Void
    
    @State private var imageLoadId = UUID() // Force image reload
    
    // Adaptive colors
    private var cardBackgroundColor: Color {
        colorScheme == .dark ? Color.appCardBackground : Color.white
    }
    
    private var primaryTextColor: Color {
        colorScheme == .dark ? Color.appPrimary : Color(hex: "1A1A1A")
    }
    
    private var secondaryTextColor: Color {
        colorScheme == .dark ? Color.appSecondary : Color(hex: "6B7280")
    }
    
    private var tertiaryTextColor: Color {
        colorScheme == .dark ? Color.appTertiary : Color(hex: "9CA3AF")
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Photo with Stats Overlay
            Button(action: onTap) {
                photoWithOverlay
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.98))
            
            // Bottom section: user info & actions
            bottomSection
        }
        .background(cardBackgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.2 : 0.1), radius: 20, y: 10)
    }
    
    // MARK: - Photo with Overlay
    
    private var photoWithOverlay: some View {
        ZStack(alignment: .bottom) {
            // Photo - Using .id() to force recreation when URL changes
            AsyncImage(url: URL(string: photo.photoURL)) { phase in
                switch phase {
                case .empty:
                    Rectangle()
                        .fill(Color.appSurfaceSecondary)
                        .overlay {
                            ProgressView()
                                .tint(.appAccent)
                        }
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                case .failure:
                    Rectangle()
                        .fill(Color.appSurfaceSecondary)
                        .overlay {
                            Button {
                                // Force image reload with new ID
                                imageLoadId = UUID()
                                Haptics.light()
                            } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 24))
                                        .foregroundColor(.appTertiary)
                                    Text("Tap to retry")
                                        .font(.caption)
                                        .foregroundColor(.appTertiary)
                                }
                            }
                        }
                @unknown default:
                    EmptyView()
                }
            }
            .id("\(photo.id)-\(imageLoadId)") // Force recreation on retry or photo change
            .frame(height: 400)
            .clipped()
            
            // Stats Overlay - Fixed to be seamless
            statsOverlay
        }
        .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
    }
    
    // MARK: - Stats Overlay (Fixed - no line/seam)
    
    private var statsOverlay: some View {
        VStack(spacing: 0) {
            Spacer()
            
            // Combined gradient + stats with single continuous background
            ZStack(alignment: .bottom) {
                // Single continuous gradient from clear to dark
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: Color.black.opacity(0.4), location: 0.3),
                        .init(color: Color.black.opacity(0.75), location: 0.7),
                        .init(color: Color.black.opacity(0.85), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 160)
                
                // Stats content positioned at bottom
                HStack(spacing: 0) {
                    // Distance
                    statItem(
                        value: photo.stats.formattedDistance,
                        unit: photo.stats.distanceUnit,
                        icon: "figure.run"
                    )
                    
                    Spacer()
                    
                    // Time
                    statItem(
                        value: photo.stats.formattedDuration,
                        unit: "TIME",
                        icon: "clock.fill"
                    )
                    
                    Spacer()
                    
                    // Pace
                    statItem(
                        value: photo.stats.formattedPace,
                        unit: photo.stats.paceUnit,
                        icon: "speedometer"
                    )
                    
                    Spacer()
                    
                    // Heart Rate - Always show
                    statItem(
                        value: photo.stats.formattedHeartRate,
                        unit: "BPM",
                        icon: "heart.fill",
                        iconColor: .fitnessRed
                    )
                }
                .padding(.horizontal, FitSpacing.lg)
                .padding(.bottom, FitSpacing.lg)
            }
        }
    }
    
    private func statItem(value: String, unit: String, icon: String, iconColor: Color = .white) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(iconColor.opacity(0.9))
                
                Text(unit)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(0.7))
                    .tracking(0.5)
            }
            
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        }
    }
    
    // MARK: - Bottom Section
    
    private var bottomSection: some View {
        VStack(spacing: FitSpacing.sm) {
            // User info row
            HStack(spacing: FitSpacing.sm) {
                // Avatar
                AsyncImage(url: URL(string: photo.userAvatarURL)) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.appAccent.opacity(0.3), Color.appAccent.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay {
                            Image(systemName: "person.fill")
                                .font(.system(size: 14))
                                .foregroundColor(.appAccent)
                        }
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(photo.username)
                        .font(FitTypography.labelMedium)
                        .foregroundColor(primaryTextColor)
                    
                    HStack(spacing: 4) {
                        Text(photo.formattedDate)
                            .font(FitTypography.labelSmall)
                            .foregroundColor(tertiaryTextColor)
                        
                        if let location = photo.location {
                            Text("•")
                                .foregroundColor(tertiaryTextColor)
                            Text(location)
                                .font(FitTypography.labelSmall)
                                .foregroundColor(tertiaryTextColor)
                        }
                    }
                }
                
                Spacer()
                
                // Like button
                Button(action: onLike) {
                    HStack(spacing: 4) {
                        Image(systemName: photo.likedByPartner ? "heart.fill" : "heart")
                            .font(.system(size: 18))
                            .foregroundColor(photo.likedByPartner ? .fitnessRed : secondaryTextColor)
                        
                        if photo.likes > 0 {
                            Text("\(photo.likes)")
                                .font(FitTypography.labelSmall)
                                .foregroundColor(secondaryTextColor)
                        }
                    }
                    .padding(.horizontal, FitSpacing.sm)
                    .padding(.vertical, FitSpacing.xs)
                }
                .buttonStyle(BounceButtonStyle())
            }
            
            // Caption
            if !photo.caption.isEmpty {
                HStack {
                    Text(photo.caption)
                        .font(FitTypography.bodySmall)
                        .foregroundColor(secondaryTextColor)
                        .lineLimit(2)
                    
                    Spacer()
                }
            }
        }
        .padding(FitSpacing.md)
    }
}

// MARK: - Create Run Photo Sheet

struct CreateRunPhotoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var fitnessCoupleService: FitnessCoupleService
    @StateObject private var photoService = RunPhotoService.shared
    @StateObject private var advancedRunningService = AdvancedRunningService.shared
    
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var selectedRun: AdvancedRunData?
    @State private var caption = ""
    @State private var location = ""
    @State private var selectedStyle: PhotoOverlayStyle = .classic
    @State private var useMetric = true
    @State private var isUploading = false
    @State private var showError = false
    @State private var errorMessage = ""
    @State private var showRunPicker = false
    @State private var showPhotoPicker = false
    
    // Adaptive colors
    private var backgroundColor: Color {
        colorScheme == .dark ? Color.appBackground : Color(hex: "F5F5F7")
    }
    
    private var cardBackgroundColor: Color {
        colorScheme == .dark ? Color.appCardBackground : Color.white
    }
    
    private var primaryTextColor: Color {
        colorScheme == .dark ? Color.appPrimary : Color(hex: "1A1A1A")
    }
    
    private var secondaryTextColor: Color {
        colorScheme == .dark ? Color.appSecondary : Color(hex: "6B7280")
    }
    
    private var tertiaryTextColor: Color {
        colorScheme == .dark ? Color.appTertiary : Color(hex: "9CA3AF")
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundColor.ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: FitSpacing.lg) {
                        // MAIN PREVIEW - Always visible at top
                        mainPreviewSection
                        
                        // Quick action buttons when no photo/run selected
                        if selectedImage == nil || selectedRun == nil {
                            quickSetupSection
                        }
                        
                        // Customization options (only when both selected)
                        if selectedImage != nil && selectedRun != nil {
                            // Style Selection
                            styleSelectionSection
                            
                            // Details
                            detailsSection
                        }
                        
                        Spacer().frame(height: FitSpacing.huge)
                    }
                    .padding(FitSpacing.lg)
                }
            }
            .navigationTitle("Share Run Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(secondaryTextColor)
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Share") {
                        Task {
                            await uploadPhoto()
                        }
                    }
                    .font(.headline)
                    .foregroundColor(canShare ? .appAccent : tertiaryTextColor)
                    .disabled(!canShare || isUploading)
                }
            }
            .onChange(of: selectedPhoto) { _ in
                loadSelectedPhoto()
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") { }
            } message: {
                Text(errorMessage)
            }
            .sheet(isPresented: $showRunPicker) {
                RunPickerSheet(selectedRun: $selectedRun, runs: advancedRunningService.recentRuns)
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhoto, matching: .images)
            .overlay {
                if isUploading {
                    uploadingOverlay
                }
            }
        }
    }
    
    private var canShare: Bool {
        selectedImage != nil && selectedRun != nil
    }
    
    // MARK: - Main Preview Section (Always Visible)
    
    private var mainPreviewSection: some View {
        VStack(spacing: 0) {
            if let image = selectedImage, let run = selectedRun {
                // Full preview with stats overlay
                RunPhotoPreview(
                    image: image,
                    stats: photoService.createStats(from: run, useMetric: useMetric),
                    style: selectedStyle
                )
                .frame(height: 450)
                .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                        .stroke(Color.white.opacity(0.1), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.3), radius: 20, y: 10)
                .overlay(alignment: .topTrailing) {
                    // Change photo button
                    Button {
                        showPhotoPicker = true
                        Haptics.light()
                    } label: {
                        Image(systemName: "photo.badge.arrow.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                    }
                    .padding(FitSpacing.md)
                }
                .overlay(alignment: .topLeading) {
                    // Change run button
                    Button {
                        showRunPicker = true
                        Haptics.light()
                    } label: {
                        Image(systemName: "figure.run")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                    }
                    .padding(FitSpacing.md)
                }
            } else if let image = selectedImage {
                // Photo selected but no run - show photo with placeholder overlay
                ZStack(alignment: .bottom) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 400)
                        .clipped()
                    
                    // Placeholder stats overlay
                    VStack(spacing: 0) {
                        Spacer()
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.7)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 100)
                        
                        HStack {
                            Text("Select a run to add stats")
                                .font(FitTypography.labelMedium)
                                .foregroundColor(.white.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FitSpacing.lg)
                        .background(Color.black.opacity(0.6))
                    }
                }
                .frame(height: 400)
                .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button {
                        showPhotoPicker = true
                        Haptics.light()
                    } label: {
                        Image(systemName: "photo.badge.arrow.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                    }
                    .padding(FitSpacing.md)
                }
            } else {
                // No photo - show placeholder
                Button {
                    showPhotoPicker = true
                    Haptics.light()
                } label: {
                    VStack(spacing: FitSpacing.lg) {
                        ZStack {
                            Circle()
                                .fill(Color.appAccent.opacity(0.15))
                                .frame(width: 80, height: 80)
                            
                            Image(systemName: "camera.fill")
                                .font(.system(size: 32, weight: .medium))
                                .foregroundColor(.appAccent)
                        }
                        
                        VStack(spacing: FitSpacing.xs) {
                            Text("Add Your Post-Run Photo")
                                .font(FitTypography.headlineSmall)
                                .foregroundColor(primaryTextColor)
                            
                            Text("Your stats will appear as a professional overlay")
                                .font(FitTypography.bodySmall)
                                .foregroundColor(secondaryTextColor)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(height: 300)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                            .fill(cardBackgroundColor)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous)
                            .stroke(Color.appAccent.opacity(0.3), style: StrokeStyle(lineWidth: 2, dash: [10]))
                    )
                }
                .buttonStyle(BounceButtonStyle())
            }
        }
    }
    
    // MARK: - Quick Setup Section
    
    private var quickSetupSection: some View {
        VStack(spacing: FitSpacing.md) {
            if selectedImage != nil && selectedRun == nil {
                // Need to select run
                Button {
                    showRunPicker = true
                    Haptics.light()
                } label: {
                    HStack(spacing: FitSpacing.md) {
                        ZStack {
                            Circle()
                                .fill(Color.fitnessGreen.opacity(0.15))
                                .frame(width: 44, height: 44)
                            
                            Image(systemName: "figure.run")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.fitnessGreen)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Select Your Run")
                                .font(FitTypography.labelLarge)
                                .foregroundColor(primaryTextColor)
                            
                            Text("Choose a recent run to display stats")
                                .font(FitTypography.labelSmall)
                                .foregroundColor(secondaryTextColor)
                        }
                        
                        Spacer()
                        
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(tertiaryTextColor)
                    }
                    .padding(FitSpacing.md)
                    .background(cardBackgroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle())
            }
            
            if selectedImage == nil && selectedRun != nil {
                // Need to select photo
                Button {
                    showPhotoPicker = true
                    Haptics.light()
                } label: {
                    HStack(spacing: FitSpacing.md) {
                        ZStack {
                            Circle()
                                .fill(Color.appAccent.opacity(0.15))
                                .frame(width: 44, height: 44)
                            
                            Image(systemName: "photo.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.appAccent)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Add Your Photo")
                                .font(FitTypography.labelLarge)
                                .foregroundColor(primaryTextColor)
                            
                            Text("Select a post-run selfie or scenery shot")
                                .font(FitTypography.labelSmall)
                                .foregroundColor(secondaryTextColor)
                        }
                        
                        Spacer()
                        
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(tertiaryTextColor)
                    }
                    .padding(FitSpacing.md)
                    .background(cardBackgroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle())
            }
            
            if selectedImage == nil && selectedRun == nil {
                // Need both - show dual buttons
                HStack(spacing: FitSpacing.md) {
                    Button {
                        showPhotoPicker = true
                        Haptics.light()
                    } label: {
                        VStack(spacing: FitSpacing.sm) {
                            Image(systemName: "photo.fill")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundColor(.appAccent)
                            
                            Text("Photo")
                                .font(FitTypography.labelMedium)
                                .foregroundColor(primaryTextColor)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FitSpacing.lg)
                        .background(cardBackgroundColor)
                        .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
                    }
                    .buttonStyle(BounceButtonStyle())
                    
                    Button {
                        showRunPicker = true
                        Haptics.light()
                    } label: {
                        VStack(spacing: FitSpacing.sm) {
                            Image(systemName: "figure.run")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundColor(.fitnessGreen)
                            
                            Text("Run")
                                .font(FitTypography.labelMedium)
                                .foregroundColor(primaryTextColor)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FitSpacing.lg)
                        .background(cardBackgroundColor)
                        .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
                    }
                    .buttonStyle(BounceButtonStyle())
                }
            }
            
            // Show selected run info if applicable
            if let run = selectedRun {
                HStack(spacing: FitSpacing.md) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.fitnessGreen)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(run.formattedDistance) • \(run.formattedPace) pace")
                            .font(FitTypography.labelMedium)
                            .foregroundColor(primaryTextColor)
                        
                        Text(run.date.formatted(date: .abbreviated, time: .shortened))
                            .font(FitTypography.labelSmall)
                            .foregroundColor(tertiaryTextColor)
                    }
                    
                    Spacer()
                    
                    Button {
                        showRunPicker = true
                        Haptics.light()
                    } label: {
                        Text("Change")
                            .font(FitTypography.labelSmall)
                            .foregroundColor(.appAccent)
                    }
                }
                .padding(FitSpacing.md)
                .background(Color.fitnessGreen.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
            }
        }
    }
    
    // MARK: - Style Selection Section
    
    private var styleSelectionSection: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                Text("CUSTOMIZE")
                    .font(FitTypography.labelMedium)
                    .foregroundColor(secondaryTextColor)
                    .tracking(0.5)
                Spacer()
            }
            
            // Overlay style picker
            VStack(alignment: .leading, spacing: FitSpacing.sm) {
                Text("Overlay Style")
                    .font(FitTypography.labelSmall)
                    .foregroundColor(tertiaryTextColor)
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: FitSpacing.sm) {
                        ForEach(PhotoOverlayStyle.allCases, id: \.self) { style in
                            Button {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                    selectedStyle = style
                                }
                                Haptics.selection()
                            } label: {
                                VStack(spacing: FitSpacing.xs) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: FitRadius.md)
                                            .fill(
                                                LinearGradient(
                                                    colors: [style.accentColor, style.accentColor.opacity(0.6)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .frame(width: 56, height: 44)
                                        
                                        if selectedStyle == style {
                                            RoundedRectangle(cornerRadius: FitRadius.md)
                                                .stroke(colorScheme == .dark ? Color.white : Color.black, lineWidth: 3)
                                                .frame(width: 56, height: 44)
                                        }
                                    }
                                    
                                    Text(style.rawValue)
                                        .font(.system(size: 11, weight: selectedStyle == style ? .semibold : .medium))
                                        .foregroundColor(selectedStyle == style ? primaryTextColor : tertiaryTextColor)
                                }
                            }
                            .buttonStyle(ScaleButtonStyle())
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(FitSpacing.md)
            .background(cardBackgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
            
            // Unit toggle
            HStack {
                HStack(spacing: FitSpacing.sm) {
                    Image(systemName: "ruler")
                        .font(.system(size: 14))
                        .foregroundColor(.appAccent)
                    
                    Text("Distance Units")
                        .font(FitTypography.bodyMedium)
                        .foregroundColor(primaryTextColor)
                }
                
                Spacer()
                
                Picker("Units", selection: $useMetric) {
                    Text("KM").tag(true)
                    Text("Miles").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 130)
            }
            .padding(FitSpacing.md)
            .background(cardBackgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
        }
    }
    
    // MARK: - Details Section
    
    private var detailsSection: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                Text("DETAILS")
                    .font(FitTypography.labelMedium)
                    .foregroundColor(secondaryTextColor)
                    .tracking(0.5)
                Spacer()
            }
            
            VStack(spacing: FitSpacing.sm) {
                // Caption
                HStack(alignment: .top, spacing: FitSpacing.sm) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 14))
                        .foregroundColor(.appAccent)
                        .padding(.top, 4)
                    
                    TextField("Add a caption...", text: $caption, axis: .vertical)
                        .font(FitTypography.bodyMedium)
                        .foregroundColor(primaryTextColor)
                        .lineLimit(2...4)
                }
                .padding(FitSpacing.md)
                .background(cardBackgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
                
                // Location
                HStack(spacing: FitSpacing.sm) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.fitnessOrange)
                    
                    TextField("Location (optional)", text: $location)
                        .font(FitTypography.bodyMedium)
                        .foregroundColor(primaryTextColor)
                }
                .padding(FitSpacing.md)
                .background(cardBackgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
            }
        }
    }
    
    // MARK: - Uploading Overlay
    
    private var uploadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
            
            VStack(spacing: FitSpacing.lg) {
                FitLoadingView(message: "Uploading photo...", showMessage: true)
                
                // Progress bar
                GeometryReader { geo in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(colorScheme == .dark ? Color.appSurfaceSecondary : Color(hex: "E5E7EB"))
                        .frame(height: 6)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.appAccent)
                                .frame(width: geo.size.width * photoService.uploadProgress)
                                .animation(.easeInOut, value: photoService.uploadProgress)
                        }
                }
                .frame(height: 6)
                .frame(maxWidth: 200)
            }
            .padding(FitSpacing.xxl)
            .background(cardBackgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.xl, style: .continuous))
        }
    }
    
    // MARK: - Actions
    
    private func loadSelectedPhoto() {
        guard let item = selectedPhoto else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                await MainActor.run {
                    selectedImage = image
                }
            }
        }
    }
    
    private func uploadPhoto() async {
        guard let image = selectedImage, let run = selectedRun else { return }
        
        isUploading = true
        
        let stats = photoService.createStats(from: run, useMetric: useMetric)
        let request = CreateRunPhotoRequest(
            image: image,
            runId: run.id,
            stats: stats,
            caption: caption,
            location: location.isEmpty ? nil : location,
            overlayStyle: selectedStyle
        )
        
        do {
            _ = try await photoService.uploadRunPhoto(request: request)
            await MainActor.run {
                isUploading = false
                dismiss()
            }
        } catch {
            await MainActor.run {
                isUploading = false
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}

// MARK: - Run Photo Preview

struct RunPhotoPreview: View {
    let image: UIImage
    let stats: RunPhotoStats
    let style: PhotoOverlayStyle
    
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // Photo
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                
                // Stats Overlay
                overlayContent
            }
        }
    }
    
    @ViewBuilder
    private var overlayContent: some View {
        VStack(spacing: 0) {
            Spacer()
            
            // Gradient fade
            LinearGradient(
                colors: [.clear, style.backgroundColor.opacity(0.5), style.backgroundColor],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 140)
            
            // Stats bar
            VStack(spacing: FitSpacing.sm) {
                // Main stats row
                HStack(spacing: 0) {
                    previewStatItem(
                        value: stats.formattedDistance,
                        label: stats.distanceUnit,
                        icon: "figure.run"
                    )
                    
                    Spacer()
                    
                    // Divider
                    Rectangle()
                        .fill(Color.white.opacity(0.2))
                        .frame(width: 1, height: 36)
                    
                    Spacer()
                    
                    previewStatItem(
                        value: stats.formattedDuration,
                        label: "TIME",
                        icon: "clock.fill"
                    )
                    
                    Spacer()
                    
                    Rectangle()
                        .fill(Color.white.opacity(0.2))
                        .frame(width: 1, height: 36)
                    
                    Spacer()
                    
                    previewStatItem(
                        value: stats.formattedPace,
                        label: stats.paceUnit,
                        icon: "speedometer"
                    )
                    
                    Spacer()
                    
                    Rectangle()
                        .fill(Color.white.opacity(0.2))
                        .frame(width: 1, height: 36)
                    
                    Spacer()
                    
                    // Heart Rate - Always show
                    previewStatItem(
                        value: stats.formattedHeartRate,
                        label: "BPM",
                        icon: "heart.fill",
                        iconColor: .fitnessRed
                    )
                }
                .padding(.horizontal, FitSpacing.lg)
            }
            .padding(.vertical, FitSpacing.lg)
            .background(style.backgroundColor)
        }
    }
    
    private func previewStatItem(value: String, label: String, icon: String, iconColor: Color = .white) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(iconColor.opacity(0.7))
                
                Text(label)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(0.5))
                    .tracking(0.8)
            }
            
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundColor(style == .neon ? style.accentColor : .white)
                .shadow(color: Color.black.opacity(0.3), radius: 2, y: 1)
        }
    }
}

// MARK: - Run Picker Sheet

struct RunPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selectedRun: AdvancedRunData?
    let runs: [AdvancedRunData]
    
    // Adaptive colors
    private var backgroundColor: Color {
        colorScheme == .dark ? Color.appBackground : Color(hex: "F5F5F7")
    }
    
    private var cardBackgroundColor: Color {
        colorScheme == .dark ? Color.appCardBackground : Color.white
    }
    
    private var primaryTextColor: Color {
        colorScheme == .dark ? Color.appPrimary : Color(hex: "1A1A1A")
    }
    
    private var secondaryTextColor: Color {
        colorScheme == .dark ? Color.appSecondary : Color(hex: "6B7280")
    }
    
    private var tertiaryTextColor: Color {
        colorScheme == .dark ? Color.appTertiary : Color(hex: "9CA3AF")
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundColor.ignoresSafeArea()
                
                if runs.isEmpty {
                    VStack(spacing: FitSpacing.lg) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 48, weight: .light))
                            .foregroundColor(tertiaryTextColor)
                        
                        Text("No recent runs found")
                            .font(FitTypography.bodyMedium)
                            .foregroundColor(secondaryTextColor)
                    }
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: FitSpacing.sm) {
                            ForEach(runs) { run in
                                runRow(run)
                            }
                        }
                        .padding(FitSpacing.lg)
                    }
                }
            }
            .navigationTitle("Select Run")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(.appAccent)
                }
            }
        }
    }
    
    private func runRow(_ run: AdvancedRunData) -> some View {
        Button {
            selectedRun = run
            Haptics.selection()
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(run.formattedDistance)
                        .font(FitTypography.headlineSmall)
                        .foregroundColor(primaryTextColor)
                    
                    HStack(spacing: FitSpacing.sm) {
                        Text(run.formattedPace + " /km")
                        Text("•")
                        Text(run.formattedDuration)
                        if run.avgHeartRate > 0 {
                            Text("•")
                            HStack(spacing: 2) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.fitnessRed)
                                Text("\(run.avgHeartRate) bpm")
                            }
                        }
                    }
                    .font(FitTypography.labelSmall)
                    .foregroundColor(secondaryTextColor)
                    
                    Text(run.date.formatted(date: .abbreviated, time: .shortened))
                        .font(FitTypography.labelSmall)
                        .foregroundColor(tertiaryTextColor)
                }
                
                Spacer()
                
                if selectedRun?.id == run.id {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.appAccent)
                } else {
                    Circle()
                        .stroke(tertiaryTextColor, lineWidth: 2)
                        .frame(width: 24, height: 24)
                }
            }
            .padding(FitSpacing.md)
            .background(cardBackgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

// MARK: - Run Photo Detail View

struct RunPhotoDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let photo: RunPhoto
    
    @State private var showSplits = false
    @State private var imageLoadId = UUID()
    @State private var showDeleteConfirmation = false
    @State private var isDeleting = false
    
    // Check if current user owns this photo
    private var isOwnPhoto: Bool {
        guard let userId = Auth.auth().currentUser?.uid else { return false }
        return photo.userId == userId
    }
    
    // Adaptive colors
    private var backgroundColor: Color {
        colorScheme == .dark ? Color.appBackground : Color(hex: "F5F5F7")
    }
    
    private var cardBackgroundColor: Color {
        colorScheme == .dark ? Color.appCardBackground : Color.white
    }
    
    private var primaryTextColor: Color {
        colorScheme == .dark ? Color.appPrimary : Color(hex: "1A1A1A")
    }
    
    private var secondaryTextColor: Color {
        colorScheme == .dark ? Color.appSecondary : Color(hex: "6B7280")
    }
    
    private var tertiaryTextColor: Color {
        colorScheme == .dark ? Color.appTertiary : Color(hex: "9CA3AF")
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                backgroundColor.ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: FitSpacing.lg) {
                        // Full Photo
                        AsyncImage(url: URL(string: photo.photoURL)) { phase in
                            switch phase {
                            case .empty:
                                Rectangle()
                                    .fill(colorScheme == .dark ? Color.appSurfaceSecondary : Color(hex: "E5E7EB"))
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay {
                                        ProgressView()
                                            .tint(.appAccent)
                                    }
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                            case .failure:
                                Rectangle()
                                    .fill(colorScheme == .dark ? Color.appSurfaceSecondary : Color(hex: "E5E7EB"))
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay {
                                        Button {
                                            imageLoadId = UUID()
                                            Haptics.light()
                                        } label: {
                                            VStack(spacing: 8) {
                                                Image(systemName: "arrow.clockwise")
                                                    .font(.system(size: 24))
                                                    .foregroundColor(.appTertiary)
                                                Text("Tap to retry")
                                                    .font(.caption)
                                                    .foregroundColor(.appTertiary)
                                            }
                                        }
                                    }
                            @unknown default:
                                EmptyView()
                            }
                        }
                        .id("\(photo.id)-\(imageLoadId)") // Force reload on retry
                        .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
                        
                        // Stats Cards
                        statsSection
                        
                        // Splits
                        if !photo.stats.splits.isEmpty {
                            splitsSection
                        }
                        
                        // Caption
                        if !photo.caption.isEmpty {
                            captionSection
                        }
                        
                        Spacer().frame(height: FitSpacing.huge)
                    }
                    .padding(FitSpacing.lg)
                }
            }
            .navigationTitle(photo.username)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isOwnPhoto {
                        Button {
                            showDeleteConfirmation = true
                            Haptics.warning()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(.fitnessRed)
                        }
                        .disabled(isDeleting)
                    }
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(tertiaryTextColor)
                    }
                }
            }
            .confirmationDialog("Delete Photo", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    deletePhoto()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to delete this photo? This action cannot be undone.")
            }
        }
    }
    
    // MARK: - Actions
    
    private func deletePhoto() {
        isDeleting = true
        Task {
            do {
                try await RunPhotoService.shared.deletePhoto(photoId: photo.id)
                await MainActor.run {
                    dismiss()
                }
            } catch {
                print("❌ Failed to delete photo: \(error)")
                await MainActor.run {
                    isDeleting = false
                }
            }
        }
    }
    
    // MARK: - Stats Section
    
    private var statsSection: some View {
        VStack(spacing: FitSpacing.md) {
            HStack {
                Text("Run Stats")
                    .font(FitTypography.headlineSmall)
                    .foregroundColor(primaryTextColor)
                Spacer()
            }
            
            LazyVGrid(columns: [
                GridItem(.flexible()),
                GridItem(.flexible())
            ], spacing: FitSpacing.md) {
                detailStatCard(
                    icon: "figure.run",
                    label: "Distance",
                    value: photo.stats.formattedDistance,
                    unit: photo.stats.distanceUnit,
                    color: .appAccent
                )
                
                detailStatCard(
                    icon: "clock.fill",
                    label: "Duration",
                    value: photo.stats.formattedDuration,
                    unit: "",
                    color: .fitnessBlue
                )
                
                detailStatCard(
                    icon: "speedometer",
                    label: "Pace",
                    value: photo.stats.formattedPace,
                    unit: photo.stats.paceUnit,
                    color: .fitnessGreen
                )
                
                detailStatCard(
                    icon: "heart.fill",
                    label: "Avg HR",
                    value: photo.stats.formattedHeartRate,
                    unit: "BPM",
                    color: .fitnessRed
                )
                
                if let calories = photo.stats.formattedCalories {
                    detailStatCard(
                        icon: "flame.fill",
                        label: "Calories",
                        value: calories,
                        unit: "KCAL",
                        color: .fitnessOrange
                    )
                }
                
                if let elevation = photo.stats.formattedElevation {
                    detailStatCard(
                        icon: "mountain.2.fill",
                        label: "Elevation",
                        value: elevation,
                        unit: "",
                        color: .fitnessPurple
                    )
                }
            }
        }
    }
    
    private func detailStatCard(icon: String, label: String, value: String, unit: String, color: Color) -> some View {
        VStack(spacing: FitSpacing.sm) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                
                Text(label)
                    .font(FitTypography.labelSmall)
                    .foregroundColor(secondaryTextColor)
            }
            
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value)
                    .font(FitTypography.numberMedium)
                    .foregroundColor(primaryTextColor)
                
                if !unit.isEmpty {
                    Text(unit)
                        .font(FitTypography.labelSmall)
                        .foregroundColor(tertiaryTextColor)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(FitSpacing.md)
        .background(cardBackgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
    }
    
    // MARK: - Splits Section
    
    private var splitsSection: some View {
        VStack(spacing: FitSpacing.md) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    showSplits.toggle()
                }
            } label: {
                HStack {
                    Text("Splits")
                        .font(FitTypography.headlineSmall)
                        .foregroundColor(primaryTextColor)
                    
                    Spacer()
                    
                    Image(systemName: showSplits ? "chevron.up" : "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(tertiaryTextColor)
                }
            }
            
            if showSplits {
                VStack(spacing: 0) {
                    ForEach(photo.stats.splits) { split in
                        HStack {
                            Text("KM \(split.kilometer)")
                                .font(FitTypography.labelMedium)
                                .foregroundColor(secondaryTextColor)
                            
                            Spacer()
                            
                            Text(split.formattedPace)
                                .font(FitTypography.monoMedium)
                                .foregroundColor(primaryTextColor)
                            
                            if let hr = split.heartRate {
                                Text("\(hr) bpm")
                                    .font(FitTypography.labelSmall)
                                    .foregroundColor(.fitnessRed)
                                    .frame(width: 70, alignment: .trailing)
                            }
                        }
                        .padding(FitSpacing.md)
                        
                        if split.id != photo.stats.splits.last?.id {
                            Divider().background(colorScheme == .dark ? Color.appMuted : Color(hex: "E5E7EB"))
                        }
                    }
                }
                .background(cardBackgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
            }
        }
    }
    
    // MARK: - Caption Section
    
    private var captionSection: some View {
        VStack(alignment: .leading, spacing: FitSpacing.sm) {
            HStack {
                Text("Caption")
                    .font(FitTypography.headlineSmall)
                    .foregroundColor(primaryTextColor)
                Spacer()
            }
            
            Text(photo.caption)
                .font(FitTypography.bodyMedium)
                .foregroundColor(secondaryTextColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(FitSpacing.md)
                .background(cardBackgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: FitRadius.lg, style: .continuous))
        }
    }
}

// MARK: - Preview

#Preview {
    RunPhotoFeedView()
        .environmentObject(FitnessCoupleService.shared)
        .environmentObject(AppState())
}
