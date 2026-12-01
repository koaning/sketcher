import AppKit
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Sketcher
@testable import SketcherCore

/// Pasting, rotating and cropping pictures, driven through the real canvas.
/// Nested in `SelectionTests` so it runs serialized with it: both drive the shared `ToolState`.
extension SelectionTests {
    @MainActor
    @Suite struct ImageEditingTests {
        typealias Harness = CanvasInteractionTests.Harness

        static func png(width: Int, height: Int, dpi: Double? = nil) -> Data {
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let data = NSMutableData()
            let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
            var props: [CFString: Any] = [:]
            if let dpi { props[kCGImagePropertyDPIWidth] = dpi; props[kCGImagePropertyDPIHeight] = dpi }
            CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
            CGImageDestinationFinalize(dest)
            return data as Data
        }

        /// A pasteboard of our own, so the tests leave the user's clipboard alone.
        static func pasteboard(with data: Data?, type: NSPasteboard.PasteboardType = .png) -> NSPasteboard {
            let pb = NSPasteboard(name: .init("sketcher-tests-\(UUID().uuidString)"))
            pb.clearContents()
            if let data { pb.setData(data, forType: type) }
            return pb
        }

        private func key(_ h: Harness, _ chars: String, keyCode: UInt16) {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: h.window.windowNumber,
                context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode)!
            h.canvas.keyDown(with: event)
            h.settle()
        }

        private func drag(_ h: Harness, from a: CGPoint, to b: CGPoint, flags: NSEvent.ModifierFlags = []) {
            h.stroke(CanvasInteractionTests.line(a, b, n: 12, wobble: 0), flags: flags)
        }

        /// A 200×100 picture centered on (400, 300) on the canvas, selected.
        private func setUp(rotation: Double = 0) throws -> (Harness, ImageItem) {
            ToolState.shared.tool = .select
            let h = Harness()
            let item = ImageItem(center: CGPoint(x: 400, y: 300), size: CGSize(width: 200, height: 100),
                                 rotation: rotation, data: Self.png(width: 200, height: 100))
            h.canvas.insertImages([item], actionName: "Paste")
            h.settle()
            #expect(h.canvas.selection == [item.id])
            return (h, try #require(h.document.drawing.images.first))
        }

        private func image(_ h: Harness) throws -> ImageItem {
            try #require(h.document.drawing.images.first)
        }

        private func close(_ a: CGFloat, _ b: CGFloat, _ tol: CGFloat = 0.01) -> Bool { abs(a - b) < tol }

        @Test func pastingAPictureMakesASelectedImage() throws {
            ToolState.shared.tool = .pen
            let h = Harness()
            h.settle()
            #expect(!h.canvas.paste(from: Self.pasteboard(with: nil)))

            // A Retina screenshot: 200×100 pixels at 144 dpi shows as 100×50 points.
            let pb = Self.pasteboard(with: Self.png(width: 200, height: 100, dpi: 144))
            #expect(h.canvas.canPaste(from: pb))
            #expect(h.canvas.paste(from: pb))
            h.settle()
            let item = try image(h)
            let scale = h.canvas.viewport.scale
            #expect(close(item.size.width, 100 / scale) && close(item.size.height, 50 / scale))
            #expect(item.rotation == 0 && !item.isCropped)
            #expect(h.canvas.selection == [item.id])
            #expect(h.canvas.tool == .select)
            #expect(h.canvas.selectionBar?.isHidden == false)
            #expect(h.canvas.selectionBar?.rootView.canCrop == true)
            ToolState.shared.tool = .pen
        }

        @Test func hugePicturesAreShrunkToFitTheWindow() throws {
            ToolState.shared.tool = .pen
            let h = Harness()
            #expect(h.canvas.paste(from: Self.pasteboard(with: Self.png(width: 3000, height: 1000))))
            h.settle()
            let item = try image(h)
            #expect(item.size.width * h.canvas.viewport.scale <= h.canvas.bounds.width * 0.7 + 0.01)
            #expect(close(item.size.width / item.size.height, 3))
            ToolState.shared.tool = .pen
        }

        /// What Finder puts on the drag pasteboard: file URLs. Non-pictures are ignored.
        @Test func droppedPictureFilesLandSideBySide() throws {
            let h = Harness()
            h.settle()
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("sketcher-tests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let png = folder.appendingPathComponent("wide.png")
            let jpeg = folder.appendingPathComponent("tall.jpg")
            let text = folder.appendingPathComponent("notes.txt")
            try Self.png(width: 200, height: 100).write(to: png)
            let image = try #require(NSImage(data: Self.png(width: 100, height: 200)))
            let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            try #require(rep.representation(using: .jpeg, properties: [:])).write(to: jpeg)
            try Data("hi".utf8).write(to: text)

            let pb = NSPasteboard(name: .init("sketcher-tests-\(UUID().uuidString)"))
            pb.clearContents()
            pb.writeObjects([png, jpeg, text] as [NSURL])
            #expect(h.canvas.hasImages(on: pb))

            let center = CGPoint(x: 500, y: 400)
            let items = h.canvas.imageItems(from: pb, centeredAt: center)
            #expect(items.count == 2)
            let (a, b) = (items[0], items[1])
            #expect(close(a.size.width / a.size.height, 2) && close(b.size.width / b.size.height, 0.5))
            #expect(close(a.center.y, center.y) && close(b.center.y, center.y))
            // Side by side with a gap, the pair centered on the drop point.
            #expect(a.center.x + a.size.width / 2 < b.center.x - b.size.width / 2)
            let left = a.center.x - a.size.width / 2, right = b.center.x + b.size.width / 2
            #expect(close((left + right) / 2, center.x))

            let onlyText = NSPasteboard(name: .init("sketcher-tests-\(UUID().uuidString)"))
            onlyText.clearContents()
            onlyText.writeObjects([text] as [NSURL])
            #expect(!h.canvas.hasImages(on: onlyText))
        }

        @Test func clickingSelectsAPictureAndDraggingOverItLassos() throws {
            let (h, item) = try setUp()
            // Some ink on top of the picture, away from its center.
            ToolState.shared.tool = .pen
            h.settle()
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 320, y: 270), CGPoint(x: 360, y: 280)))
            let ink = try #require(h.document.drawing.strokes.first)
            ToolState.shared.tool = .select
            h.settle()

            let viewport = h.canvas.viewport
            func v(_ p: CGPoint) -> CGPoint { viewport.toView(p) }
            h.stroke([v(CGPoint(x: 470, y: 330)), v(CGPoint(x: 470, y: 330))]) // a click
            #expect(h.canvas.selection == [item.id])

            h.canvas.selection = []
            h.stroke(SelectionTests.lasso(around: CGRect(x: 320, y: 265, width: 40, height: 20)).map { v($0) })
            #expect(h.canvas.selection == [ink.id])
            ToolState.shared.tool = .pen
        }

        @Test func eraserLeavesPicturesAlone() throws {
            let (h, item) = try setUp()
            ToolState.shared.tool = .eraser
            h.settle()
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 300, y: 300), CGPoint(x: 500, y: 300)))
            #expect(h.document.drawing.images.map(\.id) == [item.id])
            ToolState.shared.tool = .pen
        }

        @Test func rotationKnobTurnsThePicture() throws {
            let (h, item) = try setUp()
            let knob = try #require(h.canvas.rotationKnobCenter)
            let c = h.canvas.viewport.toView(item.center)
            #expect(close(knob.x, c.x) && knob.y < c.y - 50) // above the top edge

            // From straight above the center to straight right of it: a quarter turn clockwise.
            drag(h, from: knob, to: CGPoint(x: c.x + 200, y: c.y))
            var turned = try image(h)
            #expect(close(turned.rotation, .pi / 2, 1e-6))
            #expect(turned.center == item.center && turned.size == item.size)

            // ⇧ snaps to 15° steps.
            let knob2 = try #require(h.canvas.rotationKnobCenter)
            drag(h, from: knob2, to: CGPoint(x: c.x + 200, y: c.y + 37), flags: .shift)
            turned = try image(h)
            let steps = turned.rotation / (.pi / 12)
            #expect(close(steps, steps.rounded(), 1e-6))
            #expect(turned.rotation > .pi / 2)

            h.canvas.rotateImageLeft(nil)
            h.canvas.rotateImageRight(nil)
            h.canvas.rotateImageRight(nil)
            #expect(close(try image(h).rotation, ImageItem.normalized(turned.rotation + .pi / 2), 1e-6))
            ToolState.shared.tool = .pen
        }

        @Test func resizingARotatedPictureKeepsItsCorner() throws {
            let (h, item) = try setUp(rotation: .pi / 2)
            let corner = item.corners[0]
            let handle = try #require(h.canvas.resizeHandleCenter)
            // The handle sits on the image's own (rotated) bottom-right corner, not the bounding box's.
            let br = h.canvas.viewport.toView(item.corners[2])
            #expect(hypot(handle.x - br.x, handle.y - br.y) < 12)

            let anchor = h.canvas.viewport.toView(corner)
            drag(h, from: handle, to: CGPoint(x: anchor.x + 2 * (handle.x - anchor.x), y: anchor.y + 2 * (handle.y - anchor.y)))
            let scaled = try image(h)
            #expect(close(scaled.size.width, 400) && close(scaled.size.height, 200))
            #expect(close(scaled.rotation, .pi / 2, 1e-9))
            #expect(close(scaled.corners[0].x, corner.x) && close(scaled.corners[0].y, corner.y))
            ToolState.shared.tool = .pen
        }

        @Test func cropHandlesCommitAndCancel() throws {
            let (h, item) = try setUp()
            h.canvas.cropImage(nil)
            h.settle()
            #expect(h.canvas.cropSession?.imageID == item.id)
            #expect(h.canvas.selectionBar?.rootView.isCropping == true)
            #expect(h.canvas.resizeHandleCenter == nil && h.canvas.rotationKnobCenter == nil)

            // Pull the right edge in by half the width, then press Return.
            let right = h.canvas.viewport.toView(
                h.canvas.cropHandlePoint(CGPoint(x: 1, y: 0.5), image: item, crop: ImageItem.fullCrop))
            let half = 100 * h.canvas.viewport.scale
            drag(h, from: right, to: CGPoint(x: right.x - half, y: right.y + 30))
            #expect(close(h.canvas.cropSession?.crop.width ?? 0, 0.5))
            #expect(try image(h).crop == ImageItem.fullCrop) // nothing changes until Done
            key(h, "\r", keyCode: 36)
            #expect(h.canvas.cropSession == nil)
            var cropped = try image(h)
            #expect(close(cropped.crop.width, 0.5) && cropped.crop.height == 1)
            #expect(close(cropped.bounds.minX, 300) && close(cropped.bounds.maxX, 400))
            #expect(close(cropped.bounds.minY, 250) && close(cropped.bounds.maxY, 350))

            // Esc throws a crop away.
            h.canvas.cropImage(nil)
            let left = h.canvas.viewport.toView(
                h.canvas.cropHandlePoint(CGPoint(x: 0, y: 0.5), image: cropped, crop: cropped.crop))
            drag(h, from: left, to: CGPoint(x: left.x + 40, y: left.y))
            key(h, "\u{1b}", keyCode: 53)
            #expect(h.canvas.cropSession == nil)
            #expect(try image(h).crop == cropped.crop)

            // Dragging inside the crop pans it over the source.
            h.canvas.cropImage(nil)
            let mid = h.canvas.viewport.toView(cropped.center)
            drag(h, from: mid, to: CGPoint(x: mid.x + 30 * h.canvas.viewport.scale, y: mid.y))
            h.canvas.commitCrop()
            cropped = try image(h)
            #expect(close(cropped.crop.minX, 0.15) && close(cropped.crop.width, 0.5))

            // Reset Crop brings the whole picture back.
            h.canvas.resetCrop(nil)
            let reset = try image(h)
            #expect(!reset.isCropped)
            #expect(close(reset.bounds.minX, 300) && close(reset.size.width, 200))
            ToolState.shared.tool = .pen
        }

        @Test func croppingARotatedPictureFollowsTheRotation() throws {
            let (h, item) = try setUp(rotation: .pi / 2)
            h.canvas.cropImage(nil)
            // After a quarter turn clockwise the source's right edge faces down.
            let edge = h.canvas.viewport.toView(
                h.canvas.cropHandlePoint(CGPoint(x: 1, y: 0.5), image: item, crop: ImageItem.fullCrop))
            let c = h.canvas.viewport.toView(item.center)
            #expect(close(edge.x, c.x, 0.5) && edge.y > c.y)
            drag(h, from: edge, to: CGPoint(x: edge.x, y: edge.y - 100 * h.canvas.viewport.scale))
            h.canvas.commitCrop()
            let cropped = try image(h)
            #expect(close(cropped.crop.width, 0.5))
            #expect(close(cropped.center.x, 400) && close(cropped.center.y, 250))
            ToolState.shared.tool = .pen
        }

        @Test func clickingAwayOrSwitchingToolsFinishesCropping() throws {
            let (h, item) = try setUp()
            h.canvas.cropImage(nil)
            h.canvas.cropSession?.crop = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
            let away = h.canvas.viewport.toView(CGPoint(x: 900, y: 600))
            h.stroke([away, away])
            #expect(h.canvas.cropSession == nil)
            #expect(try image(h).crop == CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
            #expect(h.canvas.selection == [item.id])

            h.canvas.cropImage(nil)
            ToolState.shared.tool = .pen
            h.settle()
            #expect(h.canvas.cropSession == nil)
        }

        @Test func copyAndPasteDuplicatesPictures() throws {
            let (h, item) = try setUp()
            h.canvas.copy(nil)
            h.canvas.paste(nil)
            h.settle()
            let images = h.document.drawing.images
            #expect(images.count == 2)
            #expect(images[1].data == item.data && images[1].id != item.id)
            #expect(h.canvas.selection == [images[1].id])
            ToolState.shared.tool = .pen
        }
    }
}
