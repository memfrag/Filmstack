//
//  Filmstack
//

import SwiftUI
import UserNotifications

/// Keeps a notification scheduled at 9:00 every Monday that opens the
/// Opening This Week list (Swedish cinemas open movies on Wednesdays and
/// Fridays). Attach once near the root with `.weeklyOpeningsNotification()`;
/// it's removed when the setting is turned off in Profile.
struct WeeklyOpeningsNotificationModifier: ViewModifier {

    @Environment(AppSettings.self) private var appSettings

    func body(content: Content) -> some View {
        content
            .task(id: "\(appSettings.weeklyOpeningsNotification)|\(appSettings.releaseRegion)") {
                await WeeklyOpeningsNotification.reschedule(
                    enabled: appSettings.weeklyOpeningsNotification,
                    region: appSettings.releaseRegion
                )
            }
    }
}

extension View {
    /// Schedules the Monday "opening this week" notification.
    func weeklyOpeningsNotification() -> some View {
        modifier(WeeklyOpeningsNotificationModifier())
    }
}

enum WeeklyOpeningsNotification {

    private static let identifier = "weekly-openings"
    private static let weekday = 2  // Monday
    private static let hour = 9

    static func reschedule(enabled: Bool, region: String) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard enabled, await PremiereNotifications.isAuthorized(center) else { return }

        let regionName = Locale.current.localizedString(forRegionCode: region) ?? region
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Opening This Week")
        content.body = String(localized: "See what opens in cinemas in \(regionName) this week, with picks for you first.")
        content.sound = .default
        content.userInfo = [NotificationRouter.discoverListKey: DiscoverList.openingThisWeek.rawValue]

        var components = DateComponents()
        components.weekday = weekday
        components.hour = hour
        components.minute = 0
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        )
        try? await center.add(request)
    }
}

/// Where a tapped notification wants to go. The root layouts watch it and
/// navigate, then clear it.
@Observable final class NotificationRouter {

    static let shared = NotificationRouter()

    /// `userInfo` key naming a `DiscoverList` to open.
    nonisolated static let discoverListKey = "discoverList"

    /// A Discover list to show, set when its notification is tapped.
    var pendingDiscoverList: DiscoverList?
}

/// Receives notification taps (including the one that launched the app) and
/// shows notifications while the app is open. Installed in `FilmstackApp.init`.
nonisolated final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {

    static let shared = NotificationHandler()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        guard let raw = userInfo[NotificationRouter.discoverListKey] as? String,
              let list = DiscoverList(rawValue: raw) else { return }
        await MainActor.run {
            NotificationRouter.shared.pendingDiscoverList = list
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
