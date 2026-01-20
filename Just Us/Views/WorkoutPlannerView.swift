import SwiftUI

struct WorkoutPlannerView: View {
    @Environment(\.dismiss) private var dismiss
    // Use @ObservedObject for singletons to avoid EXC_BAD_ACCESS crashes
    @ObservedObject private var workoutService = WorkoutService.shared
    @ObservedObject private var exerciseDatabase = ExerciseDatabase.shared
    
    @State private var planName = ""
    @State private var selectedSplit: WorkoutSplitType = .push
    @State private var exercises: [WorkoutExercise] = []
    @State private var showingExercisePicker = false
    
    var editingTemplate: WorkoutTemplate?
    
    init(editingTemplate: WorkoutTemplate? = nil) {
        self.editingTemplate = editingTemplate
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        // Plan Info Section
                        planInfoSection
                        
                        // Exercises Section
                        exercisesSection
                        
                        // Add Exercise Button
                        addExerciseButton
                    }
                    .padding(20)
                    .padding(.bottom, 100)
                }
            }
            .navigationTitle(editingTemplate == nil ? "New Workout" : "Edit Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveTemplate()
                    }
                    .fontWeight(.semibold)
                    .disabled(planName.isEmpty || exercises.isEmpty)
                }
            }
            .sheet(isPresented: $showingExercisePicker) {
                ExerciseLibraryView(mode: .picker) { exercise in
                    addExercise(exercise)
                    showingExercisePicker = false
                }
            }
            .onAppear {
                if let template = editingTemplate {
                    planName = template.name
                    selectedSplit = template.splitType
                    exercises = template.exercises
                }
            }
        }
    }
    
    // MARK: - Plan Info Section
    private var planInfoSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Name
            VStack(alignment: .leading, spacing: 8) {
                Text("Workout Name")
                    .font(.headline)
                
                TextField("e.g., Push Day A", text: $planName)
                    .textFieldStyle(.roundedBorder)
            }
            
            // Split Type
            VStack(alignment: .leading, spacing: 12) {
                Text("Workout Type")
                    .font(.headline)
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(WorkoutSplitType.allCases, id: \.self) { split in
                            Button {
                                selectedSplit = split
                                if planName.isEmpty {
                                    planName = "\(split.rawValue) Day"
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: split.icon)
                                        .font(.caption)
                                    Text(split.rawValue)
                                        .font(.caption)
                                        .fontWeight(.medium)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(
                                    Capsule()
                                        .fill(selectedSplit == split ? split.color : split.color.opacity(0.15))
                                )
                                .foregroundColor(selectedSplit == split ? .white : split.color)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }
    
    // MARK: - Exercises Section
    private var exercisesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Exercises")
                    .font(.headline)
                
                Spacer()
                
                Text("\(exercises.count) total")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            if exercises.isEmpty {
                emptyExercisesState
            } else {
                VStack(spacing: 12) {
                    ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                        exerciseRow(exercise, index: index)
                    }
                    .onMove { from, to in
                        exercises.move(fromOffsets: from, toOffset: to)
                        reorderExercises()
                    }
                }
            }
        }
    }
    
    private var emptyExercisesState: some View {
        VStack(spacing: 12) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 32))
                .foregroundColor(.secondary.opacity(0.5))
            
            Text("No exercises added")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Text("Add exercises manually or use AI to generate")
                .font(.caption)
                .foregroundColor(.secondary.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }
    
    private func exerciseRow(_ exercise: WorkoutExercise, index: Int) -> some View {
        HStack(spacing: 12) {
            // Drag Handle
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundColor(.secondary)
            
            // Order Number
            Text("\(index + 1)")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(exercise.exercise.primaryMuscles.first?.color ?? .gray)
                .clipShape(Circle())
            
            // Exercise Info
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.exercise.name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                HStack(spacing: 8) {
                    Text("\(exercise.targetSets) sets")
                    Text("•")
                    Text("\(exercise.targetReps.lowerBound)-\(exercise.targetReps.upperBound) reps")
                    Text("•")
                    Text("\(exercise.restSeconds)s rest")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // Edit/Remove Buttons
            HStack(spacing: 8) {
                Button {
                    // Edit sets/reps
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Button {
                    removeExercise(at: index)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(.red.opacity(0.7))
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }
    
    // MARK: - Add Exercise Button
    private var addExerciseButton: some View {
        Button {
            showingExercisePicker = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                
                Text("Add Exercise")
                    .font(.subheadline)
                    .fontWeight(.medium)
            }
            .foregroundColor(.orange)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.3), lineWidth: 2)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.orange.opacity(0.05))
                    )
            )
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Actions
    private func addExercise(_ exercise: Exercise) {
        let workoutExercise = WorkoutExercise(
            exercise: exercise,
            targetSets: 3,
            targetReps: 8...12,
            targetRPE: 8,
            restSeconds: 90,
            order: exercises.count
        )
        exercises.append(workoutExercise)
    }
    
    private func removeExercise(at index: Int) {
        exercises.remove(at: index)
        reorderExercises()
    }
    
    private func reorderExercises() {
        for i in exercises.indices {
            exercises[i] = WorkoutExercise(
                id: exercises[i].id,
                exercise: exercises[i].exercise,
                sets: exercises[i].sets,
                targetSets: exercises[i].targetSets,
                targetReps: exercises[i].targetReps,
                targetRPE: exercises[i].targetRPE,
                restSeconds: exercises[i].restSeconds,
                notes: exercises[i].notes,
                supersetGroupId: exercises[i].supersetGroupId,
                order: i
            )
        }
    }
    
    private func saveTemplate() {
        let template = WorkoutTemplate(
            id: editingTemplate?.id ?? UUID(),
            name: planName,
            splitType: selectedSplit,
            exercises: exercises,
            estimatedDuration: TimeInterval(exercises.count * 10 * 60),
            difficulty: .intermediate,
            createdAt: editingTemplate?.createdAt ?? Date(),
            timesCompleted: editingTemplate?.timesCompleted ?? 0,
            isAIGenerated: false
        )
        
        if editingTemplate != nil {
            workoutService.updateTemplate(template)
        } else {
            workoutService.addTemplate(template)
        }
        
        dismiss()
    }
}

#Preview {
    WorkoutPlannerView()
}

