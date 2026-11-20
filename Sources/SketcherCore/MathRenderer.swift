import AppKit
import CoreGraphics
import Foundation
import SwiftMath

/// Typesets LaTeX with SwiftMath and draws it in canvas coordinates.
///
/// SwiftMath's public API hands back a vector `NSImage` whose drawing handler re-typesets into
/// whatever context it is drawn in, so the math stays sharp at every zoom level and in exports.
public enum MathRenderer {
    public static let minFontSize: Double = 10
    public static let maxFontSize: Double = 240

    /// Typeset size of `latex` at `fontSize`, or nil if the LaTeX doesn't parse.
    public static func size(latex: String, fontSize: Double) -> CGSize? {
        guard let image = cache.image(latex: latex, fontSize: fontSize, color: RGBA(0, 0, 0)) else { return nil }
        return image.size
    }

    /// Whether SwiftMath can parse and typeset `latex`.
    public static func isValid(_ latex: String) -> Bool {
        size(latex: latex, fontSize: 20) != nil
    }

    /// Font size and frame so typeset `latex` takes up about the same space as the handwriting in `inkBounds`.
    public static func fit(latex: String, to inkBounds: CGRect) -> (fontSize: Double, frame: CGRect) {
        let reference: Double = 40
        guard let refSize = size(latex: latex, fontSize: reference) else {
            // Shown as source text: as wide as the handwriting, never taller than it.
            let refWidth = Double(fallbackSize(latex: latex, fontSize: reference).width)
            let byWidth = reference * Double(inkBounds.width) / max(refWidth, 1)
            let fontSize = min(maxFontSize, max(minFontSize, min(byWidth, Double(inkBounds.height) / 1.3, 28)))
            let size = fallbackSize(latex: latex, fontSize: fontSize)
            return (fontSize, CGRect(x: inkBounds.minX, y: inkBounds.midY - size.height / 2,
                                     width: size.width, height: size.height))
        }
        var scale = Double(inkBounds.height) / max(Double(refSize.height), 1)
        // Very wide handwriting (a long line) should fit by width instead of growing tall.
        if Double(refSize.width) * scale > Double(inkBounds.width) * 1.6 {
            scale = Double(inkBounds.width) / max(Double(refSize.width), 1)
        }
        let fontSize = min(maxFontSize, max(minFontSize, reference * scale))
        let typeset = size(latex: latex, fontSize: fontSize) ?? fallbackSize(latex: latex, fontSize: fontSize)
        let frame = CGRect(
            x: inkBounds.minX,
            y: inkBounds.midY - typeset.height / 2,
            width: typeset.width,
            height: typeset.height
        )
        return (fontSize, frame)
    }

    /// Size used for LaTeX that doesn't parse: it is shown as its source text.
    public static func fallbackSize(latex: String, fontSize: Double) -> CGSize {
        let line = sourceLine(latex, fontSize: fontSize, color: RGBA(0, 0, 0))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        return CGSize(width: max(width, fontSize), height: fontSize * 1.3)
    }

    /// The size an item should have for its current LaTeX and font size.
    public static func layoutSize(latex: String, fontSize: Double) -> CGSize {
        size(latex: latex, fontSize: fontSize) ?? fallbackSize(latex: latex, fontSize: fontSize)
    }

    /// Draws `item` into a y-down context in canvas coordinates.
    public static func draw(_ item: MathItem, theme: Theme, in ctx: CGContext) {
        let color = theme.color(for: item)
        let rect = item.bounds
        if let image = cache.image(latex: item.latex, fontSize: item.fontSize, color: color) {
            // Aspect-fit at the top-left, so a stale frame (say, saved before the LaTeX typeset) never stretches it.
            let natural = image.size
            let fit = min(rect.width / max(natural.width, 1), rect.height / max(natural.height, 1))
            let target = CGRect(x: rect.minX, y: rect.minY + (rect.height - natural.height * fit) / 2,
                                width: natural.width * fit, height: natural.height * fit)
            let previous = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.current = previous
        } else {
            drawSource(item.latex, in: rect, fontSize: item.fontSize, color: color, ctx: ctx)
        }
    }

    /// Unparseable LaTeX: show the raw source with a red squiggle-ish underline so it can be fixed.
    private static func drawSource(_ latex: String, in rect: CGRect, fontSize: Double, color: RGBA, ctx: CGContext) {
        let line = sourceLine(latex, fontSize: fontSize, color: color)
        ctx.saveGState()
        ctx.textMatrix = .identity
        // Text draws y-up; flip around the baseline.
        ctx.translateBy(x: rect.minX, y: rect.minY + fontSize)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(RGBA(0.86, 0.2, 0.2).cgColor)
        ctx.setLineWidth(max(1, fontSize / 16))
        ctx.setLineDash(phase: 0, lengths: [fontSize / 6, fontSize / 10])
        let y = rect.minY + fontSize * 1.18
        ctx.move(to: CGPoint(x: rect.minX, y: y))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func sourceLine(_ latex: String, fontSize: Double, color: RGBA) -> CTLine {
        let font = CTFontCreateUIFontForLanguage(.userFixedPitch, fontSize, nil)
            ?? CTFontCreateWithName("Menlo" as CFString, fontSize, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: latex, attributes: attributes))
    }

    private static let cache = ImageCache()

    /// Typesetting is the expensive part; images are reused per LaTeX, size and color.
    private final class ImageCache: @unchecked Sendable {
        private struct Key: Hashable {
            let latex: String
            let fontSize: Double
            let color: RGBA
        }

        private let lock = NSLock()
        /// SwiftMath's font loading and typesetter aren't thread-safe.
        private static let typesetLock = NSLock()
        /// `nil` entries remember LaTeX that failed to parse.
        private var images: [Key: NSImage?] = [:]

        func image(latex: String, fontSize: Double, color: RGBA) -> NSImage? {
            let key = Key(latex: latex, fontSize: fontSize, color: color)
            lock.lock()
            if let cached = images[key] {
                lock.unlock()
                return cached
            }
            lock.unlock()

            let image = Self.typesetLock.withLock { Self.typeset(latex: latex, fontSize: fontSize, color: color) }
            lock.lock()
            if images.count > 400 { images.removeAll() }
            images[key] = image
            lock.unlock()
            return image
        }

        private static func typeset(latex: String, fontSize: Double, color: RGBA) -> NSImage? {
            let trimmed = LatexCompat.normalize(latex)
            guard !trimmed.isEmpty, let textColor = NSColor(cgColor: color.cgColor) else { return nil }
            let math = MTMathImage(latex: trimmed, fontSize: fontSize, textColor: textColor,
                                   labelMode: .display, textAlignment: .left)
            let (error, image) = math.asImage()
            guard error == nil, let image, image.size.width > 0, image.size.height > 0 else { return nil }
            // Redraw the vectors every time instead of caching a bitmap at one resolution.
            image.cacheMode = .never
            return image
        }
    }
}
