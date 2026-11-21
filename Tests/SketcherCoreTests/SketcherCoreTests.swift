import CoreGraphics
import Foundation
import Testing
@testable import SketcherCore

@Suite struct DrawingTests {
    @Test func codableRoundTrip() throws {
        let stroke = Stroke(tool: .marker, color: RGBA(0.1, 0.2, 0.3), swatch: 3, width: 12,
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
    @Test func paletteStrokesFollowTheTheme() {
        let stroke = Stroke(tool: .pen, color: Theme.lightPalette[0], swatch: 0, width: 2, points: [.zero])
        #expect(Theme.light.color(for: stroke) == Theme.lightPalette[0])
        #expect(Theme.dark.color(for: stroke) == Theme.darkPalette[0])
    }

    @Test func palettesMatchSlotForSlot() {
        #expect(Theme.lightPalette.count == Theme.darkPalette.count)
    }

    @Test func strokesWithoutSlotStayAsDrawn() {
        let custom = RGBA(0.3, 0.6, 0.9)
        let stroke = Stroke(tool: .pen, color: custom, width: 2, points: [.zero])
        #expect(Theme.light.color(for: stroke) == custom)
        #expect(Theme.dark.color(for: stroke) == custom)
    }

    @Test func oldFilesWithoutSwatchStillDecode() throws {
        let json = #"{"version":1,"background":"dots","strokes":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tool":"pen","color":{"r":0,"g":0,"b":0,"a":1},"width":2,"points":[[0,0]]}]}"#
        let drawing = try Drawing.decode(Data(json.utf8))
        #expect(drawing.strokes.first?.swatch == nil)
    }

    @Test func darkExportUsesSlatePaper() throws {
        let stroke = Stroke(tool: .pen, color: RGBA(0, 0, 0), swatch: 0, width: 3, points: [.zero, CGPoint(x: 50, y: 50)])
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

    @Test func straightLinesSnapTo15Degrees() {
        let o = CGPoint(x: 10, y: 20)
        func angle(_ p: CGPoint) -> Double { atan2(p.y - o.y, p.x - o.x) * 180 / .pi }

        // Nearly horizontal: exactly horizontal, keeping its horizontal reach.
        let flat = Snapping.angleSnapped(from: o, to: CGPoint(x: 110, y: 23))
        #expect(flat.y == o.y)
        #expect(abs(flat.x - 110) < 0.01)
        // Nearly vertical (upward) stays exactly vertical.
        #expect(Snapping.angleSnapped(from: o, to: CGPoint(x: 12, y: -80)).x == o.x)

        let p44 = CGPoint(x: o.x + 100 * cos(44 * .pi / 180), y: o.y + 100 * sin(44 * .pi / 180))
        #expect(abs(angle(Snapping.angleSnapped(from: o, to: p44)) - 45) < 1e-9)
        let p31 = CGPoint(x: o.x - 100 * cos(31 * .pi / 180), y: o.y + 100 * sin(31 * .pi / 180))
        #expect(abs(angle(Snapping.angleSnapped(from: o, to: p31)) - 150) < 1e-9)

        #expect(Snapping.angleSnapped(from: o, to: o) == o)
    }

    @Test func gridStepFollowsZoom() {
        #expect(Snapping.gridStep(atScale: 1) == 24)
        #expect(Snapping.gridStep(atScale: 0.4) == 48)
        #expect(Snapping.gridStep(atScale: 0.2) == 96)
        #expect(Snapping.toGrid(CGPoint(x: 37, y: -13), step: 24) == CGPoint(x: 48, y: -24))
    }

    @Test func gridLinesJoinGridPoints() {
        // ⌥: both ends on the grid, any angle.
        #expect(Snapping.line(from: CGPoint(x: 5, y: 30), to: CGPoint(x: 70, y: 95), snapAngle: false, gridStep: 24)
            == [CGPoint(x: 0, y: 24), CGPoint(x: 72, y: 96)])
        // A click on its own is a dot on the nearest grid point.
        #expect(Snapping.line(from: CGPoint(x: 5, y: 30), to: CGPoint(x: 6, y: 31), snapAngle: false, gridStep: 24)
            == [CGPoint(x: 0, y: 24)])
        // ⇧⌥: horizontal and diagonal lines end on the grid too…
        #expect(Snapping.line(from: CGPoint(x: 5, y: 30), to: CGPoint(x: 100, y: 36), snapAngle: true, gridStep: 24)
            == [CGPoint(x: 0, y: 24), CGPoint(x: 96, y: 24)])
        #expect(Snapping.line(from: CGPoint(x: 1, y: 1), to: CGPoint(x: 70, y: 74), snapAngle: true, gridStep: 24)
            == [CGPoint(x: 0, y: 0), CGPoint(x: 72, y: 72)])
        // …while 30° keeps its angle, starting on the grid.
        let p = Snapping.line(from: CGPoint(x: 1, y: 1), to: CGPoint(x: 100, y: 57), snapAngle: true, gridStep: 24)
        #expect(p[0] == .zero)
        #expect(abs(atan2(p[1].y, p[1].x) * 180 / .pi - 30) < 1e-9)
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

    /// Renders at scale 1 and returns a lookup for the RGB value at a canvas point.
    private func render(_ strokes: [Stroke], theme: Theme) throws -> (CGPoint) -> [Int] {
        let drawing = Drawing(strokes: strokes)
        let image = try #require(Renderer.image(for: drawing, theme: theme, scale: 1))
        let data = try #require(image.dataProvider?.data as Data?)
        let origin = drawing.contentBounds.insetBy(dx: -32, dy: -32).integral.origin
        let bytesPerRow = image.bytesPerRow
        return { p in
            let i = Int(p.y - origin.y) * bytesPerRow + Int(p.x - origin.x) * 4
            return [Int(data[i]), Int(data[i + 1]), Int(data[i + 2])]
        }
    }

    private func marker(_ swatch: Int, _ a: CGPoint, _ b: CGPoint) -> Stroke {
        Stroke(tool: .marker, color: RGBA(0, 0, 0), swatch: swatch, width: 20, points: [a, b])
    }

    private func close(_ a: [Int], _ b: [Int]) -> Bool {
        zip(a, b).allSatisfy { abs($0 - $1) <= 1 }
    }

    // A horizontal and a vertical stroke crossing at (100, 100).
    private let crossing = CGPoint(x: 100, y: 100)
    private let horizontalOnly = CGPoint(x: 40, y: 100)
    private let verticalOnly = CGPoint(x: 100, y: 40)
    private func horizontal(_ swatch: Int) -> Stroke { marker(swatch, CGPoint(x: 0, y: 100), CGPoint(x: 200, y: 100)) }
    private func vertical(_ swatch: Int) -> Stroke { marker(swatch, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 200)) }

    @Test(arguments: [Theme.light, Theme.dark])
    func sameColorHighlightsDoNotBuildUp(theme: Theme) throws {
        let pixel = try render([horizontal(5), vertical(5)], theme: theme)
        #expect(close(pixel(crossing), pixel(horizontalOnly)))
        #expect(close(pixel(crossing), pixel(verticalOnly)))
    }

    @Test(arguments: [Theme.light, Theme.dark])
    func differentColorHighlightsMix(theme: Theme) throws {
        let pixel = try render([horizontal(5), vertical(2)], theme: theme)
        #expect(!close(pixel(crossing), pixel(horizontalOnly)))
        #expect(!close(pixel(crossing), pixel(verticalOnly)))
    }

    @Test func highlightsSitUnderInk() throws {
        let chalk = Stroke(tool: .pen, color: RGBA(0, 0, 0), swatch: 0, width: 6,
                           points: [CGPoint(x: 0, y: 100), CGPoint(x: 200, y: 100)])
        let pixel = try render([chalk, vertical(5)], theme: .dark)
        let white = Theme.darkPalette[0]
        #expect(close(pixel(crossing), [white.r, white.g, white.b].map { Int(($0 * 255).rounded()) }))
    }
}
