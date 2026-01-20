import SwiftUI
import CoreData

/// Full run history view with physiological insights for each run.
struct AllRunsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.managedObjectContext) private var viewContext

    @ObservedObject var advancedService: AdvancedRunningService
    @ObservedObject var featuresService: RunningFeaturesService
    @StateObject private var coachingService = RunGoalCoachingService.shared
    @StateObject private var physiologicalEngine = PhysiologicalCoachingEngine.shared

    @FetchRequest(
        sortDescriptors: [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)],
        predicate: NSPredicate(format: "workoutType CONTAINS[c] %@", "run")
    ) private var runLogs: FetchedResults<WorkoutLog>

    @State private var query: String = ""
    @State private var selectedRun: AdvancedRunData?
    @State private var isBuilding = false

    private var filteredRuns: [WorkoutLog] {
        let all = Array(runLogs)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }

        return all.filter { log in
            let date = log.timestamp.formatted(date: .abbreviated, time: .shortened)
            let distance = log.formattedDistance
            let pace = log.formattedPace
            let hr = log.avgHeartRate > 0 ? "\(Int(log.avgHeartRate))" : ""
            return date.localizedCaseInsensitiveContains(q) ||
                distance.localizedCaseInsensitiveContains(q) ||
                pace.localizedCaseInsensitiveContains(q) ||
                hr.localizedCaseInsensitiveContains(q)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.05) : Color.white)
            .shadow(color: colorScheme == .dark ? .clear : .black.opacity(0.04), radius: 12, x: 0, y: 4)
    }

    private let accentColor = Color(hex: "10B981")
    private let warningColor = Color(hex: "F59E0B")
    private let heartRed = Color(hex: "EF4444")

    var body: some View {
        NavigationStack {
            ZStack {
                (colorScheme == .dark ? Color(hex: "0A0A0B") : Color(hex: "F5F5F7"))
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        headerCard

                        if filteredRuns.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredRuns) { run in
                                    runRowCard(run)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }

                if isBuilding {
                    Color.black.opacity(0.25)
                        .ignoresSafeArea()
                    ProgressView("Loading run…")
                        .tint(accentColor)
                        .padding(16)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .navigationTitle("All Runs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(accentColor)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search date, distance, pace, HR")
        .sheet(item: $selectedRun) { run in
            AdvancedRunDetailView(run: run, service: advancedService, featuresService: featuresService)
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Run History")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                    Text("\(filteredRuns.count) runs")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                }
                Spacer()
                Image(systemName: "calendar")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(accentColor)
                    .padding(10)
                    .background(accentColor.opacity(colorScheme == .dark ? 0.16 : 0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            
            // Goal context if active
            if let goal = coachingService.activeGoal {
                HStack(spacing: 10) {
                    Image(systemName: "target")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accentColor)
                    
                    Text("Training for \(goal.goalType.displayName) in \(goal.formattedTargetTime)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.7) : Color(hex: "4B5563"))
                    
                    Spacer()
                    
                    // Runs on track count
                    let onTrackCount = countOnTrackRuns()
                    Text("\(onTrackCount) on track")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(accentColor)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accentColor.opacity(0.08))
                )
            }

            Text("Each run shows heart rate-based intensity and whether it contributed to your goal.")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))
        }
        .padding(18)
        .background(cardBackground)
    }
    
    private func countOnTrackRuns() -> Int {
        let zones = UserProfileManager.shared.getHeartRateZones()
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        return filteredRuns.filter { log in
            guard log.avgHeartRate > 0 else { return false }
            let zone = zones.zoneFor(heartRate: Int(log.avgHeartRate))
            
            if aerobicStatus == .needsDevelopment || aerobicStatus == .developing {
                return zone <= 2
            } else {
                return zone <= 4
            }
        }.count
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "figure.run")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.25) : Color(hex: "D1D5DB"))
            Text(query.isEmpty ? "No runs yet" : "No matches")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
            Text(query.isEmpty ? "When you record runs, they’ll show up here." : "Try searching for a different date, distance, or pace.")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(cardBackground)
    }

    private func runRowCard(_ log: WorkoutLog) -> some View {
        let insight = getPhysiologicalInsight(for: log)
        
        return Button {
            Task {
                isBuilding = true
                let adv = await advancedService.buildAdvancedRunData(from: log)
                isBuilding = false
                selectedRun = adv
            }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    // Physiological status indicator
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(hex: insight.statusColor).opacity(0.12))
                            .frame(width: 52, height: 52)
                        Image(systemName: insight.statusIcon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(Color(hex: insight.statusColor))
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(log.formattedDistance)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(colorScheme == .dark ? .white : Color(hex: "1A1A1A"))
                            
                            // Physiological intensity badge
                            Text(insight.intensityLabel)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(Color(hex: insight.statusColor))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(Color(hex: insight.statusColor).opacity(0.15))
                                )

                            if log.route != nil {
                                Image(systemName: "map.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(accentColor)
                            }
                        }

                        // HR-first metrics
                        HStack(spacing: 8) {
                            if log.avgHeartRate > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(heartRed)
                                    Text("\(Int(log.avgHeartRate)) bpm")
                                }
                                Text("•")
                            }
                            Text(log.formattedDuration)
                            Text("•")
                            Text(log.formattedPace)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(colorScheme == .dark ? .white.opacity(0.5) : Color(hex: "6B6B6B"))
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        Text(log.timestamp.formatted(date: .abbreviated, time: .omitted))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.45) : Color(hex: "9CA3AF"))

                        // Goal contribution indicator
                        if insight.contributesToGoal {
                            HStack(spacing: 3) {
                                Image(systemName: "target")
                                    .font(.system(size: 9))
                                Text("On track")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundColor(accentColor)
                        }
                    }
                }
                .padding(16)
                
                // Coaching insight row
                if let coachingInsight = insight.coachingInsight {
                    HStack(spacing: 8) {
                        Image(systemName: insight.insightIcon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Color(hex: insight.insightColor))
                        
                        Text(coachingInsight)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(colorScheme == .dark ? .white.opacity(0.6) : Color(hex: "6B6B6B"))
                            .lineLimit(1)
                        
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .padding(.top, -4)
                }
            }
            .background(cardBackground)
        }
        .buttonStyle(.plain)
        .disabled(isBuilding)
        .opacity(isBuilding ? 0.6 : 1)
    }
    
    // MARK: - Physiological Insight
    
    private struct RunInsight {
        let intensityLabel: String
        let statusColor: String
        let statusIcon: String
        let contributesToGoal: Bool
        let coachingInsight: String?
        let insightIcon: String
        let insightColor: String
    }
    
    private func getPhysiologicalInsight(for log: WorkoutLog) -> RunInsight {
        let zones = UserProfileManager.shared.getHeartRateZones()
        let aerobicStatus = physiologicalEngine.aerobicBaseStatus
        
        func zoneDisplayName(_ zone: Int) -> String {
            switch zone {
            case 1: return "Recovery"
            case 2: return "Aerobic Base"
            case 3: return "Tempo"
            case 4: return "Threshold"
            case 5: return "VO2 Max"
            default: return "Unknown"
            }
        }
        
        func zoneDisplayColor(_ zone: Int) -> String {
            switch zone {
            case 1: return "6EE7B7"
            case 2: return "34D399"
            case 3: return "FBBF24"
            case 4: return "F97316"
            case 5: return "EF4444"
            default: return "9CA3AF"
            }
        }
        
        func zoneIcon(_ zone: Int) -> String {
            switch zone {
            case 1: return "leaf.fill"
            case 2: return "heart.fill"
            case 3: return "bolt.fill"
            case 4: return "flame.fill"
            case 5: return "bolt.heart.fill"
            default: return "waveform.path.ecg"
            }
        }
        
        let zone: Int?
        let intensity: String
        let statusColor: String
        let statusIcon: String
        
        if log.avgHeartRate > 0 {
            let z = zones.zoneFor(heartRate: Int(log.avgHeartRate))
            zone = z
            intensity = zoneDisplayName(z)
            statusColor = zoneDisplayColor(z)
            statusIcon = zoneIcon(z)
        } else {
            zone = nil
            intensity = "No HR"
            statusColor = "6B7280"
            statusIcon = "waveform.path.ecg"
        }
        
        // Determine goal contribution
        var contributesToGoal = false
        var coachingInsight: String? = nil
        var insightIcon = "info.circle.fill"
        var insightColor = "6B7280"
        
        if let goal = coachingService.activeGoal {
            if aerobicStatus == .needsDevelopment || aerobicStatus == .developing {
                if let z = zone, z <= 2 {
                    contributesToGoal = true
                    coachingInsight = "Good aerobic work toward \(goal.formattedTargetTime)"
                    insightIcon = "checkmark.circle.fill"
                    insightColor = "10B981"
                } else if let z = zone, z >= 4 {
                    coachingInsight = "HR was high—slowing down builds base faster"
                    insightIcon = "arrow.down.circle.fill"
                    insightColor = "F59E0B"
                } else if let z = zone, z == 3 {
                    contributesToGoal = true
                    coachingInsight = "Moderate effort—aim for easier runs mostly"
                    insightIcon = "info.circle.fill"
                    insightColor = "3B82F6"
                }
            } else {
                if let z = zone {
                    contributesToGoal = true
                    switch z {
                    case 1, 2:
                        coachingInsight = "Maintaining aerobic base"
                        insightIcon = "checkmark.circle.fill"
                        insightColor = "10B981"
                    case 3:
                        coachingInsight = "Tempo work building fitness"
                        insightIcon = "bolt.fill"
                        insightColor = "FBBF24"
                    case 4:
                        coachingInsight = "Quality threshold work"
                        insightIcon = "flame.fill"
                        insightColor = "F97316"
                    default:
                        coachingInsight = "High intensity—ensure recovery follows"
                        insightIcon = "bolt.heart.fill"
                        insightColor = "EF4444"
                    }
                }
            }
        } else if let z = zone {
            if z <= 2 {
                coachingInsight = "Good aerobic effort"
                insightIcon = "checkmark.circle.fill"
                insightColor = "10B981"
            } else if z == 3 {
                coachingInsight = "Moderate to hard effort"
                insightIcon = "bolt.fill"
                insightColor = "FBBF24"
            } else {
                coachingInsight = "High intensity effort"
                insightIcon = "flame.fill"
                insightColor = "EF4444"
            }
        }
        
        return RunInsight(
            intensityLabel: intensity,
            statusColor: statusColor,
            statusIcon: statusIcon,
            contributesToGoal: contributesToGoal,
            coachingInsight: coachingInsight,
            insightIcon: insightIcon,
            insightColor: insightColor
        )
    }
}


