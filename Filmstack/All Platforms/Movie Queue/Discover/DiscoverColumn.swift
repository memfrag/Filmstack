//
//  Filmstack
//

import SwiftUI
import SwiftData
import NukeUI

/// Browses a TMDB Discover list (now playing / popular / top rated / upcoming) as
/// a poster grid. Tapping a movie opens the add-to-queue confirmation.
struct DiscoverColumn: View {

    let list: DiscoverList
    @Binding var selection: BrowseSelection?

    @Environment(AppSettings.self) private var appSettings
    @Query private var libraryMovies: [Movie]
    private let store = DiscoverStore.shared
    /// List or grid, remembered per list; grid by default.
    @AppStorage private var viewModeRaw: String

    init(list: DiscoverList, selection: Binding<BrowseSelection?>) {
        self.list = list
        self._selection = selection
        _viewModeRaw = AppStorage(wrappedValue: LibraryViewMode.grid.rawValue,
                                  "filmstack.libraryViewMode.discover.\(list.rawValue)")
    }

    /// "For You" picks per list, best first, with why each might appeal.
    @State private var picks: [DiscoverList: [(tmdbID: Int, reason: String)]] = [:]
    @State private var showsForYou = false
    @State private var isRecommending = false
    @State private var recommendError: String?

    private var currentPicks: [(tmdbID: Int, reason: String)] {
        if list == .forYou {
            return ForYouPicks.shared.picks.map { ($0.result.tmdbID, $0.reason) }
        }
        return showsForYou ? picks[list] ?? [] : []
    }

    /// Fetches the list again; for For You, makes a new round of picks.
    private func reload() {
        if list == .forYou {
            let library = libraryMovies
            let region = appSettings.releaseRegion
            Task {
                await ForYouPicks.shared.refresh(library: library, region: region,
                                                 client: AppEnvironment.default.movieAPIClient, force: true)
            }
        } else {
            picks[list] = nil
            Task { await store.refresh(list, region: region) }
        }
    }

    private func reason(for movie: MovieSearchResult) -> String? {
        currentPicks.first { $0.tmdbID == movie.tmdbID }?.reason
    }

    /// With For You on, the picks lead the list in rank order.
    private func ordered(_ movies: [MovieSearchResult]) -> [MovieSearchResult] {
        let ranks = Dictionary(uniqueKeysWithValues: currentPicks.enumerated().map { ($1.tmdbID, $0) })
        guard !ranks.isEmpty else { return movies }
        return movies.enumerated()
            .sorted { lhs, rhs in
                (ranks[lhs.element.tmdbID] ?? Int.max, lhs.offset) < (ranks[rhs.element.tmdbID] ?? Int.max, rhs.offset)
            }
            .map(\.element)
    }

    private var hasMovies: Bool {
        if case .loaded(let movies) = store.phase(for: list) { !movies.isEmpty } else { false }
    }

    private func toggleForYou() {
        if showsForYou {
            withAnimation { showsForYou = false }
            return
        }
        showForYou(silently: false)
    }

    /// Ranks the list against the user's favorites and puts the picks first.
    /// `silently` (when the list does this by itself) skips the error alert,
    /// e.g. when nothing has been rated yet.
    private func showForYou(silently: Bool) {
        if picks[list] != nil {
            withAnimation { showsForYou = true }
            return
        }
        guard case .loaded(let movies) = store.phase(for: list) else { return }
        isRecommending = true
        let list = list
        Task {
            defer { isRecommending = false }
            do {
                let result = try await DiscoverRecommender.recommend(from: movies, library: libraryMovies)
                picks[list] = result
                withAnimation { showsForYou = true }
            } catch is CancellationError {
            } catch {
                if !silently { recommendError = FilmstackAI.message(for: error) }
            }
        }
    }

    private var viewMode: LibraryViewMode {
        LibraryViewMode(rawValue: viewModeRaw) ?? .grid
    }

    private var viewPickerPlacement: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }


    private var region: String? { appSettings.releaseRegion }

    /// TMDB IDs already in the library.
    private var libraryTMDBIDs: Set<Int> {
        Set(libraryMovies.compactMap(\.tmdbID))
    }

    var body: some View {
        // The header is a top bar the content scrolls beneath, as in the
        // library sections.
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaBar(edge: .top) { header }
            .filmWindowBackground()
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("")
        #else
        .navigationTitle(list.title)
        #endif
        .toolbar {
        ToolbarItem(placement: viewPickerPlacement) {
            Menu {
                Picker("View", selection: $viewModeRaw) {
                    Label("List", systemImage: "list.bullet").tag(LibraryViewMode.list.rawValue)
                    Label("Grid", systemImage: "square.grid.2x2").tag(LibraryViewMode.grid.rawValue)
                }
                .pickerStyle(.inline)
            } label: {
                Label("View", systemImage: viewMode == .grid ? "square.grid.2x2" : "list.bullet")
            }
        }
            if FilmstackAI.isAvailable, list != .forYou {
                ToolbarItem {
                    Button(action: toggleForYou) {
                        if isRecommending {
                            ProgressView()
                        } else {
                            Label("For You", systemImage: showsForYou ? "sparkles.rectangle.stack.fill" : "sparkles")
                        }
                    }
                    .help("Put the movies most like your favorites first")
                    .disabled(isRecommending || !hasMovies)
                }
            }
            ToolbarItem {
                Button(action: reload) {
                    Label(list == .forYou ? "New Picks" : "Refresh", systemImage: "arrow.clockwise")
                }
                .help(list == .forYou ? "Pick new movies for you now" : "Load the list again")
                .disabled(store.phase(for: list) == .loading || ForYouPicks.shared.isRefreshing)
            }
        }
        .task(id: list) {
            showsForYou = false
            await store.ensureLoaded(list, region: region)
            if list == .forYou, ForYouPicks.shared.isDue {
                await ForYouPicks.shared.refresh(library: libraryMovies, region: appSettings.releaseRegion,
                                                 client: AppEnvironment.default.movieAPIClient)
            }
            if list.recommendsAutomatically, FilmstackAI.isAvailable, hasMovies, !isRecommending {
                showForYou(silently: true)
            }
        }
        .alert("Couldn't Recommend", isPresented: Binding(
            get: { recommendError != nil },
            set: { if !$0 { recommendError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(recommendError ?? "")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(list.title)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Palette.textPrimary)
            if !currentPicks.isEmpty {
                Label("\(currentPicks.count) for you", systemImage: "sparkles")
                    .font(.title3)
                    .foregroundStyle(Palette.accentBright)
            } else if case .loaded(let movies) = store.phase(for: list), list != .forYou {
                Text("\(movies.count) movies")
                    .font(.title3)
                    .foregroundStyle(Palette.textSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch store.phase(for: list) {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let movies) where movies.isEmpty && list == .forYou:
            ContentUnavailableView("No Picks Yet", systemImage: "sparkles",
                                   description: Text(FilmstackAI.isAvailable
                                       ? "Twice a week, Filmstack picks new movies like the ones you've rated highest."
                                       : "Picks for you need Apple Intelligence."))
        case .loaded(let movies) where movies.isEmpty:
            ContentUnavailableView("Nothing Here", systemImage: "film",
                                   description: Text("TMDB returned no movies for this list."))
        case .loaded(let movies):
            if viewMode == .grid {
                grid(movies)
            } else {
                listView(movies)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again", action: reload)
            }
        }
    }

    private func grid(_ movies: [MovieSearchResult]) -> some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 100, maximum: 150), spacing: 16)],
                spacing: 18
            ) {
                ForEach(ordered(movies)) { movie in
                    posterCard(movie)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 2)
            .padding(.bottom, 16)
        }
    }

    private func listView(_ movies: [MovieSearchResult]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(ordered(movies)) { movie in
                    row(movie)
                    Divider().overlay(Palette.hairline).padding(.leading, 20)
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 16)
        }
    }

    private func row(_ movie: MovieSearchResult) -> some View {
        let isSelected = selection?.id == movie.id
        let inLibrary = libraryTMDBIDs.contains(movie.tmdbID)
        return Button {
            selection = BrowseSelection(result: movie)
        } label: {
            HStack(spacing: 14) {
                poster(movie)
                    .frame(width: 50, height: 75)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isSelected ? Palette.accent : Palette.hairline,
                                          lineWidth: isSelected ? 2 : 1)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(movie.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(inLibrary ? Palette.accentBright : Palette.textPrimary)
                        .lineLimit(2)
                    if let year = movie.releaseYear {
                        Text(String(year))
                            .font(.subheadline)
                            .foregroundStyle(Palette.textSecondary)
                    }
                    if let reason = reason(for: movie) {
                        Label(reason, systemImage: "sparkles")
                            .font(.footnote)
                            .foregroundStyle(Palette.accentBright)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if inLibrary { inLibraryBadge }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func posterCard(_ movie: MovieSearchResult) -> some View {
        let isSelected = selection?.id == movie.id
        let inLibrary = libraryTMDBIDs.contains(movie.tmdbID)
        return Button {
            selection = BrowseSelection(result: movie)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                poster(movie)
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Palette.accent : Palette.hairline,
                                          lineWidth: isSelected ? 3 : 1)
                    }
                    .overlay(alignment: .topTrailing) {
                        if inLibrary { inLibraryBadge.padding(6) }
                    }
                    .shadow(color: isSelected ? Palette.accent.opacity(0.4) : .black.opacity(0.4),
                            radius: isSelected ? 10 : 5, y: 3)

                Text(movie.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(inLibrary ? Palette.accentBright : Palette.textSecondary)
                    .lineLimit(1)
                if let reason = reason(for: movie) {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(Palette.accentBright)
                        .lineLimit(2, reservesSpace: true)
                }
            }
            .opacity(inLibrary ? 0.92 : 1)
        }
        .buttonStyle(.plain)
    }

    private var inLibraryBadge: some View {
        Image(systemName: "checkmark")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(5)
            .background(Palette.accent, in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.25)) }
            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
            .accessibilityLabel("In your library")
    }

    @ViewBuilder private func poster(_ movie: MovieSearchResult) -> some View {
        if let url = TMDBImage.posterURL(path: movie.posterPath, size: .detail) {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else {
                    posterPlaceholder
                }
            }
        } else {
            posterPlaceholder
        }
    }

    private var posterPlaceholder: some View {
        Rectangle()
            .fill(.fill.tertiary)
            .overlay { Image(systemName: "film").foregroundStyle(.secondary) }
    }
}
