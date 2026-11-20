import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Shared stroke drawing used by both the live canvas and image export.
public enum Renderer {
    /// Strokes `path` with the stroke's style. Assumes the context is in canvas coordinates.
    public static func draw(_ stroke: Stroke, path: CGPath, theme: Theme, in ctx: CGContext) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(theme.renderColor(for: stroke).cgColor)
        ctx.setLineWidth(stroke.width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if stroke.tool == .marker {
            // Overlapping marker strokes build up like real highlighter ink.
            ctx.setBlendMode(theme.markerBlendMode)
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    public static func draw(_ stroke: Stroke, theme: Theme, in ctx: CGContext) {
        draw(stroke, path: Smoothing.path(for: stroke.points), theme: theme, in: ctx)
    }

    /// Draws both layers: math first, ink on top. Assumes canvas coordinates.
    public static func drawLayers(of drawing: Drawing, theme: Theme, in ctx: CGContext) {
        for item in drawing.math {
            MathRenderer.draw(item, theme: theme, in: ctx)
        }
        for stroke in drawing.strokes {
            draw(stroke, theme: theme, in: ctx)
        }
    }

    /// Renders both layers onto a paper-colored bitmap cropped to the content (plus padding).
    public static func image(
        for drawing: Drawing, theme: Theme = .light, scale: CGFloat = 2, padding: CGFloat = 32
    ) -> CGImage? {
        let content = drawing.contentBounds
        guard !content.isNull else { return nil }
        let rect = content.insetBy(dx: -padding, dy: -padding).integral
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
        guard let image = image(for: drawing, theme: theme, scale: scale, padding: padding) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
