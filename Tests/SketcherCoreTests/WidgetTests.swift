import CoreGraphics
import Foundation
import Testing
@testable import SketcherCore

private func onGrid(_ v: CGFloat, step: CGFloat = Snapping.gridSpacing) -> Bool {
    abs(v / step - (v / step).rounded()) < 1e-9
}

@Suite struct WidgetTests {
    @Test func newChartSitsOnTheGrid() {
        let item = WidgetItem.make(.chartAxes, centeredAt: CGPoint(x: 413.7, y: 251.2))
        #expect(item.kind == .chartAxes)
        #expect(item.columns == 12 && item.rows == 8)
        #expect(item.cellSize == Double(Snapping.gridSpacing))
        #expect(onGrid(item.origin.x) && onGrid(item.origin.y))
        // Roughly centered on the requested point.
        #expect(abs(item.plotRect.midX - 413.7) <= Snapping.gridSpacing)
        #expect(abs(item.plotRect.midY - 251.2) <= Snapping.gridSpacing)
        // The axes start in the bottom-left corner; arrows poke out past the plot area.
        #expect(item.axisOrigin == CGPoint(x: item.plotRect.minX, y: item.plotRect.maxY))
        #expect(item.bounds.contains(item.plotRect))
        #expect(item.bounds.width > item.plotRect.width)
    }

    @Test func zoomedOutChartsUseTheVisibleGridStep() {
        // At a zoom where the canvas shows every other grid line, corners land on the visible lines.
        let step = Snapping.gridSpacing * 2
        let item = WidgetItem.make(.chartAxes, centeredAt: CGPoint(x: 1000, y: -333), gridStep: step)
        #expect(onGrid(item.origin.x, step: step) && onGrid(item.origin.y, step: step))
        #expect(item.columns == 24 && item.rows == 16)
        #expect(item.cellSize == Double(Snapping.gridSpacing))
    }

    @Test func fourQuadrantAxesCrossOnAGridLine() {
        let item = WidgetItem(kind: .chartQuadrants, origin: CGPoint(x: 48, y: 96), columns: 7, rows: 10)
        let o = item.axisOrigin
        #expect(onGrid(o.x) && onGrid(o.y))
        #expect(item.plotRect.contains(o))
        #expect(o == CGPoint(x: 48 + 3 * 24, y: 96 + 5 * 24))
    }

    @Test func resizingWorksInWholeCells() {
        let item = WidgetItem(kind: .chartAxes, origin: CGPoint(x: 0, y: 0), columns: 12, rows: 8)
        let cells = item.cells(reaching: CGPoint(x: 24 * 5 + 10, y: 24 * 3 - 10))
        #expect(cells.columns == 5 && cells.rows == 3)
        let tiny = item.cells(reaching: CGPoint(x: -500, y: -500))
        #expect(tiny.columns == WidgetItem.minCells && tiny.rows == WidgetItem.minCells)

        let drawing = Drawing(widgets: [item]).resizingWidget(item.id, columns: 20, rows: 1)
        let resized = drawing.widgets[0]
        #expect(resized.columns == 20 && resized.rows == WidgetItem.minCells)
        #expect(resized.origin == item.origin && resized.cellSize == item.cellSize)
        #expect(Drawing(widgets: [item]).resizingWidget(UUID(), columns: 3, rows: 3).widgets == [item])
    }

    @Test func editsCarryWidgetsAlong() {
        let widget = WidgetItem(kind: .chartAxes, origin: CGPoint(x: 24, y: 48), columns: 4, rows: 3)
        let stroke = Stroke(tool: .pen, color: Theme.lightPalette[0], width: 2,
                            points: [CGPoint(x: 30, y: 60), CGPoint(x: 100, y: 90)])
        let drawing = Drawing(strokes: [stroke], widgets: [widget])
        #expect(drawing.allIDs == [stroke.id, widget.id])
        #expect(drawing.contentBounds.contains(widget.bounds))
        #expect(!Drawing(widgets: [widget]).isEmpty)
        #expect(drawing.bounds(of: [widget.id]) == widget.bounds)

        let moved = drawing.translating([widget.id], by: CGVector(dx: 24, dy: -24))
        #expect(moved.widgets[0].origin == CGPoint(x: 48, y: 24))
        #expect(moved.strokes == drawing.strokes)

        let scaled = drawing.scaling([widget.id, stroke.id], by: 2, around: .zero)
        #expect(scaled.widgets[0].origin == CGPoint(x: 48, y: 96))
        #expect(scaled.widgets[0].cellSize == 48)
        #expect(scaled.widgets[0].columns == 4)  // same chart, just bigger

        #expect(drawing.removing([widget.id]).widgets.isEmpty)

        let fragment = drawing.fragment([widget.id])
        #expect(fragment.widgets == [widget] && fragment.strokes.isEmpty)
        let (pasted, ids) = drawing.inserting(fragment, offset: CGVector(dx: 24, dy: 0))
        #expect(pasted.widgets.count == 2 && ids.count == 1)
        #expect(!ids.contains(widget.id))
        #expect(pasted.widgets[1].origin == CGPoint(x: 48, y: 48))
    }

    @Test func hitTestingUsesThePlotArea() {
        let widget = WidgetItem(kind: .chartAxes, origin: CGPoint(x: 0, y: 0), columns: 10, rows: 5)
        #expect(HitTest.widget(at: CGPoint(x: 120, y: 60), in: [widget]) == widget.id)
        #expect(HitTest.widget(at: CGPoint(x: 400, y: 60), in: [widget]) == nil)
        let lasso = [CGPoint(x: -10, y: -10), CGPoint(x: 260, y: -10), CGPoint(x: 260, y: 130), CGPoint(x: -10, y: 130)]
        #expect(HitTest.widgetsInLasso(lasso, items: [widget]) == [widget.id])
        #expect(HitTest.widgetsInLasso(lasso.map { CGPoint(x: $0.x + 500, y: $0.y) }, items: [widget]).isEmpty)
    }

    @Test func widgetsRoundTripThroughTheFile() throws {
        let widgets = [
            WidgetItem(kind: .chartAxes, origin: CGPoint(x: 24, y: 48), columns: 12, rows: 8),
            WidgetItem(kind: .chartQuadrants, origin: CGPoint(x: -96, y: 0), columns: 10, rows: 10, cellSize: 36),
        ]
        let drawing = Drawing(widgets: widgets, background: .grid)
        let data = try drawing.encoded()
        #expect(String(decoding: data, as: UTF8.self).contains("\"kind\":\"chartAxes\""))
        let decoded = try Drawing.decode(data)
        #expect(decoded == drawing)
        #expect(decoded.version == 5)

        let fragment = try JSONDecoder().decode(DrawingFragment.self, from: JSONEncoder().encode(drawing.fragment([widgets[1].id])))
        #expect(fragment.widgets == [widgets[1]])
    }

    @Test func olderBoardsAndUnknownWidgetsStillOpen() throws {
        // A version 4 board: no widgets key at all.
        let v4 = #"{"background":"dots","images":[],"math":[],"strokes":[],"texts":[],"version":4}"#
        let old = try Drawing.decode(Data(v4.utf8))
        #expect(old.widgets.isEmpty && old.version == Drawing.currentVersion)

        // A board from a newer version with a widget kind this one doesn't know: it is skipped.
        let id = UUID().uuidString
        let newer = """
        {"background":"plain","strokes":[],"version":9,"widgets":[
          {"cellSize":24,"columns":4,"id":"\(UUID().uuidString)","kind":"timeline","origin":[0,0],"rows":1},
          {"cellSize":24,"columns":4,"id":"\(id)","kind":"chartAxes","origin":[24,24],"rows":3}
        ]}
        """
        let board = try Drawing.decode(Data(newer.utf8))
        #expect(board.widgets.map(\.id.uuidString) == [id])
    }

    @Test func chartsRenderInBothThemes() throws {
        let widget = WidgetItem(kind: .chartAxes, origin: CGPoint(x: 0, y: 0), columns: 8, rows: 6)
        let drawing = Drawing(widgets: [widget], background: .plain)
        for theme in [Theme.light, Theme.dark] {
            let image = try #require(Renderer.image(for: drawing, theme: theme, scale: 1, padding: 32))
            let pixels = try #require(image.dataProvider?.data as Data?)
            let bpr = image.bytesPerRow
            func luminance(_ x: Int, _ y: Int) -> Int {
                let i = y * bpr + x * 4
                return (Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])) / 3
            }
            // Bitmap rows run top-down here; the canvas spans (-overhang, -overhang) to the plot's far corner.
            let left = 32 + Int(widget.overhang), bottom = left + 6 * 24
            let paper = luminance(left + 12, bottom - 12)       // inside a grid cell
            let axis = luminance(left, bottom - 60)              // on the y axis
            let gridLine = luminance(left + 48, bottom - 60)     // on a grid line
            #expect(abs(axis - paper) > 60)                      // axes are clearly visible
            #expect(abs(gridLine - paper) > 3)                   // the grid is there...
            #expect(abs(gridLine - paper) < abs(axis - paper) / 3) // ...but subtle
            #expect(theme.isDark ? axis > paper : axis < paper)
        }
    }
}
