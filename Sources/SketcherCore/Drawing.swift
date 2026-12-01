import CoreGraphics
import Foundation

public enum CanvasBackground: String, Codable, Sendable, CaseIterable {
    case plain
    case dots
    case grid
}

/// The document model: four fixed layers plus a background style.
///
/// From the bottom up: the image layer (`images`, pasted pictures), the math layer
/// (`math`, typeset LaTeX), the text layer (`texts`) and the ink layer (`strokes`).
public struct Drawing: Codable, Equatable, Sendable {
    /// 1: strokes only. 2: adds the math layer. 3: adds the image layer. 4: adds the text layer.
    public static let currentVersion = 4

    public var version: Int
    /// The ink layer.
    public var strokes: [Stroke]
    /// The math layer.
    public var math: [MathItem]
    /// The image layer.
    public var images: [ImageItem]
    /// The text layer.
    public var texts: [TextItem]
    public var background: CanvasBackground

    public init(
        strokes: [Stroke] = [], math: [MathItem] = [], images: [ImageItem] = [], texts: [TextItem] = [],
        background: CanvasBackground = .dots
    ) {
        self.version = Drawing.currentVersion
        self.strokes = strokes
        self.math = math
        self.images = images
        self.texts = texts
        self.background = background
    }

    private enum CodingKeys: String, CodingKey {
        case version, strokes, math, images, texts, background
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        strokes = try c.decode([Stroke].self, forKey: .strokes)
        // Version 1 boards have no math layer, version 2 no image layer, version 3 no text layer.
        math = try c.decodeIfPresent([MathItem].self, forKey: .math) ?? []
        images = try c.decodeIfPresent([ImageItem].self, forKey: .images) ?? []
        texts = try c.decodeIfPresent([TextItem].self, forKey: .texts) ?? []
        background = try c.decode(CanvasBackground.self, forKey: .background)
    }

    /// Union of the bounds of everything on the board, or `.null` when empty.
    public var contentBounds: CGRect {
        let ink = strokes.reduce(CGRect.null) { $0.union($1.bounds) }
        let withMath = math.reduce(ink) { $0.union($1.bounds) }
        let withText = texts.reduce(withMath) { $0.union($1.bounds) }
        return images.reduce(withText) { $0.union($1.bounds) }
    }

    public var isEmpty: Bool {
        strokes.isEmpty && math.isEmpty && images.isEmpty && texts.isEmpty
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
