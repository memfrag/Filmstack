//
//  Filmstack
//

import SwiftUI
import SwiftData
import AppDesign
import AppRouting

/// Three-column `NavigationSplitView` root used on iPad (regular width), macOS, and
/// visionOS: sidebar (library sections) → movie list → movie detail.
///
/// Shares the `Router<MainRouting>.activeSelectable` selection with `PhoneTabRoot`,
/// so the selected library section persists across iPad compact↔regular transitions.
struct SplitRoot: View {

    @Environment(Router<MainRouting>.self) private var router

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    /// Selection is remembered per library section, so switching sections and
    /// returning preserves what was selected. Shared with the tab layout (see
    /// `RootView`).
    @Binding var selections: [MainRouting.Selectable: Movie]
    /// The first movie in each library section. On iPhone Duo and iPad it
    /// fills the detail column until a movie is picked, instead of an empty
    /// placeholder. It isn't a selection, so the tab layout doesn't push it.
    @State private var firstMovies: [MainRouting.Selectable: Movie] = [:]
    @State private var discoverSelection: BrowseSelection?

    var body: some View {
        @Bindable var router = router

        NavigationSplitView(columnVisibility: $columnVisibility) {
            Sidebar(selection: $router.activeSelectable)
        } content: {
            Group {
                if let list = router.activeSelectable.discoverList {
                    DiscoverColumn(list: list, selection: $discoverSelection)
                } else if router.activeSelectable == .letterboxd {
                    LetterboxdColumn(selection: $discoverSelection)
                } else if router.activeSelectable == .profile {
                    NavigationStack {
                        SettingsScreen()
                    }
                } else {
                    let section = router.activeSelectable
                    MovieListColumn(
                        section: section,
                        selection: selectionBinding,
                        onFirstMovieChange: { firstMovies[section] = $0 }
                    )
                }
            }
            .id(router.activeSelectable)
        } detail: {
            detailColumn
                .ignoresSafeArea(edges: .top)
        }
        .toolbar(removing: .title)
        #if os(macOS)
        .toolbarBackground(.clear, for: .windowToolbar)
        #endif
        .onChange(of: router.activeSelectable) { discoverSelection = nil }
        // A tapped notification (Opening This Week) selects its list.
        .onChange(of: NotificationRouter.shared.pendingDiscoverList, initial: true) { _, list in
            guard let list else { return }
            router.activeSelectable = .discover(list)
            NotificationRouter.shared.pendingDiscoverList = nil
        }
        #if os(macOS)
        // macOS has a Settings window instead of a Settings section.
        .onAppear {
            if router.activeSelectable == .profile { router.activeSelectable = .queue }
        }
        #endif
    }

    @ViewBuilder private var detailColumn: some View {
        if router.activeSelectable == .profile {
            Palette.base
        } else if router.activeSelectable.isExternalBrowse {
            if let result = discoverSelection {
                DiscoverDetailColumn(selection: result)
            } else {
                discoverEmptyState
            }
        } else {
            MovieDetailColumn(selection: selectionBinding)
        }
    }

    private var discoverEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(Palette.accent.opacity(0.8))
            Text("Discover Movies")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
            Text("Select a movie to see details and add it to your library.")
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.base)
    }

    private var selectionBinding: Binding<Movie?> {
        Binding(
            get: {
                let section = router.activeSelectable
                #if os(iOS)
                return selections[section] ?? firstMovies[section]
                #else
                return selections[section]
                #endif
            },
            set: { selections[router.activeSelectable] = $0 }
        )
    }
}

#if DEBUG
#Preview {
    SplitRoot(selections: .constant([:]))
        .appEnvironment(.mock())
        .modelContainer(MovieStore.previewContainer)
}
#endif
