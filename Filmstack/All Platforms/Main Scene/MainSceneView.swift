//
//  Copyright © 2026 Apparata AB. All rights reserved.
//

import SwiftUI
import AppRouting

/// The top-level view inside the main `WindowGroup`.
///
/// On iOS, this view layers the bootstrapping splash over the platform
/// dispatcher (`RootView`). Every platform shows the first-launch welcome
/// (`firstLaunchWelcome()`) over it.
///
struct MainSceneView: View {

    @Environment(AuthService.self) private var authService

    @Namespace private var presentationMainNamespace

    var body: some View {
        #if os(iOS)
        Bootstrapped {
            rootContent
        } task: {
            await refreshAuth()
        }
        #else
        rootContent
            .task { await refreshAuth() }
        #endif
    }

    @ViewBuilder private var rootContent: some View {
        RootView()
            .movieLibrary()
            .presentableDestination(for: MainRouting.self) { destination in
                presentable(destination)
            }
            .environment(\.presentationNamespace, presentationMainNamespace)
            .firstLaunchWelcome()
    }

    // MARK: Navigation

    @ViewBuilder private func presentable(_ destination: MainRouting.Presentable) -> some View {
        switch destination {
        case .experiments:
            #if os(iOS)
            Text("Experiments")
                .navigationTransition(.zoom(sourceID: destination, in: presentationMainNamespace))
            #else
            Text("Experiments")
            #endif
        case .whatsNew:
            Text("What's New")
        }
    }

    // MARK: Auth

    private func refreshAuth() async {
        do {
            try await authService.refreshTokenStatus()
        } catch {
            dump(error)
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    MainSceneView()
        .appEnvironment(.mock())
}
#endif
