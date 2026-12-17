import CoreGraphics
import Foundation

/// The kinds of ready-made templates ("widgets") that can be stamped onto a board.
///
/// Add a case here (and its drawing in `WidgetRenderer`) for a new widget. Boards from a newer
/// version with kinds this one doesn't know still open; those widgets are left out.
public enum WidgetKind: String, Codable, CaseIterable, Sendable {
    /// An x and a y axis meeting in the bottom-left corner, over a light grid.
    case chartAxes
    /// Axes crossing in the middle (four quadrants), over a light grid.
    case chartQuadrants

    public var title: String {
        switch self {
        case .chartAxes: "Chart Axes"
        case .chartQuadrants: "Four-Quadrant Axes"
        }
    }

    /// Grid cells a freshly inserted widget spans.
    public var defaultCells: (columns: Int, rows: Int) {
        switch self {
        case .chartAxes: (12, 8)
        case .chartQuadrants: (10, 10)
        }
    }
}

/// A template on the widget layer: above pictures, below math, text and ink.
///
/// The plot area is a grid of `columns` × `rows` square cells of `cellSize` canvas units, with its
/// top-left corner at `origin`. Inserted widgets use the canvas grid spacing and sit on grid points,
/// so ⌥-snapped lines land on the chart's grid lines. The eraser leaves widgets alone.
public struct WidgetItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: WidgetKind
    /// Top-left corner of the plot area, in canvas coordinates.
    public var origin: CGPoint
    public var columns: Int
    public var rows: Int
    /// Side of one grid cell in canvas units. Scaling the widget along with other items scales this.
    public var cellSize: Double

    public static let minCells = 2
    public static let maxCells = 200

    public init(
        id: UUID = UUID(), kind: WidgetKind, origin: CGPoint, columns: Int, rows: Int,
        cellSize: Double = Snapping.gridSpacing
    ) {
        self.id = id
        self.kind = kind
        self.origin = origin
        self.columns = Self.clampedCells(columns)
        self.rows = Self.clampedCells(rows)
        self.cellSize = cellSize
    }

    /// A widget of the default size, its plot area centered near `center` with corners on the grid.
    public static func make(_ kind: WidgetKind, centeredAt center: CGPoint, gridStep: CGFloat = Snapping.gridSpacing)
        -> WidgetItem
    {
        let cell = Snapping.gridSpacing
        // Whole multiples of the visible grid step, so the corners land on visible grid points.
        let per = max(1, Int((gridStep / cell).rounded()))
        let (c, r) = kind.defaultCells
        let columns = c * per, rows = r * per
        let corner = CGPoint(x: center.x - CGFloat(columns) * cell / 2, y: center.y - CGFloat(rows) * cell / 2)
        return WidgetItem(kind: kind, origin: Snapping.toGrid(corner, step: gridStep), columns: columns, rows: rows)
    }

    public static func clampedCells(_ n: Int) -> Int { max(minCells, min(maxCells, n)) }

    // MARK: Geometry

    /// The gridded plot area.
    public var plotRect: CGRect {
        CGRect(x: origin.x, y: origin.y, width: CGFloat(columns) * cellSize, height: CGFloat(rows) * cellSize)
    }

    /// How far axes (and their arrowheads) reach past the plot area.
    public var overhang: CGFloat { cellSize * 0.75 }

    /// Everything the widget draws: the plot area plus the axes' overhang.
    public var bounds: CGRect {
        plotRect.insetBy(dx: -overhang, dy: -overhang)
    }

    /// Where the axes cross, in canvas coordinates: the bottom-left corner, or the grid line
    /// nearest the middle for four quadrants.
    public var axisOrigin: CGPoint {
        switch kind {
        case .chartAxes:
            return CGPoint(x: plotRect.minX, y: plotRect.maxY)
        case .chartQuadrants:
            return CGPoint(x: origin.x + CGFloat(columns / 2) * cellSize, y: origin.y + CGFloat(rows / 2) * cellSize)
        }
    }

    public func contains(_ p: CGPoint, slack: CGFloat = 0) -> Bool {
        plotRect.insetBy(dx: -slack, dy: -slack).contains(p)
    }

    // MARK: Edits

    public func translated(by d: CGVector) -> WidgetItem {
        var w = self
        w.origin = CGPoint(x: origin.x + d.dx, y: origin.y + d.dy)
        return w
    }

    /// Scales position and cell size about `anchor` (the number of cells stays).
    public func scaled(by f: CGFloat, around anchor: CGPoint) -> WidgetItem {
        var w = self
        w.origin = CGPoint(x: anchor.x + (origin.x - anchor.x) * f, y: anchor.y + (origin.y - anchor.y) * f)
        w.cellSize = cellSize * Double(f)
        return w
    }

    /// The same widget with a different number of cells; the top-left corner stays put.
    public func resized(columns: Int, rows: Int) -> WidgetItem {
        var w = self
        w.columns = Self.clampedCells(columns)
        w.rows = Self.clampedCells(rows)
        return w
    }

    /// Cells needed for the plot area's bottom-right corner to reach `corner` (rounded to whole cells).
    public func cells(reaching corner: CGPoint) -> (columns: Int, rows: Int) {
        let c = Int(((corner.x - origin.x) / cellSize).rounded())
        let r = Int(((corner.y - origin.y) / cellSize).rounded())
        return (Self.clampedCells(c), Self.clampedCells(r))
    }
}

/// Draws widgets in canvas coordinates (y-down), in the theme's colors.
public enum WidgetRenderer {
    /// Draws a widget. `scale` is the zoom level: when zoomed out, grid lines are thinned out
    /// the same way as the canvas grid so the plot doesn't turn into a solid block.
    public static func draw(_ item: WidgetItem, theme: Theme, scale: CGFloat = 1, in ctx: CGContext) {
        switch item.kind {
        case .chartAxes, .chartQuadrants:
            drawChart(item, theme: theme, scale: scale, in: ctx)
        }
    }

    private static func drawChart(_ item: WidgetItem, theme: Theme, scale: CGFloat, in ctx: CGContext) {
        let plot = item.plotRect
        let cell = CGFloat(item.cellSize)
        guard cell > 0, plot.width > 0, plot.height > 0 else { return }
        ctx.saveGState()

        // Grid. Lines are at the same multiples as the canvas grid, thinned out the same way.
        var every = 1
        while cell * CGFloat(every) * scale < 12, every < 1 << 20 { every *= 2 }
        let step = cell * CGFloat(every)
        let grid = CGMutablePath()
        var x = (plot.minX / step).rounded(.up) * step
        while x <= plot.maxX + 1e-6 {
            grid.move(to: CGPoint(x: x, y: plot.minY))
            grid.addLine(to: CGPoint(x: x, y: plot.maxY))
            x += step
        }
        var y = (plot.minY / step).rounded(.up) * step
        while y <= plot.maxY + 1e-6 {
            grid.move(to: CGPoint(x: plot.minX, y: y))
            grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            y += step
        }
        ctx.addPath(grid)
        ctx.setStrokeColor(theme.widgetGridColor.cgColor)
        // At least a hairline on screen, however far out.
        ctx.setLineWidth(max(cell / 24, 1 / max(scale, 1e-6)))
        ctx.strokePath()

        // Axes with ticks and arrowheads.
        let o = item.axisOrigin
        let reach = item.overhang
        let tick = cell * 0.22
        let head = cell * 0.38
        let axisWidth = cell / 14
        let axes = CGMutablePath()
        let heads = CGMutablePath()
        func arrowhead(at tip: CGPoint, dx: CGFloat, dy: CGFloat) {
            // (dx, dy) is the unit direction the arrow points.
            let back = CGPoint(x: tip.x - dx * head, y: tip.y - dy * head)
            heads.move(to: CGPoint(x: back.x - dy * head * 0.5, y: back.y + dx * head * 0.5))
            heads.addLine(to: tip)
            heads.addLine(to: CGPoint(x: back.x + dy * head * 0.5, y: back.y - dx * head * 0.5))
        }

        switch item.kind {
        case .chartAxes:
            // x axis along the bottom, y axis up the left side; ticks point outward.
            axes.move(to: CGPoint(x: o.x, y: o.y))
            axes.addLine(to: CGPoint(x: plot.maxX + reach, y: o.y))
            axes.move(to: CGPoint(x: o.x, y: o.y))
            axes.addLine(to: CGPoint(x: o.x, y: plot.minY - reach))
            for i in 1...item.columns {
                let tx = plot.minX + CGFloat(i) * cell
                axes.move(to: CGPoint(x: tx, y: o.y))
                axes.addLine(to: CGPoint(x: tx, y: o.y + tick))
            }
            for j in 1...item.rows {
                let ty = plot.maxY - CGFloat(j) * cell
                axes.move(to: CGPoint(x: o.x, y: ty))
                axes.addLine(to: CGPoint(x: o.x - tick, y: ty))
            }
            arrowhead(at: CGPoint(x: plot.maxX + reach, y: o.y), dx: 1, dy: 0)
            arrowhead(at: CGPoint(x: o.x, y: plot.minY - reach), dx: 0, dy: -1)
        case .chartQuadrants:
            // Both axes across the whole plot, ticks straddling them, arrows on both ends.
            axes.move(to: CGPoint(x: plot.minX - reach, y: o.y))
            axes.addLine(to: CGPoint(x: plot.maxX + reach, y: o.y))
            axes.move(to: CGPoint(x: o.x, y: plot.maxY + reach))
            axes.addLine(to: CGPoint(x: o.x, y: plot.minY - reach))
            for i in 0...item.columns {
                let tx = plot.minX + CGFloat(i) * cell
                guard abs(tx - o.x) > 1e-6 else { continue }
                axes.move(to: CGPoint(x: tx, y: o.y - tick / 2))
                axes.addLine(to: CGPoint(x: tx, y: o.y + tick / 2))
            }
            for j in 0...item.rows {
                let ty = plot.minY + CGFloat(j) * cell
                guard abs(ty - o.y) > 1e-6 else { continue }
                axes.move(to: CGPoint(x: o.x - tick / 2, y: ty))
                axes.addLine(to: CGPoint(x: o.x + tick / 2, y: ty))
            }
            arrowhead(at: CGPoint(x: plot.maxX + reach, y: o.y), dx: 1, dy: 0)
            arrowhead(at: CGPoint(x: plot.minX - reach, y: o.y), dx: -1, dy: 0)
            arrowhead(at: CGPoint(x: o.x, y: plot.minY - reach), dx: 0, dy: -1)
            arrowhead(at: CGPoint(x: o.x, y: plot.maxY + reach), dx: 0, dy: 1)
        }
        ctx.setStrokeColor(theme.widgetAxisColor.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(axisWidth)
        ctx.addPath(axes)
        ctx.strokePath()
        ctx.addPath(heads)
        ctx.strokePath()
        ctx.restoreGState()
    }
}
