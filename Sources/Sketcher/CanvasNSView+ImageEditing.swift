import AppKit
import SketcherCore
import UniformTypeIdentifiers

/// The image being cropped and the crop it will get.
struct CropSession {
    let imageID: UUID
    /// Fractions of the source image, like `ImageItem.crop`.
    var crop: CGRect
    var drag: CropDrag?
}

struct CropDrag {
    /// Which handle, as a position on the crop rect (0, ½ or 1 on each axis); `nil` moves the whole rect.
    var handle: CGPoint?
    var startCrop: CGRect
    /// Where the drag started, as fractions of the source.
    var startFraction: CGPoint
}

/// Pasting and dropping pictures, rotating them, and cropping them.
extension CanvasNSView {
    // MARK: Queries

    var selectedImages: [ImageItem] {
        drawing.images.filter { selection.contains($0.id) }
    }

    /// The selected image when it is the only thing selected.
    var singleSelectedImage: ImageItem? {
        guard selection.count == 1 else { return nil }
        return drawing.images.first { selection.contains($0.id) }
    }

    var croppingImage: ImageItem? {
        guard let id = cropSession?.imageID else { return nil }
        return drawing.images.first { $0.id == id }
    }

    /// How far the rotation knob sits above the image's top edge, in view points.
    static let rotationKnobDistance: CGFloat = 26

    /// The rotation knob, in view coordinates. Shown for a lone selected image.
    var rotationKnobCenter: CGPoint? {
        guard tool == .select, cropSession == nil, let image = singleSelectedImage else { return nil }
        let shown = image.applying(selectionPreviewTransform)
        let lift = (Self.selectionOutset + Self.rotationKnobDistance) / viewport.scale
        return viewport.toView(shown.toCanvas(CGPoint(x: 0, y: -shown.size.height / 2 - lift)))
    }

    // MARK: Rotation

    func beginRotate(grabbing p: CGPoint) {
        guard let image = singleSelectedImage else { return }
        rotateCenter = image.center
        rotateStartAngle = atan2(p.y - image.center.y, p.x - image.center.x)
        rotateBaseRotation = image.rotation
        rotateDelta = 0
        NSCursor.closedHand.push()
        updateSelectionBar()
    }

    /// Turns with the pointer; ⇧ snaps the resulting angle to 15° steps.
    func continueRotate(to p: CGPoint, flags: NSEvent.ModifierFlags) {
        guard let c = rotateCenter else { return }
        let raw = ImageItem.normalized(atan2(p.y - c.y, p.x - c.x) - rotateStartAngle)
        if flags.contains(.shift) {
            let step = Double.pi / 12
            rotateDelta = ((rotateBaseRotation + raw) / step).rounded() * step - rotateBaseRotation
        } else {
            rotateDelta = raw
        }
        needsDisplay = true
    }

    func endRotate() {
        let delta = rotateDelta
        rotateCenter = nil
        rotateDelta = 0
        NSCursor.pop()
        if abs(delta) > 1e-6 {
            let updated = drawing.rotatingImages(selection, by: delta)
            drawing = updated
            onChange?(updated, "Rotate")
        }
        needsDisplay = true
        updateSelectionBar()
    }

    @objc func rotateImageLeft(_ sender: Any?) { rotateSelectedImages(by: -.pi / 2) }
    @objc func rotateImageRight(_ sender: Any?) { rotateSelectedImages(by: .pi / 2) }

    private func rotateSelectedImages(by angle: Double) {
        let ids = Set(selectedImages.map(\.id))
        guard !ids.isEmpty, cropSession == nil else { return NSSound.beep() }
        let updated = drawing.rotatingImages(ids, by: angle)
        drawing = updated
        onChange?(updated, "Rotate")
        updateSelectionBar()
    }

    // MARK: Cropping

    @objc func cropImage(_ sender: Any?) {
        guard tool == .select, cropSession == nil, let image = singleSelectedImage else { return NSSound.beep() }
        mathEditor?.close()
        cropSession = CropSession(imageID: image.id, crop: image.crop)
        needsDisplay = true
        updateSelectionBar()
    }

    /// In crop mode, shows the whole image again (Done keeps it); otherwise un-crops the selected images.
    @objc func resetCrop(_ sender: Any?) {
        if cropSession != nil {
            cropSession?.crop = ImageItem.fullCrop
            needsDisplay = true
            return
        }
        let cropped = selectedImages.filter(\.isCropped)
        guard !cropped.isEmpty else { return NSSound.beep() }
        let updated = cropped.reduce(drawing) { $0.croppingImage($1.id, to: ImageItem.fullCrop) }
        drawing = updated
        onChange?(updated, "Reset Crop")
        updateSelectionBar()
    }

    func commitCrop() {
        guard let session = cropSession else { return }
        cropSession = nil
        if let image = drawing.images.first(where: { $0.id == session.imageID }), session.crop != image.crop {
            let updated = drawing.croppingImage(session.imageID, to: session.crop)
            drawing = updated
            onChange?(updated, "Crop")
        }
        needsDisplay = true
        updateSelectionBar()
    }

    func cancelCrop() {
        guard cropSession != nil else { return }
        cropSession = nil
        needsDisplay = true
        updateSelectionBar()
    }

    /// The eight crop handles as positions on the crop rect, corners first so they win where they overlap.
    static let cropHandles: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1),
        CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 0.5), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 0.5),
    ]

    /// A handle's position in canvas coordinates.
    func cropHandlePoint(_ handle: CGPoint, image: ImageItem, crop: CGRect) -> CGPoint {
        let r = image.localRect(forCrop: crop)
        return image.toCanvas(CGPoint(x: r.minX + handle.x * r.width, y: r.minY + handle.y * r.height))
    }

    func cropMouseDown(at p: CGPoint) {
        guard var session = cropSession, let image = croppingImage else { return cancelCrop() }
        let v = viewport.toView(p)
        let fraction = image.sourceFraction(ofLocal: image.toLocal(p))
        let handle = Self.cropHandles.first { h in
            let hp = viewport.toView(cropHandlePoint(h, image: image, crop: session.crop))
            return hypot(hp.x - v.x, hp.y - v.y) <= 10
        }
        if handle != nil || image.fullLocalRect.contains(image.toLocal(p)) {
            session.drag = CropDrag(handle: handle, startCrop: session.crop, startFraction: fraction)
            cropSession = session
        } else {
            // A click away from the image finishes cropping.
            commitCrop()
        }
    }

    func cropMouseDragged(to p: CGPoint) {
        guard var session = cropSession, let drag = session.drag, let image = croppingImage else { return }
        let f = image.sourceFraction(ofLocal: image.toLocal(p))
        let dx = f.x - drag.startFraction.x, dy = f.y - drag.startFraction.y
        let start = drag.startCrop
        if let h = drag.handle {
            // Never smaller than a few points on screen.
            let full = image.fullLocalRect
            let minW = min(1, 12 / max(full.width * viewport.scale, 1e-9))
            let minH = min(1, 12 / max(full.height * viewport.scale, 1e-9))
            var minX = start.minX, maxX = start.maxX, minY = start.minY, maxY = start.maxY
            if h.x == 0 { minX = max(0, min(maxX - minW, minX + dx)) }
            if h.x == 1 { maxX = min(1, max(minX + minW, maxX + dx)) }
            if h.y == 0 { minY = max(0, min(maxY - minH, minY + dy)) }
            if h.y == 1 { maxY = min(1, max(minY + minH, maxY + dy)) }
            session.crop = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        } else {
            let x = max(0, min(1 - start.width, start.minX + dx))
            let y = max(0, min(1 - start.height, start.minY + dy))
            session.crop = CGRect(x: x, y: y, width: start.width, height: start.height)
        }
        cropSession = session
        needsDisplay = true
    }

    func cropMouseUp() {
        cropSession?.drag = nil
        needsDisplay = true
    }

    // MARK: Drawing (canvas coordinates)

    /// The image being cropped: the whole source dimmed, the part that stays at full strength.
    func drawCroppingImage(_ image: ImageItem, crop: CGRect, in ctx: CGContext) {
        ImageRenderer.draw(image, clippedTo: image.fullLocalRect, alpha: 0.3, in: ctx)
        ImageRenderer.draw(image, clippedTo: image.localRect(forCrop: crop), alpha: 1, in: ctx)
    }

    func drawCropChrome(in ctx: CGContext) {
        guard let session = cropSession, let image = croppingImage else { return }
        let px = 1 / viewport.scale
        let accent = NSColor.controlAccentColor.cgColor
        ctx.saveGState()
        // The whole source, faintly.
        ctx.addLines(between: ImageItem.corners(of: image.fullLocalRect, through: image.transform))
        ctx.closePath()
        ctx.setStrokeColor(accent.copy(alpha: 0.5) ?? accent)
        ctx.setLineWidth(px)
        ctx.setLineDash(phase: 0, lengths: [4 * px, 3 * px])
        ctx.strokePath()
        // The crop rect.
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.addLines(between: ImageItem.corners(of: image.localRect(forCrop: session.crop), through: image.transform))
        ctx.closePath()
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(1.5 * px)
        ctx.strokePath()
        // Handles.
        let r = 4.5 * px
        for h in Self.cropHandles {
            let c = cropHandlePoint(h, image: image, crop: session.crop)
            let dot = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            ctx.setFillColor(theme.paper.cgColor)
            ctx.fillEllipse(in: dot)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.5 * px)
            ctx.strokeEllipse(in: dot)
        }
        ctx.restoreGState()
    }

    /// The stem and knob for rotating a lone selected image.
    func drawRotationKnob(in ctx: CGContext, transform: CGAffineTransform) {
        guard let knob = rotationKnobCenter, let image = singleSelectedImage else { return }
        let px = 1 / viewport.scale
        let shown = image.applying(transform)
        let accent = NSColor.controlAccentColor.cgColor
        let top = shown.toCanvas(CGPoint(x: 0, y: -shown.size.height / 2 - Self.selectionOutset * px))
        let center = viewport.toCanvas(knob)
        let r = Self.resizeHandleRadius * px
        ctx.saveGState()
        ctx.move(to: top)
        ctx.addLine(to: center)
        ctx.setStrokeColor(accent.copy(alpha: 0.8) ?? accent)
        ctx.setLineWidth(px)
        ctx.strokePath()
        let dot = CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
        ctx.setFillColor(theme.paper.cgColor)
        ctx.fillEllipse(in: dot)
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(1.5 * px)
        ctx.strokeEllipse(in: dot)
        ctx.restoreGState()
    }

    // MARK: Pasting and dropping pictures

    /// Whether the pasteboard holds a picture (or picture files) we can turn into image items.
    func hasImages(on pasteboard: NSPasteboard) -> Bool {
        !imageFileURLs(on: pasteboard).isEmpty || imageType(on: pasteboard) != nil
    }

    private func imageFileURLs(on pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        return pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    /// The best picture type on the pasteboard: PNG if there is one, else any image type.
    private func imageType(on pasteboard: NSPasteboard) -> NSPasteboard.PasteboardType? {
        guard let types = pasteboard.types else { return nil }
        if types.contains(.png) { return .png }
        return types.first { UTType($0.rawValue)?.conforms(to: .image) == true }
    }

    /// Image items for the picture(s) on the pasteboard, side by side and centered on `point` (canvas).
    /// Each shows at its natural size on screen, shrunk to fit in the window.
    func imageItems(from pasteboard: NSPasteboard, centeredAt point: CGPoint) -> [ImageItem] {
        var sources: [Data] = imageFileURLs(on: pasteboard).compactMap { try? Data(contentsOf: $0) }
        if sources.isEmpty, let type = imageType(on: pasteboard), let data = pasteboard.data(forType: type) {
            sources = [data]
        }
        return imageItems(fromSources: sources, centeredAt: point)
    }

    /// Image items for encoded pictures (PNG, JPEG, …), laid out like `imageItems(from:centeredAt:)`.
    func imageItems(fromSources sources: [Data], centeredAt point: CGPoint) -> [ImageItem] {
        let prepared = sources.compactMap { ImageImport.prepare($0) }
        guard !prepared.isEmpty else { return [] }

        let scale = viewport.scale
        let room = CGSize(width: max(bounds.width, 200) * 0.7 / scale, height: max(bounds.height, 200) * 0.7 / scale)
        let gap = 16 / scale
        var sizes = prepared.map { p -> CGSize in
            let natural = CGSize(width: p.pointSize.width / scale, height: p.pointSize.height / scale)
            let fit = min(1, room.width / max(natural.width, 1e-9), room.height / max(natural.height, 1e-9))
            return CGSize(width: natural.width * fit, height: natural.height * fit)
        }
        // A row of several shouldn't run off the window either.
        let rowWidth = sizes.reduce(0) { $0 + $1.width } + gap * CGFloat(sizes.count - 1)
        if rowWidth > room.width {
            let f = room.width / rowWidth
            sizes = sizes.map { CGSize(width: $0.width * f, height: $0.height * f) }
        }
        let total = sizes.reduce(0) { $0 + $1.width } + gap * CGFloat(sizes.count - 1)
        var x = point.x - total / 2
        return zip(prepared, sizes).map { p, size in
            defer { x += size.width + gap }
            return ImageItem(center: CGPoint(x: x + size.width / 2, y: point.y), size: size, data: p.data)
        }
    }

    func insertImages(_ items: [ImageItem], actionName: String) {
        var updated = drawing
        updated.images.append(contentsOf: items)
        drawing = updated
        onChange?(updated, actionName)
        ToolState.shared.tool = .select
        tool = .select
        selection = Set(items.map(\.id))
    }

    /// File promises for pictures: what the screenshot thumbnail, Photos and some browsers drag.
    /// The file only exists once we ask for it, so these can't be read straight off the pasteboard.
    private func imagePromises(on pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        return receivers.filter { receiver in
            receiver.fileTypes.contains { UTType($0)?.conforms(to: .image) == true }
        }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let pasteboard = sender.draggingPasteboard
        return hasImages(on: pasteboard) || !imagePromises(on: pasteboard).isEmpty ? .copy : []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let p = viewport.toCanvas(convert(sender.draggingLocation, from: nil))
        let items = imageItems(from: sender.draggingPasteboard, centeredAt: p)
        if !items.isEmpty {
            window?.makeFirstResponder(self)
            insertImages(items, actionName: items.count == 1 ? "Drop Image" : "Drop Images")
            return true
        }
        let promises = imagePromises(on: sender.draggingPasteboard)
        guard !promises.isEmpty else { return false }
        receive(promises, centeredAt: p)
        return true
    }

    /// Has the promised pictures written to a scratch folder, then drops them all at once at `point`.
    private func receive(_ promises: [NSFilePromiseReceiver], centeredAt point: CGPoint) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Sketcher-drop-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return
        }
        let received = ReceivedFiles()
        let group = DispatchGroup()
        for promise in promises {
            // The reader runs once per promised file, successful or not.
            for _ in promise.fileTypes { group.enter() }
            promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: Self.promiseQueue) { url, error in
                if error == nil, let data = try? Data(contentsOf: url) { received.append(data) }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            try? FileManager.default.removeItem(at: folder)
            MainActor.assumeIsolated {
                guard let self else { return }
                let items = self.imageItems(fromSources: received.all, centeredAt: point)
                guard !items.isEmpty else { return }
                self.window?.makeFirstResponder(self)
                self.insertImages(items, actionName: items.count == 1 ? "Drop Image" : "Drop Images")
            }
        }
    }

    private static let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()
}

/// Picture data collected from file promises, which arrive on a background queue.
private final class ReceivedFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var data: [Data] = []

    func append(_ item: Data) { lock.withLock { data.append(item) } }
    var all: [Data] { lock.withLock { data } }
}
