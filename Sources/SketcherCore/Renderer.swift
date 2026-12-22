import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Shared stroke drawing used by both the live canvas and image export.
public enum Renderer {
    /// A stroke together with its (smoothed) path, in canvas coordinates.
    public typealias Item = (stroke: Stroke, path: CGPath)

    /// Draws a whole board. Assumes the context is in canvas coordinates.
    ///
    /// Highlights go first, underneath all pen ink. Highlights of the same color share one
    /// transparency layer: they are painted opaque inside it and the layer is composited once at
    /// marker opacity, so overlapping strokes of one color never build up. Different colors are
    /// separate layers and still mix where they cross.
    public static func draw(_ items: [Item], theme: Theme, in ctx: CGContext) {
        // Group highlights by color, ordered by first appearance so the stacking stays stable.
        var groups: [(color: RGBA, items: [Item])] = []
        for item in items where item.stroke.tool == .marker {
            let color = theme.color(for: item.stroke)
            if let i = groups.firstIndex(where: { $0.color == color }) {
                groups[i].items.append(item)
            } else {
                groups.append((color, [item]))
            }
        }
        for group in groups {
            drawHighlights(group.items, color: group.color, theme: theme, in: ctx)
        }
        for item in items where item.stroke.tool == .pen {
            draw(item.stroke, path: item.path, theme: theme, in: ctx)
        }
    }

    private static func drawHighlights(_ items: [Item], color: RGBA, theme: Theme, in ctx: CGContext) {
        var bounds = CGRect.null
        for item in items {
            let pad = item.stroke.width / 2 + 1
            bounds = bounds.union(item.path.boundingBoxOfPath.insetBy(dx: -pad, dy: -pad))
        }
        ctx.saveGState()
        ctx.clip(to: bounds)
        ctx.setAlpha(theme.markerAlpha)
        ctx.setBlendMode(theme.markerBlendMode)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for item in items {
            ctx.addPath(item.path)
            ctx.setLineWidth(item.stroke.width)
            ctx.strokePath()
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    /// Strokes a single `path` with the stroke's style. Assumes the context is in canvas coordinates.
    ///
    /// A lone marker stroke is blended on its own here; use ``draw(_:theme:in:)`` to keep
    /// overlapping highlights flat.
    public static func draw(_ stroke: Stroke, path: CGPath, theme: Theme, in ctx: CGContext) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(theme.renderColor(for: stroke).cgColor)
        ctx.setLineWidth(stroke.width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if stroke.tool == .marker {
            ctx.setBlendMode(theme.markerBlendMode)
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    public static func draw(_ stroke: Stroke, theme: Theme, in ctx: CGContext) {
        draw(stroke, path: Smoothing.path(for: stroke.points), theme: theme, in: ctx)
    }

    /// Draws every layer: images first, then widgets, math, text, ink on top. Assumes canvas coordinates.
    public static func drawLayers(of drawing: Drawing, theme: Theme, in ctx: CGContext) {
        for item in drawing.images {
            ImageRenderer.draw(item, in: ctx)
        }
        for item in drawing.widgets {
            WidgetRenderer.draw(item, theme: theme, in: ctx)
        }
        for item in drawing.math {
            MathRenderer.draw(item, theme: theme, in: ctx)
        }
        for item in drawing.texts {
            TextRenderer.draw(item, theme: theme, in: ctx)
        }
        draw(drawing.strokes.map { ($0, Smoothing.path(for: $0.points)) }, theme: theme, in: ctx)
    }

    /// Renders all layers onto a paper-colored bitmap cropped to the content (plus padding).
    public static func image(
        for drawing: Drawing, theme: Theme = .light, scale: CGFloat = 2, padding: CGFloat = 32
    ) -> CGImage? {
        let content = drawing.contentBounds
        guard !content.isNull else { return nil }
        return image(for: drawing, in: content.insetBy(dx: -padding, dy: -padding), theme: theme, scale: scale)
    }

    /// Renders the part of the board inside `rect` (canvas coordinates) onto a paper-colored bitmap.
    public static func image(for drawing: Drawing, in rect: CGRect, theme: Theme = .light, scale: CGFloat = 2) -> CGImage? {
        guard !rect.isNull, !rect.isInfinite else { return nil }
        let rect = rect.integral
        let width = Int(rect.width * scale), height = Int(rect.height * scale)
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        ctx.setFillColor(theme.paper.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // Canvas coordinates are y-down; bitmap contexts are y-up.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        drawLayers(of: drawing, theme: theme, in: ctx)
        return ctx.makeImage()
    }

    public static func pngData(
        for drawing: Drawing, theme: Theme = .light, scale: CGFloat = 2, padding: CGFloat = 32
    ) -> Data? {
        image(for: drawing, theme: theme, scale: scale, padding: padding).flatMap(png)
    }

    public static func pngData(for drawing: Drawing, in rect: CGRect, theme: Theme = .light, scale: CGFloat = 2) -> Data? {
        image(for: drawing, in: rect, theme: theme, scale: scale).flatMap(png)
    }

    public static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
