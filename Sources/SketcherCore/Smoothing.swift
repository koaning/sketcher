import CoreGraphics

public enum Smoothing {
    /// Builds a smooth path through the points using quadratic curves between midpoints.
    /// A single point becomes a zero-length segment so round caps render a dot.
    public static func path(for points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        switch points.count {
        case 1:
            path.addLine(to: first)
        case 2:
            path.addLine(to: points[1])
        default:
            for i in 1..<(points.count - 1) {
                let mid = midpoint(points[i], points[i + 1])
                path.addQuadCurve(to: mid, control: points[i])
            }
            path.addLine(to: points[points.count - 1])
        }
        return path
    }

    @inline(__always)
    static func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}
