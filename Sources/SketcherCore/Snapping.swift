import CoreGraphics

/// Straight lines drawn with ⇧ (angle snapping) and ⌥ (grid snapping).
public enum Snapping {
    /// Spacing of the dots and grid lines at 100% zoom, in canvas units.
    public static let gridSpacing: CGFloat = 24
    /// Snapped angles are multiples of this (15°).
    public static let angleStep: CGFloat = .pi / 12

    /// The grid spacing shown at a zoom level: doubled until lines are at least 12pt apart on screen.
    public static func gridStep(atScale scale: CGFloat) -> CGFloat {
        var step = gridSpacing
        while step * scale < 12 { step *= 2 }
        return step
    }

    /// The nearest grid point (multiples of `step` on both axes).
    public static func toGrid(_ p: CGPoint, step: CGFloat) -> CGPoint {
        CGPoint(x: (p.x / step).rounded() * step, y: (p.y / step).rounded() * step)
    }

    /// The end of a straight line from `start` toward `end`, its angle snapped to multiples of `step`
    /// radians. The length is `end`'s projection onto the snapped direction.
    public static func angleSnapped(from start: CGPoint, to end: CGPoint, step: CGFloat = angleStep) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        guard dx != 0 || dy != 0 else { return start }
        let angle = (atan2(dy, dx) / step).rounded() * step
        let ux = cos(angle), uy = sin(angle)
        let length = dx * ux + dy * uy
        // Exact zeros keep horizontal/vertical lines perfectly aligned.
        let ex = abs(ux) < 1e-12 ? 0 : ux * length
        let ey = abs(uy) < 1e-12 ? 0 : uy * length
        return CGPoint(x: start.x + ex, y: start.y + ey)
    }

    /// A straight line from `start` to `end`: one point if it has no length, else two.
    ///
    /// - `snapAngle`: the angle snaps to 15° steps.
    /// - `gridStep`: both ends snap to the grid. With `snapAngle` too, the end lands on the grid
    ///   when that keeps the angle (0°, 45°, 90°, …) and stays off it otherwise.
    public static func line(from start: CGPoint, to end: CGPoint, snapAngle: Bool, gridStep: CGFloat?) -> [CGPoint] {
        var a = start, b = end
        if let gridStep { a = toGrid(a, step: gridStep) }
        if snapAngle {
            b = angleSnapped(from: a, to: b)
            if let gridStep {
                let g = toGrid(b, step: gridStep)
                let cross = (b.x - a.x) * (g.y - a.y) - (b.y - a.y) * (g.x - a.x)
                if abs(cross) < 1e-6 * gridStep * gridStep { b = g }
            }
        } else if let gridStep {
            b = toGrid(b, step: gridStep)
        }
        return a == b ? [a] : [a, b]
    }
}
