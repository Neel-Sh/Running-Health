import SwiftUI
import CoreData

struct WorkoutView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var healthKitService: HealthKitService
    // Use @ObservedObject for singletons to avoid EXC_BAD_ACCESS crashes
    @ObservedObject private var workoutService = WorkoutService.shared
    @ObservedObject private var exerciseDatabase = ExerciseDatabase.shared

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)],
        animation: .default
    ) private var workoutLogs: FetchedResults<WorkoutLog>
    
    @State private var showingTemplates = false
    @State private var showingExerciseLibrary = false
    @State private var showingActiveWorkout = false
    @State private var selectedTemplate: WorkoutTemplate?
    @State private var showingQuickStart = false
    @State private var showingNewWorkout = false
    @State private var showingExerciseDetail: Exercise?
    @State private var selectedDayIndex = Calendar.current.component(.weekday, from: Date()) - 1
    @State private var selectedStrengthWorkout: WorkoutLog?
    
    // Premium accent color
    private let accentColor = Color(hex: "E07A5F")
    
    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]
    
    // Filter to only show strength workouts from Apple Watch (no walks/runs)
    private var strengthWorkouts: [WorkoutLog] {
        workoutLogs.filter { log in
            let type = log.workoutType.lowercased()
            // Exclude cardio activities - these belong in Running view
            return !type.contains("run") &&
                   !type.contains("walk") &&
                   !type.contains("hike") &&
                   !type.contains("cycling") &&
                   !type.contains("bike") &&
                   !type.contains("swim") &&
                   !type.contains("rowing") &&
                   !type.contains("elliptical")
        }
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                // Background
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        // Header
                        headerSection
                        
                        // Today's Workout Plan
                        todaysWorkoutSection
                        
                        // Weekly Schedule
                        weeklyScheduleSection
                        
                        // Quick Actions
                        quickActionsSection
                        
                        // Recent Strength Workouts (from Apple Watch)
                        if !strengthWorkouts.isEmpty {
                            recentStrengthWorkoutsSection
                        }
                        
                        // Weekly Stats
                        weeklyStatsSection
                        
                        // Muscle Recovery Status
                        muscleRecoverySection
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 120)
                }
                .refreshable {
                    await refreshAppleWatchWorkouts()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingTemplates) {
                WorkoutTemplatesSheet(onSelect: { template in
                    selectedTemplate = template
                    showingTemplates = false
                    startWorkout(from: template)
                })
            }
            .sheet(isPresented: $showingExerciseLibrary) {
                ExerciseLibraryView(mode: .browse)
            }
            .sheet(isPresented: $showingQuickStart) {
                QuickStartSheet(onStart: { splitType, name in
                    showingQuickStart = false
                    workoutService.startEmptyWorkout(splitType: splitType, name: name)
                    showingActiveWorkout = true
                })
            }
            .sheet(isPresented: $showingNewWorkout) {
                WorkoutPlannerView()
            }
            .sheet(item: $showingExerciseDetail) { exercise in
                ExerciseDetailSheet(exercise: exercise)
            }
            .sheet(item: $selectedStrengthWorkout) { workout in
                WorkoutHistoryDetailSheet(workout: workout)
            }
            .fullScreenCover(isPresented: $showingActiveWorkout) {
                ActiveWorkoutView()
                    .environmentObject(workoutService)
                    .environmentObject(exerciseDatabase)
            }
            .onChange(of: workoutService.isWorkoutActive) { isActive in
                showingActiveWorkout = isActive
            }
            .onAppear {
                Task { await refreshAppleWatchWorkouts() }
            }
        }
    }
    
    // MARK: - Header
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(greetingText)
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(getMotivationalText())
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good Morning"
        case 12..<17: return "Good Afternoon"
        case 17..<22: return "Good Evening"
        default: return "Good Night"
        }
    }
    
    private func getMotivationalText() -> String {
        let todayWorkout = getTodaysRecommendedWorkout()
        if let workout = todayWorkout {
            return "\(workout.name) day • Start from Apple Watch"
        }
        return "Ready to crush it today?"
    }
    
    // MARK: - Today's Workout Section
    private var todaysWorkoutSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Today's Workout")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text(Date().formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            }
            
            if let todayWorkout = getTodaysRecommendedWorkout() {
                todayWorkoutCard(todayWorkout)
            } else {
                restDayCard
            }
        }
    }
    
    private func getTodaysRecommendedWorkout() -> WorkoutTemplate? {
        // Get day of week (0 = Sunday)
        let weekday = Calendar.current.component(.weekday, from: Date())
        
        // Sample PPL schedule: Mon-Push, Tue-Pull, Wed-Legs, Thu-Push, Fri-Pull, Sat-Legs, Sun-Rest
        let schedule: [Int: WorkoutSplitType?] = [
            1: nil, // Sunday - Rest
            2: .push, // Monday
            3: .pull, // Tuesday
            4: .legs, // Wednesday
            5: .push, // Thursday
            6: .pull, // Friday
            7: .legs  // Saturday
        ]
        
        guard let splitType = schedule[weekday] ?? nil else { return nil }
        return workoutService.templates.first { $0.splitType == splitType }
    }
    
    private func todayWorkoutCard(_ template: WorkoutTemplate) -> some View {
        VStack(spacing: 0) {
            // Header with workout type
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(template.splitType.color.opacity(colorScheme == .dark ? 0.2 : 0.12))
                        .frame(width: 48, height: 48)
                    
                    Image(systemName: template.splitType.icon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(template.splitType.color)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(template.name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    
                    HStack(spacing: 12) {
                        Label("\(template.exercises.count) exercises", systemImage: "dumbbell.fill")
                        Label(template.formattedDuration, systemImage: "clock")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                
                Spacer()
            }
            .padding(16)
            
            Divider()
                .background(colorScheme == .dark ? Color.white.opacity(0.1) : Color.black.opacity(0.05))
            
            // Exercise list with instructions
            VStack(spacing: 0) {
                ForEach(Array(template.exercises.enumerated()), id: \.element.id) { index, exercise in
                    Button {
                        showingExerciseDetail = exercise.exercise
                    } label: {
                        HStack(spacing: 14) {
                            // Exercise number
                            Text("\(index + 1)")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(accentColor)
                                .frame(width: 28, height: 28)
                                .background(
                                    Circle()
                                        .fill(accentColor.opacity(colorScheme == .dark ? 0.15 : 0.1))
                                )
                            
                            VStack(alignment: .leading, spacing: 3) {
                                Text(exercise.exercise.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                
                                HStack(spacing: 8) {
                                    Text("\(exercise.targetSets) sets")
                                    Text("•")
                                    Text("\(exercise.targetReps.lowerBound)-\(exercise.targetReps.upperBound) reps")
                                }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                            }
                            
                            Spacer()
                            
                            Image(systemName: "info.circle")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    
                    if index < template.exercises.count - 1 {
                        Divider()
                            .padding(.leading, 58)
                            .background(colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.03))
                    }
                }
            }
            
            // Apple Watch reminder
            HStack(spacing: 10) {
                Image(systemName: "applewatch")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(hex: "3B82F6"))
                
                Text("Start this workout from your Apple Watch")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                
                Spacer()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(hex: "3B82F6").opacity(colorScheme == .dark ? 0.1 : 0.06))
            )
            .padding(12)
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.05)
                      : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                            colorScheme == .dark
                                ? Color.white.opacity(0.08)
                                : Color.black.opacity(0.04),
                            lineWidth: 1
                        )
                )
                .shadow(
                    color: colorScheme == .dark ? .clear : .black.opacity(0.04),
                    radius: 12, x: 0, y: 4
                )
        )
    }
    
    private var restDayCard: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color(hex: "10B981").opacity(colorScheme == .dark ? 0.15 : 0.1))
                    .frame(width: 64, height: 64)
                
                Image(systemName: "figure.yoga")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(Color(hex: "10B981"))
            }
            
            VStack(spacing: 4) {
                Text("Rest Day")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Text("Your muscles grow during rest. Focus on recovery, stretching, or light activity.")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.05)
                      : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(
                            colorScheme == .dark
                                ? Color.white.opacity(0.08)
                                : Color.black.opacity(0.04),
                            lineWidth: 1
                        )
                )
        )
    }
    
    // MARK: - Weekly Schedule
    private var weeklyScheduleSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This Week")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            let schedule = getWeeklySchedule()
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(schedule.enumerated()), id: \.offset) { index, day in
                        weekDayCard(day: day, isToday: index == selectedDayIndex)
                            .onTapGesture {
                                withAnimation(.spring(response: 0.3)) {
                                    selectedDayIndex = index
                                }
                            }
                    }
                }
            }
        }
    }
    
    private struct WeekDay {
        let name: String
        let shortName: String
        let workout: WorkoutSplitType?
        let isCompleted: Bool
    }
    
    private func getWeeklySchedule() -> [WeekDay] {
        let calendar = Calendar.current
        let today = Date()
        let weekday = calendar.component(.weekday, from: today)
        
        // PPL schedule
        let schedule: [(WorkoutSplitType?, String, String)] = [
            (nil, "Sun", "Sunday"),
            (.push, "Mon", "Monday"),
            (.pull, "Tue", "Tuesday"),
            (.legs, "Wed", "Wednesday"),
            (.push, "Thu", "Thursday"),
            (.pull, "Fri", "Friday"),
            (.legs, "Sat", "Saturday")
        ]
        
        return schedule.enumerated().map { index, item in
            let dayOfWeek = index + 1
            let isCompleted = dayOfWeek < weekday && strengthWorkouts.contains { log in
                let logWeekday = calendar.component(.weekday, from: log.timestamp)
                return logWeekday == dayOfWeek && calendar.isDate(log.timestamp, equalTo: today, toGranularity: .weekOfYear)
            }
            
            return WeekDay(
                name: item.2,
                shortName: item.1,
                workout: item.0,
                isCompleted: isCompleted
            )
        }
    }
    
    private func weekDayCard(day: WeekDay, isToday: Bool) -> some View {
        VStack(spacing: 8) {
            Text(day.shortName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(isToday ? .white : (colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B")))
            
            if let workout = day.workout {
                ZStack {
                    Circle()
                        .fill(isToday ? workout.color : workout.color.opacity(colorScheme == .dark ? 0.2 : 0.12))
                        .frame(width: 40, height: 40)
                    
                    if day.isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(isToday ? .white : workout.color)
                    } else {
                        Image(systemName: workout.icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(isToday ? .white : workout.color)
                    }
                }
            } else {
                ZStack {
                    Circle()
                        .fill(isToday ? Color(hex: "10B981") : (colorScheme == .dark ? Color.white.opacity(0.08) : Color(hex: "F3F4F6")))
                        .frame(width: 40, height: 40)
                    
                    Image(systemName: "bed.double.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(isToday ? .white : (colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF")))
                }
            }
            
            Text(day.workout?.rawValue ?? "Rest")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(isToday ? (day.workout?.color ?? Color(hex: "10B981")) : (colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF")))
        }
        .frame(width: 52)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isToday
                      ? (colorScheme == .dark ? Color.white.opacity(0.1) : (day.workout?.color.opacity(0.08) ?? Color(hex: "10B981").opacity(0.08)))
                      : Color.clear)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isToday ? (day.workout?.color ?? Color(hex: "10B981")).opacity(0.3) : Color.clear, lineWidth: 1.5)
                )
        )
    }
    
    // MARK: - Quick Actions
    private var quickActionsSection: some View {
        HStack(spacing: 12) {
            actionButton(
                title: "View Exercises",
                icon: "dumbbell.fill",
                color: Color(hex: "8B5CF6")
            ) {
                showingExerciseLibrary = true
            }
            
            actionButton(
                title: "Custom Workout",
                icon: "plus.circle.fill",
                color: accentColor
            ) {
                showingNewWorkout = true
            }
        }
    }
    
    private func actionButton(title: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
                
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(colorScheme == .dark
                          ? Color.white.opacity(0.05)
                          : Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(
                                colorScheme == .dark
                                    ? Color.white.opacity(0.08)
                                    : Color.black.opacity(0.04),
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Recent Strength Workouts
    private var recentStrengthWorkoutsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "applewatch")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "3B82F6"))
                
                Text("Workout History")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Button("Sync") {
                    Task { await refreshAppleWatchWorkouts() }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(hex: "3B82F6"))
            }
            
            Text("Tap to view details and AI analysis")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            
            VStack(spacing: 10) {
                ForEach(Array(strengthWorkouts.prefix(5))) { log in
                    Button {
                        selectedStrengthWorkout = log
                    } label: {
                        strengthWorkoutRow(log)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
    
    private func strengthWorkoutRow(_ log: WorkoutLog) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(accentColor.opacity(colorScheme == .dark ? 0.15 : 0.1))
                    .frame(width: 44, height: 44)
                
                Image(systemName: log.workoutTypeIcon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(accentColor)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(displayWorkoutType(log.workoutType))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                HStack(spacing: 10) {
                    Label(log.formattedDuration, systemImage: "clock")
                    if log.calories > 0 {
                        Label("\(Int(log.calories)) kcal", systemImage: "flame.fill")
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                Text(formatRelativeDate(log.timestamp))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                
                if log.avgHeartRate > 0 {
                    Text("Avg \(log.avgHeartRate) bpm")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: "EF4444"))
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.04)
                      : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            colorScheme == .dark
                                ? Color.white.opacity(0.06)
                                : Color.black.opacity(0.03),
                            lineWidth: 1
                        )
                )
        )
    }
    
    private func displayWorkoutType(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch s {
        case "strength": return "Strength Training"
        case "hiit": return "HIIT"
        case "functionalstrengthtraining": return "Functional Training"
        case "traditionalstrengthtraining": return "Weight Training"
        case "crosstraining": return "Cross Training"
        case "flexibility": return "Flexibility"
        case "yoga": return "Yoga"
        case "pilates": return "Pilates"
        default:
            return raw.isEmpty ? "Workout" : raw.capitalized
        }
    }
    
    // MARK: - Weekly Stats
    private var weeklyStatsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This Week")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            let stats = workoutService.getStats(for: 7)
            
            HStack(spacing: 12) {
                weeklyStatCard(
                    value: "\(stats.totalWorkouts)",
                    label: "Workouts",
                    icon: "figure.strengthtraining.traditional",
                    color: accentColor
                )
                
                weeklyStatCard(
                    value: stats.formattedTotalVolume,
                    label: "Volume",
                    icon: "scalemass.fill",
                    color: Color(hex: "3B82F6")
                )
                
                weeklyStatCard(
                    value: "\(stats.totalSets)",
                    label: "Sets",
                    icon: "number.circle.fill",
                    color: Color(hex: "34D399")
                )
            }
        }
    }
    
    private func weeklyStatCard(value: String, label: String, icon: String, color: Color) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                
                Text(value)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.04)
                      : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            colorScheme == .dark
                                ? Color.white.opacity(0.06)
                                : Color.black.opacity(0.03),
                            lineWidth: 1
                        )
                )
        )
    }
    
    // MARK: - Muscle Recovery
    private var muscleRecoverySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Muscle Recovery")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(MuscleCategory.allCases, id: \.self) { category in
                    muscleRecoveryCard(category)
                }
            }
        }
    }
    
    private func muscleRecoveryCard(_ category: MuscleCategory) -> some View {
        let muscles = category.muscles
        let daysSinceLastWorkout = muscles.compactMap { workoutService.daysSinceLastWorkout(for: $0) }.min()
        
        let status: (String, Color) = {
            guard let days = daysSinceLastWorkout else {
                return ("Not trained", Color(hex: "6B7280"))
            }
            switch days {
            case 0: return ("Just trained", accentColor)
            case 1: return ("Recovering", Color(hex: "F59E0B"))
            case 2: return ("Ready", Color(hex: "34D399"))
            default: return ("Ready to go!", Color(hex: "34D399"))
            }
        }()
        
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle()
                    .fill(category.color)
                    .frame(width: 8, height: 8)
                
                Text(category.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
            }
            
            HStack {
                Text(status.0)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(status.1)
                
                Spacer()
                
                if let days = daysSinceLastWorkout {
                    Text("\(days)d ago")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.4) : Color(hex: "9CA3AF"))
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(colorScheme == .dark
                      ? Color.white.opacity(0.04)
                      : Color.white)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            colorScheme == .dark
                                ? Color.white.opacity(0.06)
                                : Color.black.opacity(0.03),
                            lineWidth: 1
                        )
                )
        )
    }
    
    // MARK: - Helpers
    private func startWorkout(from template: WorkoutTemplate) {
        workoutService.startWorkout(from: template)
        showingActiveWorkout = true
    }
    
    private func formatRelativeDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
    
    private func refreshAppleWatchWorkouts() async {
        guard healthKitService.hasValidAuthorization() else { return }
        await healthKitService.syncRecentWorkouts()
    }
}

// MARK: - Exercise Detail Sheet
struct ExerciseDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let exercise: Exercise
    
    private let accentColor = Color(hex: "E07A5F")
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        // Exercise header
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                ForEach(exercise.primaryMuscles, id: \.self) { muscle in
                                    Text(muscle.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(muscle.color)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule()
                                                .fill(muscle.color.opacity(colorScheme == .dark ? 0.2 : 0.12))
                                        )
                                }
                                
                                Spacer()
                                
                                Text(exercise.difficulty.rawValue)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(exercise.difficulty.color)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule()
                                            .fill(exercise.difficulty.color.opacity(colorScheme == .dark ? 0.2 : 0.12))
                                    )
                            }
                            
                            Text(exercise.name)
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            // Equipment
                            HStack(spacing: 8) {
                                Image(systemName: "wrench.and.screwdriver.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                                
                                Text(exercise.equipment.map { $0.rawValue }.joined(separator: ", "))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                            }
                        }
                        
                        // Instructions
                        if !exercise.instructions.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack {
                                    Image(systemName: "list.number")
                                        .foregroundColor(accentColor)
                                    Text("How To Perform")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                }
                                
                                VStack(alignment: .leading, spacing: 12) {
                                    ForEach(Array(exercise.instructions.enumerated()), id: \.offset) { index, instruction in
                                        HStack(alignment: .top, spacing: 12) {
                                            Text("\(index + 1)")
                                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                                .foregroundColor(.white)
                                                .frame(width: 26, height: 26)
                                                .background(Circle().fill(accentColor))
                                            
                                            Text(instruction)
                                                .font(.system(size: 14, weight: .regular))
                                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                            .padding(18)
                            .background(cardBackground)
                        }
                        
                        // Tips
                        if !exercise.tips.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack {
                                    Image(systemName: "lightbulb.fill")
                                        .foregroundColor(Color(hex: "F59E0B"))
                                    Text("Pro Tips")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                }
                                
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(exercise.tips, id: \.self) { tip in
                                        HStack(alignment: .top, spacing: 10) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 14))
                                                .foregroundColor(Color(hex: "34D399"))
                                            
                                            Text(tip)
                                                .font(.system(size: 14, weight: .regular))
                                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))
                                        }
                                    }
                                }
                            }
                            .padding(18)
                            .background(cardBackground)
                        }
                        
                        // Muscles worked
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Image(systemName: "figure.strengthtraining.traditional")
                                    .foregroundColor(Color(hex: "8B5CF6"))
                                Text("Muscles Worked")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            }
                            
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Primary:")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                                    
                                    ForEach(exercise.primaryMuscles, id: \.self) { muscle in
                                        Text(muscle.rawValue)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(muscle.color)
                                    }
                                }
                                
                                if !exercise.secondaryMuscles.isEmpty {
                                    HStack {
                                        Text("Secondary:")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                                        
                                        ForEach(exercise.secondaryMuscles, id: \.self) { muscle in
                                            Text(muscle.rawValue)
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "4B5563"))
                                        }
                                    }
                                }
                            }
                        }
                        .padding(18)
                        .background(cardBackground)
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Exercise Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundColor(accentColor)
                }
            }
        }
    }
    
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(colorScheme == .dark
                  ? Color.white.opacity(0.05)
                  : Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        colorScheme == .dark
                            ? Color.white.opacity(0.08)
                            : Color.black.opacity(0.04),
                        lineWidth: 1
                    )
            )
    }
}

// MARK: - Workout Templates Sheet
struct WorkoutTemplatesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var workoutService = WorkoutService.shared
    
    let onSelect: (WorkoutTemplate) -> Void
    private let accentColor = Color(hex: "E07A5F")
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                List {
                    ForEach(WorkoutSplitType.allCases, id: \.self) { splitType in
                        let templates = workoutService.templates.filter { $0.splitType == splitType }
                        
                        if !templates.isEmpty {
                            Section {
                                ForEach(templates) { template in
                                    Button {
                                        onSelect(template)
                                    } label: {
                                        HStack(spacing: 14) {
                                            Image(systemName: template.splitType.icon)
                                                .font(.system(size: 18, weight: .semibold))
                                                .foregroundColor(template.splitType.color)
                                                .frame(width: 28)
                                            
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(template.name)
                                                    .font(.system(size: 15, weight: .medium))
                                                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                                                
                                                Text("\(template.exercises.count) exercises • \(template.formattedDuration)")
                                                    .font(.system(size: 12, weight: .regular))
                                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                                            }
                                            
                                            Spacer()
                                            
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(colorScheme == .dark ? .white.opacity(0.3) : Color(hex: "9CA3AF"))
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .listRowBackground(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white)
                                }
                            } header: {
                                Text(splitType.rawValue)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Choose Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(accentColor)
                }
            }
        }
    }
}

// MARK: - Quick Start Sheet
struct QuickStartSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedSplit: WorkoutSplitType = .custom
    @State private var workoutName = ""
    
    let onStart: (WorkoutSplitType, String) -> Void
    private let accentColor = Color(hex: "E07A5F")
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                VStack(spacing: 24) {
                    // Name Input
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Workout Name")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        TextField("e.g., Morning Push", text: $workoutName)
                            .font(.system(size: 15, weight: .regular))
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(colorScheme == .dark
                                          ? Color.white.opacity(0.04)
                                          : Color.white)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(
                                                colorScheme == .dark
                                                    ? Color.white.opacity(0.1)
                                                    : Color.black.opacity(0.06),
                                                lineWidth: 1
                                            )
                                    )
                            )
                    }
                    
                    // Split Type Selection
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Workout Type")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                        
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(WorkoutSplitType.allCases, id: \.self) { split in
                                Button {
                                    selectedSplit = split
                                    if workoutName.isEmpty {
                                        workoutName = "\(split.rawValue) Day"
                                    }
                                } label: {
                                    VStack(spacing: 10) {
                                        Image(systemName: split.icon)
                                            .font(.system(size: 22, weight: .semibold))
                                            .foregroundColor(selectedSplit == split ? .white : split.color)
                                        
                                        Text(split.rawValue)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(selectedSplit == split ? .white : (colorScheme == .dark ? .white : Color(hex: "1A1A1A")))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 18)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(selectedSplit == split
                                                  ? split.color
                                                  : (colorScheme == .dark
                                                     ? Color.white.opacity(0.04)
                                                     : split.color.opacity(0.08)))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    
                    Spacer()
                    
                    // Start Button
                    Button {
                        let name = workoutName.isEmpty ? "Quick Workout" : workoutName
                        onStart(selectedSplit, name)
                    } label: {
                        Text("Start Workout")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(accentColor)
                            )
                    }
                }
                .padding(24)
            }
            .navigationTitle("Quick Start")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(accentColor)
                }
            }
        }
    }
}

// MARK: - Workout History Detail Sheet with AI Analysis
struct WorkoutHistoryDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let workout: WorkoutLog
    
    private let accentColor = Color(hex: "E07A5F")
    
    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F8F8FA"))
                    .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        // Workout Summary Hero
                        summaryHero
                        
                        // AI Analysis Card
                        aiAnalysisCard
                        
                        // Key Metrics Grid
                        metricsGrid
                        
                        // Heart Rate Section
                        if workout.avgHeartRate > 0 {
                            heartRateSection
                        }
                        
                        // Performance Score
                        performanceScoreCard
                    }
                    .padding(20)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Workout Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(accentColor)
                }
            }
        }
    }
    
    // MARK: - Summary Hero
    private var summaryHero: some View {
        VStack(spacing: 16) {
            // Workout Icon
            ZStack {
                Circle()
                    .fill(accentColor.opacity(colorScheme == .dark ? 0.2 : 0.15))
                    .frame(width: 80, height: 80)
                
                Image(systemName: workout.workoutTypeIcon)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundColor(accentColor)
            }
            
            // Workout Type
            Text(displayWorkoutType(workout.workoutType))
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            // Date & Time
            Text(workout.timestamp.formatted(date: .complete, time: .shortened))
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            // Quick Stats
            HStack(spacing: 24) {
                statItem(value: workout.formattedDuration, label: "Duration")
                if workout.calories > 0 {
                    statItem(value: "\(Int(workout.calories))", label: "Calories")
                }
                if workout.avgHeartRate > 0 {
                    statItem(value: "\(workout.avgHeartRate)", label: "Avg HR")
                }
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 24)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            )
        }
    }
    
    private func statItem(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
        }
    }
    
    // MARK: - AI Analysis Card
    private var aiAnalysisCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(hex: "8B5CF6"))
                
                Text("AI Analysis")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text(workoutRating)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(ratingColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(ratingColor.opacity(0.15), in: Capsule())
            }
            
            Text(aiAnalysisText)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.8) : Color(hex: "374151"))
                .lineSpacing(4)
            
            // AI Insights
            VStack(alignment: .leading, spacing: 10) {
                ForEach(aiInsights, id: \.self) { insight in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(Color(hex: "10B981"))
                        
                        Text(insight)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    // MARK: - Metrics Grid
    private var metricsGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Workout Metrics")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                metricCard(icon: "clock.fill", label: "Duration", value: workout.formattedDuration, color: Color(hex: "3B82F6"))
                metricCard(icon: "flame.fill", label: "Calories", value: "\(Int(workout.calories)) kcal", color: Color(hex: "F59E0B"))
                metricCard(icon: "heart.fill", label: "Avg Heart Rate", value: workout.avgHeartRate > 0 ? "\(workout.avgHeartRate) bpm" : "N/A", color: Color(hex: "EF4444"))
                metricCard(icon: "heart.fill", label: "Max Heart Rate", value: workout.maxHeartRate > 0 ? "\(workout.maxHeartRate) bpm" : "N/A", color: Color(hex: "DC2626"))
            }
        }
    }
    
    private func metricCard(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                
                Text(value)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            }
            
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.03) : Color(hex: "F9FAFB"))
        )
    }
    
    // MARK: - Heart Rate Section
    private var heartRateSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Heart Rate Zone")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            
            HStack(spacing: 16) {
                // Heart Rate Zone Indicator
                ZStack {
                    Circle()
                        .stroke(heartRateZoneColor.opacity(0.2), lineWidth: 8)
                        .frame(width: 80, height: 80)
                    
                    Circle()
                        .trim(from: 0, to: heartRateZonePercentage)
                        .stroke(heartRateZoneColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .frame(width: 80, height: 80)
                        .rotationEffect(.degrees(-90))
                    
                    VStack(spacing: 0) {
                        Text(heartRateZoneName)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(heartRateZoneColor)
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    heartRateRow(label: "Average", value: "\(workout.avgHeartRate) bpm")
                    heartRateRow(label: "Maximum", value: workout.maxHeartRate > 0 ? "\(workout.maxHeartRate) bpm" : "N/A")
                    heartRateRow(label: "Zone", value: heartRateZoneDescription)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    private func heartRateRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
            
            Spacer()
            
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
        }
    }
    
    // MARK: - Performance Score Card
    private var performanceScoreCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Performance Score")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                
                Spacer()
                
                Text("\(performanceScore)/100")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(performanceColor)
            }
            
            // Score Bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(performanceColor.opacity(0.2))
                        .frame(height: 12)
                    
                    RoundedRectangle(cornerRadius: 6)
                        .fill(performanceColor)
                        .frame(width: geometry.size.width * CGFloat(performanceScore) / 100, height: 12)
                }
            }
            .frame(height: 12)
            
            Text(performanceFeedback)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
        )
    }
    
    // MARK: - Computed Properties
    private func displayWorkoutType(_ type: String) -> String {
        let lowered = type.lowercased()
        if lowered.contains("strength") || lowered.contains("functional") || lowered.contains("traditional") {
            return "Strength Training"
        }
        if lowered.contains("hiit") || lowered.contains("high intensity") {
            return "HIIT"
        }
        if lowered.contains("core") {
            return "Core Training"
        }
        return type.capitalized
    }
    
    private var workoutRating: String {
        let score = performanceScore
        if score >= 85 { return "Excellent" }
        if score >= 70 { return "Good" }
        if score >= 55 { return "Fair" }
        return "Light"
    }
    
    private var ratingColor: Color {
        let score = performanceScore
        if score >= 85 { return Color(hex: "10B981") }
        if score >= 70 { return Color(hex: "3B82F6") }
        if score >= 55 { return Color(hex: "F59E0B") }
        return Color(hex: "6B6B6B")
    }
    
    private var performanceScore: Int {
        var score = 50
        
        // Duration factor (30+ mins is good for strength)
        let durationMinutes = workout.duration / 60
        if durationMinutes >= 45 { score += 20 }
        else if durationMinutes >= 30 { score += 15 }
        else if durationMinutes >= 20 { score += 10 }
        else if durationMinutes >= 10 { score += 5 }
        
        // Calorie factor
        if workout.calories >= 300 { score += 15 }
        else if workout.calories >= 200 { score += 10 }
        else if workout.calories >= 100 { score += 5 }
        
        // Heart rate factor (indicates intensity)
        if workout.avgHeartRate >= 140 { score += 15 }
        else if workout.avgHeartRate >= 120 { score += 10 }
        else if workout.avgHeartRate >= 100 { score += 5 }
        
        return min(100, score)
    }
    
    private var performanceColor: Color {
        let score = performanceScore
        if score >= 80 { return Color(hex: "10B981") }
        if score >= 60 { return Color(hex: "3B82F6") }
        if score >= 40 { return Color(hex: "F59E0B") }
        return Color(hex: "6B6B6B")
    }
    
    private var performanceFeedback: String {
        let score = performanceScore
        if score >= 85 {
            return "Outstanding workout! You pushed hard and maintained great intensity throughout."
        }
        if score >= 70 {
            return "Solid workout! Good effort and duration. Keep up the consistency."
        }
        if score >= 55 {
            return "Decent session. Consider increasing duration or intensity next time."
        }
        return "Light workout logged. Good for recovery days or active rest."
    }
    
    private var aiAnalysisText: String {
        let durationMinutes = Int(workout.duration / 60)
        let type = displayWorkoutType(workout.workoutType)
        
        var analysis = "You completed a \(durationMinutes)-minute \(type.lowercased()) session"
        
        if workout.calories > 0 {
            analysis += ", burning approximately \(Int(workout.calories)) calories"
        }
        analysis += "."
        
        if workout.avgHeartRate > 0 {
            if workout.avgHeartRate >= 140 {
                analysis += " Your heart rate indicates high-intensity effort, which is great for building strength and burning fat."
            } else if workout.avgHeartRate >= 120 {
                analysis += " Your heart rate shows moderate intensity, ideal for muscle building and endurance."
            } else {
                analysis += " Your heart rate suggests a lighter intensity session, good for technique work or recovery."
            }
        }
        
        return analysis
    }
    
    private var aiInsights: [String] {
        var insights: [String] = []
        
        let durationMinutes = workout.duration / 60
        
        if durationMinutes >= 30 {
            insights.append("Good workout duration for muscle growth and strength gains")
        }
        
        if workout.calories >= 200 {
            insights.append("Solid calorie burn indicating effective effort")
        }
        
        if workout.avgHeartRate >= 120 && workout.avgHeartRate <= 160 {
            insights.append("Heart rate in optimal zone for strength training")
        }
        
        if insights.isEmpty {
            insights.append("Every workout counts toward your fitness goals")
        }
        
        return insights
    }
    
    // Heart Rate Zone Properties
    private var heartRateZoneName: String {
        guard workout.avgHeartRate > 0 else { return "N/A" }
        let hr = workout.avgHeartRate
        if hr >= 170 { return "Z5" }
        if hr >= 150 { return "Z4" }
        if hr >= 130 { return "Z3" }
        if hr >= 110 { return "Z2" }
        return "Z1"
    }
    
    private var heartRateZoneColor: Color {
        guard workout.avgHeartRate > 0 else { return Color(hex: "6B6B6B") }
        let hr = workout.avgHeartRate
        if hr >= 170 { return Color(hex: "EF4444") }
        if hr >= 150 { return Color(hex: "F59E0B") }
        if hr >= 130 { return Color(hex: "10B981") }
        if hr >= 110 { return Color(hex: "3B82F6") }
        return Color(hex: "8B5CF6")
    }
    
    private var heartRateZonePercentage: Double {
        guard workout.avgHeartRate > 0 else { return 0 }
        return min(1.0, Double(workout.avgHeartRate) / 200.0)
    }
    
    private var heartRateZoneDescription: String {
        guard workout.avgHeartRate > 0 else { return "No data" }
        let hr = workout.avgHeartRate
        if hr >= 170 { return "Maximum Effort" }
        if hr >= 150 { return "Hard Effort" }
        if hr >= 130 { return "Moderate Effort" }
        if hr >= 110 { return "Light Effort" }
        return "Very Light"
    }
}

#Preview {
    WorkoutView()
}
