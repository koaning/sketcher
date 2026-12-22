import CoreGraphics

/// Light ("paper") or dark ("slate") board styling.
///
/// Each theme has its own small palette. Strokes drawn with a palette color remember the slot,
/// so black ink on paper becomes white chalk on slate and so on; custom colors stay as drawn.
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
        isDark ? RGBA(1, 1, 1, 0.045) : RGBA(0, 0, 0, 0.045)
    }

    /// Grid inside a chart widget: a touch stronger than the canvas grid, so the plot area reads
    /// on any background (and still sits quietly under the ink).
    public var widgetGridColor: RGBA {
        isDark ? RGBA(1, 1, 1, 0.075) : RGBA(0, 0, 0, 0.07)
    }

    /// Axes of a chart widget: softer than ink, so hand-drawn curves stand out on top.
    public var widgetAxisColor: RGBA {
        isDark ? RGBA(1, 1, 1, 0.55) : RGBA(0, 0, 0, 0.5)
    }

    /// Ink on paper: black, gray, blue, red, green, yellow.
    /// Only the first four are offered for new ink; green and yellow remain so older drawings
    /// that used them still follow the theme.
    public static let lightPalette: [RGBA] = [
        RGBA(0.11, 0.11, 0.12),
        RGBA(0.54, 0.54, 0.56),
        RGBA(0.05, 0.42, 0.88),
        RGBA(0.86, 0.20, 0.20),
        RGBA(0.13, 0.56, 0.32),
        RGBA(0.98, 0.74, 0.10),
    ]

    /// Chalk on slate, slot for slot: white, gray, sky, coral, mint, yellow.
    public static let darkPalette: [RGBA] = [
        RGBA(0.95, 0.95, 0.93),
        RGBA(0.62, 0.62, 0.64),
        RGBA(0.42, 0.72, 1.00),
        RGBA(1.00, 0.47, 0.43),
        RGBA(0.38, 0.85, 0.56),
        RGBA(1.00, 0.85, 0.32),
    ]

    public var palette: [RGBA] {
        isDark ? Self.darkPalette : Self.lightPalette
    }

    /// The color a stroke shows in this theme (before marker translucency).
    public func color(for stroke: Stroke) -> RGBA {
        color(swatch: stroke.swatch, fallback: stroke.color)
    }

    /// The color a math item shows in this theme.
    public func color(for item: MathItem) -> RGBA {
        color(swatch: item.swatch, fallback: item.color)
    }

    /// The color a text item shows in this theme.
    public func color(for item: TextItem) -> RGBA {
        color(swatch: item.swatch, fallback: item.color)
    }

    /// Palette color for `swatch`, or `fallback` for custom colors.
    public func color(swatch: Int?, fallback: RGBA) -> RGBA {
        if let slot = swatch, palette.indices.contains(slot) { return palette[slot] }
        return fallback
    }

    /// Final stroke color including marker translucency.
    public func renderColor(for stroke: Stroke) -> RGBA {
        let c = color(for: stroke)
        return stroke.tool == .marker ? c.withAlpha(c.a * markerAlpha) : c
    }

    /// Opacity of a highlight layer. Overlapping same-color highlights stay at this opacity.
    /// Highlighter ink needs more body on slate to stay vivid instead of muddy.
    public var markerAlpha: Double {
        isDark ? 0.55 : Stroke.markerAlpha
    }

    /// Multiply darkens like highlighter ink on paper; it would vanish on slate.
    public var markerBlendMode: CGBlendMode {
        isDark ? .normal : .multiply
    }
}
