//
//  Filmstack
//

import Foundation
import Testing
@testable import Filmstack

/// The Monday-to-Sunday week the Opening This Week list asks TMDB for.
struct OpeningWeekTests {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        calendar.firstWeekday = 1  // Sunday, as in the US: must not matter
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func mondayStartsTheWeek() {
        let week = DiscoverList.openingWeek(containing: date(2026, 12, 21, 9), calendar: calendar)
        #expect(week.first == "2026-12-21")
        #expect(week.last == "2026-12-27")
    }

    @Test func sundayBelongsToThePreviousMonday() {
        let week = DiscoverList.openingWeek(containing: date(2026, 12, 20, 23), calendar: calendar)
        #expect(week.first == "2026-12-14")
        #expect(week.last == "2026-12-20")
    }

    @Test func weekCanSpanTheNewYear() {
        let week = DiscoverList.openingWeek(containing: date(2027, 1, 1), calendar: calendar)
        #expect(week.first == "2026-12-28")
        #expect(week.last == "2027-01-03")
    }
}
