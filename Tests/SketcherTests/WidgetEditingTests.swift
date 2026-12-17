import AppKit
import SwiftUI
import Testing
@testable import Sketcher
@testable import SketcherCore

/// Inserting chart axes and drawing over them, driven through the real canvas.
/// Nested in `SelectionTests` so it runs serialized with it: both drive the shared `ToolState`.
extension SelectionTests {
    @MainActor
    @Suite struct WidgetEditingTests {
        typealias Harness = CanvasInteractionTests.Harness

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

        private func onGrid(_ p: CGPoint, step: CGFloat = Snapping.gridSpacing) -> Bool {
            abs(p.x / step - (p.x / step).rounded()) < 1e-6 && abs(p.y / step - (p.y / step).rounded()) < 1e-6
        }

        /// Chart axes inserted around (500, 300) on the canvas, selected.
        private func setUp() throws -> (Harness, WidgetItem) {
            ToolState.shared.tool = .pen
            let h = Harness()
            h.canvas.insertWidget(.chartAxes, at: CGPoint(x: 500, y: 300))
            h.settle()
            let item = try #require(h.document.drawing.widgets.first)
            return (h, item)
        }

        @Test func insertingPlacesASelectedChartOnTheGrid() throws {
            let (h, item) = try setUp()
            #expect(h.document.drawing.widgets.count == 1)
            #expect(item.kind == .chartAxes)
            #expect(onGrid(item.origin, step: Snapping.gridStep(atScale: h.canvas.viewport.scale)))
            #expect(abs(item.plotRect.midX - 500) <= 24 && abs(item.plotRect.midY - 300) <= 24)
            #expect(h.canvas.selection == [item.id])
            #expect(h.canvas.tool == .select)
            #expect(h.canvas.resizeHandleCenter != nil)

            // The menu action works through the responder chain too.
            h.canvas.insertChartQuadrants(nil)
            h.settle()
            #expect(h.document.drawing.widgets.map(\.kind) == [.chartAxes, .chartQuadrants])
            #expect(h.canvas.selection == [h.document.drawing.widgets[1].id])

            // Undo takes it away again.
            let undo = try #require(h.window.undoManager)
            #expect(undo.canUndo)
            undo.undo()
            h.settle()
            #expect(h.document.drawing.widgets.map(\.kind) == [.chartAxes])
            ToolState.shared.tool = .pen
        }

        @Test func inkGoesOnTopAndTheEraserLeavesTheChartAlone() throws {
            let (h, item) = try setUp()
            ToolState.shared.tool = .pen
            h.settle()
            let view = { (p: CGPoint) -> CGPoint in h.canvas.viewport.toView(p) }
            let plot = item.plotRect
            h.stroke(CanvasInteractionTests.line(view(CGPoint(x: plot.minX + 10, y: plot.maxY - 10)),
                                                 view(CGPoint(x: plot.maxX - 10, y: plot.minY + 10))))
            #expect(h.document.drawing.strokes.count == 1)
            #expect(h.document.drawing.widgets == [item])

            // An ⌥-snapped line through the chart lands on its grid lines.
            h.stroke(CanvasInteractionTests.line(view(CGPoint(x: plot.minX + 2 * 24 + 7, y: plot.maxY - 3)),
                                                 view(CGPoint(x: plot.minX + 2 * 24 - 5, y: plot.minY + 4 * 24 + 6)),
                                                 wobble: 4), flags: .option)
            let line = try #require(h.document.drawing.strokes.last?.points)
            #expect(line.count == 2)
            #expect(line[0] == CGPoint(x: plot.minX + 2 * 24, y: plot.maxY))
            #expect(line[1] == CGPoint(x: plot.minX + 2 * 24, y: plot.minY + 4 * 24))

            // A swipe right across the chart wipes the ink but not the axes.
            ToolState.shared.tool = .eraser
            h.settle()
            h.stroke(CanvasInteractionTests.line(view(CGPoint(x: plot.minX - 40, y: plot.midY)),
                                                 view(CGPoint(x: plot.maxX + 40, y: plot.midY)), wobble: 0))
            h.stroke(CanvasInteractionTests.line(view(CGPoint(x: plot.minX + 2 * 24, y: plot.minY - 40)),
                                                 view(CGPoint(x: plot.minX + 2 * 24, y: plot.maxY + 40)), wobble: 0))
            #expect(h.document.drawing.strokes.isEmpty)
            #expect(h.document.drawing.widgets == [item])
            ToolState.shared.tool = .pen
        }

        @Test func clickingSelectsMovingSnapsAndDeleteRemoves() throws {
            let (h, item) = try setUp()
            h.canvas.selection = []
            h.settle()
            let center = h.canvas.viewport.toView(CGPoint(x: item.plotRect.midX, y: item.plotRect.midY))
            h.stroke([center, center])
            #expect(h.canvas.selection == [item.id])

            // Dragging moves it, its corner staying on a grid point.
            drag(h, from: center, to: CGPoint(x: center.x + 61, y: center.y + 29))
            let moved = try #require(h.document.drawing.widgets.first)
            #expect(onGrid(moved.origin))
            let scale = h.canvas.viewport.scale
            #expect(abs(moved.origin.x - item.origin.x - 61 / scale) <= 12 / scale + 0.01)
            #expect(abs(moved.origin.y - item.origin.y - 29 / scale) <= 12 / scale + 0.01)
            #expect(moved.columns == item.columns && moved.rows == item.rows)

            // Right-click offers the usual actions; ⌫ deletes.
            let menu = try #require(h.canvas.menu(for: h.event(.rightMouseDown, at: center)))
            #expect(menu.items.contains { $0.title == "Delete" })
            key(h, "\u{7f}", keyCode: 51)
            #expect(h.document.drawing.widgets.isEmpty)
            #expect(h.canvas.selection.isEmpty)
            ToolState.shared.tool = .pen
        }

        @Test func cornerHandleAddsAndRemovesCells() throws {
            let (h, item) = try setUp()
            let scale = h.canvas.viewport.scale
            let handle = try #require(h.canvas.resizeHandleCenter)
            // Four cells wider and two cells shorter (plus a bit that rounds away).
            drag(h, from: handle, to: CGPoint(x: handle.x + (4 * 24 + 5) * scale, y: handle.y - (2 * 24 + 4) * scale))
            let resized = try #require(h.document.drawing.widgets.first)
            #expect(resized.columns == item.columns + 4 && resized.rows == item.rows - 2)
            #expect(resized.origin == item.origin && resized.cellSize == item.cellSize)
            #expect(h.canvas.selection == [item.id])

            // Along with ink, the handle scales everything instead.
            ToolState.shared.tool = .pen
            h.settle()
            let plot = resized.plotRect
            h.stroke(CanvasInteractionTests.line(h.canvas.viewport.toView(CGPoint(x: plot.minX + 20, y: plot.midY)),
                                                 h.canvas.viewport.toView(CGPoint(x: plot.maxX - 20, y: plot.midY))))
            ToolState.shared.tool = .select
            h.settle()
            h.canvas.selectAll(nil)
            h.settle()
            let both = try #require(h.canvas.resizeHandleCenter)
            drag(h, from: both, to: CGPoint(x: both.x + 100, y: both.y + 60))
            let scaled = try #require(h.document.drawing.widgets.first)
            #expect(scaled.columns == resized.columns && scaled.rows == resized.rows)
            #expect(scaled.cellSize > resized.cellSize)
            ToolState.shared.tool = .pen
        }

        @Test func copyAndPasteMakesASecondChart() throws {
            let (h, item) = try setUp()
            let fragment = h.document.drawing.fragment([item.id])
            let pb = NSPasteboard(name: .init("sketcher-tests-\(UUID().uuidString)"))
            pb.clearContents()
            pb.setData(try JSONEncoder().encode(fragment), forType: .init(DrawingFragment.pasteboardType))
            #expect(h.canvas.paste(from: pb))
            h.settle()
            let widgets = h.document.drawing.widgets
            #expect(widgets.count == 2)
            #expect(widgets[0].id != widgets[1].id)
            #expect(h.canvas.selection == [widgets[1].id])
            ToolState.shared.tool = .pen
        }

        /// Draws a board with charts and hand-drawn ink over them; with SKETCHER_SNAPSHOT set, writes
        /// `…-charts.png`, `…-charts-dark.png` and `…-charts-selected.png` next to it.
        @Test func chartsWithInkSnapshot() throws {
            let tools = ToolState.shared
            tools.tool = .pen
            let h = Harness()
            #expect(h.canvas.viewport.scale == 1)
            let line = WidgetItem(kind: .chartAxes, origin: CGPoint(x: 144, y: 72), columns: 16, rows: 9)
            let bars = WidgetItem(kind: .chartAxes, origin: CGPoint(x: 144, y: 384), columns: 16, rows: 9)
            let quads = WidgetItem(kind: .chartQuadrants, origin: CGPoint(x: 672, y: 96), columns: 16, rows: 16)
            var board = h.document.drawing
            board.widgets = [line, bars, quads]
            h.document.drawing = board
            h.settle()
            let v = { (p: CGPoint) -> CGPoint in h.canvas.viewport.toView(p) }

            // Colors and widths are set on the strokes directly: other suites change the shared
            // ToolState swatch concurrently, so picking swatches here would race with them.
            func ink(_ points: [CGPoint], swatch: Int, tool: StrokeTool = .pen, width: Double = 2.5) {
                var board = h.document.drawing
                board.strokes.append(Stroke(tool: tool, color: Theme.lightPalette[swatch], swatch: swatch,
                                            width: width, points: points))
                h.document.drawing = board
                h.settle()
            }

            // A growth curve in blue over the top chart.
            let base = line.plotRect.maxY
            ink((0...60).map { i in
                let x = line.plotRect.minX + 6 + Double(i) * 6.1
                return CGPoint(x: x, y: base - 6 - 170 / (1 + exp(-(x - 330) / 38)) + sin(Double(i) / 3) * 1.2)
            }, swatch: 2)

            // Bars drawn by hand with ⌥ (so they snap to the grid), then colored red and filled in
            // with the highlighter.
            let floor = bars.plotRect.maxY
            let heights = [4, 6, 3, 8, 5]
            for (i, cells) in heights.enumerated() {
                let left = bars.plotRect.minX + 24 + Double(i) * 72, right = left + 48
                let top = floor - Double(cells) * 24
                h.stroke(CanvasInteractionTests.line(v(CGPoint(x: left + 3, y: floor - 2)), v(CGPoint(x: left - 4, y: top + 5))), flags: .option)
                h.stroke(CanvasInteractionTests.line(v(CGPoint(x: left + 2, y: top + 3)), v(CGPoint(x: right - 3, y: top - 4))), flags: .option)
                h.stroke(CanvasInteractionTests.line(v(CGPoint(x: right - 2, y: top + 4)), v(CGPoint(x: right + 5, y: floor - 3))), flags: .option)
            }
            var recolored = h.document.drawing
            recolored.strokes = recolored.strokes.map { stroke in
                guard stroke.points.count == 2 else { return stroke }
                var s = stroke
                s.swatch = 3
                s.color = Theme.lightPalette[3]
                s.width = 2.5
                return s
            }
            h.document.drawing = recolored
            h.settle()
            for (i, cells) in heights.enumerated() {
                let mid = bars.plotRect.minX + 48 + Double(i) * 72
                ink(CanvasInteractionTests.line(CGPoint(x: mid, y: floor - 20),
                                                CGPoint(x: mid, y: floor - Double(cells) * 24 + 20), wobble: 1.5),
                    swatch: 3, tool: .marker, width: 36)
            }

            // A parabola and a sine wave over the four-quadrant axes.
            let o = quads.axisOrigin
            ink((0...56).map { i in
                let x = o.x - 140 + Double(i) * 5
                return CGPoint(x: x, y: o.y + 96 - pow((x - o.x) / 140, 2) * 280)
            }, swatch: 4)
            ink((0...90).map { i in
                let x = o.x - 180 + Double(i) * 4
                return CGPoint(x: x, y: o.y - 72 * sin((x - o.x) / 38))
            }, swatch: 2)

            // The bars all sit on the chart's grid lines.
            let barLines = h.document.drawing.strokes.filter { $0.tool == .pen && $0.points.count == 2 }
            #expect(barLines.count == heights.count * 3)
            #expect(barLines.allSatisfy { $0.points.allSatisfy { onGrid($0) } })
            #expect(barLines.allSatisfy { $0.points.allSatisfy(bars.plotRect.insetBy(dx: -0.01, dy: -0.01).contains) })
            #expect(h.document.drawing.widgets == [line, bars, quads])

            if let path = ProcessInfo.processInfo.environment["SKETCHER_SNAPSHOT"] {
                h.window.appearance = NSAppearance(named: .aqua)
                h.settle()
                #expect(h.canvas.theme == .light)
                try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-charts.png"))

                h.window.appearance = NSAppearance(named: .darkAqua)
                h.settle()
                #expect(h.canvas.theme == .dark)
                try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-charts-dark.png"))

                h.window.appearance = NSAppearance(named: .aqua)
                tools.tool = .select
                h.settle()
                h.canvas.selection = [quads.id]
                h.settle()
                try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-charts-selected.png"))
            }
            tools.tool = .pen
        }
    }
}
