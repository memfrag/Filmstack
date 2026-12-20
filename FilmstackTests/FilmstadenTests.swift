//
//  Filmstack
//

import Foundation
import Testing
@testable import Filmstack

/// Filmstaden movie page addresses. The first two cases match real pages
/// (December 2026); the rest follow the same pattern.
struct FilmstadenTests {

    @Test func plainTitle() {
        #expect(Filmstaden.slug(for: "A Talent for Murder") == "a-talent-for-murder")
    }

    @Test func colonAndSwedishLetters() {
        #expect(Filmstaden.slug(for: "Asterix: Kungariket Nubien") == "asterix-kungariket-nubien")
        #expect(Filmstaden.slug(for: "Mästerdetektiven Blomkvist") == "masterdetektiven-blomkvist")
        #expect(Filmstaden.slug(for: "Ronja Rövardotter") == "ronja-rovardotter")
    }

    @Test func apostrophesJoinAndRunsOfSymbolsCollapse() {
        #expect(Filmstaden.slug(for: "Ocean's Eleven") == "oceans-eleven")
        #expect(Filmstaden.slug(for: "  Mission: Impossible – The Final Reckoning ") == "mission-impossible-the-final-reckoning")
    }

    @Test func url() {
        #expect(Filmstaden.url(title: "Dune: Part Two")?.absoluteString == "https://www.filmstaden.se/film/dune-part-two/")
    }
}
