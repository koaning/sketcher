import CoreGraphics

/// Light ("paper") or dark ("slate") board styling.
///
/// Stroke colors are stored as drawn; the theme decides how they are displayed so a board
/// reads well in both modes. Neutral inks (black, grays) flip lightness in dark mode, colored
/// inks keep their hue and brightness.
public struct Theme: Equatable, Sendable {
    public var isDark: Bool

    public static let light = Theme(isDark: false)
    public static let dark = Theme(isDark: true)

    public init(isDark: Bool) {
        self.isDark = isDark
    }

    public var paper: RGBA {
        isDark ? RGBA(0.118, 0.122, 0.133) : RGBA(0.985, 0.983, 0.972)
    }

    /// Color for background dots and grid lines.
    public var patternColor: RGBA {
        isDark ? RGBA(1, 1, 1, 0.14) : RGBA(0, 0, 0, 0.16)
    }

    public var gridLineColor: RGBA {
        isDark ? RGBA(1, 1, 1, 0.07) : RGBA(0, 0, 0, 0.07)
    }

    /// How a stored ink color is shown on this theme.
    public func display(_ color: RGBA) -> RGBA {
        guard isDark else { return color }
        let maxC = max(color.r, color.g, color.b), minC = min(color.r, color.g, color.b)
        let saturation = maxC == 0 ? 0 : (maxC - minC) / maxC
        guard saturation < 0.15 else { return color }
        // Neutral ink: invert lightness but keep each channel's offset, so tints survive.
        let flipped = 1 - (maxC + minC) / 2
        let mean = (color.r + color.g + color.b) / 3
        func channel(_ v: Double) -> Double { min(1, max(0, flipped + v - mean)) }
        return RGBA(channel(color.r), channel(color.g), channel(color.b), color.a)
    }

    /// Final stroke color including marker translucency.
    public func renderColor(for stroke: Stroke) -> RGBA {
        let c = display(stroke.color)
        return stroke.tool == .marker ? c.withAlpha(c.a * markerAlpha) : c
    }

    /// Highlighter ink needs more body on slate to stay vivid instead of muddy.
    public var markerAlpha: Double {
        isDark ? 0.55 : Stroke.markerAlpha
    }

    /// Multiply darkens like highlighter ink on paper; it would vanish on slate.
    public var markerBlendMode: CGBlendMode {
        isDark ? .normal : .multiply
    }
}
