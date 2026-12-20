//
//  Filmstack
//

import Foundation
import OSLog

/// Movies picked for the user twice a week: TMDB's recommendations for some
/// of their favorites plus new releases, ranked against their taste by
/// `DiscoverRecommender` (Private Cloud Compute first). Shown as the For You
/// list in Browse; a movie is never picked twice.
@MainActor
@Observable
final class ForYouPicks {

    static let shared = ForYouPicks()

    struct Pick: Codable, Equatable {
        var result: MovieSearchResult
        var reason: String
    }

    private(set) var picks: [Pick] = []
    private(set) var generatedAt: Date?
    private(set) var isRefreshing = false
    private(set) var lastError: String?
    /// Every movie picked so far, so later rounds bring up new ones.
    private var pickedIDs: Set<Int> = []

    /// Twice a week.
    nonisolated static let interval: TimeInterval = 3.5 * 24 * 60 * 60

    var isDue: Bool {
        guard let generatedAt else {
            return true
        }
        return Date().timeIntervalSince(generatedAt) >= Self.interval
    }

    /// When the next round should run.
    var nextDue: Date {
        (generatedAt ?? Date()).addingTimeInterval(Self.interval)
    }

    private let logger = Logger(subsystem: "io.apparata.Filmstack", category: "ForYou")

    init() {
        load()
    }

    /// Makes a new round of picks when one is due (or `force`). Returns how
    /// many picks it made, or nil when it didn't run or failed.
    @discardableResult
    func refresh(library: [Movie], region: String, client: any MovieAPIClient, force: Bool = false) async -> Int? {
        // Demo mode has its own library; picks are only for the user's own.
        guard !isRefreshing, force || isDue, FilmstackAI.isAvailable, !DemoMode.isActive else {
            return nil
        }
        isRefreshing = true
        publish()
        defer {
            isRefreshing = false
            publish()
        }

        do {
            let owned = Set(library.compactMap(\.tmdbID))
            let seeds = Self.seeds(from: library)
            var recommendations: [[MovieSearchResult]] = []
            for seed in seeds {
                if let list = try? await client.fetchRecommendations(tmdbID: seed) {
                    recommendations.append(list)
                }
            }
            var releases: [[MovieSearchResult]] = []
            for list in [DiscoverList.openingThisWeek, .upcoming, .nowPlaying] {
                if let movies = try? await client.fetchDiscover(list: list, region: region) {
                    releases.append(movies)
                }
            }
            let candidates = ForYouCandidates.merge(
                recommendations: recommendations,
                releases: releases,
                excluding: owned.union(pickedIDs)
            )
            guard !candidates.isEmpty else {
                throw TMDBError.invalidResponse
            }

            let ranked = try await DiscoverRecommender.recommend(from: candidates, library: library)
            let byID = Dictionary(candidates.map { ($0.tmdbID, $0) }, uniquingKeysWith: { first, _ in first })
            let newPicks = ranked.compactMap { pick in
                byID[pick.tmdbID].map { Pick(result: $0, reason: pick.reason) }
            }
            picks = newPicks
            generatedAt = Date()
            pickedIDs.formUnion(newPicks.map(\.result.tmdbID))
            lastError = nil
            save()
            logger.info("Picked \(newPicks.count) movies from \(candidates.count) candidates")
            return newPicks.count
        } catch is CancellationError {
            return nil
        } catch {
            lastError = FilmstackAI.message(for: error)
            logger.error("For You failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Up to six favorites to ask TMDB about, varied between rounds: a random
    /// handful of the 20 best-rated watched movies.
    private static func seeds(from library: [Movie]) -> [Int] {
        let favorites = library
            .filter { $0.status == .watched && ($0.userRating ?? 0) >= 4 && $0.tmdbID != nil }
            .sorted { ($0.userRating ?? 0) > ($1.userRating ?? 0) }
            .prefix(20)
        return Array(favorites.shuffled().prefix(6).compactMap(\.tmdbID))
    }

    /// Hands the current state to the Browse list.
    private func publish() {
        DiscoverStore.shared.setForYou(phase)
    }

    var phase: DiscoverStore.Phase {
        if DemoMode.isActive {
            return .loaded([])
        }
        if !picks.isEmpty {
            return .loaded(picks.map(\.result))
        }
        if isRefreshing {
            return .loading
        }
        if let lastError {
            return .failed(lastError)
        }
        return .loaded([])
    }

    // MARK: - Persistence

    private struct Stored: Codable {
        var picks: [Pick]
        var generatedAt: Date?
        var pickedIDs: Set<Int>
    }

    private var fileURL: URL? {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("for-you-picks.json")
    }

    private func load() {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        picks = stored.picks
        generatedAt = stored.generatedAt
        pickedIDs = stored.pickedIDs
    }

    private func save() {
        guard let url = fileURL else {
            return
        }
        let stored = Stored(picks: picks, generatedAt: generatedAt, pickedIDs: pickedIDs)
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

/// Builds the candidate list the model ranks.
nonisolated enum ForYouCandidates {

    /// Recommendations first, the ones suggested for the most favorites at
    /// the top, then new releases to fill up to `limit`. Owned and already
    /// picked movies are left out, and each movie appears once.
    static func merge(
        recommendations: [[MovieSearchResult]],
        releases: [[MovieSearchResult]],
        excluding excluded: Set<Int>,
        recommendationLimit: Int = 20,
        limit: Int = 30
    ) -> [MovieSearchResult] {
        var counts: [Int: Int] = [:]
        var firstSeen: [Int: (order: Int, movie: MovieSearchResult)] = [:]
        var order = 0
        for list in recommendations {
            for movie in list where !excluded.contains(movie.tmdbID) {
                counts[movie.tmdbID, default: 0] += 1
                if firstSeen[movie.tmdbID] == nil {
                    firstSeen[movie.tmdbID] = (order, movie)
                    order += 1
                }
            }
        }
        let recommended = firstSeen.values
            .sorted { lhs, rhs in
                let left = counts[lhs.movie.tmdbID] ?? 0
                let right = counts[rhs.movie.tmdbID] ?? 0
                return left != right ? left > right : lhs.order < rhs.order
            }
            .prefix(recommendationLimit)
            .map(\.movie)

        var result = Array(recommended)
        var seen = Set(result.map(\.tmdbID))
        for list in releases {
            for movie in list where result.count < limit
                && !excluded.contains(movie.tmdbID) && seen.insert(movie.tmdbID).inserted {
                result.append(movie)
            }
        }
        return result
    }
}
