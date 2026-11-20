import CoreGraphics
import Foundation

public enum CanvasBackground: String, Codable, Sendable, CaseIterable {
    case plain
    case dots
    case grid
}

/// The document model: an ordered list of strokes plus a background style.
public struct Drawing: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var strokes: [Stroke]
    public var background: CanvasBackground

    public init(strokes: [Stroke] = [], background: CanvasBackground = .dots) {
        self.version = Drawing.currentVersion
        self.strokes = strokes
        self.background = background
    }

    /// Union of all stroke bounds, or `.null` when empty.
    public var contentBounds: CGRect {
        strokes.reduce(CGRect.null) { $0.union($1.bounds) }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> Drawing {
        try JSONDecoder().decode(Drawing.self, from: data)
    }
}
