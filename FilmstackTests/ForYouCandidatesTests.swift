//
//  Filmstack
//

import Foundation
import Testing
@testable import Filmstack

/// How the For You candidate list is put together before the model ranks it.
struct ForYouCandidatesTests {

    private func movie(_ id: Int) -> MovieSearchResult {
        MovieSearchResult(tmdbID: id, title: "Movie \(id)")
    }

    private func ids(_ movies: [MovieSearchResult]) -> [Int] {
        movies.map(\.tmdbID)
    }

    @Test func recommendedForMoreFavoritesComesFirst() {
        let result = ForYouCandidates.merge(
            recommendations: [[movie(1), movie(2)], [movie(3), movie(2)]],
            releases: [],
            excluding: []
        )
        #expect(ids(result) == [2, 1, 3])
    }

    @Test func ownedAndAlreadyPickedAreLeftOut() {
        let result = ForYouCandidates.merge(
            recommendations: [[movie(1), movie(2), movie(3)]],
            releases: [[movie(4), movie(5)]],
            excluding: [2, 5]
        )
        #expect(ids(result) == [1, 3, 4])
    }

    @Test func releasesFillUpAfterRecommendationsWithoutDuplicates() {
        let result = ForYouCandidates.merge(
            recommendations: [[movie(1), movie(2)]],
            releases: [[movie(2), movie(3)], [movie(3), movie(4)]],
            excluding: []
        )
        #expect(ids(result) == [1, 2, 3, 4])
    }

    @Test func limitsAreKept() {
        let result = ForYouCandidates.merge(
            recommendations: [(1...10).map(movie)],
            releases: [(11...20).map(movie)],
            excluding: [],
            recommendationLimit: 4,
            limit: 6
        )
        #expect(ids(result) == [1, 2, 3, 4, 11, 12])
    }
}
