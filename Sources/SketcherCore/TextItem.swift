import CoreGraphics
import Foundation

/// The typeface of a text item. Only fonts that ship with every Mac, so boards look the same anywhere.
public enum TextStyle: String, Codable, CaseIterable, Sendable {
    /// The system font (SF Pro).
    case sans
    /// New York.
    case serif
    /// SF Pro Rounded.
    case rounded
    /// SF Mono.
    case mono
}

/// A piece of plain text on the text layer (typed or dictated).
///
/// Lines never wrap; a newline in `text` starts a new line. Resizing scales `fontSize`.
public struct TextItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var text: String
    /// Top-left corner in canvas coordinates.
    public var origin: CGPoint
    /// Font size in canvas units.
    public var fontSize: Double
    /// Laid-out size in canvas units, cached so bounds never need text layout.
    public var size: CGSize
    /// Color as drawn; see `swatch`, which works exactly like `Stroke.swatch`.
    public var color: RGBA
    public var swatch: Int?
    public var style: TextStyle

    public init(
        id: UUID = UUID(), text: String, origin: CGPoint, fontSize: Double, size: CGSize,
        color: RGBA, swatch: Int? = 0, style: TextStyle = .sans
    ) {
        self.id = id
        self.text = text
        self.origin = origin
        self.fontSize = fontSize
        self.size = size
        self.color = color
        self.swatch = swatch
        self.style = style
    }

    /// An item whose size is measured from its text.
    public init(
        id: UUID = UUID(), text: String, origin: CGPoint, fontSize: Double, color: RGBA, swatch: Int? = 0,
        style: TextStyle = .sans
    ) {
        self.init(
            id: id, text: text, origin: origin, fontSize: fontSize,
            size: TextRenderer.layoutSize(text: text, fontSize: fontSize, style: style),
            color: color, swatch: swatch, style: style
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, origin, fontSize, size, color, swatch, style
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        origin = try c.decode(CGPoint.self, forKey: .origin)
        fontSize = try c.decode(Double.self, forKey: .fontSize)
        size = try c.decode(CGSize.self, forKey: .size)
        color = try c.decode(RGBA.self, forKey: .color)
        swatch = try c.decodeIfPresent(Int.self, forKey: .swatch)
        // Missing (or from a newer version and unknown here): the default font.
        style = (try? c.decodeIfPresent(TextStyle.self, forKey: .style)) ?? .sans
    }

    public var bounds: CGRect {
        CGRect(origin: origin, size: size)
    }
}
