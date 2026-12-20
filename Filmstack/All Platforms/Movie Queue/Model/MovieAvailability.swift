//
//  Filmstack
//

import Foundation

/// Where a movie can be watched right now in the user's region, for the
/// Availability filter. A movie can be in several at once (streaming and for
/// rent, say), or in none (released, but nowhere to watch it yet).
nonisolated enum MovieAvailability: String, CaseIterable, Sendable {
    case inTheaters
    case streaming
    case rentOrBuy
    case upcoming

    var title: String {
        switch self {
        case .inTheaters: String(localized: "In Theaters")
        case .streaming: String(localized: "Streaming")
        case .rentOrBuy: String(localized: "Rent or Buy")
        case .upcoming: String(localized: "Upcoming")
        }
    }

    var systemImage: String {
        switch self {
        case .inTheaters: "popcorn"
        case .streaming: "play.tv"
        case .rentOrBuy: "cart"
        case .upcoming: "calendar"
        }
    }

    /// How long after its cinema release a movie counts as still showing,
    /// when no digital release ends the run sooner.
    static let theatricalRun: TimeInterval = 8 * 7 * 24 * 60 * 60

    /// - Parameters:
    ///   - releaseDate: The movie's (regional, when known) release date.
    ///   - theatricalRelease: The regional cinema release, if fetched;
    ///     otherwise `releaseDate` stands in for it.
    ///   - digitalRelease: The regional digital release, if any.
    ///   - streamingServices: The services the user subscribes to. Empty
    ///     means streaming on any service counts.
    static func of(
        releaseDate: Date?,
        theatricalRelease: Date?,
        digitalRelease: Date?,
        providers: [WatchProvider],
        streamingServices: Set<String>,
        now: Date
    ) -> Set<MovieAvailability> {
        var result: Set<MovieAvailability> = []

        let streamsAnywhere = providers.contains { $0.access == .stream }
        let streamsOnMine = providers.contains {
            $0.access == .stream && (streamingServices.isEmpty || streamingServices.contains($0.name))
        }
        let rentsOrSells = providers.contains { $0.access != .stream }

        if streamsOnMine { result.insert(.streaming) }
        if rentsOrSells { result.insert(.rentOrBuy) }
        if let releaseDate, releaseDate > now { result.insert(.upcoming) }

        // In cinemas from the cinema release until it goes digital (or the
        // run is over), and only while it can't be watched at home.
        if let opening = theatricalRelease ?? releaseDate,
           opening <= now,
           now < opening.addingTimeInterval(theatricalRun),
           digitalRelease.map({ $0 > now }) ?? true,
           !streamsAnywhere, !rentsOrSells {
            result.insert(.inTheaters)
        }
        return result
    }
}

extension Movie {

    /// Where this movie can be watched right now; see `MovieAvailability`.
    func availability(streamingServices: Set<String>, now: Date = Date()) -> Set<MovieAvailability> {
        MovieAvailability.of(
            releaseDate: releaseDate,
            theatricalRelease: theatricalReleaseDate,
            digitalRelease: digitalReleaseDate,
            providers: watchProviders,
            streamingServices: streamingServices,
            now: now
        )
    }

    /// Stores freshly fetched availability: providers, the JustWatch link and
    /// the regional release dates.
    func apply(_ availability: WatchAvailability) {
        watchProviders = availability.providers
        justWatchURL = availability.link
        theatricalReleaseDate = availability.theatricalRelease
        digitalReleaseDate = availability.digitalRelease
        let now = Date()
        watchProvidersUpdatedAt = now
        availabilityFetchedAt = now
        updatedAt = now
    }
}
