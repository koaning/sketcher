import AppKit
import SketcherCore
import UniformTypeIdentifiers

/// The drawing surface: handles pen/mouse/trackpad input, the viewport and rendering.
///
/// The view keeps a local copy of the drawing so committed strokes show up immediately;
/// every change is reported through `onChange` so the document can record it (with undo).
final class CanvasNSView: NSView {
    // MARK: Inputs from SwiftUI

    var drawing = Drawing() {
        didSet {
            syncPathCache()
            needsDisplay = true
        }
    }

    var tool: Tool = .pen { didSet { if tool != oldValue { cursorChanged() } } }
    /// Current ink, already resolved for the theme; `swatch` is its palette slot.
    var color = Theme.lightPalette[0] { didSet { if color != oldValue { cursorChanged() } } }
    var swatch = 0
    var screenWidth: CGFloat = 3 { didSet { if screenWidth != oldValue { cursorChanged() } } }
    var documentName = "Sketch"
    var theme = Theme.light {
        didSet {
            guard theme != oldValue else { return }
            needsDisplay = true
            cursorChanged()
        }
    }

    /// Called with the new drawing and an undo action name.
    var onChange: ((Drawing, String) -> Void)?

    // MARK: State

    private(set) var viewport = Viewport()
    private var didInitialFit = false

    private struct CachedPath {
        let path: CGPath
        let bounds: CGRect
    }

    private var pathCache: [UUID: CachedPath] = [:]

    private var liveStroke: Stroke?
    private var erasedIDs: Set<UUID> = []
    private var lastEraserPoint: CGPoint?

    /// Minimum on-screen distance between recorded points; filters jitter without visible loss.
    private static let minPointSpacing: CGFloat = 1.5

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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.makeFirstResponder(self)
        window.acceptsMouseMovedEvents = true
    }

    override func layout() {
        super.layout()
        fitInitiallyIfNeeded()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitInitiallyIfNeeded()
    }

    private func fitInitiallyIfNeeded() {
        guard !didInitialFit, bounds.width > 0, bounds.height > 0 else { return }
        didInitialFit = true
        if !drawing.strokes.isEmpty {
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
            }
        }
        if seen.count != pathCache.count {
            pathCache = pathCache.filter { seen.contains($0.key) }
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.setFillColor(theme.paper.cgColor)
        ctx.fill(dirtyRect)
        drawBackgroundPattern(in: ctx, rect: dirtyRect)

        ctx.saveGState()
        ctx.concatenate(viewport.transform)
        let visible = viewport.toCanvas(dirtyRect)
        var items: [Renderer.Item] = []
        for stroke in drawing.strokes where !erasedIDs.contains(stroke.id) {
            guard let cached = pathCache[stroke.id], cached.bounds.intersects(visible) else { continue }
            items.append((stroke, cached.path))
        }
        // The live stroke joins its color's highlight layer, so it is flat while drawing too.
        if let liveStroke {
            items.append((liveStroke, Smoothing.path(for: liveStroke.points)))
        }
        Renderer.draw(items, theme: theme, in: ctx)
        ctx.restoreGState()
    }

    private func drawBackgroundPattern(in ctx: CGContext, rect: CGRect) {
        guard drawing.background != .plain else { return }
        var step: CGFloat = 24
        while step * viewport.scale < 12 { step *= 2 }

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
    private func invalidate(canvasRect: CGRect) {
        guard !canvasRect.isNull else { return }
        setNeedsDisplay(viewport.toView(canvasRect).insetBy(dx: -2, dy: -2))
    }

    // MARK: Mouse & pen input

    private func location(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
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
            invalidate(canvasRect: liveStroke!.bounds)
        case .eraser:
            erasedIDs = []
            lastEraserPoint = canvasPoint
            erase(from: canvasPoint, to: canvasPoint)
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
            let last = stroke.points[stroke.points.count - 1]
            let minDistance = Self.minPointSpacing / viewport.scale
            guard hypot(canvasPoint.x - last.x, canvasPoint.y - last.y) >= minDistance else { return }
            stroke.points.append(canvasPoint)
            liveStroke = stroke
            invalidateLiveTail()
        } else if let last = lastEraserPoint {
            erase(from: last, to: canvasPoint)
            lastEraserPoint = canvasPoint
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
            liveStroke = nil
            var updated = drawing
            updated.strokes.append(stroke)
            drawing = updated
            onChange?(updated, stroke.tool == .marker ? "Marker Stroke" : "Pen Stroke")
        } else if lastEraserPoint != nil {
            lastEraserPoint = nil
            let ids = erasedIDs
            erasedIDs = []
            guard !ids.isEmpty else { return }
            var updated = drawing
            updated.strokes.removeAll { ids.contains($0.id) }
            drawing = updated
            onChange?(updated, "Erase")
        }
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
        let candidates = drawing.strokes.filter { !erasedIDs.contains($0.id) }
        let hits = HitTest.strokesTouched(in: candidates, by: a, b, radius: radius)
        guard !hits.isEmpty else { return }
        for id in hits {
            erasedIDs.insert(id)
            if let cached = pathCache[id] { invalidate(canvasRect: cached.bounds) }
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
        case "e": tools.tool = .eraser
        case "[": tools.adjustWidth(by: -1)
        case "]": tools.adjustWidth(by: 1)
        case "1", "2", "3", "4", "5", "6":
            tools.selectSwatch(Int(chars)! - 1)
        default:
            super.keyDown(with: event)
        }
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

    private func cursorChanged() {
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
        guard !drawing.strokes.isEmpty else { return }
        var updated = drawing
        updated.strokes = []
        drawing = updated
        onChange?(updated, "Clear Canvas")
    }

    @objc func copyAsImage(_ sender: Any?) {
        guard let png = Renderer.pngData(for: drawing, theme: theme) else {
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
