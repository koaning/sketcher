import AppKit
import SwiftUI
import Testing
@testable import Sketcher
@testable import SketcherCore

/// Drives the real canvas inside an offscreen window with synthesized events.
/// Set SKETCHER_SNAPSHOT=/path/to/file.png to also write a rendered snapshot of the window.
@MainActor
@Suite(.serialized) struct CanvasInteractionTests {
    final class Harness {
        let document = SketchDocument()
        let window: NSWindow
        let hosting: NSHostingView<ContentView>
        let canvas: CanvasNSView

        @MainActor init(size: CGSize = CGSize(width: 1200, height: 700)) {
            _ = NSApplication.shared
            hosting = NSHostingView(rootView: ContentView(document: document, fileURL: nil))
            window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
            // Light, whatever the Mac is set to, so palette colors are predictable. Tests that want
            // dark switch the window's appearance themselves.
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = hosting
            hosting.frame = CGRect(origin: .zero, size: size)
            hosting.layoutSubtreeIfNeeded()
            canvas = Harness.find(in: hosting)!
            settle()
        }

        static func find(in view: NSView) -> CanvasNSView? {
            if let c = view as? CanvasNSView { return c }
            for sub in view.subviews { if let c = find(in: sub) { return c } }
            return nil
        }

        /// Lets SwiftUI propagate state changes into the representable.
        @MainActor func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            hosting.layoutSubtreeIfNeeded()
        }

        @MainActor func event(_ type: NSEvent.EventType, at p: CGPoint, flags: NSEvent.ModifierFlags = []) -> NSEvent {
            // Canvas is flipped; window coordinates are y-up.
            let windowPoint = canvas.convert(p, to: nil)
            return NSEvent.mouseEvent(with: type, location: windowPoint, modifierFlags: flags, timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                      clickCount: 1, pressure: 1)!
        }

        @MainActor func stroke(_ points: [CGPoint], flags: NSEvent.ModifierFlags = []) {
            canvas.mouseDown(with: event(.leftMouseDown, at: points[0], flags: flags))
            for p in points.dropFirst() { canvas.mouseDragged(with: event(.leftMouseDragged, at: p, flags: flags)) }
            canvas.mouseUp(with: event(.leftMouseUp, at: points[points.count - 1], flags: flags))
            settle()
        }

        @MainActor func snapshot(to path: String) throws {
            hosting.layoutSubtreeIfNeeded()
            hosting.display()
            let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
        }
    }

    static func line(_ a: CGPoint, _ b: CGPoint, n: Int = 30, wobble: Double = 1) -> [CGPoint] {
        (0...n).map { i in
            let t = Double(i) / Double(n)
            return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t + sin(t * 9) * wobble)
        }
    }

    static func box(_ r: CGRect) -> [CGPoint] {
        line(CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY))
            + line(CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
            + line(CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY))
            + line(CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY + 3))
    }

    static func ellipse(_ c: CGPoint, _ rx: Double, _ ry: Double) -> [CGPoint] {
        (0...80).map { i in
            let t = Double(i) / 76 * 2 * .pi
            return CGPoint(x: c.x + rx * cos(t) * (1 + 0.03 * sin(3 * t)), y: c.y + ry * sin(t))
        }
    }

    @Test func drawEraseAndSnapshot() throws {
        let tools = ToolState.shared
        tools.tool = .pen; tools.selectSwatch(0); tools.widthIndex = 1
        let h = Harness()
        #expect(h.canvas.bounds.width == 1200)

        // Two boxes joined by an arrow, an ellipse below — a typical whiteboard diagram.
        h.stroke(Self.box(CGRect(x: 230, y: 120, width: 240, height: 130)))
        h.stroke(Self.box(CGRect(x: 730, y: 120, width: 240, height: 130)))
        h.stroke(Self.ellipse(CGPoint(x: 600, y: 420), 170, 80))
        #expect(h.document.drawing.strokes.count == 3)

        tools.selectSwatch(2); h.settle()  // blue
        h.stroke(Self.line(CGPoint(x: 480, y: 185), CGPoint(x: 715, y: 185)))
        h.stroke(Self.line(CGPoint(x: 695, y: 170), CGPoint(x: 717, y: 185), n: 6, wobble: 0))
        h.stroke(Self.line(CGPoint(x: 695, y: 200), CGPoint(x: 717, y: 185), n: 6, wobble: 0))
        tools.selectSwatch(3); h.settle()  // red
        h.stroke(Self.line(CGPoint(x: 350, y: 260), CGPoint(x: 470, y: 360)))
        h.stroke(Self.line(CGPoint(x: 850, y: 260), CGPoint(x: 730, y: 360)))
        #expect(h.document.drawing.strokes.last?.swatch == 3)
        #expect(h.document.drawing.strokes.last?.color == Theme.lightPalette[3])

        tools.tool = .marker; tools.selectSwatch(5); h.settle()  // yellow highlighter
        h.stroke(Self.line(CGPoint(x: 500, y: 420), CGPoint(x: 700, y: 420), wobble: 2))
        #expect(h.document.drawing.strokes.last?.tool == .marker)

        tools.tool = .pen; tools.selectSwatch(0); tools.widthIndex = 0; h.settle()
        for row in 0..<2 {  // scribbled "text" inside the boxes
            let y = 165.0 + Double(row) * 30
            h.stroke((0...50).map { i in CGPoint(x: 260 + Double(i) * 3.4, y: y + sin(Double(i) / 1.6) * 6) })
            h.stroke((0...50).map { i in CGPoint(x: 760 + Double(i) * 3.4, y: y + cos(Double(i) / 1.4) * 6) })
        }

        // A throwaway stroke, then erase it with a swipe across it.
        h.stroke(Self.line(CGPoint(x: 1000, y: 500), CGPoint(x: 1100, y: 560)))
        let beforeErase = h.document.drawing.strokes.count
        tools.tool = .eraser; h.settle()
        h.stroke(Self.line(CGPoint(x: 1050, y: 460), CGPoint(x: 1050, y: 600), wobble: 0))
        #expect(h.document.drawing.strokes.count == beforeErase - 1)

        tools.tool = .pen; h.settle()
        if let path = ProcessInfo.processInfo.environment["SKETCHER_SNAPSHOT"] {
            h.window.appearance = NSAppearance(named: .aqua)
            h.settle()
            #expect(h.canvas.theme == .light)
            try h.snapshot(to: path)

            h.window.appearance = NSAppearance(named: .darkAqua)
            h.settle()
            #expect(h.canvas.theme == .dark)
            try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-dark.png"))
        }
    }

    @Test func shiftDrawsStraightLines() {
        let tools = ToolState.shared
        tools.tool = .pen
        let h = Harness()
        let wobbly = Self.line(CGPoint(x: 200, y: 300), CGPoint(x: 600, y: 315), wobble: 6)

        h.stroke(wobbly)
        #expect(h.document.drawing.strokes.last!.points.count > 10)

        h.stroke(wobbly, flags: .shift)
        let line = h.document.drawing.strokes.last!.points
        #expect(line.count == 2)
        #expect(line[0].y == line[1].y)  // snapped to horizontal
        #expect(line[1].x > line[0].x + 50)

        // Shift released before letting go: the freehand stroke is kept.
        let start = wobbly[0], end = wobbly[wobbly.count - 1]
        h.canvas.mouseDown(with: h.event(.leftMouseDown, at: start, flags: .shift))
        for p in wobbly.dropFirst() { h.canvas.mouseDragged(with: h.event(.leftMouseDragged, at: p, flags: .shift)) }
        h.canvas.mouseUp(with: h.event(.leftMouseUp, at: end))
        h.settle()
        #expect(h.document.drawing.strokes.count == 3)
        #expect(h.document.drawing.strokes.last!.points.count > 10)
    }

    @Test func optionSnapsLinesToTheGrid() {
        let tools = ToolState.shared
        tools.tool = .pen
        let h = Harness()
        let step = Snapping.gridStep(atScale: h.canvas.viewport.scale)
        func onGrid(_ p: CGPoint) -> Bool {
            abs(p.x / step - (p.x / step).rounded()) < 1e-6 && abs(p.y / step - (p.y / step).rounded()) < 1e-6
        }

        h.stroke(Self.line(CGPoint(x: 203, y: 309), CGPoint(x: 590, y: 437), wobble: 6), flags: .option)
        let line = h.document.drawing.strokes.last!.points
        #expect(line.count == 2)
        #expect(line.allSatisfy(onGrid))

        h.stroke(Self.line(CGPoint(x: 203, y: 309), CGPoint(x: 590, y: 320), wobble: 6), flags: [.shift, .option])
        let flat = h.document.drawing.strokes.last!.points
        #expect(flat.count == 2)
        #expect(flat.allSatisfy(onGrid))
        #expect(flat[0].y == flat[1].y)
    }

    @Test func appearanceSettingOverridesSystem() {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: AppearanceSetting.storageKey)
        defer { defaults.set(previous, forKey: AppearanceSetting.storageKey) }

        let h = Harness()
        h.window.appearance = NSAppearance(named: .aqua)
        defaults.set(AppearanceSetting.dark.rawValue, forKey: AppearanceSetting.storageKey)
        h.settle()
        #expect(h.canvas.theme == .dark)
        defaults.set(AppearanceSetting.light.rawValue, forKey: AppearanceSetting.storageKey)
        h.settle()
        #expect(h.canvas.theme == .light)
        defaults.set(AppearanceSetting.system.rawValue, forKey: AppearanceSetting.storageKey)
    }

    @Test func panAndZoomMoveTheViewport() {
        let h = Harness()
        let before = h.canvas.viewport
        h.canvas.zoomIn(nil)
        #expect(h.canvas.viewport.scale > before.scale)
        h.canvas.zoomToActualSize(nil)
        #expect(h.canvas.viewport.scale == 1)
    }

    @Test func documentUndoRestoresPreviousDrawing() {
        let doc = SketchDocument()
        let undo = UndoManager()
        undo.groupsByEvent = false
        let stroke = Stroke(tool: .pen, color: RGBA(0, 0, 0), width: 2, points: [.zero, CGPoint(x: 5, y: 5)])
        undo.beginUndoGrouping()
        doc.apply(Drawing(strokes: [stroke]), actionName: "Pen Stroke", undoManager: undo)
        undo.endUndoGrouping()
        #expect(doc.drawing.strokes.count == 1)
        undo.undo()
        #expect(doc.drawing.strokes.isEmpty)
        undo.redo()
        #expect(doc.drawing.strokes.count == 1)
    }
}
