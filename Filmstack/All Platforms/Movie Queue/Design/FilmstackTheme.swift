//
//  Filmstack
//

import SwiftUI

/// Core color palette for the cinematic dark-purple visual system.
enum Palette {
    /// Near-black with a slight purple tint — the app's base surface.
    static let base = Color(red: 0.055, green: 0.047, blue: 0.090)
    /// Slightly raised surface.
    static let elevated = Color(red: 0.098, green: 0.082, blue: 0.145)
    /// Darker glassy sidebar panel.
    static let sidebar = Color(red: 0.043, green: 0.035, blue: 0.075)

    /// Subtle card fill over the base.
    static let card = Color.white.opacity(0.045)

    /// Violet accent.
    static let accent = Color(red: 0.60, green: 0.42, blue: 0.98)
    static let accentBright = Color(red: 0.73, green: 0.57, blue: 1.0)

    static let textPrimary = Color(white: 0.97)
    static let textSecondary = Color(red: 0.72, green: 0.70, blue: 0.82)

    /// DVD keep-case plastic, used by the movie picker shelf.
    static let dvdCase = Color(white: 0.11)
    /// Darker shade of the case plastic for spines and edges.
    static let dvdCaseDark = Color(white: 0.03)

    static let separator = Color.white.opacity(0.10)
    static let hairline = Color.white.opacity(0.06)
}

/// Reusable gradients.
enum Gradients {

    /// Window-wide background wash.
    static let window = LinearGradient(
        colors: [Color(red: 0.105, green: 0.072, blue: 0.165), Color(red: 0.035, green: 0.028, blue: 0.055)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Deep purple gradient for a selected row.
    static let selectedRow = LinearGradient(
        colors: [Palette.accent.opacity(0.90), Palette.accent.opacity(0.45)],
        startPoint: .leading,
        endPoint: .trailing
    )

    /// Primary accent button fill.
    static let accentButton = LinearGradient(
        colors: [Palette.accentBright.opacity(0.3), Palette.accent.opacity(0.3)],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Hero backdrop fallback when no artwork is available.
    static let hero = LinearGradient(
        colors: [Color(red: 0.28, green: 0.18, blue: 0.45), Color(red: 0.09, green: 0.07, blue: 0.15)],
        startPoint: .topTrailing,
        endPoint: .bottomLeading
    )

    /// The purple the hero fades into: the window background at the top,
    /// where the list meets the hero.
    static let heroLeadingFadeColor = Color(red: 0.085, green: 0.060, blue: 0.135)

    /// Fades the hero image's leading edge into the purple of the window
    /// background beside it. Eased at both ends, so there's no visible line
    /// where the fade starts or stops.
    static let heroLeadingFade = easedFade(heroLeadingFadeColor)

    /// Multiplied over the hero ahead of the colour fade, so the image's own
    /// shadows turn purple and lead into the flat colour rather than the
    /// image being washed over.
    static let heroLeadingTint = easedFade(Color(red: 0.42, green: 0.32, blue: 0.58))

    /// Where the hero goes soft before it goes dark: a mask for a blurred
    /// copy of the image, reaching further than the colour fade.
    static let heroLeadingBlurMask = easedFade(.black)

    /// Grain strength across the fade: none at either end, most where the
    /// image meets the purple.
    static let heroGrainMask: LinearGradient = {
        let steps = 16
        let stops = (0...steps).map { step -> Gradient.Stop in
            let t = Double(step) / Double(steps)
            let bump = sin(t * .pi)
            return .init(color: .black.opacity(bump * bump), location: t)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }()

    /// `color` at the leading edge, easing out (smoothstep) to clear at the
    /// trailing edge.
    static func easedFade(_ color: Color, steps: Int = 16) -> LinearGradient {
        let stops = (0...steps).map { step -> Gradient.Stop in
            let t = Double(step) / Double(steps)
            let eased = t * t * (3 - 2 * t)
            return .init(color: color.opacity(1 - eased), location: t)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    /// Vertical scrim that fades artwork into the base color for readable text.
    static func heroScrim(to color: Color = Palette.base) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: color.opacity(0.55), location: 0.6),
                .init(color: color, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}
