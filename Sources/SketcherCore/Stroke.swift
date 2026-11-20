import CoreGraphics
import Foundation

/// The kind of tool that produced a stroke.
public enum StrokeTool: String, Codable, Sendable, CaseIterable {
    case pen
    case marker
}

/// A simple, platform-independent RGBA color.
public struct RGBA: Codable, Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    public func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(r, g, b, alpha)
    }
}

/// A single committed stroke in canvas coordinates.
public struct Stroke: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var tool: StrokeTool
    /// Color as drawn. For palette strokes this is only a fallback; see `swatch`.
    public var color: RGBA
    /// Palette slot the color came from, so the stroke follows light/dark palettes.
    /// `nil` for custom colors, which are always shown as drawn.
    public var swatch: Int?
    /// Line width in canvas units.
    public var width: Double
    public var points: [CGPoint]

    public init(
        id: UUID = UUID(), tool: StrokeTool, color: RGBA, swatch: Int? = nil, width: Double, points: [CGPoint]
    ) {
        self.id = id
        self.tool = tool
        self.color = color
        self.swatch = swatch
        self.width = width
        self.points = points
    }

    public static let markerAlpha = 0.35

    /// Bounding box of the points, outset by half the line width.
    public var bounds: CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); minY = min(minY, p.y)
            maxX = max(maxX, p.x); maxY = max(maxY, p.y)
        }
        let pad = width / 2 + 1
        return CGRect(x: minX - pad, y: minY - pad, width: maxX - minX + 2 * pad, height: maxY - minY + 2 * pad)
    }
}
