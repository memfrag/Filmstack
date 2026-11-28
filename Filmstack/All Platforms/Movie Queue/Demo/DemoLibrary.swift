//
//  Filmstack
//

import Foundation

/// The bundled sample data for demo mode, generated from a library export by
/// `Scripts/make-demo-library.py` (personal fields removed).
nonisolated struct DemoLibrary: Decodable, Sendable {

    /// When the data was made. Dates are moved forward by the time since, so
    /// the sample library always looks recent.
    var referenceDate: Date
    /// Added to the library: a queue and a watched history.
    var library: [LibraryArchive.Record]
    /// Further movies that only show up in search and Browse.
    var catalog: [LibraryArchive.Record]
    /// Library movies (by id) that premiere this many days from now, so the
    /// Upcoming section has something in it.
    var upcomingDayOffsets: [String: Int]

    enum LoadError: LocalizedError {
        case missing

        var errorDescription: String? {
            String(localized: "The demo library is missing from the app.")
        }
    }

    static func bundled() throws -> DemoLibrary {
        guard let url = Bundle.main.url(forResource: "DemoLibrary", withExtension: "json") else {
            throw LoadError.missing
        }
        return try LibraryArchive.decoder().decode(DemoLibrary.self, from: Data(contentsOf: url))
    }

    /// The library movies with their dates moved up to `now`.
    func libraryRecords(now: Date, calendar: Calendar = .current) -> [LibraryArchive.Record] {
        let shift = max(0, now.timeIntervalSince(referenceDate))
        return library.map { record in
            var record = record
            record.dateAdded += shift
            record.createdAt += shift
            record.updatedAt = now
            record.dateWatched = record.dateWatched.map { $0 + shift }
            if let days = upcomingDayOffsets[record.id.uuidString],
               let release = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now)) {
                record.releaseDate = release
                record.releaseYear = calendar.component(.year, from: release)
            }
            return record
        }
    }

    /// Every movie, once each.
    var allRecords: [LibraryArchive.Record] {
        var seen = Set<Int>()
        return (library + catalog).filter { record in
            guard let tmdbID = record.tmdbID else {
                return false
            }
            return seen.insert(tmdbID).inserted
        }
    }
}

extension LibraryArchive.Record {

    var searchResult: MovieSearchResult {
        MovieSearchResult(
            tmdbID: tmdbID ?? 0,
            title: title,
            originalTitle: originalTitle,
            releaseDate: releaseDate,
            releaseYear: releaseYear,
            overview: overview,
            posterPath: posterPath,
            genres: genres,
            tmdbRating: tmdbRating
        )
    }

    var details: MovieDetails {
        var details = MovieDetails(
            tmdbID: tmdbID ?? 0,
            title: title,
            originalTitle: originalTitle,
            releaseDate: releaseDate,
            releaseYear: releaseYear,
            overview: overview,
            posterPath: posterPath,
            backdropPath: backdropPath,
            runtimeMinutes: runtimeMinutes,
            genres: genres,
            director: director,
            cast: cast,
            tmdbRating: tmdbRating,
            imdbID: imdbID,
            watchProviders: watchProviders,
            watchLink: justWatchURLString.flatMap(URL.init(string:))
        )
        details.keywords = keywords
        details.tagline = tagline
        details.certification = certification
        details.originalLanguage = originalLanguage
        details.countries = countries
        return details
    }
}
