import CoreGraphics
import Foundation

/// A pasted picture on the image layer, underneath math and ink.
///
/// The item shows the `crop` part of the source image in a `size` box, centered on `center`
/// and turned by `rotation`. The source bytes are never changed, so cropping can always be undone.
///
/// "Local" coordinates are the item's own frame: the origin is the center, x and y point along
/// the unrotated box, and the displayed part spans `-size/2 ... size/2`.
public struct ImageItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Middle of the displayed (cropped) region, in canvas coordinates. Rotation pivots here.
    public var center: CGPoint
    /// Displayed size of the cropped region, before rotation, in canvas units.
    public var size: CGSize
    /// Radians, clockwise on screen (canvas coordinates are y-down).
    public var rotation: Double
    /// The visible part of the source as fractions of its width and height; `ImageItem.fullCrop` shows it all.
    public var crop: CGRect
    /// The source image, PNG or JPEG.
    public var data: Data

    public static let fullCrop = CGRect(x: 0, y: 0, width: 1, height: 1)

    public init(
        id: UUID = UUID(), center: CGPoint, size: CGSize, rotation: Double = 0,
        crop: CGRect = ImageItem.fullCrop, data: Data
    ) {
        self.id = id
        self.center = center
        self.size = size
        self.rotation = rotation
        self.crop = crop
        self.data = data
    }

    public var isCropped: Bool { crop != Self.fullCrop }

    // MARK: Geometry

    /// Maps local coordinates to canvas coordinates.
    public var transform: CGAffineTransform {
        CGAffineTransform(translationX: center.x, y: center.y).rotated(by: rotation)
    }

    public func toCanvas(_ local: CGPoint) -> CGPoint { local.applying(transform) }
    public func toLocal(_ p: CGPoint) -> CGPoint { p.applying(transform.inverted()) }

    /// The displayed region in local coordinates.
    public var localRect: CGRect {
        CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
    }

    /// Where the whole, uncropped source would sit, in local coordinates.
    public var fullLocalRect: CGRect {
        let w = size.width / max(crop.width, 1e-9), h = size.height / max(crop.height, 1e-9)
        return CGRect(x: -size.width / 2 - crop.minX * w, y: -size.height / 2 - crop.minY * h, width: w, height: h)
    }

    /// A crop rect (fractions of the source) in local coordinates.
    public func localRect(forCrop c: CGRect) -> CGRect {
        let f = fullLocalRect
        return CGRect(x: f.minX + c.minX * f.width, y: f.minY + c.minY * f.height,
                      width: c.width * f.width, height: c.height * f.height)
    }

    /// A local point as fractions of the source (not clamped).
    public func sourceFraction(ofLocal p: CGPoint) -> CGPoint {
        let f = fullLocalRect
        return CGPoint(x: (p.x - f.minX) / f.width, y: (p.y - f.minY) / f.height)
    }

    /// The corners of the displayed region in canvas coordinates: top-left, top-right, bottom-right, bottom-left.
    public var corners: [CGPoint] { Self.corners(of: localRect, through: transform) }

    /// The corners of a local rect, mapped through `t`, in the same order as `corners`.
    public static func corners(of r: CGRect, through t: CGAffineTransform) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
         CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)].map { $0.applying(t) }
    }

    /// Axis-aligned box around the (rotated) displayed region.
    public var bounds: CGRect {
        corners.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    public func contains(_ p: CGPoint, slack: CGFloat = 0) -> Bool {
        localRect.insetBy(dx: -slack, dy: -slack).contains(toLocal(p))
    }

    // MARK: Edits

    public func translated(by d: CGVector) -> ImageItem {
        var m = self
        m.center = CGPoint(x: center.x + d.dx, y: center.y + d.dy)
        return m
    }

    /// Scales position and size about `anchor`.
    public func scaled(by f: CGFloat, around anchor: CGPoint) -> ImageItem {
        var m = self
        m.center = CGPoint(x: anchor.x + (center.x - anchor.x) * f, y: anchor.y + (center.y - anchor.y) * f)
        m.size = CGSize(width: size.width * f, height: size.height * f)
        return m
    }

    /// Turns the item about its own center.
    public func rotated(by angle: Double) -> ImageItem {
        var m = self
        m.rotation = Self.normalized(rotation + angle)
        return m
    }

    /// Moves the item by a similarity transform (translation, rotation and uniform scale only).
    public func applying(_ t: CGAffineTransform) -> ImageItem {
        var m = self
        let scale = hypot(t.a, t.b)
        m.center = center.applying(t)
        m.size = CGSize(width: size.width * scale, height: size.height * scale)
        m.rotation = Self.normalized(rotation + atan2(t.b, t.a))
        return m
    }

    /// Shows a different part of the source. The part that stays visible doesn't move on the canvas.
    public func cropped(to newCrop: CGRect) -> ImageItem {
        let c = Self.clampedCrop(newCrop)
        let local = localRect(forCrop: c)
        var m = self
        m.center = toCanvas(CGPoint(x: local.midX, y: local.midY))
        m.size = local.size
        m.crop = c
        return m
    }

    /// Keeps a crop rect inside the source and at least a sliver wide.
    public static func clampedCrop(_ r: CGRect, minSize: CGFloat = 0.01) -> CGRect {
        let minX = max(0, min(1 - minSize, r.minX)), minY = max(0, min(1 - minSize, r.minY))
        let maxX = min(1, max(minX + minSize, r.maxX)), maxY = min(1, max(minY + minSize, r.maxY))
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// An angle in (-π, π].
    public static func normalized(_ angle: Double) -> Double {
        var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if a > .pi { a -= 2 * .pi }
        if a <= -.pi { a += 2 * .pi }
        // Keep exact quarter turns exact, so 4 × 90° comes back to 0.
        let quarter = (a / (.pi / 2)).rounded()
        if abs(a - quarter * .pi / 2) < 1e-9 { a = quarter * .pi / 2 }
        return a == -.pi ? .pi : a
    }
}
