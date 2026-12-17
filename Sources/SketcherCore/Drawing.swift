import CoreGraphics
import Foundation

public enum CanvasBackground: String, Codable, Sendable, CaseIterable {
    case plain
    case dots
    case grid
}

/// The document model: five fixed layers plus a background style.
///
/// From the bottom up: the image layer (`images`, pasted pictures), the widget layer (`widgets`,
/// templates like chart axes), the math layer (`math`, typeset LaTeX), the text layer (`texts`)
/// and the ink layer (`strokes`).
public struct Drawing: Codable, Equatable, Sendable {
    /// 1: strokes only. 2: adds the math layer. 3: adds the image layer. 4: adds the text layer.
    /// 5: adds the widget layer.
    public static let currentVersion = 5

    public var version: Int
    /// The ink layer.
    public var strokes: [Stroke]
    /// The math layer.
    public var math: [MathItem]
    /// The image layer.
    public var images: [ImageItem]
    /// The text layer.
    public var texts: [TextItem]
    /// The widget layer.
    public var widgets: [WidgetItem]
    public var background: CanvasBackground

    public init(
        strokes: [Stroke] = [], math: [MathItem] = [], images: [ImageItem] = [], texts: [TextItem] = [],
        widgets: [WidgetItem] = [], background: CanvasBackground = .dots
    ) {
        self.version = Drawing.currentVersion
        self.strokes = strokes
        self.math = math
        self.images = images
        self.texts = texts
        self.widgets = widgets
        self.background = background
    }

    private enum CodingKeys: String, CodingKey {
        case version, strokes, math, images, texts, widgets, background
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        strokes = try c.decode([Stroke].self, forKey: .strokes)
        // Version 1 boards have no math layer, version 2 no image layer, version 3 no text layer.
        math = try c.decodeIfPresent([MathItem].self, forKey: .math) ?? []
        images = try c.decodeIfPresent([ImageItem].self, forKey: .images) ?? []
        texts = try c.decodeIfPresent([TextItem].self, forKey: .texts) ?? []
        // Version 4 and older have no widgets. Kinds from a newer version are skipped.
        widgets = try c.decodeIfPresent([LossyWidget].self, forKey: .widgets)?.compactMap(\.item) ?? []
        background = try c.decode(CanvasBackground.self, forKey: .background)
    }

    /// Union of the bounds of everything on the board, or `.null` when empty.
    public var contentBounds: CGRect {
        let ink = strokes.reduce(CGRect.null) { $0.union($1.bounds) }
        let withMath = math.reduce(ink) { $0.union($1.bounds) }
        let withText = texts.reduce(withMath) { $0.union($1.bounds) }
        let withImages = images.reduce(withText) { $0.union($1.bounds) }
        return widgets.reduce(withImages) { $0.union($1.bounds) }
    }

    public var isEmpty: Bool {
        strokes.isEmpty && math.isEmpty && images.isEmpty && texts.isEmpty && widgets.isEmpty
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        // Unescaped slashes keep base64 image data compact.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Drawing {
        var drawing = try JSONDecoder().decode(Drawing.self, from: data)
        drawing.version = currentVersion
        return drawing
    }
}

/// Decodes a widget, or nothing if it can't be read (an unknown kind from a newer version).
struct LossyWidget: Decodable {
    let item: WidgetItem?

    init(from decoder: Decoder) throws {
        item = try? WidgetItem(from: decoder)
    }
}
