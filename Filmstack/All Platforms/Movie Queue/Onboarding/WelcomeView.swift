//
//  Filmstack
//

import SwiftUI

/// The first-launch screen: add a TMDB key, try demo mode, or skip for now.
struct WelcomeView: View {

    /// Runs once the user has made a choice.
    var onFinish: () -> Void

    @State private var model: TMDBKeySettingsModel
    @FocusState private var tokenFocused: Bool

    private let tokenURL = URL(string: "https://www.themoviedb.org/settings/api")!

    init(model: TMDBKeySettingsModel = TMDBKeySettingsModel(), onFinish: @escaping () -> Void) {
        _model = State(wrappedValue: model)
        self.onFinish = onFinish
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                header
                keyCard
                demoCard
                Button("Set Up Later") { onFinish() }
                    .buttonStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(Palette.textSecondary)
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 24)
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .filmWindowBackground()
        .foregroundStyle(Palette.textPrimary)
        .onChange(of: model.isConfigured) { _, configured in
            if configured { onFinish() }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(Palette.accentBright)
            Text("Welcome to Filmstack")
                .font(.largeTitle.bold())
            Text("Keep track of what to watch, what's coming up and what you've seen.")
                .font(.body)
                .foregroundStyle(Palette.textSecondary)
        }
        .multilineTextAlignment(.center)
    }

    private var keyCard: some View {
        @Bindable var model = model

        return VStack(alignment: .leading, spacing: 12) {
            Label("Connect to TMDB", systemImage: "key.fill")
                .font(.headline)
            Text("Movie search, posters and Browse come from The Movie Database. Paste your free API Read Access Token to turn them on.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            SecureField("Paste Read Access Token", text: $model.tokenInput)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .focused($tokenFocused)
                .submitLabel(.done)
                .onSubmit(save)

            if let feedback = model.feedback, feedback.kind == .error {
                Text(feedback.text)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            HStack {
                Link("Get a token", destination: tokenURL)
                    .font(.subheadline)
                Spacer()
                if model.isBusy {
                    ProgressView().controlSize(.small)
                }
                Button("Save Key", action: save)
                    .buttonStyle(.filmAccent)
                    .disabled(!model.canSave)
            }
        }
        .padding(18)
        .filmCard(cornerRadius: 18)
    }

    private var demoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Just Looking?", systemImage: "sparkles.tv")
                .font(.headline)
            Text("Demo mode fills the app with a sample library so you can try everything without a key. You can leave it any time in Settings.")
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                DemoModeButton(onChange: onFinish)
                    .buttonStyle(.filmGlass)
            }
        }
        .padding(18)
        .filmCard(cornerRadius: 18)
    }

    private func save() {
        guard model.canSave else { return }
        tokenFocused = false
        Task { await model.saveToken() }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    WelcomeView(
        model: TMDBKeySettingsModel(keyStore: InMemoryAPIKeyStore(), client: MockMovieAPIClient()),
        onFinish: {}
    )
    .modelContainer(MovieStore.previewContainer)
}
#endif
