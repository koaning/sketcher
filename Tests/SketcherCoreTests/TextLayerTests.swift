import CoreGraphics
import Foundation
import Testing
@testable import SketcherCore

private func text(_ s: String, at origin: CGPoint = CGPoint(x: 10, y: 20), fontSize: Double = 20) -> TextItem {
    TextItem(text: s, origin: origin, fontSize: fontSize, color: Theme.lightPalette[2], swatch: 2)
}

@Suite struct TextLayerTests {
    @Test func olderBoardsHaveNoText() throws {
        let json = #"{"version":3,"strokes":[],"math":[],"images":[],"background":"dots"}"#
        let drawing = try Drawing.decode(Data(json.utf8))
        #expect(drawing.texts.isEmpty)
        #expect(drawing.version == Drawing.currentVersion)
    }

    @Test func textRoundTrips() throws {
        let drawing = Drawing(texts: [text("Hello\nworld")])
        let decoded = try Drawing.decode(drawing.encoded())
        #expect(decoded == drawing)
        #expect(!decoded.isEmpty)
        #expect(decoded.contentBounds == drawing.texts[0].bounds)
    }

    @Test func layoutGrowsWithFontSizeAndLines() {
        let small = TextRenderer.layoutSize(text: "Hello", fontSize: 20)
        let big = TextRenderer.layoutSize(text: "Hello", fontSize: 40)
        let twoLines = TextRenderer.layoutSize(text: "Hello\nHello", fontSize: 20)
        #expect(big.width > small.width * 1.8 && big.height > small.height * 1.8)
        #expect(abs(twoLines.width - small.width) < 1)
        #expect(twoLines.height > small.height * 1.8)
        // Empty text still takes up a line, so the caret has somewhere to be.
        let empty = TextRenderer.layoutSize(text: "", fontSize: 20)
        #expect(empty.height == small.height && empty.width > 0)
    }

    @Test func scalingScalesFontSizeAboutTheAnchor() {
        let item = text("Hi", at: CGPoint(x: 110, y: 120))
        let scaled = Drawing(texts: [item]).scaling([item.id], by: 2, around: CGPoint(x: 100, y: 100)).texts[0]
        #expect(scaled.fontSize == 40)
        #expect(scaled.origin == CGPoint(x: 120, y: 140))
        #expect(scaled.size == CGSize(width: item.size.width * 2, height: item.size.height * 2))
    }

    @Test func editsTreatTextLikeEverythingElse() {
        let a = text("a"), b = text("b", at: CGPoint(x: 300, y: 300))
        let drawing = Drawing(texts: [a, b])
        #expect(drawing.allIDs == [a.id, b.id])
        #expect(drawing.bounds(of: [b.id]) == b.bounds)

        let moved = drawing.translating([a.id], by: CGVector(dx: 5, dy: -5))
        #expect(moved.texts[0].origin == CGPoint(x: 15, y: 15))
        #expect(moved.texts[1] == b)

        #expect(drawing.removing([a.id]).texts == [b])

        let fragment = drawing.fragment([a.id])
        #expect(fragment.texts == [a] && !fragment.isEmpty)
        let (pasted, ids) = drawing.inserting(fragment, offset: CGVector(dx: 10, dy: 0))
        #expect(pasted.texts.count == 3 && ids.count == 1 && !ids.contains(a.id))
        #expect(pasted.texts[2].text == "a" && pasted.texts[2].origin == CGPoint(x: 20, y: 20))

        var edited = a
        edited.text = "abc"
        #expect(drawing.replacingText(edited).texts[0].text == "abc")
        #expect(drawing.addingText(text("c")).texts.count == 3)
    }

    @Test func fragmentsWithoutTextStillDecode() throws {
        let fragment = try JSONDecoder().decode(DrawingFragment.self, from: Data(#"{"strokes":[]}"#.utf8))
        #expect(fragment.texts.isEmpty)
    }

    @Test func hitTesting() {
        let item = text("Hello", at: CGPoint(x: 100, y: 100))
        let center = CGPoint(x: item.bounds.midX, y: item.bounds.midY)
        #expect(HitTest.textItem(at: center, in: [item]) == item.id)
        #expect(HitTest.textItem(at: CGPoint(x: 0, y: 0), in: [item]) == nil)

        let lasso = [CGPoint(x: 90, y: 90), CGPoint(x: 300, y: 90), CGPoint(x: 300, y: 200), CGPoint(x: 90, y: 200)]
        #expect(HitTest.textItemsInLasso(lasso, items: [item]) == [item.id])

        let across = HitTest.textItemsTouched(
            in: [item], by: CGPoint(x: center.x, y: 0), CGPoint(x: center.x, y: 300), radius: 2)
        #expect(across == [item.id])
        let away = HitTest.textItemsTouched(in: [item], by: CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 300), radius: 2)
        #expect(away.isEmpty)
    }

    @Test func textIsRenderedOnExport() throws {
        let drawing = Drawing(texts: [text("Hello", fontSize: 40)], background: .plain)
        let image = try #require(Renderer.image(for: drawing, theme: .light, scale: 1, padding: 0))
        // Some pixels differ from the paper color.
        let data = try #require(image.dataProvider?.data as Data?)
        let paper = Theme.light.paper
        let distinct = stride(from: 0, to: data.count, by: 4).contains { i in
            abs(Double(data[i]) / 255 - paper.r) > 0.2
        }
        #expect(distinct)
    }
}

@Suite struct TextStyleTests {
    @Test func styleRoundTripsAndDefaultsToSans() throws {
        var item = text("Hi")
        item.style = .serif
        let decoded = try JSONDecoder().decode(TextItem.self, from: JSONEncoder().encode(item))
        #expect(decoded.style == .serif && decoded == item)

        // Without a style (or with one this version doesn't know), it's the default font.
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        json["style"] = nil
        #expect(try JSONDecoder().decode(TextItem.self, from: JSONSerialization.data(withJSONObject: json)).style == .sans)
        json["style"] = "gothic"
        #expect(try JSONDecoder().decode(TextItem.self, from: JSONSerialization.data(withJSONObject: json)).style == .sans)
    }

    @Test func everyStyleHasItsOwnFont() {
        let names = Set(TextStyle.allCases.map { TextRenderer.font(size: 20, style: $0).fontName })
        #expect(names.count == TextStyle.allCases.count)
        // Mono really is monospaced.
        let narrow = TextRenderer.layoutSize(text: "iiii", fontSize: 20, style: .mono)
        let wide = TextRenderer.layoutSize(text: "MMMM", fontSize: 20, style: .mono)
        #expect(narrow.width == wide.width)
    }

    @Test func changingTheStyleRemeasures() {
        let item = text("Hello there")
        let mono = Drawing(texts: [item]).settingTextStyle([item.id], to: .mono).texts[0]
        #expect(mono.style == .mono && mono.origin == item.origin)
        #expect(mono.size == TextRenderer.layoutSize(text: item.text, fontSize: item.fontSize, style: .mono))
        #expect(mono.size != item.size)
    }
}
