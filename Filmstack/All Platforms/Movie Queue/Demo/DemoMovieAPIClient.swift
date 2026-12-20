//
//  Filmstack
//

import Foundation

/// Answers search, Browse and details from the bundled demo data, without
/// the network or a TMDB key.
final class DemoMovieAPIClient: MovieAPIClient {

    private var cached: DemoLibrary?

    private func library() throws -> DemoLibrary {
        if let cached {
            return cached
        }
        let library = try DemoLibrary.bundled()
        cached = library
        return library
    }

    func searchMovies(query: String) async throws -> [MovieSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }
        return try library().allRecords
            .filter {
                $0.title.localizedStandardContains(trimmed)
                    || ($0.originalTitle?.localizedStandardContains(trimmed) ?? false)
                    || ($0.director?.localizedStandardContains(trimmed) ?? false)
            }
            .map(\.searchResult)
    }

    func fetchMovieDetails(tmdbID: Int, region: String?) async throws -> MovieDetails {
        guard let record = try library().allRecords.first(where: { $0.tmdbID == tmdbID }) else {
            throw TMDBError.requestFailed(statusCode: 404)
        }
        return record.details
    }

    func fetchWatchProviders(tmdbID: Int, region: String?) async throws -> WatchAvailability {
        let record = try library().allRecords.first { $0.tmdbID == tmdbID }
        return WatchAvailability(
            providers: record?.watchProviders ?? [],
            link: record?.justWatchURLString.flatMap(URL.init(string:))
        )
    }

    func fetchDiscover(list: DiscoverList, region: String?) async throws -> [MovieSearchResult] {
        let all = try library().allRecords
        let sorted: [LibraryArchive.Record] = switch list {
        case .nowPlaying, .openingThisWeek, .forYou:
            all.sorted { ($0.releaseDate ?? .distantPast) > ($1.releaseDate ?? .distantPast) }
        case .popular:
            // A stable mix rather than another sort order.
            all.sorted { ($0.tmdbID ?? 0).hashValueStable < ($1.tmdbID ?? 0).hashValueStable }
        case .topRated:
            all.sorted { ($0.tmdbRating ?? 0) > ($1.tmdbRating ?? 0) }
        case .upcoming:
            all.sorted { ($0.releaseYear ?? 0, $0.title) > ($1.releaseYear ?? 0, $1.title) }
        }
        return sorted.prefix(20).map(\.searchResult)
    }

    func fetchRecommendations(tmdbID: Int) async throws -> [MovieSearchResult] {
        // A stable, per-movie slice of the demo library.
        try library().allRecords
            .filter { $0.tmdbID != tmdbID }
            .sorted { (($0.tmdbID ?? 0) ^ tmdbID).hashValueStable < (($1.tmdbID ?? 0) ^ tmdbID).hashValueStable }
            .prefix(12)
            .map(\.searchResult)
    }

    func fetchLocalizedTitle(tmdbID: Int, language: String) async throws -> String? {
        nil
    }

    func posterURL(path: String, size: PosterSize) -> URL? {
        TMDBImage.posterURL(path: path, size: size)
    }

    func validateToken(_ token: String) async throws -> Bool {
        false
    }
}

private extension Int {
    /// A fixed scramble (Swift's `hashValue` changes per launch).
    nonisolated var hashValueStable: Int {
        (self &* 2_654_435_761) % 1_000_003
    }
}

/// The live client: TMDB normally, the bundled demo data while demo mode is
/// on. Checked per call, so switching takes effect at once.
final class DemoAwareMovieAPIClient: MovieAPIClient {

    private let live: any MovieAPIClient
    private let demo: any MovieAPIClient

    init(live: any MovieAPIClient, demo: any MovieAPIClient = DemoMovieAPIClient()) {
        self.live = live
        self.demo = demo
    }

    private var current: any MovieAPIClient {
        DemoMode.isActive ? demo : live
    }

    func searchMovies(query: String) async throws -> [MovieSearchResult] {
        try await current.searchMovies(query: query)
    }

    func fetchMovieDetails(tmdbID: Int, region: String?) async throws -> MovieDetails {
        try await current.fetchMovieDetails(tmdbID: tmdbID, region: region)
    }

    func fetchWatchProviders(tmdbID: Int, region: String?) async throws -> WatchAvailability {
        try await current.fetchWatchProviders(tmdbID: tmdbID, region: region)
    }

    func fetchDiscover(list: DiscoverList, region: String?) async throws -> [MovieSearchResult] {
        try await current.fetchDiscover(list: list, region: region)
    }

    func fetchRecommendations(tmdbID: Int) async throws -> [MovieSearchResult] {
        try await current.fetchRecommendations(tmdbID: tmdbID)
    }

    func fetchLocalizedTitle(tmdbID: Int, language: String) async throws -> String? {
        try await current.fetchLocalizedTitle(tmdbID: tmdbID, language: language)
    }

    func posterURL(path: String, size: PosterSize) -> URL? {
        live.posterURL(path: path, size: size)
    }

    /// Always TMDB: this checks a real key.
    func validateToken(_ token: String) async throws -> Bool {
        try await live.validateToken(token)
    }
}
