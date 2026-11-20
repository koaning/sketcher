import CoreGraphics

public enum HitTest {
    /// Shortest distance from `p` to the segment `a`–`b`.
    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x, aby = b.y - a.y
        let lenSq = abx * abx + aby * aby
        var t: CGFloat = 0
        if lenSq > 0 {
            t = ((p.x - a.x) * abx + (p.y - a.y) * aby) / lenSq
            t = max(0, min(1, t))
        }
        let cx = a.x + t * abx - p.x, cy = a.y + t * aby - p.y
        return (cx * cx + cy * cy).squareRoot()
    }

    /// Shortest distance between segments `a1`–`a2` and `b1`–`b2` (0 if they intersect).
    public static func distance(segment a1: CGPoint, _ a2: CGPoint, toSegment b1: CGPoint, _ b2: CGPoint) -> CGFloat {
        if segmentsIntersect(a1, a2, b1, b2) { return 0 }
        return min(
            distance(from: a1, toSegment: b1, b2),
            distance(from: a2, toSegment: b1, b2),
            distance(from: b1, toSegment: a1, a2),
            distance(from: b2, toSegment: a1, a2)
        )
    }

    static func segmentsIntersect(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> Bool {
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        let d1 = cross(p3, p4, p1), d2 = cross(p3, p4, p2)
        let d3 = cross(p1, p2, p3), d4 = cross(p1, p2, p4)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    /// Whether the eraser segment `e1`–`e2` (with given radius) touches the stroke.
    public static func stroke(_ stroke: Stroke, touchedBy e1: CGPoint, _ e2: CGPoint, radius: CGFloat) -> Bool {
        let reach = radius + stroke.width / 2
        let eraserBox = CGRect(
            x: min(e1.x, e2.x), y: min(e1.y, e2.y),
            width: abs(e2.x - e1.x), height: abs(e2.y - e1.y)
        ).insetBy(dx: -reach, dy: -reach)
        guard stroke.bounds.intersects(eraserBox) else { return false }

        let pts = stroke.points
        if pts.count == 1 {
            return distance(from: pts[0], toSegment: e1, e2) <= reach
        }
        for i in 0..<(pts.count - 1) where distance(segment: pts[i], pts[i + 1], toSegment: e1, e2) <= reach {
            return true
        }
        return false
    }

    /// IDs of strokes touched by the eraser segment.
    public static func strokesTouched(in strokes: [Stroke], by e1: CGPoint, _ e2: CGPoint, radius: CGFloat) -> [Stroke.ID] {
        strokes.filter { stroke($0, touchedBy: e1, e2, radius: radius) }.map(\.id)
    }
}
