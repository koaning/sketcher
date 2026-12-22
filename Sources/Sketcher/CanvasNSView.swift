import AppKit
import SketcherCore
import SwiftUI
import UniformTypeIdentifiers

/// The drawing surface: handles pen/mouse/trackpad input, the viewport and rendering.
///
/// The view keeps a local copy of the drawing so committed strokes show up immediately;
/// every change is reported through `onChange` so the document can record it (with undo).
/// Selection, clipboard and "Convert to LaTeX" live in `CanvasNSView+Selection.swift`;
/// pasted pictures (rotating, cropping) in `CanvasNSView+ImageEditing.swift`; typing and editing
/// text in `CanvasNSView+Text.swift`; widgets (chart axes) in `CanvasNSView+Widgets.swift`;
/// sharing the view with coding agents in `CanvasNSView+Agents.swift`.
final class CanvasNSView: NSView {
    // MARK: Inputs from SwiftUI

    var drawing = Drawing() {
        didSet {
            syncPathCache()
            if cropSession != nil, croppingImage == nil { cropSession = nil }
            textDrawingChanged()
            pruneSelection()
            needsDisplay = true
            agentStateChanged()
        }
    }

    var tool: Tool = .pen {
        didSet {
            guard tool != oldValue else { return }
            if tool != .select { selection = [] }
            commitTextEditing()
            cursorChanged()
        }
    }

    /// Current ink, already resolved for the theme; `swatch` is its palette slot.
    var color = Theme.lightPalette[0] { didSet { if color != oldValue { cursorChanged() } } }
    /// Set after `color`, so picking a swatch while typing can recolor the text.
    var swatch = 0 { didSet { if swatch != oldValue { textSwatchChanged() } } }
    /// Font for new text.
    var textStyle = TextStyle.sans
    var screenWidth: CGFloat = 2.5 {
        didSet {
            guard screenWidth != oldValue else { return }
            cursorChanged()
            textSizeChanged()
        }
    }
    var documentName = "Sketch"
    var theme = Theme.light {
        didSet {
            guard theme != oldValue else { return }
            needsDisplay = true
            cursorChanged()
            updateSelectionBar()
            layoutTextEditor()
        }
    }

    var showsInk = true { didSet { if showsInk != oldValue { layersChanged() } } }
    var showsMath = true { didSet { if showsMath != oldValue { layersChanged() } } }
    var showsText = true { didSet { if showsText != oldValue { layersChanged() } } }

    /// Called with the new drawing and an undo action name.
    var onChange: ((Drawing, String) -> Void)?

    /// Turns selected handwriting into LaTeX, with the provider from Settings. Swapped out in tests.
    var recognizer: any LatexRecognizer = ConfiguredRecognizer()

    // MARK: State

    var viewport = Viewport() {
        didSet {
            guard viewport != oldValue else { return }
            updateSelectionBar()
            layoutTextEditor()
            agentStateChanged()
        }
    }
    private var didInitialFit = false

    struct CachedPath {
        let path: CGPath
        let bounds: CGRect
    }

    var pathCache: [UUID: CachedPath] = [:]

    private var liveStroke: Stroke?
    /// Snapping keys held during the live stroke: ⇧ gives a straight line at 15° steps,
    /// ⌥ a straight line between grid points. Either way it shows (and commits) as a line.
    private var lineModifiers: NSEvent.ModifierFlags = []
    /// Strokes and math items the current eraser drag has touched.
    var erasedIDs: Set<UUID> = []
    private var lastEraserPoint: CGPoint?

    /// Selected stroke, math item and image IDs (transient; not part of undo).
    var selection: Set<UUID> = [] {
        didSet {
            guard selection != oldValue else { return }
            // Selecting something else finishes a crop.
            if let session = cropSession, !selection.contains(session.imageID) { commitCrop() }
            needsDisplay = true
            updateSelectionBar()
            agentStateChanged()
        }
    }

    /// The lasso being drawn, in canvas coordinates.
    var lasso: [CGPoint]?
    /// Where a selection drag started (canvas coordinates) and how far it has moved.
    var moveAnchor: CGPoint?
    var moveOffset = CGVector.zero
    /// While dragging the resize handle: the fixed corner, the dragged corner's start, and the factor.
    var scaleAnchor: CGPoint?
    var scaleStartCorner = CGPoint.zero
    var scaleFactor: CGFloat = 1
    /// While dragging the rotation knob: the image's center, the pointer's starting angle,
    /// the image's rotation before the drag, and the turn so far.
    var rotateCenter: CGPoint?
    var rotateStartAngle: Double = 0
    var rotateBaseRotation: Double = 0
    var rotateDelta: Double = 0
    /// The image being cropped, if any.
    var cropSession: CropSession?
    /// A lone widget being resized cell by cell, if any.
    var widgetResize: WidgetResize?

    /// Strokes waiting on the recognizer, keyed by request.
    var pendingConversions: [UUID: Set<UUID>] = [:]
    var conversionTasks: [UUID: Task<Void, Never>] = [:]
    var pendingTimer: Timer?
    var pendingPhase: CGFloat = 0

    var selectionBar: NSHostingView<SelectionBar>?
    /// Key-window and close observers for sharing the view with agents (`CanvasNSView+Agents`).
    var windowObservers: [NSObjectProtocol] = []
    /// Where view and selection changes are reported. Swapped out in tests.
    var agentLink = AgentLink.shared
    var mathEditor: NSPopover?
    /// The text item being typed or dictated, shown in an inline `NSTextView`.
    var textSession: TextSession?

    /// Minimum on-screen distance between recorded points; filters jitter without visible loss.
    static let minPointSpacing: CGFloat = 1.5

    private var spaceDown = false
    private var panAnchor: CGPoint?

    // MARK: View setup

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        // Picture files, raw picture data, and file promises (e.g. the screenshot thumbnail).
        registerForDraggedTypes([.fileURL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeWindowForAgents()
        guard let window else { return }
        window.makeFirstResponder(self)
        window.acceptsMouseMovedEvents = true
    }

    override func layout() {
        super.layout()
        fitInitiallyIfNeeded()
        updateSelectionBar()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitInitiallyIfNeeded()
        agentStateChanged()
    }

    private func fitInitiallyIfNeeded() {
        guard !didInitialFit, bounds.width > 0, bounds.height > 0 else { return }
        didInitialFit = true
        if !drawing.isEmpty {
            viewport = Viewport.fitting(drawing.contentBounds, in: bounds.size)
        }
        needsDisplay = true
    }

    private func syncPathCache() {
        var seen = Set<UUID>()
        for stroke in drawing.strokes {
            seen.insert(stroke.id)
            if pathCache[stroke.id] == nil {
                pathCache[stroke.id] = CachedPath(path: Smoothing.path(for: stroke.points), bounds: stroke.bounds)
            } else if pathCache[stroke.id]?.bounds != stroke.bounds {
                // Moved: same ID, new points.
                pathCache[stroke.id] = CachedPath(path: Smoothing.path(for: stroke.points), bounds: stroke.bounds)
            }
        }
        if seen.count != pathCache.count {
            pathCache = pathCache.filter { seen.contains($0.key) }
        }
    }

    private func layersChanged() {
        if !showsText { commitTextEditing() }
        // Hidden things can't stay selected.
        pruneSelection()
        needsDisplay = true
    }

    /// Strokes on the ink layer that are currently visible.
    var visibleStrokes: [Stroke] { showsInk ? drawing.strokes : [] }
    /// Items on the math layer that are currently visible.
    var visibleMath: [MathItem] { showsMath ? drawing.math : [] }
    /// Items on the text layer that are currently visible.
    var visibleTexts: [TextItem] { showsText ? drawing.texts : [] }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.setFillColor(theme.paper.cgColor)
        ctx.fill(dirtyRect)
        drawBackgroundPattern(in: ctx, rect: dirtyRect)

        ctx.saveGState()
        ctx.concatenate(viewport.transform)
        let visible = viewport.toCanvas(dirtyRect)
        let preview = selectionPreviewTransform
        let isTransforming = !preview.isIdentity

        // Image layer, at the bottom.
        for var item in drawing.images {
            if let session = cropSession, session.imageID == item.id {
                drawCroppingImage(item, crop: session.crop, in: ctx)
                continue
            }
            if isTransforming, selection.contains(item.id) { item = item.applying(preview) }
            guard item.bounds.intersects(visible) else { continue }
            ImageRenderer.draw(item, in: ctx)
        }

        // Widget layer, above the images. The eraser never touches it.
        for var item in drawing.widgets {
            if let resize = widgetResize, resize.preview.id == item.id {
                item = resize.preview
            } else if isTransforming, selection.contains(item.id) {
                // Mid move/resize: draw it where it is going.
                item = item.scaled(by: hypot(preview.a, preview.b), around: .zero)
                    .translated(by: CGVector(dx: preview.tx, dy: preview.ty))
            }
            guard item.bounds.intersects(visible) else { continue }
            WidgetRenderer.draw(item, theme: theme, scale: viewport.scale, in: ctx)
        }

        // Math layer, above the widgets.
        for var item in visibleMath where !erasedIDs.contains(item.id) {
            if isTransforming, selection.contains(item.id) { item = previewItem(item, transform: preview) }
            guard item.bounds.intersects(visible) else { continue }
            MathRenderer.draw(item, theme: theme, in: ctx)
        }

        // Text layer, above the math. The item being edited is shown by its text view instead.
        let editingID = textSession?.item.id
        for item in visibleTexts where !erasedIDs.contains(item.id) && item.id != editingID {
            if isTransforming, selection.contains(item.id) {
                guard item.bounds.applying(preview).intersects(visible) else { continue }
                ctx.saveGState()
                ctx.concatenate(preview)
                TextRenderer.draw(item, theme: theme, in: ctx)
                ctx.restoreGState()
                continue
            }
            guard item.bounds.intersects(visible) else { continue }
            TextRenderer.draw(item, theme: theme, in: ctx)
        }

        // Ink layer, on top, drawn in one batch so same-color highlights stay flat.
        var items: [Renderer.Item] = []
        for stroke in visibleStrokes where !erasedIDs.contains(stroke.id) {
            guard let cached = pathCache[stroke.id] else { continue }
            let selected = selection.contains(stroke.id)
            var item: Renderer.Item = (stroke, cached.path)
            var bounds = cached.bounds
            if selected && isTransforming {
                // Mid move/resize: draw the stroke where it is going (line width scales along).
                var t = preview
                item.path = cached.path.copy(using: &t) ?? cached.path
                item.stroke.width = stroke.width * Double(hypot(preview.a, preview.b))
                bounds = bounds.applying(preview)
            }
            guard bounds.intersects(visible) else { continue }
            if selected { drawSelectionHalo(for: item.stroke, path: item.path, in: ctx) }
            items.append(item)
        }
        // The live stroke joins its color's highlight layer, so it is flat while drawing too.
        if let stroke = displayedLiveStroke {
            items.append((stroke, Smoothing.path(for: stroke.points)))
        }
        Renderer.draw(items, theme: theme, in: ctx)
        drawSelectionChrome(in: ctx, transform: preview)
        ctx.restoreGState()
    }

    private func drawBackgroundPattern(in ctx: CGContext, rect: CGRect) {
        guard drawing.background != .plain else { return }
        let step = Snapping.gridStep(atScale: viewport.scale)

        let area = viewport.toCanvas(rect)
        let startX = (area.minX / step).rounded(.down) * step
        let startY = (area.minY / step).rounded(.down) * step

        switch drawing.background {
        case .plain:
            return
        case .dots:
            let path = CGMutablePath()
            let r: CGFloat = 1.1
            var y = startY
            while y <= area.maxY + step {
                var x = startX
                while x <= area.maxX + step {
                    let p = viewport.toView(CGPoint(x: x, y: y))
                    path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                    x += step
                }
                y += step
            }
            ctx.addPath(path)
            ctx.setFillColor(theme.patternColor.cgColor)
            ctx.fillPath()
        case .grid:
            let path = CGMutablePath()
            var x = startX
            while x <= area.maxX + step {
                let vx = viewport.toView(CGPoint(x: x, y: 0)).x.rounded() + 0.5
                path.move(to: CGPoint(x: vx, y: rect.minY))
                path.addLine(to: CGPoint(x: vx, y: rect.maxY))
                x += step
            }
            var y = startY
            while y <= area.maxY + step {
                let vy = viewport.toView(CGPoint(x: 0, y: y)).y.rounded() + 0.5
                path.move(to: CGPoint(x: rect.minX, y: vy))
                path.addLine(to: CGPoint(x: rect.maxX, y: vy))
                y += step
            }
            ctx.addPath(path)
            ctx.setStrokeColor(theme.gridLineColor.cgColor)
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
    }

    /// Invalidates a canvas-space rect (converted to view space, with a margin).
    func invalidate(canvasRect: CGRect) {
        guard !canvasRect.isNull else { return }
        setNeedsDisplay(viewport.toView(canvasRect).insetBy(dx: -2, dy: -2))
    }

    // MARK: Mouse & pen input

    func location(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        // Clicking the canvas while typing finishes the text (the text view resigns first responder).
        let wasEditingText = textSession != nil
        window?.makeFirstResponder(self)
        commitTextEditing()
        let p = location(of: event)
        if spaceDown {
            beginPan(at: p)
            return
        }
        let canvasPoint = viewport.toCanvas(p)
        switch tool {
        case .pen, .marker:
            liveStroke = Stroke(
                tool: tool == .marker ? .marker : .pen,
                color: color,
                swatch: swatch,
                width: screenWidth / viewport.scale,
                points: [canvasPoint]
            )
            lineModifiers = Self.lineModifiers(of: event)
            invalidate(canvasRect: liveStroke!.bounds)
        case .text:
            // The first click away from a text box just finishes it.
            if !wasEditingText { textMouseDown(at: canvasPoint) }
        case .eraser:
            erasedIDs = []
            lastEraserPoint = canvasPoint
            erase(from: canvasPoint, to: canvasPoint)
        case .select:
            selectMouseDown(at: canvasPoint, clickCount: event.clickCount)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = location(of: event)
        if panAnchor != nil {
            continuePan(to: p)
            return
        }
        let canvasPoint = viewport.toCanvas(p)
        if var stroke = liveStroke {
            let wasStraight = !lineModifiers.isEmpty
            lineModifiers = Self.lineModifiers(of: event)
            let before = wasStraight || !lineModifiers.isEmpty ? displayedLiveStroke?.bounds : nil
            let last = stroke.points[stroke.points.count - 1]
            let minDistance = Self.minPointSpacing / viewport.scale
            guard hypot(canvasPoint.x - last.x, canvasPoint.y - last.y) >= minDistance else { return }
            stroke.points.append(canvasPoint)
            liveStroke = stroke
            if let before {
                // A straight line moves as a whole: redraw where it was and where it is.
                let after = displayedLiveStroke?.bounds ?? .null
                invalidate(canvasRect: before.union(after).insetBy(dx: -stroke.width, dy: -stroke.width))
            } else {
                invalidateLiveTail()
            }
        } else if let last = lastEraserPoint {
            erase(from: last, to: canvasPoint)
            lastEraserPoint = canvasPoint
        } else if tool == .select {
            selectMouseDragged(to: canvasPoint, flags: event.modifierFlags)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if panAnchor != nil {
            endPan()
            return
        }
        if var stroke = liveStroke {
            let end = viewport.toCanvas(location(of: event))
            if let last = stroke.points.last, last != end {
                stroke.points.append(end)
            }
            lineModifiers = Self.lineModifiers(of: event)
            stroke.points = straightened(stroke.points)
            liveStroke = nil
            lineModifiers = []
            var updated = drawing
            updated.strokes.append(stroke)
            drawing = updated
            onChange?(updated, stroke.tool == .marker ? "Marker Stroke" : "Pen Stroke")
        } else if lastEraserPoint != nil {
            lastEraserPoint = nil
            let ids = erasedIDs
            erasedIDs = []
            guard !ids.isEmpty else { return }
            let updated = drawing.removing(ids)
            drawing = updated
            onChange?(updated, "Erase")
        } else if tool == .select {
            selectMouseUp(at: viewport.toCanvas(location(of: event)))
        }
    }

    static func lineModifiers(of event: NSEvent) -> NSEvent.ModifierFlags {
        event.modifierFlags.intersection([.shift, .option])
    }

    /// The live stroke as drawn: a straight line while ⇧ or ⌥ is held.
    private var displayedLiveStroke: Stroke? {
        guard var stroke = liveStroke else { return nil }
        stroke.points = straightened(stroke.points)
        return stroke
    }

    /// The points as they should be drawn for the held snapping keys: unchanged when none are held,
    /// otherwise a line from the first point to the last, snapped to 15° (⇧) and/or the visible grid (⌥).
    private func straightened(_ points: [CGPoint]) -> [CGPoint] {
        guard !lineModifiers.isEmpty, let first = points.first, let last = points.last else { return points }
        return Snapping.line(
            from: first, to: last,
            snapAngle: lineModifiers.contains(.shift),
            gridStep: lineModifiers.contains(.option) ? Snapping.gridStep(atScale: viewport.scale) : nil
        )
    }

    /// Redraws just the region around the newest points of the live stroke.
    private func invalidateLiveTail() {
        guard let stroke = liveStroke else { return }
        let tail = stroke.points.suffix(4)
        var rect = CGRect.null
        for p in tail { rect = rect.union(CGRect(origin: p, size: .zero)) }
        invalidate(canvasRect: rect.insetBy(dx: -stroke.width, dy: -stroke.width))
    }

    private func erase(from a: CGPoint, to b: CGPoint) {
        let radius = ToolState.eraserRadius / viewport.scale
        let strokes = visibleStrokes.filter { !erasedIDs.contains($0.id) }
        let items = visibleMath.filter { !erasedIDs.contains($0.id) }
        let texts = visibleTexts.filter { !erasedIDs.contains($0.id) }
        let strokeHits = HitTest.strokesTouched(in: strokes, by: a, b, radius: radius)
        let mathHits = HitTest.mathItemsTouched(in: items, by: a, b, radius: radius)
        let textHits = HitTest.textItemsTouched(in: texts, by: a, b, radius: radius)
        for id in strokeHits {
            erasedIDs.insert(id)
            if let cached = pathCache[id] { invalidate(canvasRect: cached.bounds) }
        }
        for id in mathHits {
            erasedIDs.insert(id)
            if let item = drawing.math.first(where: { $0.id == id }) { invalidate(canvasRect: item.bounds) }
        }
        for id in textHits {
            erasedIDs.insert(id)
            if let item = drawing.texts.first(where: { $0.id == id }) { invalidate(canvasRect: item.bounds) }
        }
    }

    // Middle mouse button pans.
    override func otherMouseDown(with event: NSEvent) { beginPan(at: location(of: event)) }
    override func otherMouseDragged(with event: NSEvent) { continuePan(to: location(of: event)) }
    override func otherMouseUp(with event: NSEvent) { endPan() }

    private func beginPan(at p: CGPoint) {
        panAnchor = p
        NSCursor.closedHand.set()
    }

    private func continuePan(to p: CGPoint) {
        guard let anchor = panAnchor else { return }
        viewport.pan(by: CGVector(dx: p.x - anchor.x, dy: p.y - anchor.y))
        panAnchor = p
        needsDisplay = true
    }

    private func endPan() {
        panAnchor = nil
        cursorChanged()
    }

    // MARK: Trackpad & scroll wheel

    override func scrollWheel(with event: NSEvent) {
        let p = location(of: event)
        let zoomModifier = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)
        if zoomModifier {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
            viewport.zoom(by: exp(delta), around: p)
        } else {
            let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
            viewport.pan(by: CGVector(dx: event.scrollingDeltaX * multiplier, dy: event.scrollingDeltaY * multiplier))
        }
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        viewport.zoom(by: 1 + event.magnification, around: location(of: event))
        needsDisplay = true
    }

    override func smartMagnify(with event: NSEvent) {
        let p = location(of: event)
        viewport.zoom(to: abs(viewport.scale - 1) < 0.01 ? 2 : 1, around: p)
        needsDisplay = true
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        guard flags.isEmpty, let chars = event.charactersIgnoringModifiers?.lowercased() else {
            super.keyDown(with: event)
            return
        }
        let tools = ToolState.shared
        switch chars {
        case " ":
            if !event.isARepeat {
                spaceDown = true
                cursorChanged()
            }
        case "p", "b": tools.tool = .pen
        case "m", "h": tools.tool = .marker
        case "t": tools.tool = .text
        case "e": tools.tool = .eraser
        case "s": tools.tool = .select
        case "[": tools.adjustWidth(by: -1)
        case "]": tools.adjustWidth(by: 1)
        case "1", "2", "3", "4":
            tools.selectSwatch(Int(chars)! - 1)
        case "\u{7f}", String(Character(UnicodeScalar(NSDeleteFunctionKey)!)):
            if selection.isEmpty { super.keyDown(with: event) } else { deleteSelection() }
        case "\u{1b}":
            if isInSelectionGesture {
                cancelSelectionGesture()
            } else if cropSession != nil {
                cancelCrop()
            } else {
                selection = []
            }
        case "\r":
            if cropSession != nil {
                commitCrop()
            } else if singleSelectedText != nil {
                editText(nil)
            } else if selectedMathItems.count == 1 {
                editLatex(nil)
            } else if singleSelectedImage != nil {
                cropImage(nil)
            } else {
                super.keyDown(with: event)
            }
        default:
            super.keyDown(with: event)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        let modifiers = Self.lineModifiers(of: event)
        if let stroke = liveStroke, modifiers != lineModifiers {
            // Pressing or releasing ⇧/⌥ mid-stroke switches between freehand and a straight line.
            let before = displayedLiveStroke?.bounds ?? .null
            lineModifiers = modifiers
            let after = displayedLiveStroke?.bounds ?? .null
            invalidate(canvasRect: before.union(after).insetBy(dx: -stroke.width, dy: -stroke.width))
        }
        super.flagsChanged(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " {
            spaceDown = false
            cursorChanged()
        } else {
            super.keyUp(with: event)
        }
    }

    // MARK: Cursor

    func cursorChanged() {
        window?.invalidateCursorRects(for: self)
        if let window, window.isKeyWindow,
           bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) {
            currentCursor.set()
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: currentCursor)
    }

    private var currentCursor: NSCursor {
        if panAnchor != nil { return .closedHand }
        if spaceDown { return .openHand }
        switch tool {
        case .eraser:
            return Self.circleCursor(diameter: ToolState.eraserRadius * 2, fill: nil)
        case .pen, .marker:
            let fill = tool == .marker ? color.withAlpha(theme.markerAlpha) : color
            return Self.circleCursor(diameter: max(screenWidth, 4), fill: fill)
        case .select:
            return .crosshair
        case .text:
            return .iBeam
        }
    }

    private static func circleCursor(diameter: CGFloat, fill: RGBA?) -> NSCursor {
        let size = diameter + 4
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2))
            if let fill {
                NSColor(cgColor: fill.cgColor)?.setFill()
                circle.fill()
            }
            NSColor.white.withAlphaComponent(0.9).setStroke()
            circle.lineWidth = 2
            circle.stroke()
            NSColor.black.withAlphaComponent(0.6).setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size / 2, y: size / 2))
    }

    // MARK: Menu actions (reached through the responder chain)

    @objc func zoomIn(_ sender: Any?) { zoomAroundCenter(by: 1.25) }
    @objc func zoomOut(_ sender: Any?) { zoomAroundCenter(by: 0.8) }

    @objc func zoomToActualSize(_ sender: Any?) {
        viewport.zoom(to: 1, around: CGPoint(x: bounds.midX, y: bounds.midY))
        needsDisplay = true
    }

    @objc func zoomToFit(_ sender: Any?) {
        viewport = Viewport.fitting(drawing.contentBounds, in: bounds.size)
        needsDisplay = true
    }

    private func zoomAroundCenter(by factor: CGFloat) {
        viewport.zoom(by: factor, around: CGPoint(x: bounds.midX, y: bounds.midY))
        needsDisplay = true
    }

    @objc func clearCanvas(_ sender: Any?) {
        guard !drawing.isEmpty else { return }
        var updated = drawing
        updated.strokes = []
        updated.math = []
        updated.images = []
        updated.texts = []
        updated.widgets = []
        drawing = updated
        onChange?(updated, "Clear Canvas")
    }

    /// The selection if there is one, otherwise the whole board.
    private var exportDrawing: Drawing {
        guard !selection.isEmpty else { return drawing }
        var board = drawing.fragment(selection).drawing
        board.background = drawing.background
        return board
    }

    @objc func copyAsImage(_ sender: Any?) {
        guard let png = Renderer.pngData(for: exportDrawing, theme: theme) else {
            NSSound.beep()
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        pasteboard.setData(png, forType: .png)
        if let tiff = NSImage(data: png)?.tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
    }

    @objc func exportPNG(_ sender: Any?) {
        guard let window, let png = Renderer.pngData(for: drawing, theme: theme) else {
            NSSound.beep()
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = documentName + ".png"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try png.write(to: url)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}
