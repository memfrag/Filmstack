//
//  Filmstack
//

import Foundation
import SwiftData
import Testing
@testable import Filmstack

/// The library file: what importing each movie does, the JSON round trip, and
/// importing into a real (in-memory) store.
@MainActor
struct LibraryArchiveTests {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func record(_ title: String, id: UUID = UUID(), tmdbID: Int? = nil, status: MovieStatus = .queued,
                        position: Int? = nil, watched: Date? = nil, updated: Date? = nil) -> LibraryArchive.Record {
        let movie = Movie(title: title, tmdbID: tmdbID, genres: ["Drama"],
                          watchProviders: [WatchProvider(name: "Netflix", access: .stream)],
                          status: status, queuePosition: position, dateAdded: date(2025, 12, 1),
                          dateWatched: watched)
        movie.id = id
        // Whole seconds: the file keeps milliseconds, `Date()` has more.
        movie.createdAt = date(2025, 12, 1)
        movie.updatedAt = updated ?? date(2026, 1, 1)
        return LibraryArchive.Record(movie)
    }

    private func existing(_ record: LibraryArchive.Record, updated: Date? = nil) -> LibraryArchive.Existing {
        LibraryArchive.Existing(id: record.id, tmdbID: record.tmdbID, statusRawValue: record.statusRawValue,
                                dateWatched: record.dateWatched, updatedAt: updated ?? record.updatedAt)
    }

    // MARK: - Decisions

    @Test func newMovieIsAdded() {
        let decision = LibraryArchive.decision(for: record("Heat", tmdbID: 949), existing: [], calendar: calendar)
        #expect(decision == .add)
    }

    @Test func sameIDIsUpdatedOnlyWhenTheFileIsNewer() {
        let id = UUID()
        let library = existing(record("Heat", id: id, updated: date(2026, 3, 1)))
        let newer = record("Heat", id: id, updated: date(2026, 4, 1))
        let older = record("Heat", id: id, updated: date(2026, 2, 1))
        let same = record("Heat", id: id, updated: date(2026, 3, 1))

        #expect(LibraryArchive.decision(for: newer, existing: [library], calendar: calendar) == .update)
        #expect(LibraryArchive.decision(for: older, existing: [library], calendar: calendar) == .skip)
        #expect(LibraryArchive.decision(for: same, existing: [library], calendar: calendar) == .skip)
    }

    @Test func sameTMDBMovieWithSameStatusIsSkipped() {
        let library = existing(record("Heat", tmdbID: 949, status: .queued))
        let queued = record("Heat", tmdbID: 949, status: .queued)
        let maybeLater = record("Heat", tmdbID: 949, status: .maybeLater)

        #expect(LibraryArchive.decision(for: queued, existing: [library], calendar: calendar) == .skip)
        #expect(LibraryArchive.decision(for: maybeLater, existing: [library], calendar: calendar) == .add)
    }

    @Test func rewatchesAreKeptButTheSameViewingIsSkipped() {
        let library = existing(record("Heat", tmdbID: 949, status: .watched, watched: date(2025, 6, 10)))
        let sameViewing = record("Heat", tmdbID: 949, status: .watched, watched: date(2025, 6, 12))
        let rewatch = record("Heat", tmdbID: 949, status: .watched, watched: date(2026, 2, 1))

        #expect(LibraryArchive.decision(for: sameViewing, existing: [library], calendar: calendar) == .skip)
        #expect(LibraryArchive.decision(for: rewatch, existing: [library], calendar: calendar) == .add)
    }

    @Test func moviesWithoutTMDBIDAreOnlyMatchedByID() {
        let library = existing(record("Home Video"))
        #expect(LibraryArchive.decision(for: record("Home Video"), existing: [library], calendar: calendar) == .add)
    }

    // MARK: - File

    @Test func roundTripsThroughJSON() throws {
        let archive = LibraryArchive(exportedAt: date(2026, 11, 28),
                                     movies: [record("Heat", tmdbID: 949, status: .watched, watched: date(2025, 6, 10)),
                                              record("Ran", tmdbID: 11645, position: 0)])
        let decoded = try LibraryArchive(data: archive.data())

        #expect(decoded.version == LibraryArchive.currentVersion)
        #expect(decoded.exportedAt == archive.exportedAt)
        #expect(decoded.movies == archive.movies)
    }

    @Test func refusesFilesFromANewerVersion() throws {
        var archive = LibraryArchive(exportedAt: date(2026, 11, 28), movies: [])
        archive.version = LibraryArchive.currentVersion + 1
        #expect(throws: LibraryArchive.ReadError.self) { try LibraryArchive(data: archive.data()) }
    }

    // MARK: - Importing

    private func makeContext() throws -> ModelContext {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: Movie.self, configurations: configuration))
    }

    @Test func importingIntoAnEmptyLibraryRestoresTheQueueOrder() throws {
        let context = try makeContext()
        let archive = LibraryArchive(exportedAt: date(2026, 11, 28), movies: [
            record("Third", tmdbID: 3, position: 2),
            record("Watched", tmdbID: 4, status: .watched, watched: date(2026, 1, 5)),
            record("First", tmdbID: 1, position: 0),
            record("Second", tmdbID: 2, position: 1),
        ])

        let summary = try archive.importMovies(into: context, calendar: calendar)

        #expect(summary == LibraryArchive.Summary(added: 4, updated: 0, skipped: 0))
        #expect(MovieActions.queuedMovies(in: context).map(\.title) == ["First", "Second", "Third"])
        let watched = try context.fetch(FetchDescriptor<Movie>()).first { $0.title == "Watched" }
        #expect(watched?.queuePosition == nil)
        #expect(watched?.watchProviders.first?.name == "Netflix")
    }

    @Test func importingTheSameFileTwiceAddsNothing() throws {
        let context = try makeContext()
        let archive = LibraryArchive(exportedAt: date(2026, 11, 28),
                                     movies: [record("First", tmdbID: 1, position: 0),
                                              record("Second", tmdbID: 2, position: 1)])

        _ = try archive.importMovies(into: context, calendar: calendar)
        let again = try archive.importMovies(into: context, calendar: calendar)

        #expect(again == LibraryArchive.Summary(added: 0, updated: 0, skipped: 2))
        #expect(try context.fetchCount(FetchDescriptor<Movie>()) == 2)
    }

    @Test func importedQueueGoesAfterTheLibrarysQueue() throws {
        let context = try makeContext()
        MovieActions.add(Movie(title: "Mine", tmdbID: 100), in: context)
        let archive = LibraryArchive(exportedAt: date(2026, 11, 28),
                                     movies: [record("Theirs", tmdbID: 200, position: 0)])

        _ = try archive.importMovies(into: context, calendar: calendar)

        #expect(MovieActions.queuedMovies(in: context).map(\.title) == ["Mine", "Theirs"])
    }

    @Test func exportPutsTheQueueFirstInOrder() throws {
        let context = try makeContext()
        MovieActions.add(Movie(title: "Seen", tmdbID: 9, status: .watched), in: context)
        MovieActions.add(Movie(title: "A", tmdbID: 1), in: context)
        MovieActions.add(Movie(title: "B", tmdbID: 2), in: context)

        let archive = try LibraryArchive.export(from: context, now: date(2026, 11, 28))

        #expect(archive.movies.map(\.title) == ["A", "B", "Seen"])
    }
}
