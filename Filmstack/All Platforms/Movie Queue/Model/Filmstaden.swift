//
//  Filmstack
//

import Foundation

/// Links to a movie's page at Filmstaden, the Swedish cinema chain. There
/// is no search URL or API, but movie pages are addressed by their Swedish
/// title: `filmstaden.se/film/asterix-kungariket-nubien/`. A title that
/// doesn't match lands on Filmstaden's 404 page.
nonisolated enum Filmstaden {

    /// The page for a movie with this Swedish title.
    static func url(title: String) -> URL? {
        let slug = slug(for: title)
        guard !slug.isEmpty else {
            return URL(string: "https://www.filmstaden.se/pa-bio-nu/")
        }
        return URL(string: "https://www.filmstaden.se/film/\(slug)/")
    }

    /// Lowercase ASCII letters and digits joined by single hyphens; Swedish
    /// letters and accents folded ("Ö" → "o").
    static func slug(for title: String) -> String {
        let folded = title
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "sv_SE"))
            .lowercased()
        var slug = ""
        var pendingHyphen = false
        for scalar in folded.unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                if pendingHyphen, !slug.isEmpty {
                    slug.append("-")
                }
                slug.unicodeScalars.append(scalar)
                pendingHyphen = false
            } else if scalar != "'" && scalar != "’" {
                pendingHyphen = true
            }
        }
        return slug
    }
}
