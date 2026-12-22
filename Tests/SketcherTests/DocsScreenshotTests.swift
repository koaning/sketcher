import AppKit
import ImageIO
import SwiftUI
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

        @Test func charts() throws {
            reset()
            let h = Harness(size: Self.size)
            let axes = WidgetItem(kind: .chartAxes, origin: CGPoint(x: 168, y: 96), columns: 14, rows: 10)
            let quads = WidgetItem(kind: .chartQuadrants, origin: CGPoint(x: 600, y: 96), columns: 14, rows: 14)
            var board = h.document.drawing
            board.widgets = [axes, quads]
            func ink(_ points: [CGPoint], swatch: Int) {
                board.strokes.append(Stroke(tool: .pen, color: Theme.lightPalette[swatch], swatch: swatch,
                                            width: 2.5, points: points))
            }
            // A growth curve over the corner axes.
            let p = axes.plotRect
            ink((0...56).map { i in
                let x = p.minX + 6 + Double(i) * (p.width - 12) / 56
                return CGPoint(x: x, y: p.maxY - 8 - (p.height - 30) / (1 + exp(-(x - p.midX) / 30)))
            }, swatch: 2)
            // A parabola and a sine wave over the four-quadrant axes.
            let o = quads.axisOrigin
            ink((0...48).map { i in
                let x = o.x - 120 + Double(i) * 5
                return CGPoint(x: x, y: o.y + 72 - pow((x - o.x) / 120, 2) * 220)
            }, swatch: 4)
            ink((0...80).map { i in
                let x = o.x - 160 + Double(i) * 4
                return CGPoint(x: x, y: o.y - 60 * sin((x - o.x) / 32))
            }, swatch: 2)
            h.document.drawing = board
            h.settle()
            try shoot(h, "charts", crop: CGRect(x: 120, y: 40, width: 860, height: 440))

            ToolState.shared.tool = .select; h.settle()
            h.canvas.selection = [axes.id]
            h.settle()
            try shoot(h, "charts-selected", crop: CGRect(x: 120, y: 30, width: 860, height: 450))
            ToolState.shared.tool = .pen
        }

        /// The home page picture: `docs/boards/hero.sketcher`, an ordinary board you can open and edit in
        /// Sketcher. The shot frames everything on it, to the right of the tool strip, without zooming in.
        @Test func hero() throws {
            reset()
            let size = CGSize(width: 1400, height: 800), strip: CGFloat = 110
            let h = Harness(size: size)
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("docs/boards/hero.sketcher")
            h.document.drawing = try Drawing.decode(Data(contentsOf: url))
            h.settle()
            var viewport = Viewport.fitting(h.document.drawing.contentBounds,
                                            in: CGSize(width: size.width - strip, height: size.height), padding: 50)
            viewport.offset.x += strip
            h.canvas.viewport = viewport
            h.settle()
            try shoot(h, "hero")
        }

        /// Sketcher ▸ Settings, set to Ollama (no API key, so nothing is read from the Keychain).
        @Test func settings() throws {
            let defaults = UserDefaults.standard
            let keys = [LatexSettingsKeys.provider, LatexSettingsKeys.model(.ollama)]
            let saved = keys.map { defaults.object(forKey: $0) }
            defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
            defaults.set(LatexProvider.ollama.rawValue, forKey: LatexSettingsKeys.provider)
            defaults.set("qwen2.5vl", forKey: LatexSettingsKeys.model(.ollama))

            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let hosting = NSHostingView(rootView: LatexSettingsView())
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: hosting.fittingSize),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                window.contentView = hosting
                window.setContentSize(hosting.fittingSize)
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                hosting.layoutSubtreeIfNeeded()
                let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                let url = outDir.appendingPathComponent("settings-\(suffix).png") as CFURL
                let dest = try #require(CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil))
                CGImageDestinationAddImage(dest, try #require(rep.cgImage), nil)
                #expect(CGImageDestinationFinalize(dest))
                window.close()
            }
        }
    }
}
