import SwiftUI

// MARK: - Coach-First Run Coaching View
/// A redesigned coaching experience that feels like talking to a calm, confident coach
/// Prioritizes interpretation over data, heart rate over pace
struct CoachFirstRunView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.managedObjectContext) private var viewContext
    @StateObject private var coachingService = RunGoalCoachingService.shared
    @StateObject private var advancedService = AdvancedRunningService.shared
    @StateObject private var physiologicalEngine = PhysiologicalCoachingEngine.shared
    @EnvironmentObject var healthKitService: HealthKitService
    
    @State private var hasConfigured = false
    @State private var showingGoalSelector = false
    @State private var selectedAdvancedRun: AdvancedRunData?
    @State private var isLoadingRunDetail = false
    
    // Design tokens
    private var backgroundColor: Color {
        colorScheme == .dark ? Color(hex: "0C0C0E") : Color(hex: "FAFAFA")
    }
    private var cardBackground: Color {
        colorScheme == .dark ? Color(hex: "1A1A1C") : Color.white
    }
    private var primaryText: Color {
        colorScheme == .dark ? .white : Color(hex: "1A1A1A")
    }
    private var secondaryText: Color {
        colorScheme == .dark ? Color.white.opacity(0.6) : Color(hex: "6B6B6B")
    }
    private var accentGreen: Color { Color(hex: "10B981") }
    private var accentAmber: Color { Color(hex: "F59E0B") }
    private var heartRed: Color { Color(hex: "EF4444") }
    
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    // Goal header (minimal)
                    goalHeader
                    
                    // Main coaching content - consolidated for less scrolling
                    VStack(spacing: 16) {
                        // 1. Combined: Today's run + Coach verdict + Next run
                        mainCoachingCard
                        
                        // 2. Upcoming runs - compact horizontal scroll
                        if let coaching = coachingService.coachingOutput, !coaching.upcomingRuns.isEmpty {
                            compactUpcomingRuns(coaching.upcomingRuns)
                        }
                        
                        // 3. Your Progress - weekly coaching with expandable sections
                        yourProgressSection
                        
                        // 4. Last run analysis - collapsible
                        if coachingService.latestFeedback != nil {
                            compactLastRunCard
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 100)
                }
            }
            .background(backgroundColor.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingGoalSelector) {
                GoalSelectorSheet(coachingService: coachingService)
            }
            .sheet(item: $selectedAdvancedRun) { run in
                AdvancedRunDetailView(
                    run: run,
                    service: advancedService,
                    featuresService: RunningFeaturesService.shared
                )
            }
            .task {
                guard !hasConfigured else { return }
                hasConfigured = true
                coachingService.configure(with: viewContext, advancedService: advancedService)
            }
        }
    }
    
    // MARK: - Goal Header (Minimal)
    
    private var goalHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your Coach")
                    .font(.system(size: 28, weight: .bold, design: .default))
                    .foregroundColor(primaryText)
                
                if let goal = coachingService.activeGoal {
                    Text("Working toward \(goal.goalType.displayName) in \(goal.formattedTargetTime)")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(secondaryText)
                }
            }
            
            Spacer()
            
            Button {
                showingGoalSelector = true
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundColor(secondaryText)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }
    
    // MARK: - Today's Completed Run
    
    /// Check if user has completed a run today
    private func getTodaysCompletedRun() -> AdvancedRunData? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        
        return advancedService.recentRuns.first { run in
            calendar.isDate(run.date, inSameDayAs: today)
        }
    }
    
    /// Check if user already ran today (for prescription labeling)
    private var ranToday: Bool {
        getTodaysCompletedRun() != nil
    }
    
    private func todaysRunCard(_ run: AdvancedRunData) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Today's run")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(secondaryText)
                    .textCase(.uppercase)
                    .tracking(0.5)
                
                Spacer()
                
                Text("✓ Completed")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accentGreen)
            }
            
            Button {
                // Load full run details and show sheet
                isLoadingRunDetail = true
                Task {
                    selectedAdvancedRun = run
                    isLoadingRunDetail = false
                }
            } label: {
                HStack(spacing: 20) {
                    // Run icon
                    ZStack {
                        Circle()
                            .fill(accentGreen.opacity(0.15))
                            .frame(width: 50, height: 50)
                        
                        Image(systemName: "figure.run")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(accentGreen)
                    }
                    
                    // Run stats
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 16) {
                            // Distance
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Distance")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(secondaryText)
                                Text(String(format: "%.2f km", run.distance))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(primaryText)
                            }
                            
                            // Duration
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Time")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(secondaryText)
                                Text(formatDuration(run.duration))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(primaryText)
                            }
                            
                            // Avg HR
                            if run.avgHeartRate > 0 {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Avg HR")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(secondaryText)
                                    HStack(spacing: 4) {
                                        Image(systemName: "heart.fill")
                                            .font(.system(size: 10))
                                            .foregroundColor(heartRed)
                                        Text("\(run.avgHeartRate)")
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(primaryText)
                                    }
                                }
                            }
                        }
                    }
                    
                    Spacer()
                    
                    // Chevron to indicate tappable
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(secondaryText.opacity(0.5))
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(accentGreen.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .disabled(isLoadingRunDetail)
            
            Text("Tap to see your full run analysis, splits, and physiological insights.")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(secondaryText.opacity(0.7))
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(accentGreen.opacity(0.3), lineWidth: 1)
        )
    }
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
    
    // MARK: - Coach Verdict Section
    
    private var coachVerdictSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Single clear verdict
            Text(generateCoachVerdict())
                .font(.system(size: 20, weight: .medium, design: .default))
                .foregroundColor(primaryText)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
            
            // Why this matters (plain language)
            VStack(alignment: .leading, spacing: 12) {
                Text("Why this matters")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(secondaryText)
                    .textCase(.uppercase)
                    .tracking(0.5)
                
                Text(generateWhyItMatters())
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(primaryText.opacity(0.85))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
    }
    
    private func generateCoachVerdict() -> String {
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        let progressionStatus = coachingService.progressionReadiness?.overallReadiness ?? .buildingBase
        
        guard let goal = coachingService.activeGoal else {
            return "Set a goal to get personalized coaching guidance."
        }
        
        // Check if they have recent runs
        if advancedService.recentRuns.isEmpty {
            return "Let's start building. Your first runs will help me understand your current fitness and create a plan that works for your body."
        }
        
        // Generate verdict based on physiological state - using confidence-calibrated language
        // Phases are mutually exclusive: Foundation → Build → Sharpen
        switch (aerobicStatus, progressionStatus) {
        case (.needsDevelopment, _):
            return "You're in the foundation phase—your heart is working hard at easy paces, which is completely normal. The most valuable thing you can do now is run at a relaxed effort. This builds the aerobic base that makes your \(goal.formattedTargetTime) \(goal.goalType.displayName) achievable."
            
        case (.developing, .buildingBase):
            return "You're making progress in the foundation phase. Your heart rate patterns are improving. Next focus: keep the easy runs genuinely easy. Quality training will become available as your efficiency improves."
            
        case (.developing, .readyForTempo):
            return "You're transitioning to the build phase. Your body is handling aerobic work more efficiently. Next focus: occasional tempo efforts while maintaining your foundation with easy running."
            
        case (.adequate, _), (.strong, .readyForTempo):
            return "You're in the build phase. Your aerobic foundation is solid enough to support quality workouts. Next focus: tempo runs that push your threshold while easy days maintain your base."
            
        case (.strong, .readyForSpeedWork):
            return "You're entering the sharpening phase. Your aerobic base is strong. Next focus: speed work and tempo runs that translate your fitness into race-ready performance for your \(goal.formattedTargetTime) goal."
            
        case (.unknown, _):
            return "I'm learning about your fitness. A few more runs will help me give you specific guidance tailored to your body's needs."
            
        default:
            return "You're on track. Keep building consistently—every easy run strengthens your aerobic system, making your goal pace feel easier over time."
        }
    }
    
    private func generateWhyItMatters() -> String {
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        guard let goal = coachingService.activeGoal else {
            return "A goal helps me personalize your training to your specific target."
        }
        
        switch aerobicStatus {
        case .needsDevelopment:
            return "When your heart rate is high at slow paces, it means your cardiovascular system is working inefficiently. By training at lower heart rates, you build more capillaries and mitochondria—the cellular machinery that delivers oxygen to your muscles. In 6-8 weeks of patient aerobic work, the same pace will feel dramatically easier, and you'll have the foundation to hold \(goal.formattedTargetTime) pace for your \(goal.goalType.displayName)."
            
        case .developing:
            return "Your body is adapting. The capillary network in your muscles is growing, your heart is becoming more efficient, and your cells are producing more energy from oxygen. This is the foundation that makes race pace sustainable. Rushing to intensity now would interrupt this adaptation."
            
        case .adequate:
            return "With a solid aerobic base, your body can now handle harder efforts and recover from them. The tempo runs and intervals we add will push your lactate threshold higher—the point at which your legs start to burn. A higher threshold means you can hold faster paces before fatigue sets in."
            
        case .strong:
            return "Your aerobic system is well-developed. Now we fine-tune. Speed work teaches your muscles to contract quickly and efficiently. Tempo runs push your threshold. Together, they transform your aerobic base into race-ready fitness for \(goal.formattedTargetTime)."
            
        case .unknown:
            return "Every run teaches me something about your fitness. Heart rate patterns, how your pace relates to effort, and how you recover—these signals guide your training."
        }
    }
    
    // MARK: - Next Run Prescription
    
    /// Gets the label for the next run section (e.g., "Tomorrow's run" or "Monday's run")
    private var nextRunLabel: String {
        if ranToday {
            // Get next run from upcoming runs
            if let coaching = coachingService.coachingOutput,
               let firstUpcoming = coaching.upcomingRuns.first {
                if firstUpcoming.isTomorrow {
                    return "Tomorrow's run"
                }
                return "\(firstUpcoming.dayLabel)'s run"
            }
            return "Tomorrow's run"
        } else {
            return "Your next run"
        }
    }
    
    private var nextRunPrescription: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(nextRunLabel)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(secondaryText)
                .textCase(.uppercase)
                .tracking(0.5)
            
            if let recommendation = coachingService.nextRunRecommendation {
                // The prescription
                VStack(alignment: .leading, spacing: 16) {
                    // Duration and HR target (primary info)
                    prescriptionMainInfo(recommendation)
                    
                    // Why this run
                    Text(generateNextRunExplanation(recommendation))
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(primaryText.opacity(0.85))
                        .lineSpacing(5)
                    
                    // Practical guidance
                    if shouldShowRunWalkGuidance() {
                        runWalkGuidance
                    }
                }
            } else {
                Text("Complete a run to get your personalized prescription.")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(secondaryText)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
    }
    
    // MARK: - Upcoming Runs Preview (Next 3 Runs)
    
    private var upcomingRunsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your week ahead")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(secondaryText)
                .textCase(.uppercase)
                .tracking(0.5)
            
            if let coaching = coachingService.coachingOutput, !coaching.upcomingRuns.isEmpty {
                VStack(spacing: 12) {
                    ForEach(coaching.upcomingRuns) { run in
                        upcomingRunRow(run)
                    }
                }
            } else {
                Text("Complete a run to see your training plan.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(secondaryText.opacity(0.7))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
    }
    
    private func upcomingRunRow(_ run: UpcomingRun) -> some View {
        HStack(spacing: 16) {
            // Day indicator - always show weekday name
            VStack(spacing: 2) {
                Text(run.dayLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(run.isToday ? accentGreen : primaryText)
                
                // Workout type icon
                Image(systemName: run.workoutType.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(run.workoutType.isWalkingPace ? secondaryText : accentGreen)
            }
            .frame(width: 70)
            
            // Run details
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(run.workoutType.rawValue)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(primaryText)
                    
                    if run.workoutType.isWalkingPace {
                        Text("Walk/Jog")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(secondaryText.opacity(0.15))
                            )
                    }
                }
                
                HStack(spacing: 12) {
                    // Distance
                    HStack(spacing: 4) {
                        Image(systemName: "ruler")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(secondaryText)
                        Text(run.formattedDistance)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(secondaryText)
                    }
                    
                    // Duration
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(secondaryText)
                        Text(run.formattedDuration)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(secondaryText)
                    }
                    
                    // HR Band
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(heartRed.opacity(0.7))
                        Text(run.formattedHRBand)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(secondaryText)
                    }
                }
            }
            
            Spacer()
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(run.isToday ? accentGreen.opacity(0.08) : Color.white.opacity(0.03))
        )
    }
    
    private func prescriptionMainInfo(_ recommendation: NextRunRecommendation) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Main metrics row: Distance • Time • HR
            HStack(alignment: .top, spacing: 24) {
                // Distance
                VStack(alignment: .leading, spacing: 4) {
                    Text("DISTANCE")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(secondaryText)
                        .tracking(0.8)
                    
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let smartDist = recommendation.smartDistance {
                            Text(String(format: "%.1f", smartDist))
                                .font(.system(size: 28, weight: .bold, design: .default))
                                .foregroundColor(primaryText)
                        } else {
                            Text(String(format: "%.0f–%.0f", recommendation.suggestedDistance.lowerBound, recommendation.suggestedDistance.upperBound))
                                .font(.system(size: 28, weight: .bold, design: .default))
                                .foregroundColor(primaryText)
                        }
                        
                        Text("km")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(secondaryText)
                    }
                }
                
                // Divider
                Rectangle()
                    .fill(secondaryText.opacity(0.2))
                    .frame(width: 1, height: 40)
                
                // Time
                VStack(alignment: .leading, spacing: 4) {
                    Text("TIME")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(secondaryText)
                        .tracking(0.8)
                    
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let smartDur = recommendation.smartDuration {
                            Text("\(smartDur)")
                                .font(.system(size: 28, weight: .bold, design: .default))
                                .foregroundColor(primaryText)
                        } else {
                            Text("\(recommendation.suggestedDuration.lowerBound)–\(recommendation.suggestedDuration.upperBound)")
                                .font(.system(size: 28, weight: .bold, design: .default))
                                .foregroundColor(primaryText)
                        }
                        
                        Text("min")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(secondaryText)
                    }
                }
            }
            
            // Heart rate target (emphasized)
            HStack(spacing: 8) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(heartRed)
                
                Text(generateSmartHRGuidance(recommendation))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(primaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(heartRed.opacity(0.1))
            )
            
            // Smart pace guidance if available
            if let smartPace = recommendation.formattedSmartPace, shouldShowPaceGuidance(recommendation) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(secondaryText)
                    
                    Text("Target pace: \(smartPace)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(secondaryText)
                }
                .padding(.top, 2)
            } else if !shouldShowPaceGuidance(recommendation) {
                HStack(spacing: 6) {
                    Text("Pace will vary.")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(secondaryText)
                    
                    Text("Let heart rate guide you.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(secondaryText)
                }
                .padding(.top, 2)
            }
            
            // Distance rationale (why this specific distance)
            if let rationale = recommendation.distanceRationale {
                Text(rationale)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(secondaryText.opacity(0.8))
                    .italic()
                    .padding(.top, 4)
            }
        }
    }
    
    /// Generates HR guidance using smart values first, falling back to defaults
    private func generateSmartHRGuidance(_ recommendation: NextRunRecommendation) -> String {
        // Prefer smart HR target from user's actual data
        if let smartHR = recommendation.smartHRTarget {
            let label = hrLabelForWorkoutType(recommendation.workoutType)
            return "\(label): \(smartHR.lowerBound)–\(smartHR.upperBound) bpm"
        }
        
        // Fallback to computed values
        return generateHRGuidance(recommendation)
    }
    
    private func hrLabelForWorkoutType(_ type: WorkoutClassification) -> String {
        switch type {
        case .recovery: return "Very relaxed"
        case .easyBase: return "Easy effort"
        case .aerobicEndurance: return "Target"
        case .longRun: return "Relaxed effort"
        case .tempo: return "Build to"
        case .intervals, .speedWork: return "Peaks to"
        default: return "Target"
        }
    }
    
    private func generateHRGuidance(_ recommendation: NextRunRecommendation) -> String {
        // Use research-based guidance from the physiological engine
        let guidance = getGoalGuidance()
        
        switch recommendation.workoutType {
        case .recovery:
            let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.50)
            let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.60)
            return "Very relaxed: \(lower)–\(upper) bpm"
        case .easyBase:
            if let g = guidance {
                return "Easy effort: \(g.adjustedEasyHRRange.lowerBound)–\(g.adjustedEasyHRRange.upperBound) bpm"
            } else {
                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.60)
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.70)
                return "Easy effort: \(lower)–\(upper) bpm"
            }
        case .aerobicEndurance:
            if let g = guidance {
                return "Target: \(g.easyHRRange.lowerBound)–\(g.easyHRRange.upperBound) bpm"
            } else {
                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.65)
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.75)
                return "Target: \(lower)–\(upper) bpm"
            }
        case .longRun:
            if let g = guidance {
                return "Relaxed effort: \(g.adjustedEasyHRRange.lowerBound)–\(g.adjustedEasyHRRange.upperBound) bpm"
            } else {
                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.60)
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.72)
                return "Relaxed effort: \(lower)–\(upper) bpm"
            }
        case .tempo:
            if let g = guidance {
                return "Build to: \(g.tempoHRRange.lowerBound)–\(g.tempoHRRange.upperBound) bpm"
            } else {
                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.80)
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.88)
                return "Build to: \(lower)–\(upper) bpm"
            }
        case .intervals, .speedWork:
            if let g = guidance {
                return "Peaks to \(g.intervalHRRange.upperBound) bpm, recover between"
            } else {
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.95)
                return "Peaks to \(upper) bpm, recover between"
            }
        default:
            let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.60)
            let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.75)
            return "Target: \(lower)–\(upper) bpm"
        }
    }
    
    private func getGoalGuidance() -> GoalSpecificGuidance? {
        guard let goal = coachingService.activeGoal else { return nil }
        return physiologicalEngine.getGoalSpecificGuidance(
            goal: goal,
            aerobicStatus: physiologicalEngine.aerobicBaseStatus
        )
    }
    
    private func shouldShowPaceGuidance(_ recommendation: NextRunRecommendation) -> Bool {
        // Only show pace for tempo/intervals where it matters
        switch recommendation.workoutType {
        case .tempo, .intervals, .speedWork, .race:
            return true
        default:
            return false
        }
    }
    
    private func generateNextRunExplanation(_ recommendation: NextRunRecommendation) -> String {
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        switch recommendation.workoutType {
        case .recovery:
            return "Your body needs active recovery. Moving lightly increases blood flow, helping clear metabolic byproducts from your last effort. Keep it genuinely easy—walking is fine."
            
        case .easyBase:
            if aerobicStatus == .needsDevelopment || aerobicStatus == .developing {
                return "This builds your aerobic engine. Ignore pace entirely—if your heart rate starts climbing, slow down or walk. The goal is time at low heart rate, not distance or speed."
            } else {
                return "Easy running maintains your aerobic base while allowing recovery from harder efforts. Keep it conversational—you should be able to talk in full sentences."
            }
            
        case .aerobicEndurance:
            return "Slightly faster than pure easy running, but still aerobic. Your breathing should be controlled. This bridges easy running and tempo work."
            
        case .longRun:
            return "Long runs build endurance through time on feet, not pace. Start slower than you think you need to. If heart rate drifts up significantly, you started too fast. Walk if needed."
            
        case .tempo:
            return "Tempo pace is 'comfortably hard'—you can speak a few words but not have a conversation. This pushes your lactate threshold higher, making race pace feel more sustainable."
            
        case .intervals:
            return "High-intensity repeats that challenge your oxygen uptake system. Run each interval hard but controlled, then recover fully between. The adaptation happens during recovery."
            
        case .speedWork:
            return "Short, fast efforts that teach your legs quick turnover. Focus on form and relaxation, not maximum effort. These should feel fast but smooth."
            
        default:
            return recommendation.rationale
        }
    }
    
    private func shouldShowRunWalkGuidance() -> Bool {
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        return aerobicStatus == .needsDevelopment || aerobicStatus == .developing
    }
    
    private var runWalkGuidance: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accentGreen)
                
                Text("Run-walk is recommended")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accentGreen)
            }
            
            Text("Try 3 minutes running, 1 minute walking. Aim for a relaxed effort during run portions. Walk whenever your heart rate climbs and stays elevated for 60+ seconds—this isn't a failure, it's smart training that builds aerobic fitness effectively.")
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(secondaryText)
                .lineSpacing(4)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accentGreen.opacity(0.08))
        )
    }
    
    // MARK: - Main Coaching Card (Consolidated)
    /// Combines today's run, coach verdict, and next run into one streamlined card
    private var mainCoachingCard: some View {
        VStack(spacing: 0) {
            // Today's completed run (if any) - compact inline
            if let todaysRun = getTodaysCompletedRun() {
                todaysRunInline(todaysRun)
                
                Divider()
                    .background(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                    .padding(.horizontal, 16)
            }
            
            // Coach verdict - main coaching message
            VStack(alignment: .leading, spacing: 10) {
                Text(generateCoachVerdict())
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(primaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                
                // "Why this matters" as collapsible
                if !generateWhyItMatters().isEmpty {
                    DisclosureGroup {
                        Text(generateWhyItMatters())
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(secondaryText)
                            .lineSpacing(3)
                            .padding(.top, 6)
                    } label: {
                        Text("Why this matters")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(secondaryText.opacity(0.7))
                            .textCase(.uppercase)
                            .tracking(0.5)
                    }
                    .accentColor(secondaryText.opacity(0.5))
                }
            }
            .padding(16)
            
            Divider()
                .background(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                .padding(.horizontal, 16)
            
            // Next run prescription - compact inline
            nextRunCompact
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    private func todaysRunInline(_ run: AdvancedRunData) -> some View {
        Button {
            selectedAdvancedRun = run
        } label: {
            HStack(spacing: 12) {
                // Checkmark
                ZStack {
                    Circle()
                        .fill(accentGreen.opacity(0.15))
                        .frame(width: 32, height: 32)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(accentGreen)
                }
                
                Text("Today:")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accentGreen)
                
                HStack(spacing: 10) {
                    Text(String(format: "%.2f km", run.distance))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(primaryText)
                    
                    Text("•")
                        .foregroundColor(secondaryText.opacity(0.5))
                    
                    Text(formatDuration(run.duration))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(primaryText)
                    
                    if run.avgHeartRate > 0 {
                        Text("•")
                            .foregroundColor(secondaryText.opacity(0.5))
                        HStack(spacing: 2) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 9))
                                .foregroundColor(heartRed)
                            Text("\(run.avgHeartRate)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(primaryText)
                        }
                    }
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(secondaryText.opacity(0.5))
            }
            .padding(12)
        }
        .buttonStyle(.plain)
    }
    
    private var nextRunCompact: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(nextRunLabel)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(secondaryText.opacity(0.7))
                    .textCase(.uppercase)
                    .tracking(0.5)
                Spacer()
            }
            
            if let recommendation = coachingService.nextRunRecommendation {
                // Compact metrics row: Distance | Time | HR
                HStack(spacing: 0) {
                    // Distance
                    VStack(spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            if let smartDist = recommendation.smartDistance {
                                Text(String(format: "%.1f", smartDist))
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryText)
                            } else {
                                Text(String(format: "%.0f", (recommendation.suggestedDistance.lowerBound + recommendation.suggestedDistance.upperBound) / 2))
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryText)
                            }
                            Text("km")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(secondaryText)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    
                    Rectangle()
                        .fill(secondaryText.opacity(0.15))
                        .frame(width: 1, height: 26)
                    
                    // Time
                    VStack(spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            if let smartDur = recommendation.smartDuration {
                                Text("\(smartDur)")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryText)
                            } else {
                                Text("\((recommendation.suggestedDuration.lowerBound + recommendation.suggestedDuration.upperBound) / 2)")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryText)
                            }
                            Text("min")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(secondaryText)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    
                    Rectangle()
                        .fill(secondaryText.opacity(0.15))
                        .frame(width: 1, height: 26)
                    
                    // HR Target
                    VStack(spacing: 2) {
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                                .foregroundColor(heartRed)
                            if let smartHR = recommendation.smartHRTarget {
                                Text("\(smartHR.lowerBound)–\(smartHR.upperBound)")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(primaryText)
                            } else {
                                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.60)
                                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.70)
                                Text("\(lower)–\(upper)")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(primaryText)
                            }
                        }
                        Text("bpm")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(secondaryText.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity)
                }
                
                // Brief explanation
                Text(generateNextRunExplanation(recommendation))
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(secondaryText)
                    .lineSpacing(2)
                    .lineLimit(2)
                
                // Run-walk if needed (compact)
                if shouldShowRunWalkGuidance() {
                    HStack(spacing: 6) {
                        Image(systemName: "figure.walk")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(accentGreen)
                        Text("Run-walk: 3 min run, 1 min walk")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(accentGreen)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(accentGreen.opacity(0.1))
                    )
                }
            } else {
                Text("Complete your first run to get a personalized prescription.")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(secondaryText)
            }
        }
        .padding(16)
    }
    
    // MARK: - Compact Upcoming Runs (Horizontal Scroll)
    private func compactUpcomingRuns(_ runs: [UpcomingRun]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Week ahead")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(secondaryText.opacity(0.7))
                .textCase(.uppercase)
                .tracking(0.5)
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(runs) { run in
                        compactRunPill(run)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    private func compactRunPill(_ run: UpcomingRun) -> some View {
        VStack(spacing: 6) {
            Text(run.dayLabel.prefix(3))
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(run.isToday ? accentGreen : primaryText)
            
            VStack(spacing: 2) {
                Text(run.formattedDistance)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(primaryText)
                
                Text(run.formattedDuration)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(secondaryText)
                
                HStack(spacing: 2) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 7))
                        .foregroundColor(heartRed.opacity(0.7))
                    Text(run.formattedHRBand)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(secondaryText)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(run.isToday
                    ? accentGreen.opacity(0.1)
                    : (colorScheme == .dark ? Color.white.opacity(0.04) : Color.black.opacity(0.02))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(run.isToday ? accentGreen.opacity(0.3) : Color.clear, lineWidth: 1)
        )
    }
    
    // MARK: - Compact Last Run Card (Collapsible)
    private var compactLastRunCard: some View {
        guard let feedback = coachingService.latestFeedback,
              let physioAnalysis = coachingService.latestPhysiologicalAnalysis else {
            return AnyView(EmptyView())
        }
        
        return AnyView(
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    // Verdict
                    Text(generateLastRunVerdict(feedback: feedback, physioAnalysis: physioAnalysis))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(primaryText)
                        .lineSpacing(3)
                    
                    // HR analysis row
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Avg HR")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(secondaryText.opacity(0.7))
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text("\(feedback.heartRateAnalysis.averageHR)")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(primaryText)
                                Text("bpm")
                                    .font(.system(size: 10, weight: .regular))
                                    .foregroundColor(secondaryText)
                            }
                        }
                        
                        Spacer()
                        
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Int(feedback.heartRateAnalysis.percentOfMaxHR))% max")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(feedback.heartRateAnalysis.percentOfMaxHR > 80 ? accentAmber : accentGreen)
                            Text(physioAnalysis.actualPhysiologicalIntensity.displayName)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundColor(secondaryText)
                        }
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(primaryText.opacity(0.03))
                    )
                    
                    // Drift warning if applicable
                    if physioAnalysis.hasHighCardiacDrift {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(accentAmber)
                            Text("HR drifted +\(Int(physioAnalysis.cardiacDriftPercent))%")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(secondaryText)
                        }
                    }
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 10) {
                    Text("Last run")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(secondaryText.opacity(0.7))
                        .textCase(.uppercase)
                        .tracking(0.5)
                    
                    Text(formatDate(feedback.runDate))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(secondaryText)
                    
                    Spacer()
                    
                    // Quick metrics summary
                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 9))
                                .foregroundColor(heartRed)
                            Text("\(feedback.heartRateAnalysis.averageHR)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(primaryText)
                        }
                        
                        Text("•")
                            .font(.system(size: 8))
                            .foregroundColor(secondaryText.opacity(0.5))
                        
                        Text(physioAnalysis.actualPhysiologicalIntensity.displayName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(feedback.heartRateAnalysis.percentOfMaxHR > 80 ? accentAmber : accentGreen)
                    }
                }
            }
            .accentColor(secondaryText.opacity(0.5))
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
            )
        )
    }
    
    // MARK: - Your Progress Section (New Weekly Coaching Plan)
    
    @ViewBuilder
    private var yourProgressSection: some View {
        if let coachingPlan = coachingService.weeklyCoachingPlan {
            YourProgressCard(
                coachingPlan: coachingPlan,
                goal: coachingService.activeGoal,
                onSetGoal: { showingGoalSelector = true }
            )
        } else if coachingService.activeGoal != nil {
            // Loading state while plan generates
            progressLoadingCard
        } else {
            // No goal set
            NoGoalProgressCard(onSetGoal: { showingGoalSelector = true })
        }
    }
    
    private var progressLoadingCard: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.2)
                .tint(accentGreen)
            
            Text("Building your coaching plan...")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(40)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    // MARK: - Last Run Analysis
    
    private var lastRunAnalysis: some View {
        guard let feedback = coachingService.latestFeedback,
              let physioAnalysis = coachingService.latestPhysiologicalAnalysis else {
            return AnyView(EmptyView())
        }
        
        return AnyView(
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Your last run")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(secondaryText)
                        .textCase(.uppercase)
                        .tracking(0.5)
                    
                    Spacer()
                    
                    Text(formatDate(feedback.runDate))
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(secondaryText)
                }
                
                // Single verdict for this run
                Text(generateLastRunVerdict(feedback: feedback, physioAnalysis: physioAnalysis))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(primaryText)
                    .lineSpacing(5)
                
                // Heart rate emphasis
                lastRunHeartRateAnalysis(feedback: feedback, physioAnalysis: physioAnalysis)
                
                // If there was a mismatch, explain it
                if let mismatch = physioAnalysis.intensityMismatch {
                    mismatchExplanation(mismatch)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(cardBackground)
            )
        )
    }
    
    private func generateLastRunVerdict(feedback: PostRunFeedback, physioAnalysis: PhysiologicalRunAnalysis) -> String {
        guard let goal = coachingService.activeGoal else {
            return feedback.insightBody
        }
        
        // Check for mismatch first
        if let mismatch = physioAnalysis.intensityMismatch {
            return "Your effort was higher than intended. Your heart rate suggests this was a \(physioAnalysis.actualPhysiologicalIntensity.displayName.lowercased()) effort, not easy running. Slowing down would better serve your \(goal.goalType.displayName) goal."
        }
        
        // No mismatch - positive feedback based on intensity
        switch physioAnalysis.actualPhysiologicalIntensity {
        case .recovery, .aerobicBase:
            return "This run built the aerobic base you need for \(goal.formattedTargetTime). Your heart rate stayed in the zone where real adaptation happens—capillary growth, mitochondrial development."
            
        case .aerobicEndurance:
            return "Good aerobic work. You stayed controlled at the upper end of easy effort, building cardiovascular efficiency."
            
        case .tempo:
            return "Effective threshold work. Running at this intensity pushes your lactate threshold higher, making \(goal.formattedTargetTime) pace feel more sustainable."
            
        case .threshold, .vo2Max:
            return "High-intensity session. You challenged your oxygen uptake systems. Make sure your next runs are genuinely easy to allow adaptation."
            
        case .anaerobic:
            return "Maximum effort. This was very demanding. Recovery is essential—your next 2-3 runs should be easy."
        }
    }
    
    private func lastRunHeartRateAnalysis(feedback: PostRunFeedback, physioAnalysis: PhysiologicalRunAnalysis) -> some View {
        let hrAnalysis = feedback.heartRateAnalysis
        
        return VStack(alignment: .leading, spacing: 12) {
            // Average HR with context
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Average heart rate")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(secondaryText)
                    
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(hrAnalysis.averageHR)")
                            .font(.system(size: 28, weight: .bold, design: .default))
                            .foregroundColor(primaryText)
                        
                        Text("bpm")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundColor(secondaryText)
                    }
                }
                
                Spacer()
                
                // HR percentage context
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(Int(hrAnalysis.percentOfMaxHR))% of max")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(hrAnalysis.percentOfMaxHR > 80 ? accentAmber : accentGreen)
                    
                    Text(physioAnalysis.actualPhysiologicalIntensity.displayName)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(secondaryText)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(primaryText.opacity(0.03))
            )
            
            // Cardiac drift if notable
            if physioAnalysis.hasHighCardiacDrift {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accentAmber)
                    
                    Text("Heart rate climbed \(Int(physioAnalysis.cardiacDriftPercent))% during the run")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(secondaryText)
                }
                
                Text("This cardiac drift suggests the effort was challenging for your current fitness. Shorter runs or a slower start would help.")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(secondaryText.opacity(0.8))
                    .lineSpacing(3)
            }
        }
    }
    
    private func mismatchExplanation(_ mismatch: IntensityMismatch) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accentAmber)
                
                Text("About your effort")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(accentAmber)
            }
            
            Text(mismatch.explanation)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(primaryText.opacity(0.85))
                .lineSpacing(4)
            
            Text(mismatch.recommendation)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(secondaryText)
                .lineSpacing(4)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accentAmber.opacity(0.08))
        )
    }
    
    // MARK: - Helpers
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }
}

// Color extension already defined in DesignSystem.swift
