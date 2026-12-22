import CoreGraphics
import Foundation
import SketcherCore

/// "x = 2" drawn the way a mouse would, used to check that a provider can read handwriting.
enum SampleHandwriting {
    static let expected = "x=2"

    static var drawing: Drawing {
        func stroke(_ pts: [CGPoint]) -> Stroke {
            Stroke(tool: .pen, color: RGBA(0, 0, 0), swatch: 0, width: 4, points: pts)
        }
        func seg(_ a: CGPoint, _ b: CGPoint) -> Stroke {
            stroke((0...12).map { i in
                let t = CGFloat(i) / 12
                return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            })
        }
        let two = stroke((0...24).map { i -> CGPoint in
            let t = CGFloat(i) / 24
            if t < 0.6 {
                let a = CGFloat.pi * (1.1 - 1.4 * t / 0.6)
                return CGPoint(x: 200 + 20 * cos(a), y: 22 - 20 * sin(a))
            }
            return t < 0.8 ? CGPoint(x: 215 - (t - 0.6) / 0.2 * 33, y: 30 + (t - 0.6) / 0.2 * 30)
                           : CGPoint(x: 182 + (t - 0.8) / 0.2 * 40, y: 60)
        })
        return Drawing(strokes: [
            seg(CGPoint(x: 20, y: 10), CGPoint(x: 60, y: 60)), seg(CGPoint(x: 60, y: 10), CGPoint(x: 20, y: 60)),
            seg(CGPoint(x: 100, y: 28), CGPoint(x: 145, y: 28)), seg(CGPoint(x: 100, y: 44), CGPoint(x: 145, y: 44)),
            two,
        ])
    }

    static var png: Data? { Renderer.pngData(for: drawing, theme: .light, scale: 2, padding: 24) }

    /// Whether a recognizer's answer says "x = 2", give or take spacing.
    static func matches(_ latex: String) -> Bool {
        // A mouse-drawn x is ambiguous in case.
        latex.replacingOccurrences(of: " ", with: "").lowercased().contains(expected)
    }
}
