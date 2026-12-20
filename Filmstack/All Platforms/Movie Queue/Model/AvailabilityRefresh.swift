//
//  Filmstack
//

import SwiftUI
import SwiftData
import OSLog

/// Keeps where-to-watch data current for movies not watched yet, so the
/// Availability filter is right without opening each movie: fetches the
/// providers and regional release dates for movies that never had them, whose
/// data is over a week old, or all of them after the region changes.
///
/// Attach once near the root with `.availabilityRefresh()`. Runs quietly in
/// the background and stops without a TMDB key or on errors, trying again on
/// the next launch.
struct AvailabilityRefreshModifier: ViewModifier {

    @Query(filter: #Predicate<Movie> { $0.statusRawValue != "watched" && $0.tmdbID != nil })
    private var unwatched: [Movie]

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var appSettings

    /// The region the stored availability was fetched for, on this device.
    @AppStorage("filmstack.availabilityRegion") private var fetchedRegion = ""

    private static let logger = Logger(subsystem: "io.apparata.Filmstack", category: "Availability")
    private static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    func body(content: Content) -> some View {
        content
            .task(id: "\(appSettings.releaseRegion)|\(stale.isEmpty)") { await refresh() }
    }

    private var regionChanged: Bool { fetchedRegion != appSettings.releaseRegion }

    private var stale: [Movie] {
        let cutoff = Date(timeIntervalSinceNow: -Self.maxAge)
        let all = regionChanged
        return unwatched.filter { movie in
            guard !movie.isDemo else { return false }
            guard !all, let fetched = movie.availabilityFetchedAt else { return true }
            return fetched < cutoff
        }
    }

    private func refresh() async {
        let movies = stale
        guard !movies.isEmpty else { return }
        let client = AppEnvironment.default.movieAPIClient
        let region = appSettings.releaseRegion
        for movie in movies {
            guard !Task.isCancelled, let tmdbID = movie.tmdbID else { return }
            do {
                let availability = try await client.fetchWatchProviders(tmdbID: tmdbID, region: region)
                // The movie may have been deleted while the request was in flight.
                guard movie.modelContext != nil else { continue }
                movie.apply(availability)
                try? context.save()
                // Stay well inside TMDB's rate limit.
                try await Task.sleep(for: .milliseconds(250))
            } catch is CancellationError {
                return
            } catch {
                Self.logger.error("Availability refresh stopped: \(String(describing: error), privacy: .public)")
                return
            }
        }
        fetchedRegion = region
    }
}

extension View {
    /// Keeps where-to-watch data current for unwatched library movies.
    func availabilityRefresh() -> some View {
        modifier(AvailabilityRefreshModifier())
    }
}
