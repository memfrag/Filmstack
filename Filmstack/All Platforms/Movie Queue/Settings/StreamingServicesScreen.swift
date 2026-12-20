//
//  Filmstack
//

import SwiftUI
import SwiftData

/// Picks the streaming services the user subscribes to, so the Availability
/// filter's Streaming option only shows movies they can watch at no extra
/// cost. Lists the services that stream movies in the library (from TMDB,
/// powered by JustWatch), plus any already picked.
struct StreamingServicesScreen: View {

    @Environment(AppSettings.self) private var appSettings
    @Query private var movies: [Movie]

    /// Every service streaming a movie in the library, plus the picked ones,
    /// alphabetically.
    private var services: [String] {
        let streaming = movies.lazy
            .flatMap(\.watchProviders)
            .filter { $0.access == .stream }
            .map(\.name)
        return Set(streaming).union(appSettings.streamingServices)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        let services = services
        Form {
            Section {
                if services.isEmpty {
                    Text("No movies in your library are streaming in \(regionName) yet.")
                        .foregroundStyle(Palette.textSecondary)
                } else {
                    ForEach(Array(services.enumerated()), id: \.element) { index, service in
                        row(for: service)
                            .filmSettingsRow(separated: index < services.count - 1)
                    }
                }
            } footer: {
                Text("The Streaming filter only shows movies on the services you pick, "
                     + "or on any service when none are picked. Services in \(regionName) "
                     + "that stream movies in your library are listed. Data from JustWatch.")
            }
            .filmSettingsRows()
        }
        .formStyle(.grouped)
        .filmSettingsForm()
        .navigationTitle("Streaming Services")
        .toolbar {
            if !appSettings.streamingServices.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Clear") { appSettings.streamingServices = [] }
                }
            }
        }
    }

    private func row(for service: String) -> some View {
        let isOn = appSettings.streamingServices.contains(service)
        return Button {
            if isOn {
                appSettings.streamingServices.removeAll { $0 == service }
            } else {
                appSettings.streamingServices.append(service)
            }
        } label: {
            HStack {
                Text(service)
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Palette.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var regionName: String {
        let code = appSettings.releaseRegion
        return Locale.current.localizedString(forRegionCode: code) ?? code
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        StreamingServicesScreen()
    }
    .environment(AppSettings.mock())
    .modelContainer(MovieStore.previewContainer)
}
#endif
