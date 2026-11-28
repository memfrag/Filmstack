//
//  Copyright © 2026 Apparata AB. All rights reserved.
//

#if os(macOS)

import SwiftUI

/// Show settings window by using a SettingsLink SwiftUI view.
struct SettingsWindow: Scene {

    private enum Tabs: Hashable {
        case movieDatabase
        case about
    }

    var body: some Scene {
        Settings {
            tabs
        }
    }

    @ViewBuilder var tabs: some View {
        TabView {
            TMDBKeySettings()
                .tabItem {
                    Label("Movie Database", systemImage: "film")
                }
                .tag(Tabs.movieDatabase)
                .frame(width: 460, height: 380)

            AboutScreen()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
                .tag(Tabs.about)
                .frame(width: 460, height: 560)
        }
        .environment(AppEnvironment.default.appSettings)
        .movieLibrary()
    }
}

#endif
