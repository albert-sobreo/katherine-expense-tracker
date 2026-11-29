import Foundation
import SwiftData
import CoreData
import Observation

/// The one data store, shared by the app's windows and by Siri and Shortcuts. Their actions run
/// inside the app, so an entry Siri logs shows up at once if the app is open.
/// Stored on device and synced through the iCloud container in KatherineExpenseTracker.entitlements.
@MainActor
enum AppData {
    static let container: ModelContainer = {
        let schema = Schema([Person.self, Account.self, Entry.self, SpendCategory.self, Recurring.self])
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
        #if DEBUG
        pushSchemaToCloudKitDevelopment(configuration)
        #endif
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Could not create the data store: \(error)")
        }
    }()

    #if DEBUG
    /// Bump after changing a model, so the next debug run pushes the new schema.
    private static let schemaVersion = 3
    private static let schemaVersionKey = "cloudKitSchemaPushed"

    /// Debug builds only: writes every model and field to CloudKit's Development schema at launch, so new fields
    /// show up in CloudKit Console (ready for Deploy Schema Changes) without waiting for records to sync.
    /// Runs once per `schemaVersion`. Apple's documented way to do this with SwiftData.
    private static func pushSchemaToCloudKitDevelopment(_ configuration: ModelConfiguration) {
        guard UserDefaults.standard.integer(forKey: schemaVersionKey) < schemaVersion,
              let bundleID = Bundle.main.bundleIdentifier else { return }
        do {
            try autoreleasepool {
                let description = NSPersistentStoreDescription(url: configuration.url)
                description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: "iCloud.\(bundleID)")
                description.shouldAddStoreAsynchronously = false
                guard let model = NSManagedObjectModel.makeManagedObjectModel(
                    for: [Person.self, Account.self, Entry.self, SpendCategory.self, Recurring.self]) else { return }
                let container = NSPersistentCloudKitContainer(name: "Kuarta", managedObjectModel: model)
                container.persistentStoreDescriptions = [description]
                var loadError: Error?
                container.loadPersistentStores { _, error in loadError = error }
                if let loadError { throw loadError }
                try container.initializeCloudKitSchema()
                // Let go of the store so SwiftData can open it next.
                if let store = container.persistentStoreCoordinator.persistentStores.first {
                    try container.persistentStoreCoordinator.remove(store)
                }
            }
            UserDefaults.standard.set(schemaVersion, forKey: schemaVersionKey)
            print("CloudKit schema pushed to Development (version \(schemaVersion)).")
        } catch {
            print("CloudKit schema push failed: \(error)")
        }
    }
    #endif
}

/// Lets the "New Entry" shortcut open the entry screen. ContentView watches it.
@MainActor @Observable
final class IntentRouter {
    static let shared = IntentRouter()
    var wantsNewEntry = false
}
