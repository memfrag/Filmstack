//
//  Filmstack
//

import Foundation
import SwiftData

/// A try-before-you-configure mode, mainly so App Review can use the app
/// without a TMDB key.
///
/// Turning it on adds a bundled sample library (`DemoLibrary.json`) and
/// answers search, Browse and details from bundled data instead of TMDB
/// (`DemoMovieAPIClient`). The movies are invented and their posters and
/// backdrops are bundled, so nothing loads from TMDB. Turning it off removes the sample movies again,
/// leaving anything the user added themselves.
nonisolated enum DemoMode {

    /// Read with `@AppStorage` in views, so they update when it changes.
    static let activeKey = "filmstack.demoMode"
    /// The ids of the sample movies added, so leaving removes exactly those.
    static let movieIDsKey = "filmstack.demoMovieIDs"

    static var isActive: Bool {
        UserDefaults.standard.bool(forKey: activeKey)
    }
}

extension DemoMode {

    /// Adds the sample library and switches to the bundled data. Returns how
    /// many movies were added.
    @discardableResult
    static func start(in context: ModelContext, now: Date = Date()) throws -> Int {
        let library = try DemoLibrary.bundled()
        let records = library.libraryRecords(now: now)
        let summary = try LibraryArchive(exportedAt: now, movies: records).importMovies(into: context)
        UserDefaults.standard.set(records.map(\.id.uuidString), forKey: movieIDsKey)
        UserDefaults.standard.set(true, forKey: activeKey)
        DiscoverStore.shared.reset()
        return summary.added
    }

    /// Removes the sample movies and goes back to TMDB.
    static func end(in context: ModelContext) throws {
        let ids = Set((UserDefaults.standard.stringArray(forKey: movieIDsKey) ?? []).compactMap(UUID.init))
        if !ids.isEmpty {
            let movies = try context.fetch(FetchDescriptor<Movie>(predicate: #Predicate { ids.contains($0.id) }))
            movies.forEach(context.delete)
            MovieActions.renumberQueue(in: context)
            try context.save()
        }
        UserDefaults.standard.removeObject(forKey: movieIDsKey)
        UserDefaults.standard.set(false, forKey: activeKey)
        DiscoverStore.shared.reset()
    }
}
