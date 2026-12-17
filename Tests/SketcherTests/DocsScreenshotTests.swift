import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Sketcher
@testable import SketcherCore

/// Renders the pictures in `docs/images/` (light and dark) through the real canvas.
/// Skipped unless SKETCHER_DOCS_SHOTS is set to an output directory:
///
///     SKETCHER_DOCS_SHOTS=$PWD/docs/images swift test --filter DocsScreenshotTests
///
/// Nested in `SelectionTests` so it runs serialized with the other suites that drive `ToolState`.
extension SelectionTests {
    @MainActor
    @Suite(.enabled(if: ProcessInfo.processInfo.environment["SKETCHER_DOCS_SHOTS"] != nil))
    struct DocsScreenshotTests {
        typealias Harness = CanvasInteractionTests.Harness
        static let size = CGSize(width: 1000, height: 600)

        private var outDir: URL {
            URL(fileURLWithPath: ProcessInfo.processInfo.environment["SKETCHER_DOCS_SHOTS"] ?? NSTemporaryDirectory())
        }

        /// Writes `<name>-light.png` and `<name>-dark.png`, cropped to `crop` (in view points) if given.
        private func shoot(_ h: Harness, _ name: String, crop: CGRect? = nil) throws {
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                h.window.appearance = NSAppearance(named: appearance)
                h.settle()
                h.hosting.layoutSubtreeIfNeeded()
                h.hosting.display()
                let rep = try #require(h.hosting.bitmapImageRepForCachingDisplay(in: h.hosting.bounds))
                h.hosting.cacheDisplay(in: h.hosting.bounds, to: rep)
                var image = try #require(rep.cgImage)
                if let crop {
                    let s = CGFloat(rep.pixelsWide) / h.hosting.bounds.width
                    image = try #require(image.cropping(to: CGRect(x: crop.minX * s, y: crop.minY * s,
                                                                   width: crop.width * s, height: crop.height * s)))
                }
                let url = outDir.appendingPathComponent("\(name)-\(suffix).png") as CFURL
                let dest = try #require(CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil))
                CGImageDestinationAddImage(dest, image, nil)
                #expect(CGImageDestinationFinalize(dest))
            }
        }

        private func reset() {
            let tools = ToolState.shared
            tools.tool = .pen; tools.selectSwatch(0); tools.widthIndex = 1; tools.textStyle = .sans
            tools.showsInk = true; tools.showsMath = true; tools.showsText = true
        }

        // MARK: Hand-drawn shapes

        static func wobbly(_ pts: [CGPoint], seed: Double = 0) -> [CGPoint] {
            pts.enumerated().map { i, p in CGPoint(x: p.x + sin(Double(i) * 0.7 + seed) * 0.8, y: p.y + cos(Double(i) * 0.9 + seed) * 0.8) }
        }

        static func path(_ f: (Double) -> CGPoint, n: Int = 24) -> [CGPoint] {
            (0...n).map { f(Double($0) / Double(n)) }
        }

        static func arc(_ c: CGPoint, _ r: Double, from a0: Double, to a1: Double, n: Int = 20) -> [CGPoint] {
            path({ t in let a = a0 + (a1 - a0) * t; return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }, n: n)
        }

        /// Handwritten "x² + y²", one stroke list per pen-down, with its top-left at `o`.
        static func handwriting(at o: CGPoint) -> [[CGPoint]] {
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x, y: o.y + y) }
            func line(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] { CanvasInteractionTests.line(a, b, n: 10, wobble: 0.6) }
            func two(_ x: Double, _ y: Double, _ s: Double) -> [CGPoint] {
                arc(p(x + s / 2, y + s * 0.3), s * 0.42, from: .pi * 1.1, to: .pi * 2.15, n: 10)
                    + [p(x + s * 0.05, y + s * 1.05), p(x + s * 0.95, y + s * 1.02)]
            }
            return [
                line(p(0, 22), p(34, 62)), line(p(34, 22), p(0, 64)),            // x
                two(42, 0, 20),                                                   // ²
                line(p(84, 42), p(116, 42)), line(p(100, 26), p(101, 58)),       // +
                line(p(130, 22), p(146, 46)), line(p(164, 20), p(134, 84)),      // y
                two(172, 0, 20),                                                  // ²
            ]
        }

        /// A small landscape "photo" to paste on the board.
        static func photo(width: Int = 480, height: Int = 320) -> Data {
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let w = CGFloat(width), h = CGFloat(height)
            let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
                CGColor(srgbRed: 0.98, green: 0.80, blue: 0.62, alpha: 1), CGColor(srgbRed: 0.55, green: 0.72, blue: 0.92, alpha: 1),
            ] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: h * 0.35), end: CGPoint(x: 0, y: h), options: [])
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0.93, blue: 0.70, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: w * 0.66, y: h * 0.55, width: w * 0.13, height: w * 0.13))
            func hill(_ y0: CGFloat, _ amp: CGFloat, _ phase: CGFloat, _ color: CGColor) {
                ctx.beginPath(); ctx.move(to: CGPoint(x: 0, y: 0))
                for x in stride(from: CGFloat(0), through: w, by: 4) {
                    ctx.addLine(to: CGPoint(x: x, y: y0 + amp * sin(x / w * 2 * .pi + phase)))
                }
                ctx.addLine(to: CGPoint(x: w, y: 0)); ctx.closePath()
                ctx.setFillColor(color); ctx.fillPath()
            }
            hill(h * 0.42, h * 0.08, 0.5, CGColor(srgbRed: 0.42, green: 0.62, blue: 0.48, alpha: 1))
            hill(h * 0.26, h * 0.07, 2.4, CGColor(srgbRed: 0.27, green: 0.47, blue: 0.36, alpha: 1))
            let data = NSMutableData()
            let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
            CGImageDestinationFinalize(dest)
            return data as Data
        }

        // MARK: Scenes

        @Test func selection() throws {
            reset()
            let h = Harness(size: Self.size)
            h.stroke(CanvasInteractionTests.box(CGRect(x: 230, y: 150, width: 220, height: 120)))
            h.stroke(CanvasInteractionTests.box(CGRect(x: 640, y: 150, width: 220, height: 120)))
            for row in 0..<2 {
                let y = 195.0 + Double(row) * 30
                h.stroke((0...44).map { i in CGPoint(x: 265 + Double(i) * 3.4, y: y + sin(Double(i) / 1.6) * 6) })
                h.stroke((0...44).map { i in CGPoint(x: 675 + Double(i) * 3.4, y: y + cos(Double(i) / 1.4) * 6) })
            }
            ToolState.shared.selectSwatch(2); h.settle()
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 465, y: 210), CGPoint(x: 625, y: 210)), flags: .shift)
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 605, y: 195), CGPoint(x: 627, y: 210), n: 6, wobble: 0))
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 605, y: 225), CGPoint(x: 627, y: 210), n: 6, wobble: 0))
            ToolState.shared.tool = .marker; ToolState.shared.selectSwatch(5); h.settle()
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 330, y: 400), CGPoint(x: 760, y: 400), wobble: 2))
            ToolState.shared.tool = .select; h.settle()
            // Lasso the right-hand box and its scribbles.
            h.stroke(Self.arc(CGPoint(x: 750, y: 210), 150, from: 0, to: 2 * .pi, n: 40).map {
                CGPoint(x: 750 + ($0.x - 750), y: 210 + ($0.y - 210) * 0.62)
            })
            #expect(h.canvas.selection.count >= 3)  // the box, its scribbles and the arrow
            try shoot(h, "selection", crop: CGRect(x: 0, y: 60, width: 900, height: 480))
        }

        @Test func latex() throws {
            reset()
            let h = Harness(size: Self.size)
            for stroke in Self.handwriting(at: CGPoint(x: 250, y: 200)) { h.stroke(Self.wobbly(stroke)) }
            let inkCount = h.document.drawing.strokes.count

            // An earlier conversion, already typeset.
            let latex = #"\int_0^1 x^2\,dx = \frac{1}{3}"#
            let (fontSize, frame) = MathRenderer.fit(latex: latex, to: CGRect(x: 560, y: 330, width: 260, height: 90))
            var drawing = h.document.drawing
            drawing.math = [MathItem(latex: latex, origin: frame.origin, fontSize: fontSize, size: frame.size,
                                     color: Theme.lightPalette[2], swatch: 2)]
            h.document.drawing = drawing
            h.settle()

            ToolState.shared.tool = .select; h.settle()
            h.stroke(SelectionTests.lasso(around: CGRect(x: 250, y: 200, width: 195, height: 85)))
            #expect(h.canvas.selection.count == inkCount)
            try shoot(h, "latex", crop: CGRect(x: 0, y: 60, width: 820, height: 480))
        }

        @Test func text() throws {
            reset()
            let h = Harness(size: Self.size)
            var drawing = h.document.drawing
            func add(_ text: String, _ x: Double, _ y: Double, _ size: Double, _ style: TextStyle, swatch: Int = 0) {
                drawing.texts.append(TextItem(
                    text: text, origin: CGPoint(x: x, y: y), fontSize: size,
                    size: TextRenderer.layoutSize(text: text, fontSize: size, style: style),
                    color: Theme.lightPalette[swatch], swatch: swatch, style: style))
            }
            add("Friday planning", 230, 110, 40, .rounded)
            add("Sans: the system font, for notes", 240, 200, 22, .sans)
            add("Serif: New York, for quotes", 240, 250, 22, .serif)
            add("Rounded: SF Pro Rounded", 240, 300, 22, .rounded)
            add("make deploy   # Mono: SF Mono", 240, 350, 22, .mono, swatch: 2)
            h.document.drawing = drawing
            h.settle()
            ToolState.shared.tool = .marker; ToolState.shared.selectSwatch(5); h.settle()
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 232, y: 166), CGPoint(x: 545, y: 166), wobble: 1.5))
            ToolState.shared.tool = .pen; ToolState.shared.selectSwatch(3); h.settle()
            h.stroke(Self.wobbly([CGPoint(x: 660, y: 358), CGPoint(x: 668, y: 366), CGPoint(x: 676, y: 374)]
                + CanvasInteractionTests.line(CGPoint(x: 678, y: 372), CGPoint(x: 706, y: 330), n: 12, wobble: 0)))
            ToolState.shared.tool = .text; h.settle()
            try shoot(h, "text", crop: CGRect(x: 0, y: 60, width: 800, height: 480))
        }

        @Test func images() throws {
            reset()
            let h = Harness(size: Self.size)
            let picture = ImageItem(center: CGPoint(x: 460, y: 300), size: CGSize(width: 360, height: 240),
                                    rotation: -0.06, data: Self.photo())
            h.canvas.insertImages([picture], actionName: "Paste")
            h.settle()
            ToolState.shared.tool = .pen; ToolState.shared.selectSwatch(3); h.settle()
            h.stroke(Self.wobbly(Self.arc(CGPoint(x: 538, y: 262), 40, from: 0.2, to: 2 * .pi + 0.4, n: 30)))
            h.stroke(Self.wobbly(CanvasInteractionTests.line(CGPoint(x: 572, y: 236), CGPoint(x: 720, y: 130), wobble: 0)))
            var drawing = h.document.drawing
            drawing.texts.append(TextItem(
                text: "sunset!", origin: CGPoint(x: 730, y: 105), fontSize: 26,
                size: TextRenderer.layoutSize(text: "sunset!", fontSize: 26, style: .rounded),
                color: Theme.lightPalette[3], swatch: 3, style: .rounded))
            h.document.drawing = drawing
            ToolState.shared.tool = .select; h.settle()
            h.canvas.selection = [picture.id]
            h.settle()
            try shoot(h, "images", crop: CGRect(x: 0, y: 60, width: 880, height: 480))

            h.canvas.cropImage(nil)
            h.settle()
            #expect(h.canvas.croppingImage != nil)
            h.canvas.cropSession?.crop = CGRect(x: 0.42, y: 0.08, width: 0.5, height: 0.62)  // around the sun
            h.canvas.needsDisplay = true
            try shoot(h, "crop", crop: CGRect(x: 0, y: 60, width: 880, height: 480))
            h.canvas.cancelCrop()
        }

        /// The home page picture: one board that shows most of what Sketcher does.
        @Test func hero() throws {
            reset()
            let h = Harness(size: CGSize(width: 1400, height: 800))
            let tools = ToolState.shared
            var drawing = h.document.drawing
            func text(_ t: String, _ x: Double, _ y: Double, _ size: Double, _ style: TextStyle, swatch: Int = 0) {
                drawing.texts.append(TextItem(
                    text: t, origin: CGPoint(x: x, y: y), fontSize: size,
                    size: TextRenderer.layoutSize(text: t, fontSize: size, style: style),
                    color: Theme.lightPalette[swatch], swatch: swatch, style: style))
            }
            text("Launch plan", 170, 62, 46, .rounded)
            text("draft", 214, 226, 26, .sans)
            text("review", 470, 226, 26, .sans)
            text("ship", 755, 226, 26, .sans)
            text("\u{201C}Simple is a feature.\u{201D}", 960, 88, 26, .serif, swatch: 1)
            text("make deploy", 975, 228, 22, .mono, swatch: 2)
            text("golden hour", 560, 392, 26, .rounded, swatch: 3)
            let latex = #"\int_{-\infty}^{\infty} e^{-x^2}\,dx = \sqrt{\pi}"#
            let (fontSize, frame) = MathRenderer.fit(latex: latex, to: CGRect(x: 960, y: 560, width: 330, height: 110))
            drawing.math = [MathItem(latex: latex, origin: frame.origin, fontSize: fontSize, size: frame.size,
                                     color: Theme.lightPalette[2], swatch: 2)]
            h.document.drawing = drawing
            h.settle()

            let photo = ImageItem(center: CGPoint(x: 340, y: 545), size: CGSize(width: 330, height: 220),
                                  rotation: -0.05, data: Self.photo())
            h.canvas.insertImages([photo], actionName: "Paste")
            tools.tool = .pen; h.settle()

            // Marker under the title, boxes and arrows for the flow.
            tools.tool = .marker; tools.selectSwatch(5); h.settle()
            h.stroke(CanvasInteractionTests.line(CGPoint(x: 165, y: 132), CGPoint(x: 445, y: 132), wobble: 1.5))
            tools.tool = .pen; tools.selectSwatch(0); h.settle()
            for x in [170.0, 430, 700] {
                h.stroke(CanvasInteractionTests.box(CGRect(x: x, y: 195, width: 180, height: 100)))
            }
            tools.selectSwatch(2); h.settle()
            for x in [360.0, 620] {
                h.stroke(CanvasInteractionTests.line(CGPoint(x: x, y: 245), CGPoint(x: x + 60, y: 245)), flags: .shift)
                h.stroke(CanvasInteractionTests.line(CGPoint(x: x + 46, y: 234), CGPoint(x: x + 62, y: 245), n: 6, wobble: 0))
                h.stroke(CanvasInteractionTests.line(CGPoint(x: x + 46, y: 256), CGPoint(x: x + 62, y: 245), n: 6, wobble: 0))
            }
            tools.selectSwatch(4); h.settle()  // a green tick on "ship"
            h.stroke(Self.wobbly([CGPoint(x: 815, y: 268), CGPoint(x: 823, y: 276), CGPoint(x: 830, y: 283)]
                + CanvasInteractionTests.line(CGPoint(x: 832, y: 281), CGPoint(x: 856, y: 248), n: 12, wobble: 0)))

            // Circle the sun in the photo and point at it.
            tools.selectSwatch(3); h.settle()
            h.stroke(Self.wobbly(Self.arc(CGPoint(x: 413, y: 518), 34, from: 0.2, to: 2 * .pi + 0.4, n: 30)))
            h.stroke(Self.wobbly(CanvasInteractionTests.line(CGPoint(x: 445, y: 495), CGPoint(x: 552, y: 420), wobble: 0)))

            // Handwritten math, lassoed, with the LaTeX button showing.
            tools.selectSwatch(0); h.settle()
            for stroke in Self.handwriting(at: CGPoint(x: 990, y: 380)) { h.stroke(Self.wobbly(stroke)) }
            tools.tool = .select; h.settle()
            h.stroke(SelectionTests.lasso(around: CGRect(x: 990, y: 380, width: 195, height: 85)))
            #expect(h.canvas.selection.count == Self.handwriting(at: .zero).count)
            try shoot(h, "hero")
        }
    }
}
