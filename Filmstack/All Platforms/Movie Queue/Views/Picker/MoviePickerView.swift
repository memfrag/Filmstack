//
//  Filmstack
//

import SwiftUI
import SwiftData
import NukeUI

/// A modal "help me pick" view: the queue as a 3D shelf of DVD cases.
///
/// The cases stream in on open and settle with a random movie pulled out.
/// Tapping the front case flips it to its back cover; "Open Full Details"
/// dismisses and selects the movie in the queue.
struct MoviePickerView: View {

    let movies: [Movie]
    let title: String
    let position: (Movie) -> Int?
    let onOpenDetails: (Movie) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var appSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scroll: ScrollPosition
    @State private var offset: CGFloat
    /// The movie the picker opened on. State, so a parent re-render (which
    /// re-runs init and rolls a new random start) can't move it mid-intro.
    @State private var initialIndex: Int
    @State private var flippedID: PersistentIdentifier?
    @State private var intro: CGFloat = 0
    @State private var chromeVisible = false
    @State private var scrollPhase: ScrollPhase = .idle
    /// The shelf is coasting slowly within a hair of a case: as good as
    /// settled, a beat before the scroll view reports idle.
    @State private var isNearRest = false
    @State private var lastOffsetSample: (offset: CGFloat, time: Date)?
    /// The movie the blurred background shows. Held while the shelf moves and
    /// only updated once it comes to rest, so the backdrop doesn't flicker.
    @State private var backgroundMovieID: PersistentIdentifier?
    @FocusState private var keyboardFocused: Bool
    @State private var contentSize: CGSize = .zero
    @State private var bottomInset: CGFloat = 0

    init(
        movies: [Movie],
        title: String,
        position: @escaping (Movie) -> Int?,
        onOpenDetails: @escaping (Movie) -> Void
    ) {
        self.movies = movies
        self.title = title
        self.position = position
        self.onOpenDetails = onOpenDetails
        // Open on a random movie, so the picker doesn't always suggest the same one.
        let start = movies.indices.randomElement() ?? 0
        _initialIndex = State(initialValue: start)
        _offset = State(initialValue: CGFloat(start))
        if movies.indices.contains(start) {
            _scroll = State(initialValue: ScrollPosition(id: movies[start].persistentModelID, anchor: .center))
        } else {
            _scroll = State(initialValue: ScrollPosition(idType: PersistentIdentifier.self))
        }
    }

    /// Where the shelf is drawn: pinned to the opening movie during the intro.
    private var displayOffset: CGFloat {
        isSettled ? offset : CGFloat(initialIndex)
    }

    private var focusedIndex: Int {
        min(max(Int(displayOffset.rounded()), 0), max(movies.count - 1, 0))
    }

    /// The shelf counts as moving until it is idle, or until it is coasting
    /// to a stop right on a case (never while a finger is on it).
    private var isMoving: Bool {
        switch scrollPhase {
        case .idle: false
        case .decelerating, .animating: !isNearRest
        default: true
        }
    }

    /// The case that is slid out of the crate: whichever is nearest the focus
    /// right now, even mid-scroll. Each case animates its own slide, so one
    /// that loses the focus glides back in from wherever it got to.
    private var pullIndex: Int? { focusedIndex }

    private var backgroundMovie: Movie? {
        guard let backgroundMovieID else { return focusedMovie }
        return movies.first { $0.persistentModelID == backgroundMovieID } ?? focusedMovie
    }

    /// +1 when the shelf moved forward from the settled movie, -1 when back.
    /// Updated while scrolling, so it is in place before the title swaps.
    @State private var titleDirection: CGFloat = 1

    private func settleBackground() {
        guard !isMoving, abs(offset - offset.rounded()) < 0.15,
              backgroundMovieID != focusedMovie?.persistentModelID else { return }
        withAnimation(.easeInOut(duration: 0.5)) {
            backgroundMovieID = focusedMovie?.persistentModelID
        }
    }

    private var focusedMovie: Movie? {
        movies.indices.contains(focusedIndex) ? movies[focusedIndex] : nil
    }

    /// True once the intro animation has finished. `intro` itself jumps to 1
    /// as soon as the animation starts, so it can't gate the pinned offset.
    @State private var introDone = false

    // Smart Pick (Apple Intelligence)
    @State private var askingSmartPick = false
    @State private var smartPickRequest = ""
    @State private var isSmartPicking = false
    /// What Smart Pick is looking for, shown in the header while it thinks.
    @State private var smartPickQuery = ""
    @State private var smartPickError: String?
    /// The movie Smart Pick chose and why; shown under its title.
    @State private var smartPickReason: (id: PersistentIdentifier, text: String)?

    private var isSettled: Bool { introDone }

    var body: some View {
        // The backdrop is its own full-screen layer rather than a background
        // of the content: as a background it stopped at the content's safe
        // area on the right, leaving the folded iPhone Duo's side bar black.
        // It's drawn in an overlay of a clear, screen-sized layer, so the
        // oversized (scaled-to-fill) poster can't widen the layout.
        //
        // Close is a toolbar item, so the system places it: at the top on
        // iPhone, in the side bar on the unfolded iPhone Duo. There's no
        // confirm: a movie's details open from its flipped case.
        NavigationStack {
            ZStack {
                Color.clear
                    .overlay { background }
                    .ignoresSafeArea()
                content
            }
            .toolbar { toolbarContent }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            #endif
        }
        .preferredColorScheme(.dark)
        .focusable()
        .focusEffectDisabled()
        .focused($keyboardFocused)
        .onKeyPress(.leftArrow) { step(-1) }
        .onKeyPress(.rightArrow) { step(1) }
        .onKeyPress(.return) { toggleFlip() }
        .onKeyPress(.space) { toggleFlip() }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            titleBlock
                .opacity(chromeVisible ? 1 : 0)
            shelf
            bottomBar
                .opacity(chromeVisible ? 1 : 0)
                .offset(y: chromeVisible ? 0 : 20)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { contentSize = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .onChange(of: isMoving) { settleBackground() }
        .task(id: backgroundMovie?.persistentModelID) {
            if let movie = backgroundMovie { await refreshProvidersIfStale(movie) }
        }
        .onChange(of: offset) { _, newOffset in
            let now = Date()
            if let last = lastOffsetSample {
                let elapsed = max(now.timeIntervalSince(last.time), 1.0 / 240)
                let velocity = (newOffset - last.offset) / CGFloat(elapsed)
                // Where the coast would end at this velocity (scroll views
                // decelerate roughly exponentially, ~0.35 s time constant).
                // Settled only once that is the case the shelf is already on,
                // so slowly passing a case never counts.
                let projected = newOffset + velocity * 0.35
                let nearRest = abs(newOffset - newOffset.rounded()) < 0.15
                    && projected.rounded() == newOffset.rounded()
                    && abs(projected - newOffset.rounded()) < 0.2
                if nearRest != isNearRest { isNearRest = nearRest }
            }
            lastOffsetSample = (newOffset, now)
            if !isMoving { settleBackground() }
        }
        .onChange(of: focusedIndex) { _, newIndex in
            if let settled = movies.firstIndex(where: { $0.persistentModelID == backgroundMovie?.persistentModelID }),
               newIndex != settled {
                titleDirection = newIndex > settled ? 1 : -1
            }
            settleBackground()
            if flippedID != nil, flippedID != focusedMovie?.persistentModelID {
                setFlipped(nil)
            }
        }
        .onChange(of: movies.count) { _, count in
            if count == 0 { dismiss() }
        }
        #if os(iOS)
        .sensoryFeedback(.selection, trigger: focusedIndex)
        #endif
        .task { await playIntro() }
        .alert("Smart Pick", isPresented: $askingSmartPick) {
            TextField("Something short and funny", text: $smartPickRequest)
            Button("Pick", action: smartPick)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Describe what you're in the mood for.")
        }
        .alert("Couldn't Pick", isPresented: Binding(
            get: { smartPickError != nil },
            set: { if !$0 { smartPickError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(smartPickError ?? "")
        }
    }

    private var shelf: some View {
        DVDShelf(
            movies: movies,
            position: position,
            scroll: $scroll,
            scrollOffset: $offset,
            offset: displayOffset,
            flippedID: flippedID,
            intro: intro,
            pullIndex: pullIndex,
            isInteractive: isSettled,
            onPhaseChange: { scrollPhase = $0 },
            onTapCase: tapCase,
            onTapFlipped: { setFlipped(nil) },
            onOpenDetails: openDetails
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Out of focus while Smart Pick thinks; it sharpens again as the
        // shelf slides to the pick.
        .blur(radius: isSmartPicking ? 10 : 0)
        .opacity(isSmartPicking ? 0.7 : 1)
        .allowsHitTesting(!isSmartPicking)
        .animation(.smooth(duration: 0.45), value: isSmartPicking)
    }

    // MARK: - Chrome

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", role: .close) {
                dismiss()
            }
        }
        if !isWide {
            ToolbarItem(placement: .principal) {
                Text("\(title.uppercased()) · \(movies.count == 1 ? "1 MOVIE" : "\(movies.count) MOVIES")")
                    .font(.caption.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    /// The shelf is moving after the intro (scroll, arrow keys or
    /// Random Pick).
    private var headerInMotion: Bool { isSettled && isMoving }

    @ViewBuilder private var titleBlock: some View {
        // On wide screens the title sits top right, over the open space
        // beside the shelf's far end, rather than centred above it.
        VStack(alignment: isWide ? .trailing : .center, spacing: 6) {
            if let movie = backgroundMovie {
                Group {
                    // One line: shrink to fit first, then truncate.
                    Text(movie.title)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .truncationMode(.tail)
                    Text(subtitle(for: movie))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                    statusRow(for: movie)
                        .padding(.top, 4)
                }
                .id(movie.persistentModelID)
                .transition(MotionBlurTransition(direction: titleDirection))
            }
        }
        .multilineTextAlignment(isWide ? .trailing : .center)
        .frame(maxWidth: isWide ? max(contentSize.width * 0.5, 320) : .infinity,
               alignment: isWide ? .trailing : .center)
        // Fixed height (title, subtitle and icon row), so the header never
        // moves the crate below it, whatever it contains.
        .frame(maxWidth: .infinity, alignment: isWide ? .trailing : .center)
        .frame(height: 92, alignment: .top)
        .padding(.horizontal, isWide ? 40 : 24)
        .padding(.top, isWide ? 12 : 14)
        .animation(.smooth(duration: 0.45), value: backgroundMovie?.persistentModelID)
        .modifier(MotionSmear(isActive: headerInMotion))
    }

    /// Under the title: what Smart Pick is looking for while it thinks, then
    /// why it chose the movie; otherwise where to watch it.
    @ViewBuilder private func statusRow(for movie: Movie) -> some View {
        if isSmartPicking {
            // Where the pick's reason will appear, so it's clear what's
            // happening and what it's looking for.
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .symbolEffect(.variableColor.iterative.reversing, isActive: true)
                Text("Finding “\(smartPickQuery)”…")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(.footnote.weight(.medium))
            // White like the subtitle: an accent colour clashes with some
            // posters' backgrounds.
            .foregroundStyle(.white.opacity(0.9))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Smart Pick is finding \(smartPickQuery)")
        } else if let reason = smartPickReason, reason.id == movie.persistentModelID {
            Label(reason.text, systemImage: "sparkles")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        } else {
            ProviderIconRow(providers: movie.watchProviders)
        }
    }

    private func subtitle(for movie: Movie) -> String {
        [movie.yearText, movie.genres.first, movie.runtimeText]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
            if movies.count > 1 {
                HStack(spacing: 12) {
                    Button(action: pickForMe) {
                        Label("Random", systemImage: "shuffle")
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(.filmGlass)
                    .disabled(!isSettled || isSmartPicking)

                    if FilmstackAI.isAvailable {
                        Button {
                            askingSmartPick = true
                        } label: {
                            Label {
                                Text(isSmartPicking ? "Thinking…" : "Smart")
                            } icon: {
                                Image(systemName: "sparkles")
                                    .symbolEffect(.variableColor.iterative.reversing, isActive: isSmartPicking)
                            }
                            .padding(.horizontal, 10)
                            .contentTransition(.opacity)
                        }
                        .buttonStyle(.filmGlass)
                        // Not dimmed while thinking: it's the busy indicator.
                        .disabled(!isSettled)
                        .allowsHitTesting(!isSmartPicking)
                        .animation(.smooth(duration: 0.25), value: isSmartPicking)
                    }
                }
            }
        }
        // On wide screens the buttons sit in the corner, as far from the
        // left edge as the home indicator's safe area puts them from the
        // bottom, so both gaps match.
        .padding(.bottom, isWide ? 0 : 20)
        .frame(minHeight: 60, alignment: isWide ? .bottom : .center)
        .padding(.leading, isWide ? max(bottomInset, 16) : 0)
        .frame(maxWidth: .infinity, alignment: isWide ? .leading : .center)
    }

    /// A wide iPhone screen (the unfolded iPhone Duo in landscape): no
    /// caption at the top, the title higher up and the pick buttons at the
    /// left, all to give the shelf more room. Same rule as the shelf's
    /// shallower angle.
    private var isWide: Bool {
        #if os(iOS)
        contentSize.width > contentSize.height * 1.3
        #else
        false
        #endif
    }

    @ViewBuilder private var background: some View {
        ZStack {
            // The generic backdrop, seen while the shelf moves (and for movies
            // without a poster): the app's wash with a bright violet glow in the
            // middle, so the dark cases keep their contrast.
            Gradients.window
            RadialGradient(
                colors: [
                    Palette.accentBright.opacity(0.75),
                    Palette.accent.opacity(0.45),
                    Palette.accent.opacity(0)
                ],
                center: UnitPoint(x: 0.5, y: 0.52),
                startRadius: 0,
                endRadius: 520
            )
            if let movie = backgroundMovie,
               let url = TMDBImage.posterURL(path: movie.posterPath, size: .thumbnail) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    }
                }
                .id(movie.persistentModelID)
                .transition(MotionBlurTransition(direction: titleDirection))
                .blur(radius: 60)
                .scaleEffect(1.3)
                // Kept bright, so the dark cases stand out against it.
                .saturation(1.15)
                .brightness(0.06)
                // While the shelf moves, fall back to the generic wash; the
                // settled movie's backdrop fades in once it comes to rest.
                .opacity(headerInMotion ? 0 : 1)
                .animation(.easeInOut(duration: 0.4), value: headerInMotion)
            }
            Color.black.opacity(0.12)
            // A soft scrim behind the header keeps the white title readable
            // over bright backdrops.
            LinearGradient(
                colors: [.black.opacity(0.45), .black.opacity(0)],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.35)
            )
        }
        .animation(.easeInOut(duration: 0.5), value: backgroundMovie?.persistentModelID)
        .clipped()
        .ignoresSafeArea()
    }

    // MARK: - Actions

    private func playIntro() async {
        keyboardFocused = true
        // Make sure the input scroll view really sits on the opening movie,
        // so nothing jumps when the intro hands over to it.
        if movies.indices.contains(initialIndex) {
            scroll.scrollTo(id: movies[initialIndex].persistentModelID, anchor: .center)
        }
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.35)) {
                intro = 1
                chromeVisible = true
            } completion: {
                introDone = true
            }
            return
        }
        withAnimation(.timingCurve(0.25, 0.6, 0.3, 1, duration: 1.9)) {
            intro = 1
        } completion: {
            introDone = true
        }
        try? await Task.sleep(for: .seconds(1.4))
        withAnimation(.smooth(duration: 0.4)) {
            chromeVisible = true
        }
    }

    private func tapCase(_ index: Int) {
        guard movies.indices.contains(index) else { return }
        if index == focusedIndex {
            setFlipped(movies[index].persistentModelID)
        } else {
            scrollTo(index, animated: true)
        }
    }

    private func toggleFlip() -> KeyPress.Result {
        guard isSettled, let movie = focusedMovie else { return .ignored }
        setFlipped(flippedID == nil ? movie.persistentModelID : nil)
        return .handled
    }

    /// Fetches where the settled movie can be watched when that has never been
    /// fetched or is over a week old (as the detail view does). Best-effort.
    private func refreshProvidersIfStale(_ movie: Movie) async {
        guard let tmdbID = movie.tmdbID, !movie.isDemo else { return }
        let weekAgo = Date(timeIntervalSinceNow: -7 * 24 * 60 * 60)
        if let updated = movie.watchProvidersUpdatedAt, updated > weekAgo { return }
        guard let availability = try? await AppEnvironment.default.movieAPIClient
            .fetchWatchProviders(tmdbID: tmdbID, region: appSettings.releaseRegion),
              movie.modelContext != nil else { return }
        withAnimation(.smooth(duration: 0.3)) {
            movie.watchProviders = availability.providers
        }
        movie.justWatchURL = availability.link
        movie.watchProvidersUpdatedAt = Date()
        movie.updatedAt = Date()
        try? context.save()
    }

    private func setFlipped(_ id: PersistentIdentifier?) {
        withAnimation(.spring(duration: 0.85, bounce: 0.1)) {
            flippedID = id
        }
    }

    private func step(_ delta: Int) -> KeyPress.Result {
        guard isSettled, !movies.isEmpty else { return .ignored }
        scrollTo(min(max(focusedIndex + delta, 0), movies.count - 1), animated: true)
        return .handled
    }

    private func scrollTo(_ index: Int, animated: Bool) {
        guard movies.indices.contains(index) else { return }
        let id = movies[index].persistentModelID
        if animated {
            withAnimation(.smooth(duration: 0.45)) {
                scroll.scrollTo(id: id, anchor: .center)
            }
        } else {
            scroll.scrollTo(id: id, anchor: .center)
        }
    }

    /// Asks Apple Intelligence for the movie that best fits the request and
    /// scrolls to it, showing the reason under its title.
    private func smartPick() {
        let request = smartPickRequest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return }
        smartPickQuery = request
        withAnimation(.smooth(duration: 0.25)) { isSmartPicking = true }
        Task {
            defer { withAnimation(.smooth(duration: 0.25)) { isSmartPicking = false } }
            do {
                let result = try await SmartPicker.pick(from: movies, request: request)
                guard movies.indices.contains(result.index) else { return }
                let id = movies[result.index].persistentModelID
                smartPickReason = (id, result.reason)
                setFlipped(nil)
                withAnimation(.smooth(duration: 0.9)) {
                    scroll.scrollTo(id: id, anchor: .center)
                }
            } catch {
                smartPickError = FilmstackAI.message(for: error)
            }
        }
    }

    private func pickForMe() {
        let candidates = movies.indices.filter { $0 != focusedIndex }
        guard let pick = candidates.randomElement() else { return }
        setFlipped(nil)
        let id = movies[pick].persistentModelID
        withAnimation(.smooth(duration: 0.9)) {
            scroll.scrollTo(id: id, anchor: .center)
        }
    }

    /// Confirms the movie named in the header: closes the picker and opens
    /// its details. Disabled until the shelf has come to rest on it.
    private func openDetails(_ movie: Movie) {
        onOpenDetails(movie)
        dismiss()
    }
}

#if DEBUG
#Preview {
    let container = MovieStore.previewContainer
    let movies = SampleMovies.makeMovies()
    MoviePickerView(
        movies: movies,
        title: "Queue",
        position: { movie in movies.firstIndex { $0 === movie }.map { $0 + 1 } },
        onOpenDetails: { _ in }
    )
    .modelContainer(container)
    .environment(AppSettings.mock())
}
#endif

/// Swaps the title like it is whipping past: the old one smears off in the
/// direction of travel and the new one smears in from the other side.
private struct MotionBlurTransition: Transition {

    /// +1 moving forward (content travels left), -1 moving back.
    let direction: CGFloat

    func body(content: Content, phase: TransitionPhase) -> some View {
        let t = abs(phase.value)
        content
            .scaleEffect(x: 1 + 0.35 * t, y: 1 - 0.04 * t)
            .blur(radius: 9 * t)
            .offset(x: -phase.value * direction * 70)
            .opacity(1 - t)
    }
}

/// Smears the header as soon as the shelf starts moving; it sharpens again
/// when the shelf settles (swapping to the new movie if the focus changed).
private struct MotionSmear: ViewModifier {

    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: isActive ? 1.12 : 1, y: 1)
            .blur(radius: isActive ? 7 : 0)
            .opacity(isActive ? 0.55 : 1)
            .animation(.smooth(duration: isActive ? 0.18 : 0.35), value: isActive)
    }
}
