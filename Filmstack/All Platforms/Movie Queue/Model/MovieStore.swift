//
//  Filmstack
//

import Foundation
import SwiftData

/// Central place to construct the SwiftData stack for movies.
enum MovieStore {

    /// All persisted model types.
    static let schema = Schema([Movie.self])

    /// The user's library, synced with iCloud.
    @MainActor
    static let library: ModelContainer = makeContainer()

    /// The sample library shown in demo mode. It's a separate, local store
    /// that never syncs, so the user's own library is left alone (and hidden)
    /// while demo mode is on.
    @MainActor
    static let demo: ModelContainer = makeDemoContainer()

    /// The container to show: the demo library while demo mode is on.
    @MainActor
    static func current(demo isDemo: Bool) -> ModelContainer {
        isDemo ? demo : library
    }

    @MainActor
    private static func makeContainer() -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Failed to create Movie ModelContainer: \(error)")
        }
    }

    @MainActor
    private static func makeDemoContainer() -> ModelContainer {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(
            "Demo",
            schema: schema,
            url: folder.appending(path: "Demo.store"),
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Failed to create demo ModelContainer: \(error)")
        }
    }

    #if DEBUG
    /// An in-memory container pre-populated with sample movies, for previews.
    @MainActor
    static var previewContainer: ModelContainer = {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        do {
            let container = try ModelContainer(for: schema, configurations: configuration)
            SampleMovies.seed(into: container.mainContext)
            return container
        } catch {
            fatalError("Failed to create preview ModelContainer: \(error)")
        }
    }()
    #endif
}
