import AppKit
import SketcherCore

/// A lone widget being resized with the corner handle: it grows or shrinks by whole grid cells.
struct WidgetResize {
    let start: WidgetItem
    /// Where the drag started (canvas coordinates).
    let grab: CGPoint
    var preview: WidgetItem
}

/// Inserting widgets (templates like chart axes), and resizing them cell by cell.
extension CanvasNSView {
    // MARK: Queries

    var selectedWidgets: [WidgetItem] {
        drawing.widgets.filter { selection.contains($0.id) }
    }

    /// The selected widget when it is the only thing selected.
    var singleSelectedWidget: WidgetItem? {
        guard selection.count == 1 else { return nil }
        return drawing.widgets.first { selection.contains($0.id) }
    }

    // MARK: Inserting

    @objc func insertChartAxes(_ sender: Any?) { insertWidget(.chartAxes) }
    @objc func insertChartQuadrants(_ sender: Any?) { insertWidget(.chartQuadrants) }

    /// Adds a widget centered on `point` (canvas coordinates; by default under the pointer, or in the
    /// middle of the view), on the visible grid, and selects it.
    func insertWidget(_ kind: WidgetKind, at point: CGPoint? = nil) {
        commitTextEditing()
        var center = point ?? viewport.toCanvas(CGPoint(x: bounds.midX, y: bounds.midY))
        if point == nil, let window {
            let mouse = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if bounds.contains(mouse) { center = viewport.toCanvas(mouse) }
        }
        let item = WidgetItem.make(kind, centeredAt: center, gridStep: Snapping.gridStep(atScale: viewport.scale))
        let updated = drawing.addingWidget(item)
        drawing = updated
        onChange?(updated, "Insert \(kind.title)")
        ToolState.shared.tool = .select
        tool = .select
        selection = [item.id]
    }

    // MARK: Moving

    /// A move offset adjusted so the first selected widget's corner stays on the visible grid
    /// (so ⌥-snapped lines keep landing on its grid lines). Unchanged without widgets.
    func widgetSnappedOffset(_ offset: CGVector) -> CGVector {
        guard let widget = selectedWidgets.first else { return offset }
        let step = Snapping.gridStep(atScale: viewport.scale)
        let moved = CGPoint(x: widget.origin.x + offset.dx, y: widget.origin.y + offset.dy)
        let snapped = Snapping.toGrid(moved, step: step)
        return CGVector(dx: snapped.x - widget.origin.x, dy: snapped.y - widget.origin.y)
    }

    // MARK: Resizing by cells

    func beginWidgetResize(_ widget: WidgetItem, grabbing p: CGPoint) {
        widgetResize = WidgetResize(start: widget, grab: p, preview: widget)
        NSCursor.frameResize(position: .bottomRight, directions: .all).push()
        updateSelectionBar()
    }

    func continueWidgetResize(to p: CGPoint) {
        guard var resize = widgetResize else { return }
        let plot = resize.start.plotRect
        let corner = CGPoint(x: plot.maxX + p.x - resize.grab.x, y: plot.maxY + p.y - resize.grab.y)
        let cells = resize.start.cells(reaching: corner)
        resize.preview = resize.start.resized(columns: cells.columns, rows: cells.rows)
        widgetResize = resize
        needsDisplay = true
    }

    func endWidgetResize() {
        guard let resize = widgetResize else { return }
        widgetResize = nil
        NSCursor.pop()
        let item = resize.preview
        if item.columns != resize.start.columns || item.rows != resize.start.rows {
            let updated = drawing.resizingWidget(item.id, columns: item.columns, rows: item.rows)
            drawing = updated
            onChange?(updated, "Resize")
        }
        needsDisplay = true
        updateSelectionBar()
    }
}
