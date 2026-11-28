//
//  Filmstack
//

import Foundation
import SwiftData
import Testing
@testable import Filmstack

/// The bundled demo library and entering and leaving demo mode.
@MainActor
@Suite(.serialized)
struct DemoModeTests {

    @Test func bundledLibraryIsInventedWithBundledArt() throws {
        let library = try DemoLibrary.bundled()
        #expect(library.library.count > 30)
        #expect(library.library.contains { $0.statusRawValue == MovieStatus.queued.rawValue })
        #expect(library.library.contains { $0.statusRawValue == MovieStatus.watched.rawValue })
        for record in library.library + library.catalog {
            #expect(DemoLibrary.isDemoMovie(tmdbID: record.tmdbID), "\(record.title)")
            #expect(record.imdbID == nil && record.justWatchURLString == nil && record.watchProviders.isEmpty)
            #expect(record.userNotes.isEmpty)
            #expect(record.letterboxdURLString == nil)
            #expect(TMDBImage.posterURL(path: record.posterPath, size: .detail)?.isFileURL == true, "\(record.title)")
            #expect(TMDBImage.backdropURL(path: record.backdropPath)?.isFileURL == true, "\(record.title)")
        }
    }

    @Test func datesMoveUpToNowAndUpcomingMoviesPremiereLater() throws {
        let library = try DemoLibrary.bundled()
        let now = library.referenceDate.addingTimeInterval(400 * 86_400)
        let records = library.libraryRecords(now: now)
        #expect(records.allSatisfy { $0.dateAdded <= now && ($0.dateWatched ?? now) <= now })
        let upcoming = records.filter { library.upcomingDayOffsets[$0.id.uuidString] != nil }
        #expect(!upcoming.isEmpty)
        #expect(upcoming.allSatisfy { ($0.releaseDate ?? .distantPast) > now })
    }

    private func makeContext() throws -> ModelContext {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: Movie.self, configurations: configuration))
    }

    private func withDemoFlagRestored(_ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let wasActive = defaults.bool(forKey: DemoMode.activeKey)
        defer { defaults.set(wasActive, forKey: DemoMode.activeKey) }
        try body()
    }

    @Test func demoLibraryIsSeparateFromTheUsersLibrary() throws {
        try withDemoFlagRestored {
            let library = try makeContext()
            library.insert(Movie(title: "My Own Movie"))
            try library.save()
            let demo = try makeContext()

            let added = try DemoMode.start(in: demo)
            #expect(DemoMode.isActive)
            #expect(added > 30)
            #expect(try demo.fetchCount(FetchDescriptor<Movie>()) == added)
            #expect(try library.fetch(FetchDescriptor<Movie>()).map(\.title) == ["My Own Movie"])

            // Starting again gives a fresh copy rather than a second one.
            #expect(try DemoMode.start(in: demo) == added)
            #expect(try demo.fetchCount(FetchDescriptor<Movie>()) == added)

            try DemoMode.end(in: demo)
            #expect(!DemoMode.isActive)
            #expect(try demo.fetchCount(FetchDescriptor<Movie>()) == 0)
            #expect(try library.fetch(FetchDescriptor<Movie>()).map(\.title) == ["My Own Movie"])
        }
    }

    @Test func prepareRemovesSampleMoviesAnEarlierBuildAddedToTheLibrary() throws {
        try withDemoFlagRestored {
            let defaults = UserDefaults.standard
            defer { defaults.removeObject(forKey: DemoMode.legacyMovieIDsKey) }
            let library = try makeContext()
            let own = Movie(title: "My Own Movie")
            let sample = Movie(title: "The Lantern Keepers")
            library.insert(own)
            library.insert(sample)
            try library.save()
            defaults.set([sample.id.uuidString], forKey: DemoMode.legacyMovieIDsKey)
            defaults.set(true, forKey: DemoMode.activeKey)
            let demo = try makeContext()

            try DemoMode.prepare(library: library, demo: demo)

            #expect(try library.fetch(FetchDescriptor<Movie>()).map(\.title) == ["My Own Movie"])
            #expect(defaults.stringArray(forKey: DemoMode.legacyMovieIDsKey) == nil)
            // Still in demo mode, so the demo library gets its movies.
            #expect(try demo.fetchCount(FetchDescriptor<Movie>()) > 30)
        }
    }

    @Test func demoClientAnswersFromBundledData() async throws {
        let client = DemoMovieAPIClient()
        let results = try await client.searchMovies(query: "the")
        #expect(!results.isEmpty)
        let details = try await client.fetchMovieDetails(tmdbID: results[0].tmdbID, region: nil)
        #expect(details.title == results[0].title)
        for list in DiscoverList.allCases {
            #expect(try await !client.fetchDiscover(list: list, region: nil).isEmpty)
        }
    }
}
