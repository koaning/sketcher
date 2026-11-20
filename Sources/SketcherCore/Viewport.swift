import CoreGraphics

/// Maps canvas coordinates to view coordinates: `view = canvas * scale + offset`.
public struct Viewport: Equatable, Sendable {
    public static let minScale: CGFloat = 0.1
    public static let maxScale: CGFloat = 8

    public var offset: CGPoint
    public var scale: CGFloat

    public init(offset: CGPoint = .zero, scale: CGFloat = 1) {
        self.offset = offset
        self.scale = Viewport.clamp(scale)
    }

    public static func clamp(_ s: CGFloat) -> CGFloat {
        min(maxScale, max(minScale, s))
    }

    public func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y)
    }

    public func toCanvas(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - offset.x) / scale, y: (p.y - offset.y) / scale)
    }

    public func toCanvas(_ r: CGRect) -> CGRect {
        let o = toCanvas(r.origin)
        return CGRect(x: o.x, y: o.y, width: r.width / scale, height: r.height / scale)
    }

    public func toView(_ r: CGRect) -> CGRect {
        let o = toView(r.origin)
        return CGRect(x: o.x, y: o.y, width: r.width * scale, height: r.height * scale)
    }

    public var transform: CGAffineTransform {
        CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offset.x, ty: offset.y)
    }

    public mutating func pan(by delta: CGVector) {
        offset.x += delta.dx
        offset.y += delta.dy
    }

    /// Zooms by `factor`, keeping the canvas point under `anchor` (view coords) fixed.
    public mutating func zoom(by factor: CGFloat, around anchor: CGPoint) {
        zoom(to: scale * factor, around: anchor)
    }

    public mutating func zoom(to newScale: CGFloat, around anchor: CGPoint) {
        let canvasAnchor = toCanvas(anchor)
        scale = Viewport.clamp(newScale)
        offset = CGPoint(x: anchor.x - canvasAnchor.x * scale, y: anchor.y - canvasAnchor.y * scale)
    }

    /// A viewport that fits `content` into `viewSize` with padding. Never zooms in past 100%.
    public static func fitting(_ content: CGRect, in viewSize: CGSize, padding: CGFloat = 40) -> Viewport {
        guard !content.isNull, content.width > 0 || content.height > 0,
              viewSize.width > 2 * padding, viewSize.height > 2 * padding
        else {
            return Viewport()
        }
        let sx = (viewSize.width - 2 * padding) / max(content.width, 1)
        let sy = (viewSize.height - 2 * padding) / max(content.height, 1)
        let s = clamp(min(1, sx, sy))
        let offset = CGPoint(
            x: viewSize.width / 2 - content.midX * s,
            y: viewSize.height / 2 - content.midY * s
        )
        return Viewport(offset: offset, scale: s)
    }
}
