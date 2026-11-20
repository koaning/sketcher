import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SketcherCore

private func line(_ a: CGPoint, _ b: CGPoint, swatch: Int? = 0, n: Int = 10) -> Stroke {
    let pts = (0...n).map { i -> CGPoint in
        let t = CGFloat(i) / CGFloat(n)
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
    return Stroke(tool: .pen, color: Theme.lightPalette[swatch ?? 0], swatch: swatch, width: 3, points: pts)
}

private let square = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]

@Suite struct LassoTests {
    @Test func pointInPolygon() {
        #expect(HitTest.contains(polygon: square, point: CGPoint(x: 50, y: 50)))
        #expect(!HitTest.contains(polygon: square, point: CGPoint(x: 150, y: 50)))
        #expect(!HitTest.contains(polygon: Array(square.prefix(2)), point: CGPoint(x: 50, y: 0)))
        // Concave "C" shape: the notch is outside.
        let c = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 30), CGPoint(x: 30, y: 30),
                 CGPoint(x: 30, y: 70), CGPoint(x: 100, y: 70), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]
        #expect(!HitTest.contains(polygon: c, point: CGPoint(x: 70, y: 50)))
        #expect(HitTest.contains(polygon: c, point: CGPoint(x: 15, y: 50)))
    }

    @Test func strokesMostlyInsideAreSelected() {
        let inside = line(CGPoint(x: 10, y: 50), CGPoint(x: 90, y: 50))
        let mostly = line(CGPoint(x: 10, y: 20), CGPoint(x: 140, y: 20)) // ~70% inside
        let barely = line(CGPoint(x: 80, y: 80), CGPoint(x: 300, y: 80)) // ~10% inside
        let outside = line(CGPoint(x: 200, y: 50), CGPoint(x: 300, y: 50))
        let ids = HitTest.strokesInLasso(square, strokes: [inside, mostly, barely, outside])
        #expect(Set(ids) == [inside.id, mostly.id])
    }

    @Test func mathItemsSelectedByCenter() {
        let a = MathItem(latex: "x", origin: CGPoint(x: 40, y: 40), fontSize: 20, size: CGSize(width: 20, height: 20),
                         color: RGBA(0, 0, 0))
        let b = MathItem(latex: "y", origin: CGPoint(x: 90, y: 90), fontSize: 20, size: CGSize(width: 40, height: 40),
                         color: RGBA(0, 0, 0))
        #expect(HitTest.mathItemsInLasso(square, items: [a, b]) == [a.id])
        #expect(HitTest.mathItem(at: CGPoint(x: 100, y: 100), in: [a, b]) == b.id)
        #expect(HitTest.mathItem(at: CGPoint(x: 0, y: 0), in: [a, b]) == nil)
    }

    @Test func eraserTouchesMathItems() {
        let a = MathItem(latex: "x", origin: CGPoint(x: 40, y: 40), fontSize: 20, size: CGSize(width: 20, height: 20),
                         color: RGBA(0, 0, 0))
        // A swipe that crosses the box without either endpoint inside it.
        #expect(HitTest.mathItemsTouched(in: [a], by: CGPoint(x: 0, y: 50), CGPoint(x: 100, y: 50), radius: 1) == [a.id])
        #expect(HitTest.mathItemsTouched(in: [a], by: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), radius: 1).isEmpty)
    }
}

@Suite struct MathModelTests {
    @Test func version1FilesDecodeWithEmptyMathLayer() throws {
        let json = #"{"version":1,"background":"grid","strokes":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tool":"pen","color":{"r":0,"g":0,"b":0,"a":1},"swatch":0,"width":2,"points":[[0,0],[5,5]]}]}"#
        let drawing = try Drawing.decode(Data(json.utf8))
        #expect(drawing.strokes.count == 1)
        #expect(drawing.math.isEmpty)
        #expect(drawing.background == .grid)
    }

    @Test func mathLayerRoundTrips() throws {
        let stroke = line(.zero, CGPoint(x: 10, y: 10))
        let item = MathItem(latex: #"\frac{a}{b}"#, origin: CGPoint(x: 5, y: 6), fontSize: 30,
                            size: CGSize(width: 20, height: 40), color: RGBA(0, 0, 0), swatch: 2, ink: [stroke])
        let drawing = Drawing(strokes: [], math: [item], background: .plain)
        let decoded = try Drawing.decode(drawing.encoded())
        #expect(decoded == drawing)
        #expect(decoded.contentBounds == item.bounds)
    }

    @Test func convertThenRevertRestoresTheInk() throws {
        let a = line(CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 0), swatch: 2)
        let b = line(CGPoint(x: 0, y: 20), CGPoint(x: 40, y: 20), swatch: 2)
        let other = line(CGPoint(x: 300, y: 0), CGPoint(x: 340, y: 0))
        let drawing = Drawing(strokes: [a, b, other])
        let frame = CGRect(x: 0, y: 0, width: 50, height: 30)
        let (converted, mathID) = try #require(
            drawing.converting(strokeIDs: [a.id, b.id], latex: "x^2", fontSize: 24, frame: frame))
        #expect(converted.strokes == [other])
        let item = try #require(converted.math.first)
        #expect(item.id == mathID && item.ink == [a, b] && item.swatch == 2 && item.bounds == frame)

        let (reverted, restored) = try #require(converted.revertingToInk(mathID))
        #expect(reverted.math.isEmpty)
        #expect(Set(reverted.strokes) == Set([a, b, other]))
        #expect(restored == [a.id, b.id])

        #expect(drawing.converting(strokeIDs: [UUID()], latex: "x", fontSize: 20, frame: frame) == nil)
    }

    @Test func moveDeleteCopyPaste() {
        let a = line(.zero, CGPoint(x: 10, y: 0))
        let item = MathItem(latex: "y", origin: .zero, fontSize: 20, size: CGSize(width: 10, height: 10),
                            color: RGBA(0, 0, 0), ink: [a])
        let drawing = Drawing(strokes: [a], math: [item])
        let ids: Set<UUID> = [a.id, item.id]

        let moved = drawing.translating(ids, by: CGVector(dx: 5, dy: 7))
        #expect(moved.strokes[0].points[0] == CGPoint(x: 5, y: 7))
        #expect(moved.math[0].origin == CGPoint(x: 5, y: 7))
        #expect(moved.math[0].ink[0].points[0] == CGPoint(x: 5, y: 7)) // hidden ink travels along

        #expect(drawing.removing([item.id]).math.isEmpty)
        #expect(drawing.removing([item.id]).strokes == [a])

        let fragment = drawing.fragment(ids)
        let (pasted, newIDs) = drawing.inserting(fragment, offset: CGVector(dx: 16, dy: 16))
        #expect(pasted.strokes.count == 2 && pasted.math.count == 2)
        #expect(newIDs.count == 2 && newIDs.isDisjoint(with: ids))
        #expect(pasted.allIDs.count == 4)
    }

    @Test func scalingAboutAnAnchor() {
        let a = line(CGPoint(x: 10, y: 10), CGPoint(x: 20, y: 10))
        let item = MathItem(latex: "x", origin: CGPoint(x: 10, y: 20), fontSize: 20, size: CGSize(width: 10, height: 10),
                            color: RGBA(0, 0, 0), ink: [a])
        let other = line(CGPoint(x: 100, y: 100), CGPoint(x: 110, y: 100))
        let drawing = Drawing(strokes: [a, other], math: [item])
        let scaled = drawing.scaling([a.id, item.id], by: 2, around: CGPoint(x: 10, y: 10))
        #expect(scaled.strokes[0].points.last == CGPoint(x: 30, y: 10))
        #expect(scaled.strokes[0].width == a.width * 2)
        #expect(scaled.strokes[1] == other)
        let m = scaled.math[0]
        #expect(m.origin == CGPoint(x: 10, y: 30) && m.size == CGSize(width: 20, height: 20) && m.fontSize == 40)
        #expect(m.ink[0].points.last == CGPoint(x: 30, y: 10))
    }

    @Test func editingLatexKeepsPosition() {
        let item = MathItem(latex: "y", origin: CGPoint(x: 3, y: 4), fontSize: 20, size: CGSize(width: 10, height: 10),
                            color: RGBA(0, 0, 0))
        let edited = Drawing(math: [item]).editingLatex(item.id, to: "y^2", size: CGSize(width: 20, height: 15))
        #expect(edited.math[0].latex == "y^2")
        #expect(edited.math[0].origin == item.origin)
        #expect(edited.math[0].size == CGSize(width: 20, height: 15))
    }

    @Test func mathColorFollowsTheme() {
        let item = MathItem(latex: "y", origin: .zero, fontSize: 20, size: .zero, color: RGBA(0, 0, 0), swatch: 0)
        #expect(Theme.dark.color(for: item) == Theme.darkPalette[0])
    }
}

@Suite struct MathRendererTests {
    @Test func layoutOfValidAndInvalidLatex() throws {
        let size = try #require(MathRenderer.size(latex: #"\frac{a}{b}+x^2"#, fontSize: 40))
        #expect(size.width > 40 && size.height > 40)
        let bigger = try #require(MathRenderer.size(latex: #"\frac{a}{b}+x^2"#, fontSize: 80))
        #expect(bigger.width > size.width * 1.8)
        #expect(MathRenderer.size(latex: #"\frac{"#, fontSize: 40) == nil)
        #expect(!MathRenderer.isValid(""))
        #expect(MathRenderer.fallbackSize(latex: #"\frac{"#, fontSize: 40).width > 40)
    }

    @Test func fitMatchesInkHeight() {
        let ink = CGRect(x: 100, y: 200, width: 120, height: 60)
        let (fontSize, frame) = MathRenderer.fit(latex: "x^2", to: ink)
        #expect(fontSize >= MathRenderer.minFontSize && fontSize <= MathRenderer.maxFontSize)
        #expect(frame.minX == ink.minX)
        #expect(abs(frame.midY - ink.midY) < 0.5)
        #expect(abs(frame.height - ink.height) < ink.height * 0.25)
    }

    @Test func exportIncludesMath() throws {
        let (fontSize, frame) = MathRenderer.fit(latex: #"\int_0^1 x^2\,dx"#, to: CGRect(x: 0, y: 0, width: 200, height: 80))
        let item = MathItem(latex: #"\int_0^1 x^2\,dx"#, origin: frame.origin, fontSize: fontSize, size: frame.size,
                            color: RGBA(0, 0, 0), swatch: 2)
        let bad = MathItem(latex: #"\frac{"#, origin: CGPoint(x: 0, y: 120), fontSize: 24,
                           size: MathRenderer.fallbackSize(latex: #"\frac{"#, fontSize: 24), color: RGBA(0, 0, 0))
        let drawing = Drawing(math: [item, bad])
        let image = try #require(Renderer.image(for: drawing, theme: .light, scale: 2, padding: 16))
        #expect(CGFloat(image.width) >= frame.width * 2)

        // Some pixels should be ink-colored (blue swatch), not just paper.
        let data = try #require(image.dataProvider?.data as Data?)
        var inked = 0
        for i in stride(from: 0, to: data.count - 4, by: 4) where data[i + 2] > 150 && data[i] < 100 {
            inked += 1
        }
        #expect(inked > 100)

        if let path = ProcessInfo.processInfo.environment["SKETCHER_SNAPSHOT"] {
            let url = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("math-export.png")
            if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, image, nil)
                CGImageDestinationFinalize(dest)
            }
        }
    }
}
