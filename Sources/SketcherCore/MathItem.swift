import CoreGraphics
import Foundation

/// A typeset LaTeX expression on the math layer.
///
/// Items made with "Convert to LaTeX" keep the handwriting they came from in `ink`,
/// so they can be turned back into strokes (or recognized again) later.
public struct MathItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var latex: String
    /// Top-left corner in canvas coordinates.
    public var origin: CGPoint
    /// Font size in canvas units.
    public var fontSize: Double
    /// Typeset size in canvas units, cached so bounds never need typesetting.
    public var size: CGSize
    /// Color as drawn; see `swatch`, which works exactly like `Stroke.swatch`.
    public var color: RGBA
    public var swatch: Int?
    /// The source strokes, removed from the ink layer while this item exists.
    public var ink: [Stroke]

    public init(
        id: UUID = UUID(), latex: String, origin: CGPoint, fontSize: Double, size: CGSize,
        color: RGBA, swatch: Int? = 0, ink: [Stroke] = []
    ) {
        self.id = id
        self.latex = latex
        self.origin = origin
        self.fontSize = fontSize
        self.size = size
        self.color = color
        self.swatch = swatch
        self.ink = ink
    }

    public var bounds: CGRect {
        CGRect(origin: origin, size: size)
    }
}
