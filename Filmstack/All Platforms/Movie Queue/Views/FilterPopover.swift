//
//  Filmstack
//

import SwiftUI

/// Popover for enabling one or more genre/source filters on the current list.
struct FilterPopover: View {

    @Binding var filter: LibraryFilter
    /// The availability options that apply to movies in the list.
    var availability: [MovieAvailability] = []
    let genres: [String]
    let sources: [String]
    var locations: [String] = []
    /// `Mood` raw values present in the list.
    var moods: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !availability.isEmpty {
                        group(
                            "Availability",
                            items: availability.map(\.rawValue),
                            label: { MovieAvailability(rawValue: $0)?.title ?? $0 },
                            isOn: { filter.availability.contains($0) },
                            toggle: { filter.toggleAvailability($0) }
                        )
                    }
                    if !genres.isEmpty {
                        group(
                            "Genre",
                            items: genres,
                            isOn: { filter.genres.contains($0) },
                            toggle: { filter.toggleGenre($0) }
                        )
                    }
                    if !moods.isEmpty {
                        group(
                            "Mood",
                            items: moods,
                            label: Mood.title(for:),
                            isOn: { filter.moods.contains($0) },
                            toggle: { filter.toggleMood($0) }
                        )
                    }
                    if !sources.isEmpty {
                        group(
                            "Source",
                            items: sources,
                            isOn: { filter.sources.contains($0) },
                            toggle: { filter.toggleSource($0) }
                        )
                    }
                    if !locations.isEmpty {
                        group(
                            "Where to Watch",
                            items: locations,
                            isOn: { filter.locations.contains($0) },
                            toggle: { filter.toggleLocation($0) }
                        )
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 250, height: 340)
        .presentationCompactAdaptation(.popover)
    }

    private var header: some View {
        HStack {
            Text("Filters")
                .font(.headline)
            Spacer()
            if filter.isActive {
                Button("Clear") { filter.clear() }
                    .buttonStyle(.plain)
                    .font(.callout)
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.separator).frame(height: 1)
        }
    }

    private func group(
        _ title: String,
        items: [String],
        label: @escaping (String) -> String = { $0 },
        isOn: @escaping (String) -> Bool,
        toggle: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption.bold())
                .foregroundStyle(Palette.textSecondary)
                .padding(.bottom, 2)

            ForEach(items, id: \.self) { item in
                Button {
                    toggle(item)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isOn(item) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isOn(item) ? Palette.accent : Palette.textSecondary)
                        Text(label(item))
                            .foregroundStyle(Palette.textPrimary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A removable chip representing one active filter.
struct FilterChip: View {
    let label: String
    var systemImage: String?
    let onRemove: () -> Void

    var body: some View {
        Button(action: onRemove) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage).font(.caption2)
                }
                Text(label)
                    .font(.caption.weight(.medium))
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.vertical, 5)
            .padding(.horizontal, 10)
            .background(Palette.accent.opacity(0.85), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.15)) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(label) filter")
    }
}

#Preview {
    FilterPopover(
        filter: .constant(LibraryFilter(genres: ["Drama"])),
        genres: ["Action", "Adventure", "Drama", "Sci-Fi"],
        sources: ["Friend", "Podcast"]
    )
}
