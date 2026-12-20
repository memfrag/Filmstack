//
//  Filmstack
//

import SwiftUI
import SwiftData
import NukeUI
import SwiftUIToolbox

/// The detail column — the most cinematic surface in the app. A wide hero image
/// (backdrop, or a blurred poster as a fallback) fades into the base color, with
/// the poster overlapping below it and the title set large and bold.
struct MovieDetailColumn: View {

    @Binding var selection: Movie?
    /// Fades the hero image into the list's purple background at its leading
    /// edge, for when the list sits right beside it (iPhone Duo in landscape).
    var fadesHeroLeadingEdge = false

    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(AppSettings.self) private var appSettings

    @State private var showingEditSheet = false
    @State private var showingDeleteConfirmation = false
    @State private var isRefreshingWatch = false
    /// How far the column reaches under the list beside it.
    @State private var heroLeadingInset: CGFloat = 0

    private let heroHeight: CGFloat = 220

    var body: some View {
        Group {
            if let movie = selection {
                content(for: movie)
                    #if os(iOS)
                    .ignoresSafeArea(edges: .top)
                    #endif
                    .sheet(isPresented: $showingEditSheet) {
                        MovieFormSheet(mode: .edit(movie))
                    }
                    .confirmationDialog(
                        "Delete \(movie.title)?",
                        isPresented: $showingDeleteConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Delete", role: .destructive) {
                            // Clear selection first so the detail stops rendering
                            // this movie before SwiftData deletes it.
                            selection = nil
                            MovieActions.delete(movie, in: context)
                        }
                    } message: {
                        Text("This removes the movie from your library.")
                    }
            } else {
                emptyState
            }
        }
        .background(Palette.base)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "film.stack")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(Palette.accent.opacity(0.8))
            Text("No Movie Selected")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.textPrimary)
            Text("Select a movie to see its details.")
                .foregroundStyle(Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Content

    private func content(for movie: Movie) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero(for: movie)
                        #if os(iOS)
                        // Backdrop art reaches under a bar on the side (iPhone
                        // Duo, iPhone in landscape); the text stays clear of it.
                        .ignoresSafeArea(edges: .horizontal)
                        #endif

                    posterAndTitle(for: movie)
                        .padding(.horizontal, 24)
                        .padding(.top, -90)

                    VStack(alignment: .leading, spacing: 22) {
                        if let overview = movie.overview, !overview.isEmpty {
                            section("Overview") { Text(overview) }
                        }
                        if !movie.cast.isEmpty {
                            section("Cast") { Text(movie.cast.joined(separator: ", ")) }
                        }
                        #if os(iOS)
                        HStack(alignment: .top, spacing: 24) {
                            section("My Rating") {
                                StarRatingView(rating: ratingBinding(for: movie), starSize: 17)
                            }
                            if let rating = movie.tmdbRating {
                                section("TMDB") { RatingBadge(rating: rating) }
                            }
                        }
                        #else
                        section("My Rating") {
                            StarRatingView(rating: ratingBinding(for: movie), starSize: 17)
                        }
                        #endif
                        if !movie.userNotes.isEmpty {
                            section("My Notes") { Text(movie.userNotes) }
                        }
                        whereToWatchSection(for: movie)
                        if let source = movie.source, !source.isEmpty {
                            section("Heard About It From") { Text(source) }
                        }
                        #if os(iOS)
                        HStack(alignment: .top, spacing: 24) {
                            section("Added") { Text(movie.dateAddedText) }
                            if let release = movie.releaseDateText {
                                section("Release Date") { Text(release) }
                            }
                        }
                        #else
                        section("Added") { Text(movie.dateAddedText) }
                        #endif
                        if let watched = movie.dateWatchedText {
                            section("Watched") { Text(watched) }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)

            #if os(macOS)
            actionBar(for: movie)
            #endif
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.leading } action: { heroLeadingInset = $0 }
        .task(id: movie.persistentModelID) {
            autoRefreshWatchIfStale(movie)
        }
        #if os(iOS)
        .toolbar { detailToolbar(for: movie) }
        #endif
    }

    /// Refreshes availability on open when it's never been fetched or is over a
    /// week old.
    private func autoRefreshWatchIfStale(_ movie: Movie) {
        guard movie.tmdbID != nil, !movie.isDemo else { return }
        let weekAgo = Date(timeIntervalSinceNow: -7 * 24 * 60 * 60)
        if let updated = movie.watchProvidersUpdatedAt, updated > weekAgo { return }
        refreshWatchProviders(for: movie)
    }

    // MARK: - Hero

    /// Only the image is stretched when the header is pulled down. The fade
    /// and scrim sit on top of it, outside the stretch, and only grow taller,
    /// so the fade keeps its width and stays put beside the list.
    private func hero(for movie: Movie) -> some View {
        heroImage(for: movie)
            .frame(height: heroHeight)
            .frame(maxWidth: .infinity)
            .clipped()
            .stretchyHeader()
            .overlay(alignment: .leading) {
                if fadesHeroLeadingEdge {
                    heroLeadingFade(for: movie)
                }
            }
            .overlay { Gradients.heroScrim().stretchedVertically() }
    }

    /// Dissolves the hero's leading edge into the list beside it: the image
    /// goes soft (a blurred copy), its shadows turn purple (a multiplied
    /// tint), then it reaches the list's flat purple (an eased fade), with
    /// faint grain so the fade doesn't look drawn.
    ///
    /// The column runs on under the list, and its leading inset can be a
    /// little wider than the list. Each layer is solid up to the inset so no
    /// bare image shows in between.
    private func heroLeadingFade(for movie: Movie) -> some View {
        ZStack(alignment: .leading) {
            // Color.clear takes exactly the hero's size; the filled image
            // inside it would otherwise spill out below the header.
            Color.clear
                .overlay { heroImage(for: movie).blur(radius: 24, opaque: true) }
                .clipped()
                // Stretched exactly like the image, so the copy lines up.
                .stretchyHeader()
                .mask(alignment: .leading) {
                    heroLeadingRamp(Gradients.heroLeadingBlurMask, solid: .black, width: 140)
                }

            heroLeadingRamp(Gradients.heroLeadingTint, solid: .white, width: 150)
                .blendMode(.multiply)

            heroLeadingRamp(Gradients.heroLeadingFade, solid: Gradients.heroLeadingFadeColor, width: 80)

            FilmGrain()
                .opacity(0.07)
                .blendMode(.overlay)
                // Only within the fade: none on the flat purple beside the
                // list, or it shows as a lighter strip.
                .mask(alignment: .leading) {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: heroLeadingInset)
                        Gradients.heroGrainMask.frame(width: 120)
                        Spacer(minLength: 0)
                    }
                }
                .stretchedVertically()
        }
    }

    /// Solid up to the leading inset, then `ramp` over `width`, then nothing.
    /// Keeps its width when the header stretches; only grows taller.
    private func heroLeadingRamp(_ ramp: LinearGradient, solid: Color, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            solid.frame(width: heroLeadingInset)
            ramp.frame(width: width)
            Spacer(minLength: 0)
        }
        .stretchedVertically()
    }

    @ViewBuilder private func heroImage(for movie: Movie) -> some View {
        if let backdrop = TMDBImage.backdropURL(path: movie.backdropPath) {
            LazyImage(url: backdrop) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else {
                    Gradients.hero
                }
            }
        } else if let poster = TMDBImage.posterURL(path: movie.posterPath, size: .detail) {
            // No backdrop: use a blurred, dimmed poster as an ambient hero.
            LazyImage(url: poster) { state in
                if let image = state.image {
                    image.resizable().scaledToFill().blur(radius: 38).opacity(0.55)
                } else {
                    Gradients.hero
                }
            }
        } else {
            Gradients.hero
        }
    }

    // MARK: - Poster + title

    private func posterAndTitle(for movie: Movie) -> some View {
        HStack(alignment: .bottom, spacing: 18) {
            PosterView(movie: movie, size: .detail, cornerRadius: 12)
                .frame(width: 132)
                .shadow(color: .black.opacity(0.6), radius: 14, y: 8)

            VStack(alignment: .leading, spacing: 8) {

                if !movie.isUpcoming {
                    #if os(macOS)
                    if let rating = movie.tmdbRating {
                        RatingBadge(rating: rating)
                    }
                    #endif
                }

                Text(movie.title)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 2) {
                    if let meta = metaLine(for: movie) {
                        Text(meta)
                    }
                    if let genres = movie.genresText {
                        Text(genres)
                    }
                }
                .font(.callout)
                .foregroundStyle(Palette.textSecondary)

                HStack(alignment: .top, spacing: 24) {
                    if let director = movie.director, !director.isEmpty {
                        labeledField("Director", director)
                    }
                    #if os(macOS)
                    if let release = movie.releaseDateText {
                        labeledField("Release Date", release)
                    }
                    #endif
                }
                .padding(.top, 4)
            }
            .padding(.bottom, 6)

            Spacer(minLength: 0)
        }
    }

    private func metaLine(for movie: Movie) -> String? {
        let value = [movie.yearText, movie.runtimeText]
            .compactMap { $0 }
            .joined(separator: " · ")
        return value.isEmpty ? nil : value
    }

    private func labeledField(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption2.bold())
                .foregroundStyle(Palette.accentBright)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Palette.textPrimary)
        }
    }

    // MARK: - Where to watch

    @ViewBuilder
    private func whereToWatchSection(for movie: Movie) -> some View {
        let hasManual = !(movie.streamingLocation ?? "").isEmpty
        // Demo movies are made up, so there's nowhere to watch them.
        if !movie.isDemo, movie.tmdbID != nil || hasManual || !movie.watchProviders.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("WHERE TO WATCH")
                        .font(.caption.bold())
                        .foregroundStyle(Palette.accentBright)
                    Spacer()
                    if movie.tmdbID != nil {
                        Button {
                            refreshWatchProviders(for: movie)
                        } label: {
                            if isRefreshingWatch {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.textSecondary)
                        .disabled(isRefreshingWatch)
                        .help("Refresh availability")
                    }
                }

                if !movie.watchProviders.isEmpty {
                    WatchProvidersView(providers: movie.watchProviders, justWatchURL: movie.justWatchURL)
                } else if hasManual {
                    Text(movie.streamingLocation ?? "")
                        .font(.body)
                        .foregroundStyle(Palette.textPrimary.opacity(0.92))
                } else {
                    Text("No streaming info yet — tap refresh to check availability.")
                        .font(.callout)
                        .foregroundStyle(Palette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func refreshWatchProviders(for movie: Movie) {
        guard let tmdbID = movie.tmdbID, !isRefreshingWatch else { return }
        isRefreshingWatch = true
        Task {
            defer { isRefreshingWatch = false }
            do {
                let availability = try await AppEnvironment.default.movieAPIClient
                    .fetchWatchProviders(tmdbID: tmdbID, region: appSettings.releaseRegion)
                // The movie may have been deleted while the request was in flight;
                // don't write back to a detached object.
                guard movie.modelContext != nil else { return }
                movie.apply(availability)
                try? context.save()
            } catch {
                // Availability refresh is best-effort; leave existing data in place.
            }
        }
    }

    private func ratingBinding(for movie: Movie) -> Binding<Double?> {
        Binding(
            get: { movie.userRating },
            set: { newValue in
                movie.userRating = newValue
                movie.updatedAt = Date()
                try? context.save()
            }
        )
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.caption.bold())
                .foregroundStyle(Palette.accentBright)
            content()
                .font(.body)
                .foregroundStyle(Palette.textPrimary.opacity(0.92))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Actions

    private func actionBar(for movie: Movie) -> some View {
        HStack(spacing: 12) {
            if movie.status == .watched {
                Button {
                    MovieActions.moveBackToQueue(movie, in: context)
                } label: {
                    Label("Move to Queue", systemImage: "arrow.uturn.left.circle.fill")
                }
                .buttonStyle(.filmAccent)
            } else {
                Button {
                    MovieActions.markWatched(movie, in: context)
                } label: {
                    Label("Mark as Watched", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.filmAccent)
            }

            Button {
                showingEditSheet = true
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .buttonStyle(.filmGlass)

            Menu {
                if movie.status == .queued {
                    Button("Move to Top") { MovieActions.moveToTop(movie, in: context) }
                    Button("Move to Bottom") { MovieActions.moveToBottom(movie, in: context) }
                    Divider()
                }
                if !movie.isDemo {
                    Button("Open in Letterboxd") { open(letterboxdURL(for: movie)) }
                    Button("Open in IMDb") { open(imdbURL(for: movie)) }
                    if showsFilmstaden {
                        Button("Open in Filmstaden") { openFilmstaden(for: movie) }
                    }
                    Divider()
                }
                Button("Delete", role: .destructive) { showingDeleteConfirmation = true }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.filmGlass)
            .fixedSize()

            Spacer(minLength: 0)
        }
        .padding(16)
        //.background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.separator).frame(height: 1)
        }
    }

    #if os(iOS)
    @ToolbarContentBuilder
    private func detailToolbar(for movie: Movie) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if movie.status == .watched {
                Button {
                    MovieActions.moveBackToQueue(movie, in: context)
                } label: {
                    Label("Move to Queue", systemImage: "arrow.uturn.left")
                }
            } else {
                Button {
                    MovieActions.markWatched(movie, in: context)
                } label: {
                    Label("Mark as Watched", systemImage: "checkmark")
                }
            }
        }
        ToolbarSpacer(placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { showingEditSheet = true } label: { Label("Edit", systemImage: "pencil") }
                if movie.status == .queued {
                    Button("Move to Top") { MovieActions.moveToTop(movie, in: context) }
                    Button("Move to Bottom") { MovieActions.moveToBottom(movie, in: context) }
                }
                Divider()
                if !movie.isDemo {
                    Button("Open in Letterboxd") { open(letterboxdURL(for: movie)) }
                    Button("Open in IMDb") { open(imdbURL(for: movie)) }
                    if showsFilmstaden {
                        Button("Open in Filmstaden") { openFilmstaden(for: movie) }
                    }
                    Divider()
                }
                Button("Delete", role: .destructive) { showingDeleteConfirmation = true }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
        }
    }
    #endif

    private func open(_ url: URL?) {
        guard let url else { return }
        openURL(url)
    }

    /// Filmstaden is a Swedish cinema chain.
    private var showsFilmstaden: Bool {
        appSettings.releaseRegion.uppercased() == "SE"
    }

    /// Opens the movie's Filmstaden page, which is addressed by the Swedish
    /// title: looked up on TMDB, falling back to the title we have.
    private func openFilmstaden(for movie: Movie) {
        let fallback = movie.title
        let tmdbID = movie.tmdbID
        Task {
            var title = fallback
            if let tmdbID,
               let swedish = try? await AppEnvironment.default.movieAPIClient
                .fetchLocalizedTitle(tmdbID: tmdbID, language: "sv-SE") {
                title = swedish
            }
            open(Filmstaden.url(title: title))
        }
    }
}

private extension View {

    /// The vertical half of `stretchyHeader()`: grows taller from the bottom
    /// by the same factor when the header is pulled down, keeping its width.
    /// For layers over the header that must cover the stretched image but
    /// not widen with it, such as the leading fade.
    func stretchedVertically() -> some View {
        visualEffect { effect, geometry in
            let height = geometry.size.height
            let pull = max(0, geometry.frame(in: .scrollView).minY)
            let scale = height > 0 ? (height + pull) / height : 1
            return effect.scaleEffect(x: 1, y: scale, anchor: .bottom)
        }
    }
}

#if DEBUG
#Preview {
    MovieDetailColumn(selection: .constant(SampleMovies.makeMovies().first))
        .appEnvironment(.mock())
        .modelContainer(MovieStore.previewContainer)
        .frame(width: 420, height: 760)
}
#endif
