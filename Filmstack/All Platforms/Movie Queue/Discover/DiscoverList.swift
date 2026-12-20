//
//  Filmstack
//

import Foundation

/// A TMDB movie list shown in the Discover section.
nonisolated enum DiscoverList: String, Codable, Hashable, Sendable, CaseIterable {
    /// Picks made twice a week from TMDB recommendations for the user's
    /// favorites and new releases, ranked by Apple Intelligence
    /// (`ForYouPicks`). Not a TMDB list.
    case forYou
    /// Movies opening in cinemas in the user's region this week (Monday to
    /// Sunday), with For You picks first.
    case openingThisWeek
    case nowPlaying
    case popular
    case topRated
    case upcoming

    var title: String {
        switch self {
        case .openingThisWeek: "Opening This Week"
        case .forYou: "For You"
        case .nowPlaying: "Now Playing"
        case .popular: "Popular"
        case .topRated: "Top Rated"
        case .upcoming: "Upcoming"
        }
    }

    var systemImage: String {
        switch self {
        case .openingThisWeek: "popcorn"
        case .forYou: "sparkles"
        case .nowPlaying: "play.circle"
        case .popular: "flame"
        case .topRated: "star"
        case .upcoming: "calendar"
        }
    }

    /// TMDB endpoint path.
    var path: String {
        switch self {
        case .openingThisWeek: "discover/movie"
        case .forYou: ""
        case .nowPlaying: "movie/now_playing"
        case .popular: "movie/popular"
        case .topRated: "movie/top_rated"
        case .upcoming: "movie/upcoming"
        }
    }

    /// Whether a region parameter is meaningful (release-window lists).
    var usesRegion: Bool { self == .nowPlaying || self == .upcoming || self == .openingThisWeek }

    /// Whether the list opens with its For You picks first.
    var recommendsAutomatically: Bool { self == .openingThisWeek }

    /// The Monday-to-Sunday week containing `date`, as its first and last
    /// day ("yyyy-MM-dd"), for TMDB's release date filters.
    static func openingWeek(containing date: Date, calendar: Calendar = .current) -> (first: String, last: String) {
        var calendar = calendar
        calendar.firstWeekday = 2  // Monday
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        func day(_ date: Date) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        return (day(start), day(end))
    }
}
