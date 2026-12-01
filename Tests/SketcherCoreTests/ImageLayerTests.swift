import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SketcherCore

/// A `width`×`height` PNG: red on the left half, blue on the right.
func testPNG(width: Int = 40, height: Int = 20, dpi: Double? = nil, alpha: Bool = false) -> Data {
    let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue
    )!
    ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    var props: [CFString: Any] = [:]
    if let dpi { props[kCGImagePropertyDPIWidth] = dpi; props[kCGImagePropertyDPIHeight] = dpi }
    CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
    CGImageDestinationFinalize(dest)
    return data as Data
}

private func close(_ a: CGPoint, _ b: CGPoint, _ tol: CGFloat = 1e-6) -> Bool {
    abs(a.x - b.x) < tol && abs(a.y - b.y) < tol
}

private func close(_ a: CGSize, _ b: CGSize, _ tol: CGFloat = 1e-6) -> Bool {
    abs(a.width - b.width) < tol && abs(a.height - b.height) < tol
}

private func image(center: CGPoint = CGPoint(x: 100, y: 50), size: CGSize = CGSize(width: 40, height: 20),
                   rotation: Double = 0, crop: CGRect = ImageItem.fullCrop) -> ImageItem {
    ImageItem(center: center, size: size, rotation: rotation, crop: crop, data: testPNG())
}

@Suite struct ImageItemGeometryTests {
    @Test func unrotatedCornersAndBounds() {
        let item = image()
        #expect(item.corners.map { [$0.x, $0.y] } == [[80, 40], [120, 40], [120, 60], [80, 60]])
        #expect(item.bounds == CGRect(x: 80, y: 40, width: 40, height: 20))
    }

    @Test func quarterTurnIsClockwiseOnScreen() {
        let item = image(rotation: .pi / 2)
        // y-down: the top-left corner swings round to the top-right.
        #expect(close(item.corners[0], CGPoint(x: 110, y: 30)))
        #expect(close(item.bounds.size, CGSize(width: 20, height: 40)))
        #expect(close(CGPoint(x: item.bounds.midX, y: item.bounds.midY), item.center))
    }

    @Test func rotatedHitTesting() {
        let item = image(size: CGSize(width: 100, height: 10), rotation: .pi / 4)
        // Along the diagonal is inside; the corner of the bounding box is not.
        #expect(item.contains(CGPoint(x: 120, y: 70)))
        #expect(!item.contains(CGPoint(x: item.bounds.maxX - 2, y: item.bounds.minY + 2)))
        #expect(HitTest.image(at: CGPoint(x: 120, y: 70), in: [item]) == item.id)
        let lasso = [CGPoint(x: 90, y: 40), CGPoint(x: 110, y: 40), CGPoint(x: 110, y: 60), CGPoint(x: 90, y: 60)]
        #expect(HitTest.imagesInLasso(lasso, items: [item]) == [item.id])
    }

    @Test func topmostImageWins() {
        let below = image(), above = image(center: CGPoint(x: 110, y: 50))
        #expect(HitTest.image(at: CGPoint(x: 105, y: 50), in: [below, above]) == above.id)
        #expect(HitTest.image(at: CGPoint(x: 85, y: 50), in: [below, above]) == below.id)
    }

    @Test func rotationsNormalizeAndComeBackExactly() {
        var item = image()
        for _ in 0..<4 { item = item.rotated(by: .pi / 2) }
        #expect(item.rotation == 0)
        #expect(ImageItem.normalized(3 * .pi / 2) == -.pi / 2)
        #expect(ImageItem.normalized(-.pi) == .pi)
    }

    @Test func scalingAboutAnAnchorKeepsShape() {
        let item = image(rotation: 0.3).scaled(by: 2, around: CGPoint(x: 0, y: 0))
        #expect(close(item.center, CGPoint(x: 200, y: 100)))
        #expect(item.size == CGSize(width: 80, height: 40))
        #expect(item.rotation == 0.3)
    }

    @Test func applyingASimilarityMatchesScaleAndRotate() {
        let item = image(rotation: 0.2)
        let t = CGAffineTransform(translationX: 100, y: 50).rotated(by: 0.5).scaledBy(x: 3, y: 3)
            .translatedBy(x: -100, y: -50)
        let moved = item.applying(t)
        #expect(close(moved.center, item.center))
        #expect(abs(moved.rotation - 0.7) < 1e-9)
        #expect(close(moved.size, CGSize(width: 120, height: 60)))
    }
}

@Suite struct ImageCropTests {
    @Test func croppingKeepsTheKeptPartInPlace() {
        let item = image() // 80...120 × 40...60
        let right = item.cropped(to: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        #expect(right.bounds == CGRect(x: 100, y: 40, width: 20, height: 20))
        #expect(right.isCropped)
        // The full source still sits where it did.
        #expect(close(right.toCanvas(CGPoint(x: right.fullLocalRect.minX, y: right.fullLocalRect.minY)),
                      CGPoint(x: 80, y: 40)))
        // Uncropping restores the original frame exactly.
        let back = right.cropped(to: ImageItem.fullCrop)
        #expect(close(back.center, item.center))
        #expect(close(back.size, item.size))
        #expect(!back.isCropped)
    }

    @Test func croppingARotatedImage() {
        let item = image(rotation: .pi / 2)
        // Keep the left (source) half; after a quarter turn clockwise it is the top half on screen.
        let left = item.cropped(to: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        #expect(close(left.center, CGPoint(x: 100, y: 40)))
        #expect(close(left.size, CGSize(width: 20, height: 20)))
        #expect(left.rotation == .pi / 2)
    }

    @Test func recroppingIsRelativeToTheSource() {
        let item = image().cropped(to: CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
        let again = item.cropped(to: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        #expect(again.bounds == CGRect(x: 100, y: 40, width: 20, height: 20))
    }

    @Test func cropRectsAreClampedToTheSource() {
        let c = ImageItem.clampedCrop(CGRect(x: -0.2, y: 0.5, width: 2, height: 0))
        #expect(c.minX == 0 && c.maxX == 1)
        #expect(c.minY == 0.5 && c.height >= 0.01)
    }
}

@Suite struct ImageLayerDrawingTests {
    @Test func version2FilesDecodeWithNoImages() throws {
        let json = #"{"version":2,"background":"dots","strokes":[],"math":[]}"#
        let d = try Drawing.decode(Data(json.utf8))
        #expect(d.images.isEmpty)
        #expect(d.version == Drawing.currentVersion)
    }

    @Test func imagesRoundTripThroughTheFile() throws {
        var d = Drawing()
        d.images = [image(rotation: 0.4, crop: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6))]
        let decoded = try Drawing.decode(try d.encoded())
        #expect(decoded == d)
        // Bytes are stored as base64 inside the JSON.
        let json = try #require(String(data: try d.encoded(), encoding: .utf8))
        #expect(json.contains(d.images[0].data.base64EncodedString()))
    }

    @Test func contentBoundsAndEmptiness() {
        var d = Drawing()
        #expect(d.isEmpty)
        d.images = [image()]
        #expect(!d.isEmpty)
        #expect(d.contentBounds == CGRect(x: 80, y: 40, width: 40, height: 20))
    }

    @Test func editsCoverImages() throws {
        let item = image()
        let d = Drawing(images: [item])
        #expect(d.allIDs == [item.id])
        #expect(d.translating([item.id], by: CGVector(dx: 5, dy: -5)).images[0].center == CGPoint(x: 105, y: 45))
        #expect(d.scaling([item.id], by: 2, around: CGPoint(x: 80, y: 40)).images[0].bounds
            == CGRect(x: 80, y: 40, width: 80, height: 40))
        #expect(d.rotatingImages([item.id], by: .pi / 2).images[0].rotation == .pi / 2)
        #expect(d.croppingImage(item.id, to: CGRect(x: 0, y: 0, width: 0.5, height: 1)).images[0].size
            == CGSize(width: 20, height: 20))
        #expect(d.removing([item.id]).images.isEmpty)

        let fragment = d.fragment([item.id])
        #expect(fragment.images == [item])
        let (pasted, ids) = Drawing().inserting(fragment, offset: CGVector(dx: 10, dy: 0))
        let copy = try #require(pasted.images.first)
        #expect(ids == [copy.id] && copy.id != item.id)
        #expect(copy.center == CGPoint(x: 110, y: 50))
        #expect(copy.data == item.data)
    }

    @Test func oldFragmentsWithoutImagesStillDecode() throws {
        let fragment = try JSONDecoder().decode(DrawingFragment.self, from: Data(#"{"strokes":[],"math":[]}"#.utf8))
        #expect(fragment.images.isEmpty)
    }

    @Test func exportDrawsImagesUnderInk() throws {
        let item = ImageItem(center: CGPoint(x: 50, y: 50), size: CGSize(width: 100, height: 100), data: testPNG())
        let cg = try #require(Renderer.image(for: Drawing(images: [item]), theme: .light, scale: 1, padding: 0))
        #expect(cg.width == 100 && cg.height == 100)
        // Left half red, right half blue — and not mirrored.
        let rep = try #require(cg.dataProvider?.data as Data?)
        func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
            let i = y * cg.bytesPerRow + x * 4
            return (rep[i], rep[i + 1], rep[i + 2])
        }
        #expect(pixel(20, 50).0 > 200 && pixel(20, 50).2 < 50)
        #expect(pixel(80, 50).2 > 200 && pixel(80, 50).0 < 50)
    }
}

@Suite struct ImageImportTests {
    @Test func smallPNGsAreKeptAsIs() throws {
        let png = testPNG()
        let prepared = try #require(ImageImport.prepare(png))
        #expect(prepared.data == png)
        #expect(prepared.pixelSize == CGSize(width: 40, height: 20))
        #expect(prepared.pointSize == CGSize(width: 40, height: 20))
    }

    @Test func retinaScreenshotsShowAtPointSize() throws {
        let prepared = try #require(ImageImport.prepare(testPNG(width: 200, height: 100, dpi: 144)))
        #expect(prepared.pointSize == CGSize(width: 100, height: 50))
    }

    @Test func bigImagesAreScaledDown() throws {
        let prepared = try #require(ImageImport.prepare(testPNG(width: 400, height: 100), maxPixelSize: 200))
        #expect(prepared.pixelSize == CGSize(width: 200, height: 50))
        // Still meant to be shown at the original size.
        #expect(prepared.pointSize == CGSize(width: 400, height: 100))
        #expect(prepared.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func tiffIsConvertedToPNG() throws {
        let source = CGImageSourceCreateWithData(testPNG() as CFData, nil)!
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 1, nil)!
        CGImageDestinationAddImageFromSource(dest, source, 0, nil)
        CGImageDestinationFinalize(dest)
        let prepared = try #require(ImageImport.prepare(data as Data))
        #expect(prepared.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(prepared.pixelSize == CGSize(width: 40, height: 20))
    }

    @Test func garbageIsRejected() {
        #expect(ImageImport.prepare(Data("not an image".utf8)) == nil)
    }
}
