import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Turns pasted image bytes into what an `ImageItem` stores.
public enum ImageImport {
    /// Longest side kept, in pixels. Bigger images are scaled down so boards stay a sensible size.
    public static let maxPixelSize = 2400
    /// PNGs bigger than this with no transparency are stored as JPEG instead (photos, mostly).
    static let maxPNGBytes = 4_000_000

    public struct Prepared: Sendable {
        /// PNG or JPEG bytes, upright.
        public var data: Data
        public var pixelSize: CGSize
        /// The size the image is meant to be shown at (pixels at its DPI, e.g. half for Retina screenshots).
        public var pointSize: CGSize
    }

    /// Reads any image format ImageIO understands. Returns the original bytes when they are already a
    /// small, upright PNG or JPEG; otherwise re-encodes (applying EXIF orientation and the size limit).
    public static func prepare(_ data: Data, maxPixelSize: Int = maxPixelSize) -> Prepared? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let dpi = props[kCGImagePropertyDPIWidth] as? Double ?? 72
        let pointScale = dpi > 0 ? 72 / dpi : 1
        let type = CGImageSourceGetType(source).map { $0 as String }
        let isPNG = type == UTType.png.identifier, isJPEG = type == UTType.jpeg.identifier

        // Orientations 5–8 swap width and height.
        let upright = orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        if (isPNG || isJPEG), orientation == 1, max(width, height) <= maxPixelSize,
           !(isPNG && data.count > maxPNGBytes && !hasAlpha(props)) {
            return Prepared(data: data, pixelSize: upright,
                            pointSize: CGSize(width: upright.width * pointScale, height: upright.height * pointScale))
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixelSize, max(width, height)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let alpha = image.alphaInfo != .none && image.alphaInfo != .noneSkipFirst && image.alphaInfo != .noneSkipLast
        // Photos stay JPEG; everything else (screenshots, diagrams) PNG, unless that gets huge.
        var encoded: Data?
        if !isJPEG || alpha {
            encoded = encode(image, as: .png)
        }
        if encoded == nil || (!alpha && encoded!.count > maxPNGBytes) {
            encoded = encode(image, as: .jpeg, quality: 0.9)
        }
        guard let encoded else { return nil }
        // Scaling down keeps the intended display size.
        return Prepared(data: encoded, pixelSize: CGSize(width: image.width, height: image.height),
                        pointSize: CGSize(width: upright.width * pointScale, height: upright.height * pointScale))
    }

    private static func hasAlpha(_ props: [CFString: Any]) -> Bool {
        props[kCGImagePropertyHasAlpha] as? Bool ?? true
    }

    static func encode(_ image: CGImage, as type: UTType, quality: Double? = nil) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        if let quality { props[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}

/// Draws image items in canvas coordinates (y-down).
public enum ImageRenderer {
    /// Draws the cropped, rotated image.
    public static func draw(_ item: ImageItem, in ctx: CGContext) {
        draw(item, clippedTo: item.localRect, alpha: 1, in: ctx)
    }

    /// Draws the source image where it sits for `item`, clipped to a local rect (`nil`: the whole source).
    public static func draw(_ item: ImageItem, clippedTo clip: CGRect?, alpha: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.concatenate(item.transform)
        if let clip { ctx.clip(to: clip) }
        ctx.setAlpha(alpha)
        let full = item.fullLocalRect
        if let image = cgImage(for: item) {
            ctx.interpolationQuality = .high
            // CGImages draw y-up; flip within the target rect.
            ctx.translateBy(x: full.minX, y: full.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(image, in: CGRect(origin: .zero, size: full.size))
        } else {
            // Unreadable bytes: a crossed-out box, so the item can still be found and deleted.
            let r = clip ?? full
            ctx.setFillColor(CGColor(gray: 0.5, alpha: 0.15))
            ctx.fill(r)
            ctx.setStrokeColor(CGColor(gray: 0.5, alpha: 0.6))
            ctx.setLineWidth(max(1, min(r.width, r.height) / 100))
            ctx.stroke(r)
            ctx.move(to: CGPoint(x: r.minX, y: r.minY)); ctx.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            ctx.move(to: CGPoint(x: r.maxX, y: r.minY)); ctx.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// The decoded source, cached per item.
    public static func cgImage(for item: ImageItem) -> CGImage? {
        cache.image(id: item.id, data: item.data)
    }

    private static let cache = DecodedCache()

    /// Decoding is the slow part; keep decoded bitmaps around, up to a memory budget.
    private final class DecodedCache: @unchecked Sendable {
        private final class Entry {
            let byteCount: Int
            let image: CGImage?
            init(byteCount: Int, image: CGImage?) { self.byteCount = byteCount; self.image = image }
        }

        private let cache: NSCache<NSUUID, Entry> = {
            let cache = NSCache<NSUUID, Entry>()
            cache.totalCostLimit = 768 * 1024 * 1024
            return cache
        }()

        func image(id: UUID, data: Data) -> CGImage? {
            let key = id as NSUUID
            // Different bytes under the same ID (it shouldn't happen) just decode again.
            if let entry = cache.object(forKey: key), entry.byteCount == data.count { return entry.image }
            let image = Self.decode(data)
            let cost = image.map { $0.bytesPerRow * $0.height } ?? 0
            cache.setObject(Entry(byteCount: data.count, image: image), forKey: key, cost: cost)
            return image
        }

        private static func decode(_ data: Data) -> CGImage? {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
    }
}
