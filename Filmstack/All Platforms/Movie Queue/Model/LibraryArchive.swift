//
//  Filmstack
//

import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The whole library as a JSON file, for moving it between devices,
/// simulators and accounts outside iCloud.
///
/// Every stored field of every movie is kept, including its id, so importing
/// a file into the library it came from recognizes the movies already there.
nonisolated struct LibraryArchive: Codable, Sendable {

    /// Bumped if the format changes in a way older apps can't read.
    static let currentVersion = 1

    var version = LibraryArchive.currentVersion
    var exportedAt: Date
    var movies: [Record]

    /// One movie, field for field.
    struct Record: Codable, Sendable, Equatable {
        var id: UUID
        var tmdbID: Int?
        var title: String
        var originalTitle: String?
        var releaseDate: Date?
        var releaseYear: Int?
        var overview: String?
        var posterPath: String?
        var backdropPath: String?
        var runtimeMinutes: Int?
        var genres: [String]
        var director: String?
        var cast: [String]
        var tmdbRating: Double?
        var moodTags: [String]
        var moodsTaggedAt: Date?
        var keywords: [String]
        var tagline: String?
        var certification: String?
        var originalLanguage: String?
        var countries: [String]
        var contextFetchedAt: Date?
        var watchProviders: [WatchProvider]
        var justWatchURLString: String?
        var watchProvidersUpdatedAt: Date?
        var imdbID: String?
        var letterboxdURLString: String?
        var userNotes: String
        var source: String?
        var streamingLocation: String?
        var userRating: Double?
        var statusRawValue: String
        var queuePosition: Int?
        var dateAdded: Date
        var dateWatched: Date?
        var createdAt: Date
        var updatedAt: Date
    }

    // MARK: - Encoding

    /// ISO 8601 with milliseconds, so timestamps compare the same after a
    /// round trip (plain `.iso8601` drops fractions of a second).
    private static let dateFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(dateFormat))
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = (try? dateFormat.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text)) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(text)")
        }
        return decoder
    }

    func data() throws -> Data {
        try Self.encoder().encode(self)
    }

    enum ReadError: LocalizedError {
        case newerVersion(Int)

        var errorDescription: String? {
            switch self {
            case .newerVersion:
                String(localized: "This library file was made by a newer version of Filmstack. Update the app to import it.")
            }
        }
    }

    init(exportedAt: Date, movies: [Record]) {
        self.exportedAt = exportedAt
        self.movies = movies
    }

    init(data: Data) throws {
        self = try Self.decoder().decode(LibraryArchive.self, from: data)
        guard version <= Self.currentVersion else { throw ReadError.newerVersion(version) }
    }

    // MARK: - Merging

    /// What's needed of a library movie to decide what an imported record
    /// does.
    struct Existing: Sendable {
        let id: UUID
        let tmdbID: Int?
        let statusRawValue: String
        let dateWatched: Date?
        let updatedAt: Date
    }

    enum Decision: Equatable {
        /// Not in the library: add it.
        case add
        /// The same movie (same id), changed more recently in the file:
        /// overwrite it with the file's version.
        case update
        /// Already in the library, as recent as the file's, or the same TMDB
        /// movie with the same status (and, for watched movies, watched
        /// within a few days).
        case skip
    }

    /// What importing `record` into a library holding `existing` should do.
    static func decision(for record: Record, existing: [Existing], calendar: Calendar = .current) -> Decision {
        if let same = existing.first(where: { $0.id == record.id }) {
            return record.updatedAt > same.updatedAt ? .update : .skip
        }
        guard let tmdbID = record.tmdbID else { return .add }
        let duplicate = existing.contains { movie in
            guard movie.tmdbID == tmdbID, movie.statusRawValue == record.statusRawValue else { return false }
            guard record.statusRawValue == MovieStatus.watched.rawValue else { return true }
            switch (movie.dateWatched, record.dateWatched) {
            case let (libraryDate?, fileDate?):
                return LetterboxdDiaryImport.isSameViewing(libraryDate, fileDate, calendar: calendar)
            case (nil, nil):
                return true
            default:
                return false
            }
        }
        return duplicate ? .skip : .add
    }

    struct Summary: Equatable {
        var added = 0
        var updated = 0
        var skipped = 0
    }
}

// MARK: - Library ↔ archive

extension LibraryArchive.Record {

    init(_ movie: Movie) {
        self.init(
            id: movie.id, tmdbID: movie.tmdbID, title: movie.title, originalTitle: movie.originalTitle,
            releaseDate: movie.releaseDate, releaseYear: movie.releaseYear, overview: movie.overview,
            posterPath: movie.posterPath, backdropPath: movie.backdropPath, runtimeMinutes: movie.runtimeMinutes,
            genres: movie.genres, director: movie.director, cast: movie.cast, tmdbRating: movie.tmdbRating,
            moodTags: movie.moodTags, moodsTaggedAt: movie.moodsTaggedAt, keywords: movie.keywords,
            tagline: movie.tagline, certification: movie.certification, originalLanguage: movie.originalLanguage,
            countries: movie.countries, contextFetchedAt: movie.contextFetchedAt,
            watchProviders: movie.watchProviders, justWatchURLString: movie.justWatchURLString,
            watchProvidersUpdatedAt: movie.watchProvidersUpdatedAt, imdbID: movie.imdbID,
            letterboxdURLString: movie.letterboxdURLString, userNotes: movie.userNotes, source: movie.source,
            streamingLocation: movie.streamingLocation, userRating: movie.userRating,
            statusRawValue: movie.statusRawValue, queuePosition: movie.queuePosition,
            dateAdded: movie.dateAdded, dateWatched: movie.dateWatched,
            createdAt: movie.createdAt, updatedAt: movie.updatedAt)
    }

    /// Copies every field onto `movie`, except the queue position, which the
    /// import assigns.
    func apply(to movie: Movie) {
        movie.id = id
        movie.tmdbID = tmdbID
        movie.title = title
        movie.originalTitle = originalTitle
        movie.releaseDate = releaseDate
        movie.releaseYear = releaseYear
        movie.overview = overview
        movie.posterPath = posterPath
        movie.backdropPath = backdropPath
        movie.runtimeMinutes = runtimeMinutes
        movie.genres = genres
        movie.director = director
        movie.cast = cast
        movie.tmdbRating = tmdbRating
        movie.moodTags = moodTags
        movie.moodsTaggedAt = moodsTaggedAt
        movie.keywords = keywords
        movie.tagline = tagline
        movie.certification = certification
        movie.originalLanguage = originalLanguage
        movie.countries = countries
        movie.contextFetchedAt = contextFetchedAt
        movie.watchProviders = watchProviders
        movie.justWatchURLString = justWatchURLString
        movie.watchProvidersUpdatedAt = watchProvidersUpdatedAt
        movie.imdbID = imdbID
        movie.letterboxdURLString = letterboxdURLString
        movie.userNotes = userNotes
        movie.source = source
        movie.streamingLocation = streamingLocation
        movie.userRating = userRating
        movie.statusRawValue = statusRawValue
        movie.dateAdded = dateAdded
        movie.dateWatched = dateWatched
        movie.createdAt = createdAt
        movie.updatedAt = updatedAt
    }
}

extension LibraryArchive {

    /// Everything in the library, queue in order first.
    @MainActor
    static func export(from context: ModelContext, now: Date = Date()) throws -> LibraryArchive {
        let movies = try context.fetch(FetchDescriptor<Movie>(sortBy: [SortDescriptor(\.dateAdded)]))
        let ordered = movies.sorted { lhs, rhs in
            switch (lhs.queuePosition, rhs.queuePosition) {
            case let (left?, right?): left < right
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): lhs.dateAdded < rhs.dateAdded
            }
        }
        return LibraryArchive(exportedAt: now, movies: ordered.map(Record.init))
    }

    /// Adds the file's movies to the library and updates those changed since.
    /// Imported queued movies go after the library's own queue, in the file's
    /// queue order, so importing into an empty library restores the queue.
    @MainActor
    func importMovies(into context: ModelContext, calendar: Calendar = .current) throws -> Summary {
        let library = try context.fetch(FetchDescriptor<Movie>())
        var existing = library.map {
            Existing(id: $0.id, tmdbID: $0.tmdbID, statusRawValue: $0.statusRawValue,
                     dateWatched: $0.dateWatched, updatedAt: $0.updatedAt)
        }
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var nextPosition = (MovieActions.queuedMovies(in: context).compactMap(\.queuePosition).max() ?? -1) + 1
        let queued = MovieStatus.queued.rawValue
        let fileQueue = movies.filter { $0.statusRawValue == queued }
            .sorted { ($0.queuePosition ?? .max) < ($1.queuePosition ?? .max) }
        let others = movies.filter { $0.statusRawValue != queued }

        var summary = Summary()
        var leftQueue = false
        for record in fileQueue + others {
            switch Self.decision(for: record, existing: existing, calendar: calendar) {
            case .skip:
                summary.skipped += 1
            case .update:
                guard let movie = byID[record.id] else { continue }
                let wasQueued = movie.statusRawValue == queued
                record.apply(to: movie)
                if record.statusRawValue != queued {
                    movie.queuePosition = nil
                    leftQueue = leftQueue || wasQueued
                } else if !wasQueued {
                    movie.queuePosition = nextPosition
                    nextPosition += 1
                }
                summary.updated += 1
            case .add:
                let movie = Movie(title: record.title)
                record.apply(to: movie)
                if record.statusRawValue == queued {
                    movie.queuePosition = nextPosition
                    nextPosition += 1
                } else {
                    movie.queuePosition = nil
                }
                context.insert(movie)
                existing.append(Existing(id: record.id, tmdbID: record.tmdbID,
                                         statusRawValue: record.statusRawValue,
                                         dateWatched: record.dateWatched, updatedAt: record.updatedAt))
                summary.added += 1
            }
        }
        // New movies were numbered on after the queue; only a movie leaving
        // it leaves a gap.
        if leftQueue { MovieActions.renumberQueue(in: context) }
        try context.save()
        return summary
    }
}

/// The library file for the system's save dialog.
nonisolated struct LibraryArchiveDocument: FileDocument {

    static let readableContentTypes: [UTType] = [.json]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
