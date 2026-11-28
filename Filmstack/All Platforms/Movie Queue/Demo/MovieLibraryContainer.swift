//
//  Filmstack
//

import SwiftUI
import SwiftData

extension View {

    /// Gives this view the library to show: the user's own, or the separate
    /// demo library while demo mode is on. The view is rebuilt when that
    /// changes, so no state holds on to movies from the other library.
    func movieLibrary() -> some View {
        modifier(MovieLibraryContainer())
    }
}

private struct MovieLibraryContainer: ViewModifier {

    @AppStorage(DemoMode.activeKey) private var demoModeActive = false

    func body(content: Content) -> some View {
        content
            .id(demoModeActive)
            .modelContainer(MovieStore.current(demo: demoModeActive))
    }
}
