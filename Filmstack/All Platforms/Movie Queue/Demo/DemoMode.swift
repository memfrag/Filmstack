//
//  Filmstack
//

import Foundation
import SwiftData

/// A try-before-you-configure mode, mainly so App Review can use the app
/// without a TMDB key.
///
/// Turning it on fills a separate, local demo library (`MovieStore.demo`)
/// from the bundled sample data (`DemoLibrary.json`) and shows it instead of
/// the user's own library, which stays as it is and comes back when demo
/// mode is turned off. Search, Browse and details answer from bundled data
/// instead of TMDB (`DemoMovieAPIClient`). The movies are invented and their
/// posters and backdrops are bundled, so nothing loads from TMDB.
nonisolated enum DemoMode {

    /// Read with `@AppStorage` in views, so they update when it changes.
    static let activeKey = "filmstack.demoMode"
    /// Set by earlier builds, which added the sample movies to the user's own
    /// library: the ids of those movies, so they can be taken out again.
    static let legacyMovieIDsKey = "filmstack.demoMovieIDs"

    static var isActive: Bool {
        UserDefaults.standard.bool(forKey: activeKey)
    }
}

@MainActor
extension DemoMode {

    /// Fills the demo library with a fresh copy of the sample movies and
    /// switches to it. Returns how many movies were added.
    @discardableResult
    static func start(in demoContext: ModelContext = MovieStore.demo.mainContext, now: Date = Date()) throws -> Int {
        let library = try DemoLibrary.bundled()
        try demoContext.delete(model: Movie.self)
        let records = library.libraryRecords(now: now)
        let summary = try LibraryArchive(exportedAt: now, movies: records).importMovies(into: demoContext)
        try demoContext.save()
        UserDefaults.standard.set(true, forKey: activeKey)
        DiscoverStore.shared.reset()
        return summary.added
    }

    /// Switches back to the user's own library and empties the demo library.
    static func end(in demoContext: ModelContext = MovieStore.demo.mainContext) throws {
        try demoContext.delete(model: Movie.self)
        try demoContext.save()
        UserDefaults.standard.set(false, forKey: activeKey)
        DiscoverStore.shared.reset()
    }

    /// Run at launch. Takes sample movies that an earlier build added to the
    /// user's own library back out, and makes sure the demo library has its
    /// movies while demo mode is on.
    static func prepare(
        library: ModelContext = MovieStore.library.mainContext,
        demo: ModelContext = MovieStore.demo.mainContext
    ) throws {
        let defaults = UserDefaults.standard
        if let legacy = defaults.stringArray(forKey: legacyMovieIDsKey) {
            let ids = Set(legacy.compactMap(UUID.init))
            if !ids.isEmpty {
                let movies = try library.fetch(FetchDescriptor<Movie>(predicate: #Predicate { ids.contains($0.id) }))
                movies.forEach(library.delete)
                MovieActions.renumberQueue(in: library)
                try library.save()
            }
            defaults.removeObject(forKey: legacyMovieIDsKey)
        }
        if isActive, try demo.fetchCount(FetchDescriptor<Movie>()) == 0 {
            try start(in: demo)
        }
    }
}
