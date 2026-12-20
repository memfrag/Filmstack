//
//  Copyright © 2026 Apparata AB. All rights reserved.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Cross-platform settings UI. Hosted by:
/// - macOS: the `Settings` scene (`SettingsWindow`), reachable from the sidebar.
/// - iPhone / iPad / visionOS: pushed onto a navigation stack.
///
struct SettingsScreen: View {

    @Environment(AppSettings.self) private var appSettings

    var body: some View {
        @Bindable var appSettings = appSettings

        Form {
            Section {
                NavigationLink {
                    AboutScreen()
                } label: {
                    Label("About Filmstack", systemImage: "info.circle")
                }
            }
            .filmSettingsRows()

            Section {
                NavigationLink {
                    TMDBKeySettings()
                } label: {
                    Label("TMDB API Key", systemImage: "key.fill")
                }
                .filmSettingsRow()
                LabeledContent {
                    TextField("Username", text: $appSettings.letterboxdUsername)
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                } label: {
                    Label("Letterboxd", systemImage: "person.crop.square")
                }
            } header: {
                Text("Accounts")
            } footer: {
                Text("Your Letterboxd username shows the films from your public diary in Browse.")
            }
            .filmSettingsRows()

            Section {
                aiStatusRow("On Device", systemImage: "iphone", status: FilmstackAI.deviceStatus)
                    .filmSettingsRow()
                aiStatusRow("Private Cloud Compute", systemImage: "cloud", status: FilmstackAI.cloudStatus)
            } header: {
                Text("Apple Intelligence")
            } footer: {
                Text("Moods, smart search, Smart pick, photo lookup, For You and your year recap need Apple Intelligence. Turn it on in Settings → Apple Intelligence & Siri.")
            }
            .filmSettingsRows()

            Section {
                Toggle("Show Maybe Later", isOn: $appSettings.showsMaybeLater)
                    .filmSettingsRow()
                NavigationLink {
                    StreamingServicesScreen()
                } label: {
                    LabeledContent("Streaming Services") {
                        Text(appSettings.streamingServices.isEmpty
                             ? String(localized: "All")
                             : "\(appSettings.streamingServices.count)")
                    }
                }
            } header: {
                Text("Library")
            } footer: {
                Text("Maybe Later is a separate list for movies you're not sure about yet. "
                     + "With streaming services picked, the Streaming filter only shows movies on them.")
            }
            .filmSettingsRows()

            Section {
                Toggle("Release Day Reminders", isOn: $appSettings.releaseNotifications)
                    .filmSettingsRow()
                Toggle("Opening This Week", isOn: $appSettings.weeklyOpeningsNotification)
                    .filmSettingsRow()
                Toggle("New Picks for You", isOn: $appSettings.forYouNotification)
            } header: {
                Text("Notifications")
            } footer: {
                Text("Release Day Reminders: 8:00 on the day a movie in your library comes out. "
                     + "Opening This Week: 9:00 on Mondays, the movies opening in cinemas that week, "
                     + "with picks for you first. New Picks for You: twice a week, movies picked "
                     + "from what you've rated highest.")
            }
            .filmSettingsRows()

            ImportExportSection()

            Section {
                Toggle("Depth of Field Blur", isOn: $appSettings.pickerDepthOfField)
            } header: {
                Text("Movie Picker")
            } footer: {
                Text("Softens cases away from the one in focus, like a camera lens. Scrolling may be less smooth on slower devices.")
            }
            .filmSettingsRows()
        }
        #if os(iOS)
        .navigationTitle("Profile")
        #else
        .navigationTitle("Settings")
        #endif
        .formStyle(.grouped)
        .filmSettingsForm()
    }

    /// A model and whether it's ready, with the reason when it isn't.
    private func aiStatusRow(_ title: LocalizedStringKey, systemImage: String,
                             status: FilmstackAI.Status) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            // Status text, then its icon (or a spinner while downloading; the
            // model updates its availability when that ends, so this turns
            // into "Ready" by itself).
            HStack(spacing: 8) {
                Text(status.text)
                    .multilineTextAlignment(.trailing)
                if status.isInProgress {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: status.isReady ? "checkmark.circle.fill" : "exclamationmark.circle")
                }
            }
            .foregroundStyle(status.isReady ? Color.green : Color.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {

    /// On iOS, puts a settings form on the app's dark base colour instead of
    /// the system grouped background, with an inline (small) title. A no-op
    /// on macOS (Settings window).
    func filmSettingsForm() -> some View {
        #if os(iOS)
        scrollContentBackground(.hidden)
            .background(Palette.base.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// On iOS, gives a settings form section rows that match the app's cards
    /// instead of the system's opaque grey ones, and hides the system
    /// separators (rows draw their own; see `filmSettingsRow(separated:)`).
    /// A no-op on macOS.
    func filmSettingsRows() -> some View {
        #if os(iOS)
        listRowBackground(SettingsRowBackground(separated: false))
            .listRowSeparator(.hidden)
        #else
        self
        #endif
    }

    /// On iOS, draws a faint separator under this row that spans the row's
    /// background edge to edge. Use on every row but the last in a section.
    /// A no-op on macOS.
    func filmSettingsRow(separated: Bool = true) -> some View {
        #if os(iOS)
        listRowBackground(SettingsRowBackground(separated: separated))
        #else
        self
        #endif
    }
}

#if os(iOS)
/// A settings row's fill, optionally with a hairline along its bottom edge.
private struct SettingsRowBackground: View {
    let separated: Bool

    var body: some View {
        Palette.elevated.opacity(0.75)
            .overlay(alignment: .bottom) {
                if separated {
                    Rectangle()
                        .fill(Palette.hairline)
                        .frame(height: 1)
                }
            }
    }
}
#endif

/// Exports the library to a file and imports one back (to move a library
/// between devices or simulators), and imports a Letterboxd diary CSV.
private struct ImportExportSection: View {

    /// What the file picker is choosing a file for.
    private enum ImportKind {
        case library
        case letterboxd

        var contentTypes: [UTType] {
            switch self {
            case .library: [.json]
            case .letterboxd: [.commaSeparatedText, .plainText]
            }
        }
    }

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var appSettings

    @State private var choosingFile = false
    /// Kept apart from `choosingFile`: dismissing the picker clears that
    /// before the result arrives.
    @State private var importKind = ImportKind.library
    @State private var exportDocument: LibraryArchiveDocument?
    @State private var task: Task<Void, Never>?
    @State private var progress: (done: Int, total: Int)?
    @State private var result: String?

    var body: some View {
        Section {
            Button("Export Library…", systemImage: "square.and.arrow.up") { exportLibrary() }
                .filmSettingsRow()
            Button("Import Library…", systemImage: "square.and.arrow.down") { chooseFile(.library) }
                .filmSettingsRow()
            if let progress {
                HStack {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    Text("\(progress.done)/\(progress.total)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button("Stop", role: .cancel) { task?.cancel() }
                }
            } else {
                Button("Import Letterboxd Diary…", systemImage: "list.bullet.rectangle") {
                    chooseFile(.letterboxd)
                }
            }
        } header: {
            Text("Import & Export")
        } footer: {
            Text("Export saves every movie in your library to a file you can import on another device, or after reinstalling. Movies already in the library are kept, and updated if the file has a newer version.\n\nThe Letterboxd diary is diary.csv from Letterboxd's data export (Settings → Import & Export on letterboxd.com). Its movies are added as watched, with their dates, ratings and details from TMDB. Movies already logged as watched within a few days of the diary date are skipped.")
        }
        .filmSettingsRows()
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: importKind.contentTypes) { picked in
            guard case .success(let url) = picked else { return }
            switch importKind {
            case .library: importLibrary(url)
            case .letterboxd: importLetterboxd(url)
            }
        }
        .fileExporter(isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                      document: exportDocument, contentType: .json,
                      defaultFilename: "Filmstack Library \(Date().formatted(.iso8601.year().month().day()))") { saved in
            if case .failure(let error) = saved {
                result = "Couldn't save the library: \(error.localizedDescription)"
            }
        }
        .alert("Import Finished", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(result ?? "")
        }
    }

    private func chooseFile(_ kind: ImportKind) {
        importKind = kind
        choosingFile = true
    }

    // MARK: - Library file

    private func exportLibrary() {
        do {
            exportDocument = LibraryArchiveDocument(data: try LibraryArchive.export(from: context).data())
        } catch {
            result = "Couldn't export the library: \(error.localizedDescription)"
        }
    }

    private func importLibrary(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let archive = try LibraryArchive(data: Data(contentsOf: url))
            let summary = try archive.importMovies(into: context)
            var parts = ["Added \(summary.added)"]
            if summary.updated > 0 { parts.append("updated \(summary.updated)") }
            parts.append("skipped \(summary.skipped) already in the library.")
            result = parts.joined(separator: ", ")
        } catch let error as LibraryArchive.ReadError {
            result = error.localizedDescription
        } catch is DecodingError {
            result = "That isn't a Filmstack library file."
        } catch {
            result = "Couldn't import the library: \(error.localizedDescription)"
        }
    }

    // MARK: - Letterboxd diary

    private func importLetterboxd(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            result = "Couldn't read that file."
            return
        }
        let rows = LetterboxdDiaryImport.parse(text)
        guard !rows.isEmpty else {
            result = "No diary rows found. Use diary.csv from Letterboxd's data export."
            return
        }
        progress = (0, rows.count)
        task = Task {
            defer { progress = nil }
            do {
                let summary = try await LetterboxdDiaryImport.run(
                    rows, context: context, client: AppEnvironment.default.movieAPIClient,
                    region: appSettings.releaseRegion) { done in progress = (done, rows.count) }
                var lines = ["Added \(summary.added.count), skipped \(summary.skipped) already in the library."]
                if !summary.notFound.isEmpty {
                    lines.append("Not found on TMDB: \(summary.notFound.joined(separator: ", ")).")
                }
                result = lines.joined(separator: "\n\n")
            } catch is CancellationError {
                result = "Import stopped."
            } catch {
                result = "Import stopped: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    NavigationStack {
        SettingsScreen()
            .appEnvironment(.mock())
    }
}
#endif
