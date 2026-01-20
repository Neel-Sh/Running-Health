import SwiftUI

// MARK: - Coach-First Embedded View
/// An embedded coaching experience that replaces the metric-heavy dashboard
/// with a calm, confident coach that helps runners understand their body
struct CoachFirstEmbeddedView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.managedObjectContext) private var viewContext
    @StateObject private var coachingService = RunGoalCoachingService.shared
    @StateObject private var physiologicalEngine = PhysiologicalCoachingEngine.shared
    @ObservedObject var advancedService: AdvancedRunningService
    @ObservedObject var healthKitService: HealthKitService
    
    @State private var showingGoalSelector = false
    @State private var hasConfigured = false
    @State private var expandedSection: ExpandedSection? = nil
    @State private var selectedAdvancedRun: AdvancedRunData?
    @State private var isLoadingRunDetail = false
    
    enum ExpandedSection: Hashable {
        case progress
        case lastRun
    }
    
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
    private var tertiaryText: Color {
        colorScheme == .dark ? Color.white.opacity(0.4) : Color(hex: "9CA3AF")
    }
    private var accentGreen: Color { Color(hex: "10B981") }
    private var accentAmber: Color { Color(hex: "F59E0B") }
    private var heartRed: Color { Color(hex: "EF4444") }
    
    var body: some View {
        LazyVStack(spacing: 16) {
            // Goal context (minimal)
            goalContextHeader
            
            // Combined: Today's run completion + Coach verdict + Next run
            mainCoachingCard
            
            // Your Week Ahead - compact view of next 3 runs
            if let coaching = coachingService.coachingOutput, !coaching.upcomingRuns.isEmpty {
                compactUpcomingRunsCard(coaching.upcomingRuns)
            }
            
            // Your Progress - weekly coaching plan with expandable sections
            yourProgressSection
            
            // Last Run - collapsible detail
            if coachingService.latestFeedback != nil {
                compactLastRunCard
            }
        }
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
    
    // MARK: - Today's Completed Run
    
    /// Check if user has completed a run today
    private func getTodaysCompletedRun() -> AdvancedRunData? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return advancedService.recentRuns.first { run in
            calendar.isDate(run.date, inSameDayAs: today)
        }
    }
    
    /// Check if user already ran today
    private var ranToday: Bool {
        getTodaysCompletedRun() != nil
    }
    
    /// Gets the label for the next run section
    private var nextRunLabel: String {
        if ranToday {
            if let coaching = coachingService.coachingOutput,
               let firstUpcoming = coaching.upcomingRuns.first {
                if firstUpcoming.isTomorrow {
                    return "Tomorrow's run"
                }
                return "\(firstUpcoming.dayLabel)'s run"
            }
            return "Tomorrow's run"
        }
        return "Your next run"
    }
    
    private func todaysRunCard(_ run: AdvancedRunData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Today's run")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(tertiaryText)
                    .textCase(.uppercase)
                    .tracking(0.8)
                
                Spacer()
                
                Text("✓ Completed")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(accentGreen)
            }
            
            Button {
                selectedAdvancedRun = run
            } label: {
                HStack(spacing: 16) {
                    // Run icon
                    ZStack {
                        Circle()
                            .fill(accentGreen.opacity(0.15))
                            .frame(width: 44, height: 44)
                        
                        Image(systemName: "figure.run")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(accentGreen)
                    }
                    
                    // Run stats
                    HStack(spacing: 16) {
                        // Distance
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Distance")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(tertiaryText)
                            Text(String(format: "%.2f km", run.distance))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(primaryText)
                        }
                        
                        // Duration
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Time")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(tertiaryText)
                            Text(formatDuration(run.duration))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(primaryText)
                        }
                        
                        // Avg HR
                        if run.avgHeartRate > 0 {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Avg HR")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(tertiaryText)
                                HStack(spacing: 3) {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(heartRed)
                                    Text("\(run.avgHeartRate)")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(primaryText)
                                }
                            }
                        }
                    }
                    
                    Spacer()
                    
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tertiaryText)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(accentGreen.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            
            Text("Tap to see your full run analysis")
                .font(.system(size: 11, weight: .regular))
                .foregroundColor(tertiaryText.opacity(0.7))
        }
        .padding(18)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(accentGreen.opacity(0.25), lineWidth: 1)
        )
    }
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
    
    // MARK: - Goal Context Header
    
    private var goalContextHeader: some View {
        HStack {
            if let goal = coachingService.activeGoal {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Training for")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(tertiaryText)
                    
                    Text("\(goal.goalType.displayName) in \(goal.formattedTargetTime)")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(primaryText)
                }
            } else {
                Button {
                    showingGoalSelector = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "target")
                            .font(.system(size: 14, weight: .semibold))
                        
                        Text("Set a Goal")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(accentGreen)
                }
            }
            
            Spacer()
            
            if coachingService.activeGoal != nil {
                Button {
                    showingGoalSelector = true
                } label: {
                    Text("Change")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(accentGreen)
                }
            }
        }
        .padding(.horizontal, 4)
    }
    
    // MARK: - Coach Verdict Card
    
    private var coachVerdictCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Main verdict - one clear sentence
            Text(generateCoachVerdict())
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(primaryText)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            
            // Why this matters
            VStack(alignment: .leading, spacing: 10) {
                Text("Why this matters")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(tertiaryText)
                    .textCase(.uppercase)
                    .tracking(0.8)
                
                Text(generateWhyItMatters())
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(secondaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    private func generateCoachVerdict() -> String {
        // Use the new data-driven coaching output if available
        if let coaching = coachingService.coachingOutput {
            return coaching.verdict
        }
        
        // Fallback to legacy logic
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        let progressionStatus = coachingService.progressionReadiness?.overallReadiness ?? .buildingBase
        
        guard let goal = coachingService.activeGoal else {
            return "Set a running goal to get personalized coaching. I'll guide your training based on your heart rate and fitness level."
        }
        
        if advancedService.recentRuns.isEmpty {
            return "Ready to start. Your first runs will help me understand your current fitness and create a plan tailored to your body."
        }
        
        // Confidence-calibrated language with mutually exclusive phases
        switch (aerobicStatus, progressionStatus) {
        case (.needsDevelopment, _):
            return "You're in the foundation phase—your heart is working hard at easy paces, which is normal. Running at a relaxed effort now builds the base for your \(goal.formattedTargetTime) \(goal.goalType.displayName)."
            
        case (.developing, .buildingBase):
            return "You're making progress in the foundation phase. Your heart rate patterns are improving. Next focus: keep the easy runs genuinely easy."
            
        case (.developing, .readyForTempo):
            return "You're transitioning to the build phase. Your body is adapting. Next focus: tempo work while maintaining your foundation."
            
        case (.adequate, _), (.strong, .readyForTempo):
            return "You're in the build phase. Your foundation is solid. Next focus: quality workouts that move you toward \(goal.formattedTargetTime)."
            
        case (.strong, .readyForSpeedWork):
            return "You're in the sharpening phase. Strong aerobic base. Next focus: speed work that translates directly to race pace."
            
        case (.unknown, _):
            return "I'm learning about your fitness. A few more runs will help me give you specific guidance."
            
        default:
            return "You're on track. Keep building consistently—every easy run strengthens your aerobic system."
        }
    }
    
    private func generateWhyItMatters() -> String {
        // Use the new data-driven coaching output if available
        if let coaching = coachingService.coachingOutput {
            return coaching.whyItMatters
        }
        
        // Fallback to legacy logic
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        guard let goal = coachingService.activeGoal else {
            return "A goal helps me personalize your training to your specific target."
        }
        
        switch aerobicStatus {
        case .needsDevelopment:
            return "When your heart rate is elevated at easy paces, it means your cardiovascular system is still building efficiency. Training at a relaxed effort grows capillaries and mitochondria—making the same pace feel noticeably easier in 6-8 weeks."
            
        case .developing:
            return "Your body is adapting. Capillaries are growing, your heart is becoming more efficient. This foundation is what makes race pace sustainable—without it, faster training has limited effect."
            
        case .adequate:
            return "With a solid aerobic base, harder efforts become productive. Tempo runs push your lactate threshold higher—you can hold faster paces before fatigue sets in."
            
        case .strong:
            return "Your aerobic system is well-developed. Speed work teaches quick muscle contractions. Tempo runs push threshold. Together, they translate your base into race fitness."
            
        case .unknown:
            return "Heart rate patterns, pace-to-effort ratio, and recovery signals will guide your training once I have a few runs to analyze."
        }
    }
    
    // MARK: - Next Run Prescription Card
    
    private var nextRunPrescriptionCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(nextRunLabel)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(tertiaryText)
                .textCase(.uppercase)
                .tracking(0.8)
            
            if let recommendation = coachingService.nextRunRecommendation {
                // Main metrics: Distance • Time
                HStack(alignment: .top, spacing: 20) {
                    // Distance
                    VStack(alignment: .leading, spacing: 2) {
                        Text("DISTANCE")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(tertiaryText)
                            .tracking(0.6)
                        
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            if let smartDist = recommendation.smartDistance {
                                Text(String(format: "%.1f", smartDist))
                                    .font(.system(size: 26, weight: .bold, design: .default))
                                    .foregroundColor(primaryText)
                            } else {
                                Text(String(format: "%.0f", (recommendation.suggestedDistance.lowerBound + recommendation.suggestedDistance.upperBound) / 2))
                                    .font(.system(size: 26, weight: .bold, design: .default))
                                    .foregroundColor(primaryText)
                            }
                            
                            Text("km")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(secondaryText)
                        }
                    }
                    
                    // Divider
                    Rectangle()
                        .fill(secondaryText.opacity(0.15))
                        .frame(width: 1, height: 36)
                    
                    // Time
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TIME")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(tertiaryText)
                            .tracking(0.6)
                        
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            if let smartDur = recommendation.smartDuration {
                                Text("\(smartDur)")
                                    .font(.system(size: 26, weight: .bold, design: .default))
                                    .foregroundColor(primaryText)
                            } else {
                                Text("\((recommendation.suggestedDuration.lowerBound + recommendation.suggestedDuration.upperBound) / 2)")
                                    .font(.system(size: 26, weight: .bold, design: .default))
                                    .foregroundColor(primaryText)
                            }
                            
                            Text("min")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(secondaryText)
                        }
                    }
                }
                
                // Heart rate target (emphasized)
                smartHeartRateTargetPill(recommendation)
                
                // Distance rationale (brief context)
                if let rationale = recommendation.distanceRationale {
                    Text(rationale)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(tertiaryText)
                        .italic()
                        .lineLimit(2)
                }
                
                // Why this run
                Text(generateNextRunExplanation(recommendation))
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(secondaryText)
                    .lineSpacing(4)
                
                // Run-walk guidance if needed
                if shouldShowRunWalkGuidance() {
                    runWalkRecommendation
                }
            } else {
                Text("Complete your first run to get a personalized prescription.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(secondaryText)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    // MARK: - Upcoming Runs Card (Next 3 Runs)
    
    private var upcomingRunsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your week ahead")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(tertiaryText)
                .textCase(.uppercase)
                .tracking(0.8)
            
            if let coaching = coachingService.coachingOutput, !coaching.upcomingRuns.isEmpty {
                VStack(spacing: 10) {
                    ForEach(coaching.upcomingRuns) { run in
                        upcomingRunRowCompact(run)
                    }
                }
            } else {
                Text("Complete a run to see your training plan.")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(tertiaryText)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
        )
    }
    
    private func upcomingRunRowCompact(_ run: UpcomingRun) -> some View {
        HStack(spacing: 12) {
            // Day indicator - always show weekday name
            Text(run.dayLabel)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(run.isToday ? accentGreen : primaryText)
                .frame(width: 65, alignment: .leading)
            
            // Workout type
            HStack(spacing: 4) {
                Image(systemName: run.workoutType.icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(run.workoutType.isWalkingPace ? secondaryText : accentGreen)
                
                Text(run.workoutType.isWalkingPace ? "Walk/Jog" : "Run")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(secondaryText)
            }
            .frame(width: 60, alignment: .leading)
            
            // Metrics
            HStack(spacing: 8) {
                Text(run.formattedDistance)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(secondaryText)
                
                Text("•")
                    .font(.system(size: 10))
                    .foregroundColor(tertiaryText)
                
                Text(run.formattedDuration)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(secondaryText)
                
                Text("•")
                    .font(.system(size: 10))
                    .foregroundColor(tertiaryText)
                
                Text(run.formattedHRBand)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(heartRed.opacity(0.8))
            }
            
            Spacer()
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(run.isToday ? accentGreen.opacity(0.08) : Color.white.opacity(0.02))
        )
    }
    
    /// Smart HR target pill that uses computed values from user data
    private func smartHeartRateTargetPill(_ recommendation: NextRunRecommendation) -> some View {
        let hrText: String
        
        // Prefer smart HR target from user's actual data
        if let smartHR = recommendation.smartHRTarget {
            let label = hrLabelForWorkoutType(recommendation.workoutType)
            hrText = "\(label): \(smartHR.lowerBound)–\(smartHR.upperBound) bpm"
        } else {
            // Fallback to legacy computed values
            hrText = legacyHRText(for: recommendation)
        }
        
        return HStack(spacing: 8) {
            Image(systemName: "heart.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(heartRed)
            
            Text(hrText)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(primaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(heartRed.opacity(0.1))
        )
    }
    
    private func hrLabelForWorkoutType(_ type: WorkoutClassification) -> String {
        switch type {
        case .recovery: return "Very relaxed"
        case .easyBase: return "Easy effort"
        case .aerobicEndurance: return "Target"
        case .longRun: return "Relaxed"
        case .tempo: return "Build to"
        case .intervals, .speedWork: return "Peaks to"
        default: return "Target"
        }
    }
    
    private func legacyHRText(for recommendation: NextRunRecommendation) -> String {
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
                return "Relaxed: \(g.adjustedEasyHRRange.lowerBound)–\(g.adjustedEasyHRRange.upperBound) bpm"
            } else {
                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.60)
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.72)
                return "Relaxed: \(lower)–\(upper) bpm"
            }
        case .tempo:
            if let g = guidance {
                return "Build to: \(g.tempoHRRange.lowerBound)–\(g.tempoHRRange.upperBound) bpm"
            } else {
                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.80)
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.88)
                return "Build to: \(lower)–\(upper) bpm"
            }
        case .intervals:
            if let g = guidance {
                return "Peaks to \(g.intervalHRRange.upperBound) bpm"
            } else {
                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.95)
                return "Peaks to \(upper) bpm"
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
    
    private func generateNextRunExplanation(_ recommendation: NextRunRecommendation) -> String {
        switch recommendation.workoutType {
        case .recovery:
            return "Active recovery increases blood flow. Keep it genuinely easy—walking is fine."
            
        case .easyBase:
            let aerobicStatus = physiologicalEngine.aerobicBaseStatus
            if aerobicStatus == .needsDevelopment || aerobicStatus == .developing {
                return "This builds your aerobic engine. Ignore pace—if heart rate climbs, slow down. The goal is time at low heart rate."
            } else {
                return "Easy running maintains your base. Keep it conversational—talk in full sentences."
            }
            
        case .aerobicEndurance:
            return "Slightly faster than easy, but still aerobic. Controlled breathing."
            
        case .longRun:
            return "Build endurance through time on feet. Start slower than you think. Walk if heart rate drifts up."
            
        case .tempo:
            return "Comfortably hard—speak a few words, not sentences. This pushes your threshold."
            
        case .intervals:
            return "Hard repeats that challenge oxygen uptake. Run hard, then recover fully between."
            
        default:
            return recommendation.rationale
        }
    }
    
    private func shouldShowRunWalkGuidance() -> Bool {
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        return aerobicStatus == .needsDevelopment || aerobicStatus == .developing
    }
    
    private var runWalkRecommendation: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "figure.walk")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(accentGreen)
                .frame(width: 20)
            
            VStack(alignment: .leading, spacing: 4) {
                Text("Run-walk recommended")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(accentGreen)
                
                Text("3 min running, 1 min walking. Walk whenever HR stays elevated for 60+ seconds—this is smart training, not a limitation.")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(secondaryText)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accentGreen.opacity(0.08))
        )
    }
    
    // MARK: - Main Coaching Card (Combined)
    /// Consolidates today's run + coach verdict + next run prescription into one card
    private var mainCoachingCard: some View {
        VStack(spacing: 0) {
            // Today's completed run (if any) - compact inline
            if let todaysRun = getTodaysCompletedRun() {
                todaysRunInline(todaysRun)
                
                Divider()
                    .background(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                    .padding(.horizontal, 16)
            }
            
            // Coach verdict - main message
            VStack(alignment: .leading, spacing: 10) {
                Text(generateCoachVerdict())
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(primaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                
                // Why this matters - collapsible or compact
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
                            .foregroundColor(tertiaryText)
                            .textCase(.uppercase)
                            .tracking(0.5)
                    }
                    .accentColor(tertiaryText)
                }
            }
            .padding(16)
            
            Divider()
                .background(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                .padding(.horizontal, 16)
            
            // Next run prescription - compact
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
                        .foregroundColor(tertiaryText)
                    
                    Text(formatDuration(run.duration))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(primaryText)
                    
                    if run.avgHeartRate > 0 {
                        Text("•")
                            .foregroundColor(tertiaryText)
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
                    .foregroundColor(tertiaryText)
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
                    .foregroundColor(tertiaryText)
                    .textCase(.uppercase)
                    .tracking(0.5)
                
                Spacer()
            }
            
            if let recommendation = coachingService.nextRunRecommendation {
                // Metrics row: Distance | Time | HR
                HStack(spacing: 0) {
                    // Distance
                    VStack(spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            if let smartDist = recommendation.smartDistance {
                                Text(String(format: "%.1f", smartDist))
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryText)
                            } else {
                                Text(String(format: "%.0f", (recommendation.suggestedDistance.lowerBound + recommendation.suggestedDistance.upperBound) / 2))
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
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
                        .frame(width: 1, height: 28)
                    
                    // Time
                    VStack(spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            if let smartDur = recommendation.smartDuration {
                                Text("\(smartDur)")
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .foregroundColor(primaryText)
                            } else {
                                Text("\((recommendation.suggestedDuration.lowerBound + recommendation.suggestedDuration.upperBound) / 2)")
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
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
                        .frame(width: 1, height: 28)
                    
                    // HR Target
                    VStack(spacing: 2) {
                        HStack(spacing: 3) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                                .foregroundColor(heartRed)
                            if let smartHR = recommendation.smartHRTarget {
                                Text("\(smartHR.lowerBound)–\(smartHR.upperBound)")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(primaryText)
                            } else {
                                let lower = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.60)
                                let upper = Int(Double(UserProfileManager.shared.maxHeartRate) * 0.70)
                                Text("\(lower)–\(upper)")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(primaryText)
                            }
                        }
                        Text("bpm")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(tertiaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
                
                // Brief explanation
                Text(generateNextRunExplanation(recommendation))
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(secondaryText)
                    .lineSpacing(2)
                    .lineLimit(2)
                
                // Run-walk if needed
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
    
    // MARK: - Compact Upcoming Runs
    private func compactUpcomingRunsCard(_ runs: [UpcomingRun]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Week ahead")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(tertiaryText)
                .textCase(.uppercase)
                .tracking(0.5)
            
            // Horizontal scroll for runs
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
    
    // MARK: - Compact Last Run Card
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
                                .foregroundColor(tertiaryText)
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
                        .foregroundColor(tertiaryText)
                        .textCase(.uppercase)
                        .tracking(0.5)
                    
                    Text(formatRelativeDate(feedback.runDate))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(secondaryText)
                    
                    Spacer()
                    
                    // Quick metrics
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
                            .foregroundColor(tertiaryText)
                        
                        Text(physioAnalysis.actualPhysiologicalIntensity.displayName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(feedback.heartRateAnalysis.percentOfMaxHR > 80 ? accentAmber : accentGreen)
                    }
                }
            }
            .accentColor(tertiaryText)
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
    
    // MARK: - Last Run Card
    
    private var lastRunCard: some View {
        guard let feedback = coachingService.latestFeedback,
              let physioAnalysis = coachingService.latestPhysiologicalAnalysis else {
            return AnyView(EmptyView())
        }
        
        return AnyView(
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Last run")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(tertiaryText)
                        .textCase(.uppercase)
                        .tracking(0.8)
                    
                    Spacer()
                    
                    Text(formatRelativeDate(feedback.runDate))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(tertiaryText)
                }
                
                // Verdict for this run
                Text(generateLastRunVerdict(feedback: feedback, physioAnalysis: physioAnalysis))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(primaryText)
                    .lineSpacing(4)
                
                // Heart rate analysis
                HStack(spacing: 16) {
                    // Average HR
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Avg HR")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(tertiaryText)
                        
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(feedback.heartRateAnalysis.averageHR)")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundColor(primaryText)
                            
                            Text("bpm")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundColor(secondaryText)
                        }
                    }
                    
                    Spacer()
                    
                    // % of max
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(Int(feedback.heartRateAnalysis.percentOfMaxHR))% of max")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(feedback.heartRateAnalysis.percentOfMaxHR > 80 ? accentAmber : accentGreen)
                        
                        Text(physioAnalysis.actualPhysiologicalIntensity.displayName)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(secondaryText)
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(primaryText.opacity(0.03))
                )
                
                // Cardiac drift note if high
                if physioAnalysis.hasHighCardiacDrift {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(accentAmber)
                        
                        Text("HR climbed \(Int(physioAnalysis.cardiacDriftPercent))% during the run")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(secondaryText)
                    }
                }
                
                // Mismatch explanation if needed
                if let mismatch = physioAnalysis.intensityMismatch {
                    mismatchNote(mismatch)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04), lineWidth: 1)
            )
        )
    }
    
    private func generateLastRunVerdict(feedback: PostRunFeedback, physioAnalysis: PhysiologicalRunAnalysis) -> String {
        guard let goal = coachingService.activeGoal else {
            return feedback.insightBody
        }
        
        if let _ = physioAnalysis.intensityMismatch {
            return "Effort was higher than intended. Your heart rate suggests this was \(physioAnalysis.actualPhysiologicalIntensity.displayName.lowercased()) work, not easy running."
        }
        
        switch physioAnalysis.actualPhysiologicalIntensity {
        case .recovery, .aerobicBase:
            return "Good aerobic work. Your heart rate stayed where real adaptation happens."
            
        case .aerobicEndurance:
            return "Controlled aerobic effort. Building efficiency."
            
        case .tempo:
            return "Effective threshold work toward your \(goal.formattedTargetTime) goal."
            
        case .threshold, .vo2Max:
            return "High intensity. Make sure next runs are genuinely easy."
            
        case .anaerobic:
            return "Maximum effort. Recovery is essential—next 2-3 runs should be easy."
        }
    }
    
    private func mismatchNote(_ mismatch: IntensityMismatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accentAmber)
                
                Text("About your effort")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(accentAmber)
            }
            
            Text(mismatch.recommendation)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(secondaryText)
                .lineSpacing(3)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accentAmber.opacity(0.08))
        )
    }
    
    private func formatRelativeDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "Today"
        } else if calendar.isDateInYesterday(date) {
            return "Yesterday"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEEE"
            return formatter.string(from: date)
        }
    }
}

// Color extension already defined in DesignSystem.swift
