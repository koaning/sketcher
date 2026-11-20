import CoreGraphics
import Foundation

public enum CanvasBackground: String, Codable, Sendable, CaseIterable {
    case plain
    case dots
    case grid
}

/// The document model: two fixed layers plus a background style.
///
/// The math layer (`math`, typeset LaTeX) is drawn first; the ink layer (`strokes`) goes on top.
public struct Drawing: Codable, Equatable, Sendable {
    /// 1: strokes only. 2: adds the math layer.
    public static let currentVersion = 2

    public var version: Int
    /// The ink layer.
    public var strokes: [Stroke]
    /// The math layer.
    public var math: [MathItem]
    public var background: CanvasBackground

    public init(strokes: [Stroke] = [], math: [MathItem] = [], background: CanvasBackground = .dots) {
        self.version = Drawing.currentVersion
        self.strokes = strokes
        self.math = math
        self.background = background
    }

    private enum CodingKeys: String, CodingKey {
        case version, strokes, math, background
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        strokes = try c.decode([Stroke].self, forKey: .strokes)
        // Version 1 boards have no math layer.
        math = try c.decodeIfPresent([MathItem].self, forKey: .math) ?? []
        background = try c.decode(CanvasBackground.self, forKey: .background)
    }

    /// Union of all stroke and math bounds, or `.null` when empty.
    public var contentBounds: CGRect {
        let ink = strokes.reduce(CGRect.null) { $0.union($1.bounds) }
        return math.reduce(ink) { $0.union($1.bounds) }
    }

    public var isEmpty: Bool {
        strokes.isEmpty && math.isEmpty
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Drawing {
        var drawing = try JSONDecoder().decode(Drawing.self, from: data)
        drawing.version = currentVersion
        return drawing
    }
}
