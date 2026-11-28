//
//  Filmstack
//

import SwiftUI

extension View {

    /// Shows `WelcomeView` over this view on first launch — full screen on
    /// iPhone and iPad, a sheet on the Mac. It's skipped when a TMDB key is
    /// already stored or demo mode is on (for example after an update).
    ///
    /// Also moves a key kept on this device only into iCloud Keychain.
    func firstLaunchWelcome() -> some View {
        modifier(FirstLaunchWelcome())
    }
}

private struct FirstLaunchWelcome: ViewModifier {

    /// Bump the version when the welcome changes and should be seen again.
    @AppStorage("Onboarding.hasSeenWelcomeV1") private var hasSeenWelcome = false
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                let keyStore = AppEnvironment.default.apiKeyStore
                keyStore.migrateToSynchronizable()
                guard !hasSeenWelcome else { return }
                if keyStore.hasTMDBToken || DemoMode.isActive {
                    hasSeenWelcome = true
                } else {
                    isPresented = true
                }
            }
            #if os(iOS)
            .fullScreenCover(isPresented: $isPresented) { welcome }
            #else
            .sheet(isPresented: $isPresented) {
                welcome.frame(width: 560, height: 680)
            }
            #endif
    }

    private var welcome: some View {
        WelcomeView {
            hasSeenWelcome = true
            isPresented = false
        }
        .interactiveDismissDisabled()
    }
}
