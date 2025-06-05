//
//  Just_UsApp.swift
//  Just Us
//
//  Created by Neel Sharma on 6/5/25.
//

import SwiftUI

@main
struct Just_UsApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
