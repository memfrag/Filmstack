//
//  Copyright © 2026 Apparata AB. All rights reserved.
//

import SwiftUI
import AppRouting

/// Top-level platform + size-class dispatcher.
///
/// - iPhone (always, including the unfolded iPhone Duo) and iPad in compact
///   horizontal size class get a `TabView` via `PhoneTabRoot`.
/// - iPad in regular width, Mac, and visionOS get a `NavigationSplitView` via
///   `SplitRoot`.
/// - The selected section is owned by the shared `Router<MainRouting>`, and
///   the movie selected in each library section by this view, so both survive
///   switching layouts: iPad compact↔regular, or folding and unfolding an
///   iPhone Duo. A movie open in the detail column is pushed in its tab after
///   folding, and a pushed movie shows in the detail column after unfolding.
///
struct RootView: View {

    @Environment(Router<MainRouting>.self) private var router

    /// The movie selected in each library section, shared by both layouts.
    @State private var selections: [MainRouting.Selectable: Movie] = [:]

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        root
            .premiereNotifications()
            .movieContextBackfill()
            .availabilityRefresh()
            .weeklyOpeningsNotification()
            .forYouPicks()
            .moodTagging()
    }

    @ViewBuilder private var root: some View {
        #if os(iOS)
        // iPhones keep their tab bar in every width; on the unfolded iPhone
        // Duo each tab shows its list and detail side by side.
        if horizontalSizeClass == .compact || UIDevice.current.userInterfaceIdiom == .phone {
            PhoneTabRoot(selections: $selections)
        } else {
            SplitRoot(selections: $selections)
        }
        #else
        SplitRoot(selections: $selections)
        #endif
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    RootView()
        .appEnvironment(.mock())
}
#endif
