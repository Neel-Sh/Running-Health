import Foundation
import CoreData

@MainActor
class AnalyticsService: ObservableObject {
    private let viewContext: NSManagedObjectContext
    
    @Published var isCalculating = false
    @Published var lastAnalysisDate: Date?
    
    /// Shared singleton instance
    static let shared = AnalyticsService()
    
    /// Convenience initializer using shared persistence
    convenience init() {
        self.init(context: PersistenceController.shared.container.viewContext)
    }
    
    init(context: NSManagedObjectContext) {
        self.viewContext = context
    }
    
    // MARK: - Health Analytics (Simplified for 4-tab app)
    func analyzeAndAdjustGoals() async {
        await MainActor.run {
            isCalculating = true
        }
        
        // Perform basic health data analysis
        await analyzeHealthTrends()
        
        await MainActor.run {
            isCalculating = false
            lastAnalysisDate = Date()
        }
    }
    
    private func analyzeHealthTrends() async {
        // Analyze health metrics trends
        await analyzeActivityTrends()
        await analyzeWorkoutTrends()
    }
    
    private func analyzeActivityTrends() async {
        let request: NSFetchRequest<HealthMetrics> = HealthMetrics.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \HealthMetrics.date, ascending: false)]
        request.fetchLimit = 30 // Last 30 days
        
        do {
            let metrics = try viewContext.fetch(request)
            
            // Calculate average activity levels
            let avgSteps = metrics.compactMap { $0.stepCount }.reduce(0, +) / Int32(metrics.count)
            let avgCalories = metrics.compactMap { $0.activeCalories }.reduce(0, +) / Double(metrics.count)
            let avgSleep = metrics.compactMap { $0.sleepHours }.reduce(0, +) / Double(metrics.count)
            
            print("Health Trends Analysis:")
            print("Average Steps: \(avgSteps)")
            print("Average Calories Burned: \(avgCalories)")
            print("Average Sleep Hours: \(avgSleep)")
            
        } catch {
            print("Error analyzing health trends: \(error)")
        }
    }
    
    private func analyzeWorkoutTrends() async {
        let request: NSFetchRequest<WorkoutLog> = WorkoutLog.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \WorkoutLog.timestamp, ascending: false)]
        request.fetchLimit = 20 // Last 20 workouts
        
        do {
            let workouts = try viewContext.fetch(request)
            
            // Calculate workout frequency and performance
            let workoutFrequency = workouts.count
            let avgDuration = workouts.compactMap { $0.duration }.reduce(0, +) / Double(workouts.count)
            let avgCalories = workouts.compactMap { $0.calories }.reduce(0, +) / Double(workouts.count)
            
            print("Workout Trends Analysis:")
            print("Recent Workouts: \(workoutFrequency)")
            print("Average Duration: \(avgDuration) minutes")
            print("Average Calories per Workout: \(avgCalories)")
            
        } catch {
            print("Error analyzing workout trends: \(error)")
        }
    }
    
    // MARK: - Health Insights
    func generateHealthInsights() async -> [AnalyticsInsight] {
        var insights: [AnalyticsInsight] = []
        
        // Activity insights
        if let activityInsight = await generateActivityInsight() {
            insights.append(activityInsight)
        }
        
        // Workout insights
        if let workoutInsight = await generateWorkoutInsight() {
            insights.append(workoutInsight)
        }
        
        return insights
    }
    
    private func generateActivityInsight() async -> AnalyticsInsight? {
        // Generate activity-based insights
        return AnalyticsInsight(
            title: "Activity Level",
            description: "Your activity levels have been consistent this week",
            category: "Activity",
            recommendation: "Try to increase daily steps by 500 for better health benefits"
        )
    }
    
    private func generateWorkoutInsight() async -> AnalyticsInsight? {
        // Generate workout-based insights
        return AnalyticsInsight(
            title: "Workout Frequency",
            description: "You've been maintaining a good workout schedule",
            category: "Fitness",
            recommendation: "Consider adding variety to your workout routine"
        )
    }
    
}

// MARK: - Analytics Insight Model
struct AnalyticsInsight {
    let title: String
    let description: String
    let category: String
    let recommendation: String
} 