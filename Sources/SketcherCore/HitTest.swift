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

// MARK: Lasso selection

extension HitTest {
    /// Even-odd point-in-polygon test. The polygon is closed implicitly.
    public static func contains(polygon: [CGPoint], point p: CGPoint) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i], b = polygon[j]
            if (a.y > p.y) != (b.y > p.y),
               p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Fraction of a stroke's points that must fall inside the lasso for it to be picked up.
    public static let lassoThreshold: Double = 0.5

    /// Strokes mostly inside the lasso.
    public static func strokesInLasso(_ lasso: [CGPoint], strokes: [Stroke]) -> [Stroke.ID] {
        guard lasso.count >= 3 else { return [] }
        let box = lasso.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        return strokes.filter { stroke in
            guard stroke.bounds.intersects(box), !stroke.points.isEmpty else { return false }
            let inside = stroke.points.reduce(0) { $0 + (contains(polygon: lasso, point: $1) ? 1 : 0) }
            return Double(inside) / Double(stroke.points.count) >= lassoThreshold
        }.map(\.id)
    }

    /// Math items whose center is inside the lasso.
    public static func mathItemsInLasso(_ lasso: [CGPoint], items: [MathItem]) -> [MathItem.ID] {
        items.filter { contains(polygon: lasso, point: CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }.map(\.id)
    }

    /// The topmost math item under `p` (with some slack), if any.
    public static func mathItem(at p: CGPoint, in items: [MathItem], slack: CGFloat = 0) -> MathItem.ID? {
        items.last { $0.bounds.insetBy(dx: -slack, dy: -slack).contains(p) }?.id
    }

    /// Math items the eraser segment passes over.
    public static func mathItemsTouched(in items: [MathItem], by e1: CGPoint, _ e2: CGPoint, radius: CGFloat) -> [MathItem.ID] {
        items.filter { rect($0.bounds, touchedBy: e1, e2, radius: radius) }.map(\.id)
    }

    /// Whether the eraser segment `e1`–`e2` (with given radius) passes over `rect`.
    static func rect(_ rect: CGRect, touchedBy e1: CGPoint, _ e2: CGPoint, radius: CGFloat) -> Bool {
        let r = rect.insetBy(dx: -radius, dy: -radius)
        if r.contains(e1) || r.contains(e2) { return true }
        let corners = [
            CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
        ]
        for i in 0..<4 where segmentsIntersect(e1, e2, corners[i], corners[(i + 1) % 4]) {
            return true
        }
        return false
    }
}

// MARK: Text

extension HitTest {
    /// Text items whose center is inside the lasso.
    public static func textItemsInLasso(_ lasso: [CGPoint], items: [TextItem]) -> [TextItem.ID] {
        items.filter { contains(polygon: lasso, point: CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }.map(\.id)
    }

    /// The topmost text item under `p` (with some slack), if any.
    public static func textItem(at p: CGPoint, in items: [TextItem], slack: CGFloat = 0) -> TextItem.ID? {
        items.last { $0.bounds.insetBy(dx: -slack, dy: -slack).contains(p) }?.id
    }

    /// Text items the eraser segment passes over.
    public static func textItemsTouched(in items: [TextItem], by e1: CGPoint, _ e2: CGPoint, radius: CGFloat) -> [TextItem.ID] {
        items.filter { rect($0.bounds, touchedBy: e1, e2, radius: radius) }.map(\.id)
    }
}

// MARK: Images

extension HitTest {
    /// Images whose center is inside the lasso.
    public static func imagesInLasso(_ lasso: [CGPoint], items: [ImageItem]) -> [ImageItem.ID] {
        items.filter { contains(polygon: lasso, point: $0.center) }.map(\.id)
    }

    /// The topmost image under `p` (with some slack), if any. Rotation is taken into account.
    public static func image(at p: CGPoint, in items: [ImageItem], slack: CGFloat = 0) -> ImageItem.ID? {
        items.last { $0.contains(p, slack: slack) }?.id
    }
}

// MARK: Widgets

extension HitTest {
    /// Widgets whose plot area's center is inside the lasso.
    public static func widgetsInLasso(_ lasso: [CGPoint], items: [WidgetItem]) -> [WidgetItem.ID] {
        items.filter { contains(polygon: lasso, point: CGPoint(x: $0.plotRect.midX, y: $0.plotRect.midY)) }.map(\.id)
    }

    /// The topmost widget under `p` (with some slack), if any.
    public static func widget(at p: CGPoint, in items: [WidgetItem], slack: CGFloat = 0) -> WidgetItem.ID? {
        items.last { $0.contains(p, slack: slack) }?.id
    }
}
