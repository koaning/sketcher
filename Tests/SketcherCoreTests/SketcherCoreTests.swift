import CoreGraphics
import Foundation
import Testing
@testable import SketcherCore

@Suite struct DrawingTests {
    @Test func codableRoundTrip() throws {
        let stroke = Stroke(tool: .marker, color: RGBA(0.1, 0.2, 0.3), width: 12,
                            points: [CGPoint(x: 1, y: 2), CGPoint(x: 3.5, y: -4)])
        let drawing = Drawing(strokes: [stroke], background: .grid)
        let decoded = try Drawing.decode(drawing.encoded())
        #expect(decoded == drawing)
        #expect(decoded.version == Drawing.currentVersion)
    }

    @Test func contentBoundsIncludeLineWidth() {
        let stroke = Stroke(tool: .pen, color: RGBA(0, 0, 0), width: 4,
                            points: [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 20)])
        let b = Drawing(strokes: [stroke]).contentBounds
        #expect(b.minX < 0 && b.minY < 0 && b.maxX > 10 && b.maxY > 20)
        #expect(Drawing().contentBounds.isNull)
    }

    @Test func markerIsTranslucent() {
        let marker = Stroke(tool: .marker, color: RGBA(1, 0, 0), width: 10, points: [.zero])
        #expect(Theme.light.renderColor(for: marker).a < 1)
        let pen = Stroke(tool: .pen, color: RGBA(1, 0, 0), width: 2, points: [.zero])
        #expect(Theme.light.renderColor(for: pen).a == 1)
    }
}

@Suite struct ThemeTests {
    @Test func lightThemeShowsColorsAsDrawn() {
        let ink = RGBA(0.11, 0.11, 0.12)
        #expect(Theme.light.display(ink) == ink)
    }

    @Test func darkThemeFlipsNeutralInk() {
        let shown = Theme.dark.display(RGBA(0.11, 0.11, 0.12))
        #expect(shown.r > 0.8 && shown.g > 0.8 && shown.b > 0.8)
        let white = Theme.dark.display(RGBA(1, 1, 1))
        #expect(white.r < 0.05)
    }

    @Test func darkThemeKeepsColoredInk() {
        let red = RGBA(0.90, 0.28, 0.30)
        #expect(Theme.dark.display(red) == red)
    }

    @Test func darkExportUsesSlatePaper() throws {
        let stroke = Stroke(tool: .pen, color: RGBA(0, 0, 0), width: 3, points: [.zero, CGPoint(x: 50, y: 50)])
        let image = try #require(Renderer.image(for: Drawing(strokes: [stroke]), theme: .dark, scale: 1))
        let data = try #require(image.dataProvider?.data as Data?)
        // Top-left pixel is padding, so it is paper colored.
        #expect(data[0] < 60 && data[1] < 60 && data[2] < 60)
    }
}

@Suite struct HitTestTests {
    let horizontal = Stroke(tool: .pen, color: RGBA(0, 0, 0), width: 2,
                            points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)])

    @Test func pointToSegmentDistance() {
        #expect(HitTest.distance(from: CGPoint(x: 50, y: 5), toSegment: .zero, CGPoint(x: 100, y: 0)) == 5)
        #expect(HitTest.distance(from: CGPoint(x: -3, y: 4), toSegment: .zero, CGPoint(x: 100, y: 0)) == 5)
    }

    @Test func eraserCrossingStrokeHits() {
        // A fast eraser swipe that jumps over the stroke still hits it.
        #expect(HitTest.stroke(horizontal, touchedBy: CGPoint(x: 50, y: -50), CGPoint(x: 50, y: 50), radius: 1))
    }

    @Test func eraserNearbyHitsWithinRadius() {
        #expect(HitTest.stroke(horizontal, touchedBy: CGPoint(x: 50, y: 8), CGPoint(x: 60, y: 8), radius: 8))
        #expect(!HitTest.stroke(horizontal, touchedBy: CGPoint(x: 50, y: 30), CGPoint(x: 60, y: 30), radius: 8))
    }

    @Test func singlePointStroke() {
        let dot = Stroke(tool: .pen, color: RGBA(0, 0, 0), width: 4, points: [CGPoint(x: 10, y: 10)])
        #expect(HitTest.stroke(dot, touchedBy: CGPoint(x: 13, y: 10), CGPoint(x: 13, y: 10), radius: 2))
        let ids = HitTest.strokesTouched(in: [dot, horizontal], by: CGPoint(x: 10, y: 10), CGPoint(x: 10, y: 10), radius: 1)
        #expect(ids == [dot.id])
    }
}

@Suite struct ViewportTests {
    @Test func roundTripTransform() {
        let vp = Viewport(offset: CGPoint(x: 30, y: -12), scale: 2.5)
        let p = CGPoint(x: 7, y: 11)
        let back = vp.toCanvas(vp.toView(p))
        #expect(abs(back.x - p.x) < 1e-9 && abs(back.y - p.y) < 1e-9)
    }

    @Test func zoomKeepsAnchorFixed() {
        var vp = Viewport(offset: CGPoint(x: 10, y: 20), scale: 1)
        let anchor = CGPoint(x: 200, y: 150)
        let before = vp.toCanvas(anchor)
        vp.zoom(by: 3, around: anchor)
        let after = vp.toCanvas(anchor)
        #expect(abs(before.x - after.x) < 1e-9 && abs(before.y - after.y) < 1e-9)
        #expect(vp.scale == 3)
    }

    @Test func scaleIsClamped() {
        var vp = Viewport()
        vp.zoom(by: 1000, around: .zero)
        #expect(vp.scale == Viewport.maxScale)
        vp.zoom(by: 0.00001, around: .zero)
        #expect(vp.scale == Viewport.minScale)
    }

    @Test func fittingCentersContent() {
        let content = CGRect(x: 1000, y: 1000, width: 400, height: 200)
        let vp = Viewport.fitting(content, in: CGSize(width: 800, height: 600))
        let center = vp.toView(CGPoint(x: content.midX, y: content.midY))
        #expect(abs(center.x - 400) < 1e-9 && abs(center.y - 300) < 1e-9)
        #expect(vp.scale == 1) // never zooms in past 100%
    }
}

@Suite struct SmoothingTests {
    @Test func pathEndsAtLastPoint() {
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 5), CGPoint(x: 20, y: 0), CGPoint(x: 30, y: 8)]
        #expect(Smoothing.path(for: pts).currentPoint == pts.last)
        #expect(!Smoothing.path(for: [CGPoint(x: 1, y: 1)]).isEmpty)
    }
}

@Suite struct RendererTests {
    @Test func exportsPNG() throws {
        let stroke = Stroke(tool: .pen, color: RGBA(0, 0, 0), width: 3,
                            points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 50)])
        let data = try #require(Renderer.pngData(for: Drawing(strokes: [stroke])))
        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        let image = try #require(Renderer.image(for: Drawing(strokes: [stroke]), scale: 2))
        #expect(image.width > 200 && image.height > 100)
        #expect(Renderer.pngData(for: Drawing()) == nil)
    }
}
