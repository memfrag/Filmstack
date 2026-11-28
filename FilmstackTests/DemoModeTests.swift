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

    @Test func leavingRemovesOnlyTheSampleMovies() throws {
        let defaults = UserDefaults.standard
        let wasActive = defaults.bool(forKey: DemoMode.activeKey)
        defer { defaults.set(wasActive, forKey: DemoMode.activeKey) }

        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: Movie.self, configurations: configuration))
        let own = Movie(title: "My Own Movie")
        context.insert(own)
        try context.save()

        let added = try DemoMode.start(in: context)
        #expect(DemoMode.isActive)
        #expect(try context.fetchCount(FetchDescriptor<Movie>()) == added + 1)

        try DemoMode.end(in: context)
        #expect(!DemoMode.isActive)
        let remaining = try context.fetch(FetchDescriptor<Movie>())
        #expect(remaining.map(\.title) == ["My Own Movie"])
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
