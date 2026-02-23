//
//  Persistence.swift
//  Shared Pace
//
//  Created by Neel Sharma on 6/5/25.
//

import CoreData

struct PersistenceController {
    static let shared = PersistenceController()

    @MainActor
    static let preview: PersistenceController = {
        let result = PersistenceController(inMemory: true)
        let viewContext = result.container.viewContext
        for _ in 0..<10 {
            let newItem = Item(context: viewContext)
            newItem.timestamp = Date()
        }
        do {
            try viewContext.save()
        } catch {
            // Handle the error gracefully instead of crashing
            print("❌ Preview Core Data save error: \(error)")
            // Clear the context to prevent data inconsistency
            viewContext.rollback()
        }
        return result
    }()

    let container: NSPersistentContainer

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Just_Us")
        if inMemory {
            // Safe unwrapping instead of force unwrapping
            container.persistentStoreDescriptions.first?.url = URL(fileURLWithPath: "/dev/null")
        }
        if let description = container.persistentStoreDescriptions.first {
            description.shouldMigrateStoreAutomatically = true
            description.shouldInferMappingModelAutomatically = true
        }
        container.loadPersistentStores(completionHandler: { (storeDescription, error) in
            if let error = error as NSError? {
                // Handle the error gracefully instead of crashing the app
                print("❌ Core Data error: \(error.localizedDescription)")
                print("📝 Error details: \(error.userInfo)")
                
                // Log specific error scenarios for debugging
                if error.code == NSPersistentStoreIncompatibleVersionHashError {
                    print("💡 Database schema migration required")
                } else if error.code == NSFileReadNoPermissionError {
                    print("💡 Database file permission issue")
                } else if error.code == NSFileReadNoSuchFileError {
                    print("💡 Database file not found")
                }
                
                // Since this app primarily uses Firestore, Core Data failure shouldn't be fatal
                // The app can continue to function without local Core Data storage
                print("ℹ️ App will continue without Core Data persistence")
            }
        })
        container.viewContext.automaticallyMergesChangesFromParent = true
    }
}
