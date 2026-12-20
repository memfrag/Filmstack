//
//  Filmstack
//

import Foundation

/// Live TMDB implementation of `MovieAPIClient` using `URLSession` and a Bearer
/// Read Access Token loaded from the Keychain.
///
/// Credentials are sent only in the `Authorization` header (never in query
/// parameters) and are never logged.
final class TMDBClient: MovieAPIClient {

    private let keyStore: any APIKeyStore
    private let session: URLSession
    private let baseURL = URL(string: "https://api.themoviedb.org/3")!

    init(keyStore: any APIKeyStore, session: URLSession = .shared) {
        self.keyStore = keyStore
        self.session = session
    }

    // MARK: - Search

    func searchMovies(query: String) async throws -> [MovieSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let data = try await get("search/movie", queryItems: [
            URLQueryItem(name: "query", value: trimmed),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "page", value: "1")
        ])

        let response = try decode(SearchResponse.self, from: data)
        return response.results.map { item in
            let parsed = Self.parseReleaseDate(item.releaseDate)
            return MovieSearchResult(
                tmdbID: item.id,
                title: item.title,
                originalTitle: item.originalTitle,
                releaseDate: parsed.date,
                releaseYear: parsed.year,
                overview: item.overview?.nilIfBlank,
                posterPath: item.posterPath,
                posterThumbnailURL: TMDBImage.posterURL(path: item.posterPath, size: .thumbnail),
                genres: item.genreIDs.map { $0.compactMap(TMDBGenre.name(for:)) },
                tmdbRating: item.voteAverage.flatMap { $0 > 0 ? $0 : nil }
            )
        }
    }

    // MARK: - Details

    func fetchMovieDetails(tmdbID: Int, region: String?) async throws -> MovieDetails {
        let data = try await get("movie/\(tmdbID)", queryItems: [
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "append_to_response", value: "credits,release_dates,watch/providers,keywords")
        ])

        let response = try decode(DetailsResponse.self, from: data)
        let primary = Self.parseReleaseDate(response.releaseDate)
        let watch = response.watchProviders?.availability(forRegion: region)

        // Prefer a local release date for the given region, keeping the canonical
        // (primary) year for display.
        var effectiveDate = primary.date
        if let regionString = response.releaseDates?.preferredReleaseString(region: region),
           let regional = Self.parseReleaseDate(String(regionString.prefix(10))).date {
            effectiveDate = regional
        }

        var details = MovieDetails(
            tmdbID: response.id,
            title: response.title,
            originalTitle: response.originalTitle,
            releaseDate: effectiveDate,
            releaseYear: primary.year,
            overview: response.overview?.nilIfBlank,
            posterPath: response.posterPath,
            backdropPath: response.backdropPath,
            runtimeMinutes: response.runtime.flatMap { $0 > 0 ? $0 : nil },
            genres: response.genres.map(\.name),
            director: response.credits?.directors,
            cast: response.credits?.topBilledCast(limit: Self.castLimit) ?? [],
            tmdbRating: response.voteAverage.flatMap { $0 > 0 ? $0 : nil },
            imdbID: response.imdbID?.nilIfBlank,
            watchProviders: watch?.providers ?? [],
            watchLink: watch?.link
        )
        details.keywords = (response.keywords?.keywords ?? []).prefix(Self.keywordLimit).map(\.name)
        details.tagline = response.tagline?.nilIfBlank
        details.certification = response.releaseDates?.certification(region: region)
        details.originalLanguage = response.originalLanguage?.nilIfBlank
        details.countries = (response.productionCountries ?? []).map(\.name)
        details.theatricalReleaseDate = response.releaseDates?.theatricalRelease(region: region)
        details.digitalReleaseDate = response.releaseDates?.digitalRelease(region: region)
        return details
    }

    /// Number of TMDB keywords to keep.
    private static let keywordLimit = 15

    /// Number of top-billed cast members to keep.
    private static let castLimit = 8

    // MARK: - Discover

    /// Number of pages to combine per discover list.
    private static let discoverPageCount = 3

    func fetchDiscover(list: DiscoverList, region: String?) async throws -> [MovieSearchResult] {
        // For You is made by ForYouPicks, not fetched.
        guard list != .forYou else { return [] }
        var combined: [MovieSearchResult] = []
        var seen = Set<Int>()

        for page in 1...Self.discoverPageCount {
            // Page 1 must succeed; later pages are best-effort.
            let results: [MovieSearchResult]
            if page == 1 {
                results = try await fetchDiscoverPage(list, region: region, page: page)
            } else {
                results = (try? await fetchDiscoverPage(list, region: region, page: page)) ?? []
            }
            for result in results where seen.insert(result.tmdbID).inserted {
                combined.append(result)
            }
        }
        return combined
    }

    private func fetchDiscoverPage(
        _ list: DiscoverList,
        region: String?,
        page: Int
    ) async throws -> [MovieSearchResult] {
        var queryItems = [
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "page", value: String(page))
        ]
        if list.usesRegion, let region {
            queryItems.append(URLQueryItem(name: "region", value: region.uppercased()))
        }
        if list == .openingThisWeek {
            // Cinema releases (limited or theatrical) dated this week in the
            // region; TMDB applies the date range to the region's releases.
            let week = DiscoverList.openingWeek(containing: Date())
            queryItems += [
                URLQueryItem(name: "with_release_type", value: "2|3"),
                URLQueryItem(name: "release_date.gte", value: week.first),
                URLQueryItem(name: "release_date.lte", value: week.last),
                URLQueryItem(name: "sort_by", value: "popularity.desc")
            ]
        }

        let data = try await get(list.path, queryItems: queryItems)
        return try searchResults(from: data)
    }

    func fetchRecommendations(tmdbID: Int) async throws -> [MovieSearchResult] {
        let data = try await get("movie/\(tmdbID)/recommendations", queryItems: [
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "page", value: "1")
        ])
        return try searchResults(from: data)
    }

    func fetchLocalizedTitle(tmdbID: Int, language: String) async throws -> String? {
        let data = try await get("movie/\(tmdbID)", queryItems: [URLQueryItem(name: "language", value: language)])
        return try decode(TitleResponse.self, from: data).title?.nilIfBlank
    }

    private func searchResults(from data: Data) throws -> [MovieSearchResult] {
        let response = try decode(SearchResponse.self, from: data)
        return response.results.map { item in
            let parsed = Self.parseReleaseDate(item.releaseDate)
            return MovieSearchResult(
                tmdbID: item.id,
                title: item.title,
                originalTitle: item.originalTitle,
                releaseDate: parsed.date,
                releaseYear: parsed.year,
                overview: item.overview?.nilIfBlank,
                posterPath: item.posterPath,
                posterThumbnailURL: TMDBImage.posterURL(path: item.posterPath, size: .thumbnail),
                genres: item.genreIDs.map { $0.compactMap(TMDBGenre.name(for:)) },
                tmdbRating: item.voteAverage.flatMap { $0 > 0 ? $0 : nil }
            )
        }
    }

    // MARK: - Watch providers

    func fetchWatchProviders(tmdbID: Int, region: String?) async throws -> WatchAvailability {
        // The movie with just its providers and release dates appended: one
        // request for everything the availability filter needs.
        let data = try await get("movie/\(tmdbID)", queryItems: [
            URLQueryItem(name: "append_to_response", value: "release_dates,watch/providers")
        ])
        let response = try decode(AvailabilityResponse.self, from: data)
        let resolved = response.watchProviders?.availability(forRegion: region) ?? (link: nil, providers: [])
        return WatchAvailability(
            providers: resolved.providers,
            link: resolved.link,
            theatricalRelease: response.releaseDates?.theatricalRelease(region: region),
            digitalRelease: response.releaseDates?.digitalRelease(region: region)
        )
    }

    // MARK: - Posters

    func posterURL(path: String, size: PosterSize) -> URL? {
        TMDBImage.posterURL(path: path, size: size)
    }

    // MARK: - Token validation

    func validateToken(_ token: String) async throws -> Bool {
        var request = URLRequest(url: baseURL.appending(path: "configuration"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "accept")

        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TMDBError.invalidResponse
        }
        switch http.statusCode {
        case 200: return true
        case 401: return false
        case 429: throw TMDBError.rateLimited
        case 500...599: throw TMDBError.serviceUnavailable
        default: throw TMDBError.requestFailed(statusCode: http.statusCode)
        }
    }

    // MARK: - Request plumbing

    private func get(_ path: String, queryItems: [URLQueryItem]) async throws -> Data {
        guard let token = try keyStore.loadTMDBToken(), !token.isEmpty else {
            throw TMDBError.missingAPIKey
        }

        var components = URLComponents(
            url: baseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components?.url else {
            throw TMDBError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TMDBError.invalidResponse
        }
        switch http.statusCode {
        case 200...299: return data
        case 401: throw TMDBError.invalidToken
        case 429: throw TMDBError.rateLimited
        case 500...599: throw TMDBError.serviceUnavailable
        default: throw TMDBError.requestFailed(statusCode: http.statusCode)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw TMDBError.invalidResponse
        }
    }

    /// Parses TMDB's "yyyy-MM-dd" date string without a (non-Sendable) shared
    /// `DateFormatter`.
    fileprivate static func parseReleaseDate(_ string: String?) -> (date: Date?, year: Int?) {
        guard let string, !string.isEmpty else { return (nil, nil) }
        let parts = string.split(separator: "-")
        guard let year = parts.first.flatMap({ Int($0) }) else { return (nil, nil) }

        var components = DateComponents()
        components.year = year
        if parts.count > 1 { components.month = Int(parts[1]) }
        if parts.count > 2 { components.day = Int(parts[2]) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        return (calendar.date(from: components), year)
    }
}

// MARK: - TMDB response DTOs

private struct TitleResponse: Decodable {
    let title: String?
}

private struct SearchResponse: Decodable {
    let results: [Item]

    struct Item: Decodable {
        let id: Int
        let title: String
        let originalTitle: String?
        let overview: String?
        let posterPath: String?
        let releaseDate: String?
        let genreIDs: [Int]?
        let voteAverage: Double?

        enum CodingKeys: String, CodingKey {
            case id, title, overview
            case originalTitle = "original_title"
            case posterPath = "poster_path"
            case releaseDate = "release_date"
            case genreIDs = "genre_ids"
            case voteAverage = "vote_average"
        }
    }
}

private struct DetailsResponse: Decodable {
    let id: Int
    let title: String
    let originalTitle: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let runtime: Int?
    let releaseDate: String?
    let genres: [Genre]
    let credits: Credits?
    let voteAverage: Double?
    let imdbID: String?
    let releaseDates: ReleaseDates?
    let watchProviders: WatchProvidersResponse?
    let keywords: Keywords?
    let tagline: String?
    let originalLanguage: String?
    let productionCountries: [Named]?

    struct Genre: Decodable {
        let name: String
    }

    struct Named: Decodable {
        let name: String
    }

    struct Keywords: Decodable {
        let keywords: [Named]
    }

    enum CodingKeys: String, CodingKey {
        case id, title, overview, runtime, genres, credits, keywords, tagline
        case originalLanguage = "original_language"
        case productionCountries = "production_countries"
        case originalTitle = "original_title"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case voteAverage = "vote_average"
        case imdbID = "imdb_id"
        case releaseDates = "release_dates"
        case watchProviders = "watch/providers"
    }
}

private struct AvailabilityResponse: Decodable {
    let releaseDates: ReleaseDates?
    let watchProviders: WatchProvidersResponse?

    enum CodingKeys: String, CodingKey {
        case releaseDates = "release_dates"
        case watchProviders = "watch/providers"
    }
}

private struct WatchProvidersResponse: Decodable {
    let results: [String: RegionProviders]

    struct RegionProviders: Decodable {
        let link: String?
        let flatrate: [Provider]?
        let free: [Provider]?
        let ads: [Provider]?
        let rent: [Provider]?
        let buy: [Provider]?
    }

    struct Provider: Decodable {
        let providerName: String
        let logoPath: String?
        let displayPriority: Int?

        enum CodingKeys: String, CodingKey {
            case providerName = "provider_name"
            case logoPath = "logo_path"
            case displayPriority = "display_priority"
        }
    }

    /// Providers for a region grouped by access type (stream/rent/buy), with the
    /// region's JustWatch link. Streaming combines subscription, free, and
    /// ad-supported buckets.
    func availability(forRegion region: String?) -> (link: URL?, providers: [WatchProvider]) {
        guard let region,
              let regionProviders = results[region.uppercased()] ?? results[region]
        else { return (nil, []) }

        func providers(_ buckets: [[Provider]?], access: WatchProvider.Access) -> [WatchProvider] {
            var seen = Set<String>()
            var result: [WatchProvider] = []
            for bucket in buckets {
                let sorted = (bucket ?? []).sorted { ($0.displayPriority ?? .max) < ($1.displayPriority ?? .max) }
                for provider in sorted where seen.insert(provider.providerName).inserted {
                    result.append(WatchProvider(name: provider.providerName, logoPath: provider.logoPath, access: access))
                }
            }
            return result
        }

        let all =
            providers([regionProviders.flatrate, regionProviders.free, regionProviders.ads], access: .stream)
            + providers([regionProviders.rent], access: .rent)
            + providers([regionProviders.buy], access: .buy)

        return (regionProviders.link.flatMap(URL.init(string:)), all)
    }
}

private struct ReleaseDates: Decodable {
    let results: [CountryReleases]

    struct CountryReleases: Decodable {
        let iso31661: String
        let releaseDates: [Release]

        enum CodingKeys: String, CodingKey {
            case iso31661 = "iso_3166_1"
            case releaseDates = "release_dates"
        }
    }

    struct Release: Decodable {
        let type: Int
        let releaseDate: String
        let certification: String?

        enum CodingKeys: String, CodingKey {
            case type, certification
            case releaseDate = "release_date"
        }
    }

    /// The age rating in the region, falling back to the US one.
    func certification(region: String?) -> String? {
        func rating(in code: String) -> String? {
            results
                .first { $0.iso31661.caseInsensitiveCompare(code) == .orderedSame }?
                .releaseDates
                .compactMap { $0.certification?.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty }
        }
        return region.flatMap(rating(in:)) ?? rating(in: "US")
    }

    /// The preferred release-date string for a region, by release-type priority:
    /// theatrical → limited → premiere → digital → physical → TV, then earliest.
    func preferredReleaseString(region: String?) -> String? {
        guard let region,
              let country = results.first(where: { $0.iso31661.caseInsensitiveCompare(region) == .orderedSame })
        else { return nil }

        let priority = [3, 2, 1, 4, 5, 6]
        for type in priority {
            if let release = country.releaseDates.first(where: { $0.type == type }) {
                return release.releaseDate
            }
        }
        return country.releaseDates.map(\.releaseDate).min()
    }

    /// The earliest cinema release (theatrical or limited) in the region.
    func theatricalRelease(region: String?) -> Date? {
        earliest(ofTypes: [2, 3], region: region)
    }

    /// The earliest digital release in the region.
    func digitalRelease(region: String?) -> Date? {
        earliest(ofTypes: [4], region: region)
    }

    private func earliest(ofTypes types: Set<Int>, region: String?) -> Date? {
        guard let region,
              let country = results.first(where: { $0.iso31661.caseInsensitiveCompare(region) == .orderedSame })
        else { return nil }
        return country.releaseDates
            .filter { types.contains($0.type) }
            .compactMap { TMDBClient.parseReleaseDate(String($0.releaseDate.prefix(10))).date }
            .min()
    }
}

private struct Credits: Decodable {
    let cast: [CastMember]
    let crew: [CrewMember]

    struct CastMember: Decodable {
        let name: String
        let order: Int?
    }

    struct CrewMember: Decodable {
        let name: String
        let job: String?
    }

    /// All directors, joined (handles co-directors like the Coen brothers).
    var directors: String? {
        let names = crew.filter { $0.job == "Director" }.map(\.name)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// Top-billed cast names, in billing order.
    func topBilledCast(limit: Int) -> [String] {
        cast
            .sorted { ($0.order ?? .max) < ($1.order ?? .max) }
            .prefix(limit)
            .map(\.name)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
