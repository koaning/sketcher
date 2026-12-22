import AppKit
import SketcherCore
import SwiftUI

/// Lasso selection, moving, resizing, clipboard, and "Convert to LaTeX".
extension CanvasNSView {
    // MARK: Selection queries

    var selectedStrokeIDs: Set<UUID> {
        Set(drawing.strokes.lazy.map(\.id).filter { self.selection.contains($0) })
    }

    var selectedMathItems: [MathItem] {
        drawing.math.filter { selection.contains($0.id) }
    }

    /// Canvas bounds of the selection (ignoring a move in progress).
    var selectionBounds: CGRect {
        drawing.bounds(of: selection)
    }

    /// Everything that can be selected: what's on the visible layers, plus all images and widgets.
    var selectableIDs: Set<UUID> {
        Set(visibleStrokes.map(\.id)).union(visibleMath.map(\.id)).union(visibleTexts.map(\.id))
            .union(drawing.images.map(\.id)).union(drawing.widgets.map(\.id))
    }

    /// Drops selected IDs that no longer exist or sit on a hidden layer.
    func pruneSelection() {
        guard !selection.isEmpty else { return }
        let available = selectableIDs
        if !selection.isSubset(of: available) {
            selection.formIntersection(available)
        }
    }

    /// How the selection is drawn while it is being moved, scaled or rotated (canvas coordinates).
    var selectionPreviewTransform: CGAffineTransform {
        if moveAnchor != nil {
            return CGAffineTransform(translationX: moveOffset.dx, y: moveOffset.dy)
        }
        if let anchor = scaleAnchor {
            return CGAffineTransform(translationX: anchor.x, y: anchor.y)
                .scaledBy(x: scaleFactor, y: scaleFactor)
                .translatedBy(x: -anchor.x, y: -anchor.y)
        }
        if let c = rotateCenter {
            return CGAffineTransform(translationX: c.x, y: c.y)
                .rotated(by: rotateDelta)
                .translatedBy(x: -c.x, y: -c.y)
        }
        return .identity
    }

    var isInSelectionGesture: Bool {
        lasso != nil || moveAnchor != nil || scaleAnchor != nil || rotateCenter != nil || widgetResize != nil
    }

    /// Gap between the selection and its outline, in view points.
    static let selectionOutset: CGFloat = 6

    /// The selection outline in canvas coordinates (top-left, top-right, bottom-right, bottom-left),
    /// as it looks under `transform`, pushed out by `outset` view points. A lone image gets its own
    /// (possibly rotated) box; anything else the axis-aligned bounds.
    func selectionQuad(outset: CGFloat, transform t: CGAffineTransform = .identity) -> [CGPoint]? {
        let o = outset / viewport.scale
        if let image = singleSelectedImage {
            let shown = image.applying(t)
            return ImageItem.corners(of: shown.localRect.insetBy(dx: -o, dy: -o), through: shown.transform)
        }
        if let resize = widgetResize {
            return ImageItem.corners(of: resize.preview.bounds.insetBy(dx: -o, dy: -o), through: .identity)
        }
        let b = selectionBounds.applying(t)
        guard !b.isNull else { return nil }
        return ImageItem.corners(of: b.insetBy(dx: -o, dy: -o), through: .identity)
    }

    /// A math item as it should be drawn mid-gesture. The font size stays put so the cached
    /// typesetting is reused; the vector image simply draws into the bigger or smaller frame.
    func previewItem(_ item: MathItem, transform: CGAffineTransform) -> MathItem {
        var m = item
        let frame = item.bounds.applying(transform)
        m.origin = frame.origin
        m.size = frame.size
        return m
    }

    /// Where the resize handle sits (the outline's bottom-right corner), in view coordinates.
    var resizeHandleCenter: CGPoint? {
        guard !selection.isEmpty, tool == .select, cropSession == nil,
              let quad = selectionQuad(outset: Self.selectionOutset, transform: selectionPreviewTransform)
        else { return nil }
        return viewport.toView(quad[2])
    }

    static let resizeHandleRadius: CGFloat = 5

    // MARK: Select tool gestures

    func selectMouseDown(at p: CGPoint, clickCount: Int) {
        if cropSession != nil {
            cropMouseDown(at: p)
            return
        }
        let slack = 4 / viewport.scale
        let v = viewport.toView(p)
        if let handle = resizeHandleCenter, hypot(v.x - handle.x, v.y - handle.y) <= Self.resizeHandleRadius + 6 {
            // A lone widget grows by grid cells instead of scaling, so it stays on the grid.
            if let widget = singleSelectedWidget {
                beginWidgetResize(widget, grabbing: p)
            } else {
                beginScale(grabbing: p)
            }
            return
        }
        if let knob = rotationKnobCenter, hypot(v.x - knob.x, v.y - knob.y) <= Self.resizeHandleRadius + 6 {
            beginRotate(grabbing: p)
            return
        }
        let textHit = HitTest.textItem(at: p, in: visibleTexts, slack: slack)
        if clickCount >= 2, let id = textHit {
            selection = [id]
            editText(nil)
            return
        }
        let mathHit = HitTest.mathItem(at: p, in: visibleMath, slack: slack)
        if clickCount >= 2, let id = mathHit {
            selection = [id]
            editLatex(nil)
            return
        }
        if clickCount >= 2, let id = HitTest.image(at: p, in: drawing.images) {
            selection = [id]
            cropImage(nil)
            return
        }
        if let quad = selectionQuad(outset: 8), HitTest.contains(polygon: quad, point: p) {
            beginMove(at: p)
            return
        }
        // Text and math items can be grabbed directly, without lassoing them first.
        if let id = textHit ?? mathHit {
            selection = [id]
            beginMove(at: p)
            return
        }
        selection = []
        lasso = [p]
        updateSelectionBar()
    }

    func selectMouseDragged(to p: CGPoint, flags: NSEvent.ModifierFlags = []) {
        if cropSession?.drag != nil {
            cropMouseDragged(to: p)
        } else if widgetResize != nil {
            continueWidgetResize(to: p)
        } else if rotateCenter != nil {
            continueRotate(to: p, flags: flags)
        } else if let anchor = scaleAnchor {
            // Project the pointer onto the diagonal so the scale stays uniform.
            let d = CGVector(dx: scaleStartCorner.x - anchor.x, dy: scaleStartCorner.y - anchor.y)
            let lengthSq = d.dx * d.dx + d.dy * d.dy
            guard lengthSq > 0 else { return }
            let t = ((p.x - anchor.x) * d.dx + (p.y - anchor.y) * d.dy) / lengthSq
            scaleFactor = max(0.05, min(20, t))
            needsDisplay = true
        } else if let anchor = moveAnchor {
            moveOffset = widgetSnappedOffset(CGVector(dx: p.x - anchor.x, dy: p.y - anchor.y))
            needsDisplay = true
        } else if var points = lasso {
            let last = points[points.count - 1]
            guard hypot(p.x - last.x, p.y - last.y) >= Self.minPointSpacing / viewport.scale else { return }
            points.append(p)
            lasso = points
            needsDisplay = true
        }
    }

    func selectMouseUp(at p: CGPoint) {
        if cropSession != nil {
            cropMouseUp()
        } else if widgetResize != nil {
            endWidgetResize()
        } else if rotateCenter != nil {
            endRotate()
        } else if let anchor = scaleAnchor {
            let factor = scaleFactor
            scaleAnchor = nil
            scaleFactor = 1
            NSCursor.pop()
            if abs(factor - 1) > 0.001 {
                let updated = drawing.scaling(selection, by: factor, around: anchor)
                drawing = updated
                onChange?(updated, "Resize")
            }
            needsDisplay = true
            updateSelectionBar()
        } else if moveAnchor != nil {
            let offset = moveOffset
            moveAnchor = nil
            moveOffset = .zero
            NSCursor.pop()
            if hypot(offset.dx, offset.dy) > 0.01 {
                let updated = drawing.translating(selection, by: offset)
                drawing = updated
                onChange?(updated, "Move")
            }
            needsDisplay = true
            updateSelectionBar()
        } else if let points = lasso {
            lasso = nil
            let box = points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
            if max(box.width, box.height) * viewport.scale > 4 {
                let strokes = HitTest.strokesInLasso(points, strokes: visibleStrokes)
                let math = HitTest.mathItemsInLasso(points, items: visibleMath)
                let texts = HitTest.textItemsInLasso(points, items: visibleTexts)
                let images = HitTest.imagesInLasso(points, items: drawing.images)
                let widgets = HitTest.widgetsInLasso(points, items: drawing.widgets)
                selection = Set(strokes).union(math).union(texts).union(images).union(widgets)
            } else if let id = HitTest.widget(at: p, in: drawing.widgets) ?? HitTest.image(at: p, in: drawing.images) {
                // A click (not a drag) on a widget or picture selects it. Dragging over one lassos,
                // so the ink drawn on top of it can still be selected.
                selection = [id]
            }
            // A click anywhere else leaves the selection cleared.
            needsDisplay = true
            updateSelectionBar()
        }
    }

    /// Starts resizing about the selection's top-left corner (a lone image's own, even when rotated).
    /// Measuring from the grab point (not the exact corner) means the scale starts at 1 wherever on
    /// the handle you click.
    private func beginScale(grabbing p: CGPoint) {
        let b = selectionBounds
        guard !b.isNull, b.width > 0 || b.height > 0, let quad = selectionQuad(outset: 0) else { return }
        scaleAnchor = quad[0]
        scaleStartCorner = p
        scaleFactor = 1
        NSCursor.frameResize(position: .bottomRight, directions: .all).push()
        updateSelectionBar()
    }

    private func beginMove(at p: CGPoint) {
        moveAnchor = p
        moveOffset = .zero
        NSCursor.closedHand.push()
        updateSelectionBar()
    }

    func cancelSelectionGesture() {
        if moveAnchor != nil || scaleAnchor != nil || rotateCenter != nil || widgetResize != nil { NSCursor.pop() }
        widgetResize = nil
        moveAnchor = nil
        moveOffset = .zero
        scaleAnchor = nil
        scaleFactor = 1
        rotateCenter = nil
        rotateDelta = 0
        lasso = nil
        needsDisplay = true
        updateSelectionBar()
    }

    // MARK: Selection drawing (canvas coordinates)

    private var accent: CGColor { NSColor.controlAccentColor.cgColor }

    func drawSelectionHalo(for stroke: Stroke, path: CGPath, in ctx: CGContext) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(accent.copy(alpha: 0.28) ?? accent)
        ctx.setLineWidth(stroke.width + 7 / viewport.scale)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawSelectionChrome(in ctx: CGContext, transform: CGAffineTransform) {
        let px = 1 / viewport.scale

        if let points = lasso, points.count > 1 {
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            ctx.saveGState()
            ctx.addPath(path)
            ctx.setFillColor(accent.copy(alpha: 0.06) ?? accent)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.25 * px)
            ctx.setLineDash(phase: 0, lengths: [5 * px, 4 * px])
            ctx.strokePath()
            ctx.restoreGState()
        }

        if cropSession != nil {
            drawCropChrome(in: ctx)
        } else if !selection.isEmpty, let quad = selectionQuad(outset: Self.selectionOutset, transform: transform) {
            ctx.saveGState()
            if singleSelectedImage != nil {
                ctx.addLines(between: quad)
                ctx.closePath()
            } else {
                let rect = CGRect(x: quad[0].x, y: quad[0].y, width: quad[2].x - quad[0].x, height: quad[2].y - quad[0].y)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 6 * px, cornerHeight: 6 * px, transform: nil))
            }
            ctx.setStrokeColor(accent.copy(alpha: 0.8) ?? accent)
            ctx.setLineWidth(1 * px)
            ctx.setLineDash(phase: 0, lengths: [4 * px, 3 * px])
            ctx.strokePath()
            // Math and text items show their own box so a single item reads as "an object".
            ctx.setFillColor(accent.copy(alpha: 0.07) ?? accent)
            for item in selectedMathItems {
                ctx.fill(item.bounds.applying(transform))
            }
            for item in selectedTextItems {
                ctx.fill(item.bounds.applying(transform))
            }
            // In a mixed selection, each picture gets its own outline.
            if singleSelectedImage == nil {
                ctx.setLineDash(phase: 0, lengths: [])
                for image in selectedImages {
                    ctx.addLines(between: image.applying(transform).corners)
                    ctx.closePath()
                }
                ctx.strokePath()
            }
            ctx.restoreGState()

            drawRotationKnob(in: ctx, transform: transform)

            // Resize handle on the bottom-right corner.
            if tool == .select {
                let r = Self.resizeHandleRadius * px
                let corner = quad[2]
                let handle = CGRect(x: corner.x - r, y: corner.y - r, width: 2 * r, height: 2 * r)
                ctx.saveGState()
                ctx.setFillColor(theme.paper.cgColor)
                ctx.fillEllipse(in: handle)
                ctx.setStrokeColor(accent)
                ctx.setLineWidth(1.5 * px)
                ctx.strokeEllipse(in: handle)
                ctx.restoreGState()
            }
        }

        // Selections waiting on the recognizer get a marching outline.
        for ids in pendingConversions.values {
            let rect = drawing.bounds(of: ids)
            guard !rect.isNull else { continue }
            let r = rect.insetBy(dx: -8 * px, dy: -8 * px)
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 8 * px, cornerHeight: 8 * px, transform: nil))
            ctx.setFillColor(accent.copy(alpha: 0.05 + 0.04 * sin(pendingPhase / 4)) ?? accent)
            ctx.fillPath()
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: 8 * px, cornerHeight: 8 * px, transform: nil))
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.5 * px)
            ctx.setLineDash(phase: pendingPhase * px, lengths: [6 * px, 4 * px])
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    // MARK: Floating action bar

    func updateSelectionBar() {
        let busy = isInSelectionGesture || cropSession?.drag != nil
        guard !selection.isEmpty, !busy, window != nil else {
            selectionBar?.isHidden = true
            return
        }
        let math = selectedMathItems
        let images = selectedImages
        let single = math.count == 1 && selectedStrokeIDs.isEmpty ? math[0] : nil
        let text = singleSelectedText
        let model = SelectionBar(
            canConvert: !selectedStrokeIDs.isEmpty,
            canEdit: single != nil || text != nil,
            editsText: text != nil,
            canRevert: math.contains { !$0.ink.isEmpty },
            canCopyLatex: !math.isEmpty,
            canCrop: singleSelectedImage != nil,
            canRotate: !images.isEmpty,
            isCropping: cropSession != nil,
            isDark: theme.isDark,
            perform: { [weak self] action in self?.perform(action) }
        )
        let bar: NSHostingView<SelectionBar>
        if let existing = selectionBar {
            bar = existing
            bar.rootView = model
        } else {
            bar = NSHostingView(rootView: model)
            addSubview(bar)
            selectionBar = bar
        }
        bar.isHidden = false
        let size = bar.fittingSize
        var area = selectionBounds
        if let image = croppingImage {
            area = ImageItem.corners(of: image.fullLocalRect, through: image.transform)
                .reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
        var rect = viewport.toView(area)
        // Keep clear of the rotation knob.
        if let knob = rotationKnobCenter { rect = rect.union(CGRect(origin: knob, size: .zero).insetBy(dx: -8, dy: -8)) }
        var origin = CGPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 14)
        if origin.y < 8 { origin.y = rect.maxY + 14 }
        origin.x = max(8, min(bounds.width - size.width - 8, origin.x))
        origin.y = max(8, min(bounds.height - size.height - 8, origin.y))
        bar.frame = CGRect(origin: origin, size: size)
    }

    func perform(_ action: SelectionBar.Action) {
        switch action {
        case .convert: convertToLatex(nil)
        case .edit: if singleSelectedText != nil { editText(nil) } else { editLatex(nil) }
        case .revert: revertToInk(nil)
        case .copyLatex: copyLatex(nil)
        case .crop: cropImage(nil)
        case .rotate: rotateImageRight(nil)
        case .resetCrop: resetCrop(nil)
        case .cancelCrop: cancelCrop()
        case .commitCrop: commitCrop()
        case .delete: deleteSelection()
        }
    }

    // MARK: Context menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = viewport.toCanvas(location(of: event))
        let slack = 4 / viewport.scale
        let hit = HitTest.textItem(at: p, in: visibleTexts, slack: slack)
            ?? HitTest.mathItem(at: p, in: visibleMath, slack: slack)
            ?? HitTest.widget(at: p, in: drawing.widgets)
            ?? HitTest.image(at: p, in: drawing.images)
        if let id = hit, !selection.contains(id) {
            selection = [id]
        }
        guard !selection.isEmpty else { return super.menu(for: event) }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        if !selectedStrokeIDs.isEmpty { add("Convert to LaTeX", #selector(convertToLatex(_:))) }
        if singleSelectedText != nil { add("Edit Text", #selector(editText(_:))) }
        if selectedMathItems.count == 1 && selectedStrokeIDs.isEmpty { add("Edit LaTeX…", #selector(editLatex(_:))) }
        if selectedMathItems.contains(where: { !$0.ink.isEmpty }) { add("Revert to Ink", #selector(revertToInk(_:))) }
        if !selectedMathItems.isEmpty { add("Copy LaTeX", #selector(copyLatex(_:))) }
        if singleSelectedImage != nil { add("Crop Image", #selector(cropImage(_:))) }
        if selectedImages.contains(where: \.isCropped) { add("Reset Crop", #selector(resetCrop(_:))) }
        if !selectedImages.isEmpty {
            add("Rotate Left", #selector(rotateImageLeft(_:)))
            add("Rotate Right", #selector(rotateImageRight(_:)))
        }
        menu.addItem(.separator())
        add("Cut", #selector(cut(_:)))
        add("Copy", #selector(copy(_:)))
        add("Delete", #selector(delete(_:)))
        return menu
    }

    // MARK: Edit actions

    func deleteSelection() {
        guard !selection.isEmpty else { return NSSound.beep() }
        cancelCrop()
        let updated = drawing.removing(selection)
        selection = []
        drawing = updated
        onChange?(updated, "Delete")
    }

    @objc func delete(_ sender: Any?) { deleteSelection() }

    @objc override func selectAll(_ sender: Any?) {
        ToolState.shared.tool = .select
        tool = .select
        selection = selectableIDs
    }

    @objc func copy(_ sender: Any?) {
        guard writeSelectionToPasteboard() else { return NSSound.beep() }
    }

    @objc func cut(_ sender: Any?) {
        guard writeSelectionToPasteboard() else { return NSSound.beep() }
        let updated = drawing.removing(selection)
        selection = []
        drawing = updated
        onChange?(updated, "Cut")
    }

    @objc func paste(_ sender: Any?) {
        if !paste(from: .general) { NSSound.beep() }
    }

    func canPaste(from pasteboard: NSPasteboard) -> Bool {
        pasteboard.data(forType: .init(DrawingFragment.pasteboardType)) != nil || hasImages(on: pasteboard)
    }

    /// Pastes Sketcher items, or else a picture from another app. Returns false if there was nothing to paste.
    @discardableResult
    func paste(from pasteboard: NSPasteboard) -> Bool {
        // Under the pointer if it is over the canvas.
        var pointer: CGPoint?
        if let window {
            let mouse = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if bounds.contains(mouse) { pointer = viewport.toCanvas(mouse) }
        }
        let type = NSPasteboard.PasteboardType(DrawingFragment.pasteboardType)
        guard let data = pasteboard.data(forType: type),
              let fragment = try? JSONDecoder().decode(DrawingFragment.self, from: data), !fragment.isEmpty
        else {
            let center = pointer ?? viewport.toCanvas(CGPoint(x: bounds.midX, y: bounds.midY))
            let items = imageItems(from: pasteboard, centeredAt: center)
            guard !items.isEmpty else { return false }
            insertImages(items, actionName: "Paste")
            return true
        }

        // Our own items go just next to the originals when the pointer is elsewhere.
        var offset = CGVector(dx: 16 / viewport.scale, dy: 16 / viewport.scale)
        if let target = pointer {
            let b = fragment.bounds
            offset = CGVector(dx: target.x - b.midX, dy: target.y - b.midY)
        }
        let (updated, ids) = drawing.inserting(fragment, offset: offset)
        drawing = updated
        onChange?(updated, "Paste")
        ToolState.shared.tool = .select
        tool = .select
        selection = ids
        return true
    }

    @discardableResult
    private func writeSelectionToPasteboard() -> Bool {
        guard !selection.isEmpty, let data = try? JSONEncoder().encode(drawing.fragment(selection)) else { return false }
        let type = NSPasteboard.PasteboardType(DrawingFragment.pasteboardType)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([type, .png], owner: nil)
        pasteboard.setData(data, forType: type)
        // Other apps get a picture of the selection.
        let fragment = drawing.fragment(selection)
        if let png = Renderer.pngData(for: fragment.drawing, theme: theme) {
            pasteboard.setData(png, forType: .png)
        }
        // Text and LaTeX also go out as plain text, top to bottom.
        let strings = (selectedTextItems.map { ($0.origin.y, $0.text) } + selectedMathItems.map { ($0.origin.y, $0.latex) })
            .sorted { $0.0 < $1.0 }
            .map(\.1)
        if !strings.isEmpty && selectedStrokeIDs.isEmpty {
            pasteboard.addTypes([.string], owner: nil)
            pasteboard.setString(strings.joined(separator: "\n"), forType: .string)
        }
        return true
    }

    @objc func copyLatex(_ sender: Any?) {
        let latex = selectedMathItems.map(\.latex)
        guard !latex.isEmpty else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(latex.joined(separator: "\n"), forType: .string)
    }

    // MARK: LaTeX

    @objc func convertToLatex(_ sender: Any?) {
        let strokeIDs = selectedStrokeIDs
        guard !strokeIDs.isEmpty,
              pendingConversions.values.allSatisfy({ $0.isDisjoint(with: strokeIDs) })
        else { return NSSound.beep() }

        let strokes = drawing.strokes.filter { strokeIDs.contains($0.id) }
        let ink = Drawing(strokes: strokes, background: .plain)
        // Black ink on paper reads best; keep the image a sensible size for big selections.
        let extent = max(ink.contentBounds.width, ink.contentBounds.height)
        let scale = max(0.5, min(2, 1600 / max(extent, 1)))
        guard let png = Renderer.pngData(for: ink, theme: .light, scale: scale, padding: 24) else {
            return NSSound.beep()
        }

        let token = UUID()
        pendingConversions[token] = strokeIDs
        selection = []
        startPendingAnimation()

        let recognizer = self.recognizer
        conversionTasks[token] = Task { [weak self] in
            let result: Result<String, any Error>
            do {
                result = .success(try await recognizer.latex(forPNG: png))
            } catch {
                result = .failure(error)
            }
            self?.finishConversion(token: token, strokeIDs: strokeIDs, result: result)
        }
    }

    private func finishConversion(token: UUID, strokeIDs: Set<UUID>, result: Result<String, any Error>) {
        pendingConversions[token] = nil
        conversionTasks[token] = nil
        if pendingConversions.isEmpty { stopPendingAnimation() }
        needsDisplay = true

        switch result {
        case .success(let latex):
            // The handwriting changed while the model was reading it; don't guess.
            let present = Set(drawing.strokes.map(\.id))
            guard strokeIDs.isSubset(of: present) else { return NSSound.beep() }
            let fit = MathRenderer.fit(latex: latex, to: drawing.bounds(of: strokeIDs))
            guard let converted = drawing.converting(
                strokeIDs: strokeIDs, latex: latex, fontSize: fit.fontSize, frame: fit.frame)
            else { return NSSound.beep() }
            let (updated, id) = converted
            drawing = updated
            onChange?(updated, "Convert to LaTeX")
            if tool == .select { selection = [id] }
        case .failure(let error):
            if error is CancellationError { return }
            showError(error, title: "Couldn't convert to LaTeX")
        }
    }

    func cancelConversions() {
        conversionTasks.values.forEach { $0.cancel() }
    }

    private func startPendingAnimation() {
        guard pendingTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingPhase -= 0.6
                for ids in self.pendingConversions.values {
                    self.invalidate(canvasRect: self.drawing.bounds(of: ids).insetBy(
                        dx: -12 / self.viewport.scale, dy: -12 / self.viewport.scale))
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pendingTimer = timer
    }

    private func stopPendingAnimation() {
        pendingTimer?.invalidate()
        pendingTimer = nil
    }

    @objc func revertToInk(_ sender: Any?) {
        var updated = drawing
        var restored = Set<UUID>()
        for item in selectedMathItems {
            if let reverted = updated.revertingToInk(item.id) {
                updated = reverted.0
                restored.formUnion(reverted.1)
            }
        }
        guard !restored.isEmpty else { return NSSound.beep() }
        drawing = updated
        onChange?(updated, "Revert to Ink")
        selection = restored
    }

    @objc func editLatex(_ sender: Any?) {
        guard let item = selectedMathItems.first, selectedMathItems.count == 1 else { return NSSound.beep() }
        mathEditor?.close()

        let popover = NSPopover()
        popover.behavior = .transient
        let editor = MathEditor(
            latex: item.latex, fontSize: item.fontSize, color: theme.color(for: item), theme: theme,
            onCommit: { [weak self, weak popover] latex in
                popover?.close()
                self?.commitLatex(latex, for: item.id)
            },
            onCancel: { [weak popover] in popover?.close() }
        )
        popover.contentViewController = NSHostingController(rootView: editor)
        let rect = viewport.toView(item.bounds).intersection(bounds.insetBy(dx: 1, dy: 1))
        popover.show(relativeTo: rect.isNull ? CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1) : rect,
                     of: self, preferredEdge: .maxY)
        mathEditor = popover
    }

    private func commitLatex(_ latex: String, for id: UUID) {
        let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let item = drawing.math.first(where: { $0.id == id }), trimmed != item.latex, !trimmed.isEmpty else {
            return
        }
        let size = MathRenderer.layoutSize(latex: trimmed, fontSize: item.fontSize)
        let updated = drawing.editingLatex(id, to: trimmed, size: size)
        drawing = updated
        onChange?(updated, "Edit LaTeX")
        window?.makeFirstResponder(self)
    }

    @objc func toggleInkLayer(_ sender: Any?) { ToolState.shared.showsInk.toggle() }
    @objc func toggleMathLayer(_ sender: Any?) { ToolState.shared.showsMath.toggle() }
    @objc func toggleTextLayer(_ sender: Any?) { ToolState.shared.showsText.toggle() }

    func showError(_ error: any Error, title: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

}

extension CanvasNSView: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(delete(_:)):
            return !selection.isEmpty
        case #selector(paste(_:)):
            return canPaste(from: .general)
        case #selector(cropImage(_:)):
            return singleSelectedImage != nil && cropSession == nil
        case #selector(resetCrop(_:)):
            return cropSession != nil || selectedImages.contains(where: \.isCropped)
        case #selector(rotateImageLeft(_:)), #selector(rotateImageRight(_:)):
            return !selectedImages.isEmpty && cropSession == nil
        case #selector(convertToLatex(_:)):
            return !selectedStrokeIDs.isEmpty
        case #selector(editLatex(_:)):
            return selectedMathItems.count == 1
        case #selector(editText(_:)):
            return singleSelectedText != nil && showsText
        case #selector(revertToInk(_:)):
            return selectedMathItems.contains { !$0.ink.isEmpty }
        case #selector(copyLatex(_:)):
            return !selectedMathItems.isEmpty
        default:
            return true
        }
    }
}
