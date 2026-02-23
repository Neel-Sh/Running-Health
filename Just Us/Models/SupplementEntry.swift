import Foundation
import CoreData

@objc(SupplementEntry)
public class SupplementEntry: NSManagedObject {
    @NSManaged public var id: UUID
    @NSManaged public var createdAt: Date
    @NSManaged public var name: String
    @NSManaged public var doseGrams: Double
    @NSManaged public var unit: String
    @NSManaged public var notes: String?

    override public func awakeFromInsert() {
        super.awakeFromInsert()
        self.id = UUID()
        self.createdAt = Date()
        self.name = ""
        self.doseGrams = 0.0
        self.unit = "g"
        self.notes = nil
    }
}

extension SupplementEntry {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<SupplementEntry> {
        return NSFetchRequest<SupplementEntry>(entityName: "SupplementEntry")
    }
}

extension SupplementEntry: Identifiable {}
