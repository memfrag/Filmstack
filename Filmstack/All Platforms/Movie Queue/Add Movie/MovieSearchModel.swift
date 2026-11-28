//
//  Filmstack
//

import Foundation

/// Drives TMDB search for the Add Movie sheet.
///
/// Debouncing and stale-request cancellation are handled by the view via
/// `.task(id:)`; this model performs a single search per call and reports the
/// resulting phase.
@MainActor
@Observable
final class MovieSearchModel {

    enum Phase: Equatable {
        case idle
        case noToken
        case searching
        case results([MovieSearchResult])
        case empty
        case failed(String)
    }

    var query: String = ""
    private(set) var phase: Phase

    private let client: any MovieAPIClient
    private let keyStore: any APIKeyStore

    init(
        client: any MovieAPIClient = AppEnvironment.default.movieAPIClient,
        keyStore: any APIKeyStore = AppEnvironment.default.apiKeyStore
    ) {
        self.client = client
        self.keyStore = keyStore
        self.phase = (keyStore.hasTMDBToken || DemoMode.isActive) ? .idle : .noToken
    }

    /// A TMDB key is set up, or demo mode answers searches instead.
    var hasToken: Bool { keyStore.hasTMDBToken || DemoMode.isActive }

    /// Leaves the no-key state once a key or demo mode becomes available.
    func refreshTokenState() {
        if hasToken, phase == .noToken { phase = .idle }
    }

    /// Minimum characters before a search is issued (per spec).
    static let minimumQueryLength = 2

    func search() async {
        guard hasToken else {
            phase = .noToken
            return
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= Self.minimumQueryLength else {
            phase = .idle
            return
        }

        phase = .searching
        do {
            let results = try await client.searchMovies(query: trimmed)
            guard !Task.isCancelled else { return }
            phase = results.isEmpty ? .empty : .results(results)
        } catch is CancellationError {
            // Superseded by a newer query; leave the newer task to set state.
        } catch let error as URLError where error.code == .cancelled {
            // Superseded request.
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(Self.message(for: error))
        }
    }

    func fetchDetails(for result: MovieSearchResult, region: String?) async throws -> MovieDetails {
        try await client.fetchMovieDetails(tmdbID: result.tmdbID, region: region)
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
