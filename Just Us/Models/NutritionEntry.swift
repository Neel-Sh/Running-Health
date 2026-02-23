import Foundation
import CoreData

@objc(NutritionEntry)
public class NutritionEntry: NSManagedObject {
    @NSManaged public var id: UUID
    @NSManaged public var createdAt: Date
    @NSManaged public var name: String
    @NSManaged public var serving: String?
    @NSManaged public var calories: Double
    @NSManaged public var protein: Double
    @NSManaged public var carbs: Double
    @NSManaged public var fat: Double
    @NSManaged public var fiber: Double
    @NSManaged public var sugar: Double
    @NSManaged public var sodium: Double
    @NSManaged public var mealType: String
    @NSManaged public var source: String
    @NSManaged public var confidence: Double
    @NSManaged public var notes: String?

    override public func awakeFromInsert() {
        super.awakeFromInsert()
        self.id = UUID()
        self.createdAt = Date()
        self.name = ""
        self.serving = nil
        self.calories = 0.0
        self.protein = 0.0
        self.carbs = 0.0
        self.fat = 0.0
        self.fiber = 0.0
        self.sugar = 0.0
        self.sodium = 0.0
        self.mealType = "snack"
        self.source = "manual"
        self.confidence = 0.0
        self.notes = nil
    }
}

extension NutritionEntry {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<NutritionEntry> {
        return NSFetchRequest<NutritionEntry>(entityName: "NutritionEntry")
    }
}

extension NutritionEntry: Identifiable {}

extension NutritionEntry {
    var displayName: String {
        name.isEmpty ? "Food" : name
    }

    var mealLabel: String {
        mealType.isEmpty ? "Snack" : mealType.capitalized
    }
}
