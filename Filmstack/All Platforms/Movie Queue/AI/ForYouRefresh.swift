//
//  Filmstack
//

import SwiftUI
import SwiftData
import UserNotifications
#if os(iOS)
import BackgroundTasks
#endif

/// Makes a new round of For You picks when one is due: when the app opens or
/// comes back, and on iOS also in the background (`ForYouBackground`), which
/// then posts a notification. Attach once near the root with `.forYouPicks()`.
struct ForYouRefreshModifier: ViewModifier {

    @Environment(AppSettings.self) private var appSettings
    @Environment(\.scenePhase) private var scenePhase
    @Query private var movies: [Movie]

    func body(content: Content) -> some View {
        content
            .task { await refreshIfDue() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active:
                    Task { await refreshIfDue() }
                case .background:
                    ForYouBackground.schedule()
                default:
                    break
                }
            }
    }

    private func refreshIfDue() async {
        let picks = ForYouPicks.shared
        guard picks.isDue else {
            return
        }
        await picks.refresh(library: movies, region: appSettings.releaseRegion,
                            client: AppEnvironment.default.movieAPIClient)
    }
}

extension View {
    /// Keeps the For You picks fresh, twice a week.
    func forYouPicks() -> some View {
        modifier(ForYouRefreshModifier())
    }
}

/// The background half: iOS wakes the app at some point after the next
/// round is due (it decides when, based on how the app is used), the round
/// runs, and new picks are announced with a notification.
enum ForYouBackground {

    nonisolated static let taskIdentifier = "io.apparata.Filmstack.forYouPicks"

    /// Asks iOS to wake the app when the next round is due.
    static func schedule() {
        #if os(iOS)
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = max(ForYouPicks.shared.nextDue, Date().addingTimeInterval(15 * 60))
        if #available(iOS 27, *) {
            Task { try? await BGTaskScheduler.shared.submitTaskRequest(request) }
        } else {
            try? BGTaskScheduler.shared.submit(request)
        }
        #endif
    }

    /// Runs a round if one is due and announces the picks.
    static func run() async {
        defer { schedule() }
        let picks = ForYouPicks.shared
        guard picks.isDue else {
            return
        }
        let settings = AppSettings()
        let movies = (try? MovieStore.library.mainContext.fetch(FetchDescriptor<Movie>())) ?? []
        guard let count = await picks.refresh(library: movies, region: settings.releaseRegion,
                                              client: AppEnvironment.default.movieAPIClient),
              count > 0, settings.forYouNotification else {
            return
        }
        await notify(picks.picks)
    }

    private static func notify(_ picks: [ForYouPicks.Pick]) async {
        guard let first = picks.first else {
            return
        }
        let center = UNUserNotificationCenter.current()
        guard await PremiereNotifications.isAuthorized(center) else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "New Picks for You")
        content.body = picks.count > 1
            ? String(localized: "\(first.result.title) and \(picks.count - 1) more. \(first.reason).")
            : String(localized: "\(first.result.title). \(first.reason).")
        content.sound = .default
        content.userInfo = [NotificationRouter.discoverListKey: DiscoverList.forYou.rawValue]
        let request = UNNotificationRequest(identifier: "for-you-picks", content: content, trigger: nil)
        try? await center.add(request)
    }
}
