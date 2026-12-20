//
//  Filmstack
//

import Foundation
import Testing
@testable import Filmstack

/// The Availability filter's rules: in cinemas, streaming (on the user's
/// services), rent or buy, and upcoming.
struct MovieAvailabilityTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func availability(
        release: TimeInterval? = nil,
        theatrical: TimeInterval? = nil,
        digital: TimeInterval? = nil,
        providers: [WatchProvider] = [],
        services: Set<String> = []
    ) -> Set<MovieAvailability> {
        MovieAvailability.of(
            releaseDate: release.map { now.addingTimeInterval($0 * day) },
            theatricalRelease: theatrical.map { now.addingTimeInterval($0 * day) },
            digitalRelease: digital.map { now.addingTimeInterval($0 * day) },
            providers: providers,
            streamingServices: services,
            now: now
        )
    }

    @Test func futureReleaseIsUpcoming() {
        #expect(availability(release: 10) == [.upcoming])
    }

    @Test func recentCinemaReleaseIsInTheaters() {
        #expect(availability(release: -10, theatrical: -10) == [.inTheaters])
    }

    @Test func releaseDateStandsInForMissingCinemaDate() {
        #expect(availability(release: -10) == [.inTheaters])
    }

    @Test func cinemaRunEndsAfterEightWeeks() {
        #expect(availability(release: -60, theatrical: -60).isEmpty)
    }

    @Test func digitalReleaseEndsCinemaRun() {
        #expect(availability(release: -20, theatrical: -20, digital: -1).isEmpty)
        #expect(availability(release: -20, theatrical: -20, digital: 5) == [.inTheaters])
    }

    @Test func digitalOnlyReleaseIsNotInTheaters() {
        #expect(availability(release: -3, digital: -3).isEmpty)
    }

    @Test func watchableAtHomeIsNotInTheaters() {
        let netflix = WatchProvider(name: "Netflix", access: .stream)
        let itunes = WatchProvider(name: "Apple TV", access: .rent)
        #expect(availability(release: -10, providers: [netflix]) == [.streaming])
        #expect(availability(release: -10, providers: [itunes]) == [.rentOrBuy])
        #expect(availability(release: -400, providers: [netflix, itunes]) == [.streaming, .rentOrBuy])
    }

    @Test func streamingCountsOnlyTheUsersServices() {
        let netflix = WatchProvider(name: "Netflix", access: .stream)
        #expect(availability(release: -400, providers: [netflix], services: ["Netflix"]) == [.streaming])
        #expect(availability(release: -400, providers: [netflix], services: ["Max"]).isEmpty)
        #expect(availability(release: -400, providers: [netflix], services: []) == [.streaming])
    }

    @Test func streamingElsewhereStillEndsCinemaRun() {
        let netflix = WatchProvider(name: "Netflix", access: .stream)
        #expect(availability(release: -10, providers: [netflix], services: ["Max"]).isEmpty)
    }

    @Test func buyCountsAsRentOrBuy() {
        let store = WatchProvider(name: "Store", access: .buy)
        #expect(availability(release: -400, providers: [store]) == [.rentOrBuy])
    }

    @Test func oldMovieWithNoProvidersIsNowhere() {
        #expect(availability(release: -400).isEmpty)
        #expect(availability().isEmpty)
    }
}
