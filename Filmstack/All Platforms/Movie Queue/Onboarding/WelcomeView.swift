//
//  Filmstack
//

import SwiftUI

/// The first-launch screen: add a TMDB key, try demo mode, or skip for now.
struct WelcomeView: View {

    /// Runs once the user has made a choice.
    var onFinish: () -> Void

    @State private var model: TMDBKeySettingsModel
    @State private var appeared = false
    @FocusState private var tokenFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tokenURL = URL(string: "https://www.themoviedb.org/settings/api")!

    init(model: TMDBKeySettingsModel = TMDBKeySettingsModel(), onFinish: @escaping () -> Void) {
        _model = State(wrappedValue: model)
        self.onFinish = onFinish
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            header
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 16)
            Spacer(minLength: 32)
            actions
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 24)
        }
        .frame(maxWidth: 380)
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { background }
        .foregroundStyle(Palette.textPrimary)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.25)) {
                appeared = true
            }
        }
        .onChange(of: model.isConfigured) { _, configured in
            if configured { onFinish() }
        }
        .task {
            // On a new device the key can arrive from iCloud Keychain a little
            // after launch; close the welcome once it does.
            while !Task.isCancelled, !model.isConfigured {
                try? await Task.sleep(for: .seconds(2))
                model.refreshStatus()
            }
        }
    }

    // MARK: - Parts

    private var background: some View {
        ZStack {
            Gradients.window
            // A soft violet glow behind the icon.
            RadialGradient(
                colors: [Palette.accent.opacity(0.35), .clear],
                center: UnitPoint(x: 0.5, y: 0.3),
                startRadius: 0,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        VStack(spacing: 20) {
            Image("WelcomeIcon")
                .resizable()
                .interpolation(.high)
                .frame(width: 116, height: 116)
                .shadow(color: Palette.accent.opacity(0.55), radius: 32, y: 10)
                .scaleEffect(appeared ? 1 : 0.85)
                .accessibilityHidden(true)

            VStack(spacing: 10) {
                Text("Welcome to Filmstack")
                    .font(.system(.largeTitle, weight: .bold))
                Text("Keep track of what to watch next, what's coming soon, and everything you've seen.")
                    .font(.callout)
                    .foregroundStyle(Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
        }
    }

    private var actions: some View {
        @Bindable var model = model

        return VStack(spacing: 14) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "key.fill")
                        .foregroundStyle(Palette.textSecondary)
                    SecureField("TMDB Read Access Token", text: $model.tokenInput)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .focused($tokenFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .background(.white.opacity(0.06), in: .rect(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(tokenFocused ? Palette.accentBright.opacity(0.7) : Palette.separator)
                }

                Button(action: save) {
                    ZStack {
                        Text("Save Key").opacity(model.isBusy ? 0 : 1)
                        if model.isBusy {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        LinearGradient(
                            colors: [Palette.accentBright, Palette.accent],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: .rect(cornerRadius: 14)
                    )
                    .opacity(model.canSave || model.isBusy ? 1 : 0.45)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!model.canSave)

                if let feedback = model.feedback, feedback.kind == .error {
                    Text(feedback.text)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                } else {
                    Link(destination: tokenURL) {
                        Text("Don't have one? Get a free token from TMDB")
                            .font(.footnote)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                Text("Your key syncs to your other devices with iCloud Keychain.")
                    .font(.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }

            orDivider

            DemoModeButton(onChange: onFinish)
                .buttonStyle(.filmGlass)

            Button("Set Up Later") { onFinish() }
                .buttonStyle(.plain)
                .font(.subheadline)
                .foregroundStyle(Palette.textSecondary)
                .padding(.top, 4)
        }
    }

    private var orDivider: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Palette.separator).frame(height: 1)
            Text("or")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
            Rectangle().fill(Palette.separator).frame(height: 1)
        }
        .padding(.vertical, 6)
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
