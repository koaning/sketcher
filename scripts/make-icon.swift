// Generates Resources/AppIcon.icns: a paper tile with a dot grid and a blue pen squiggle.
// Usage: swift scripts/make-icon.swift <output.icns>
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    // macOS icon grid: 824pt tile centered in 1024.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(srgbRed: 0.985, green: 0.983, blue: 0.972, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    ctx.setFillColor(CGColor(gray: 0, alpha: 0.14))
    var y: CGFloat = 160
    while y < 924 {
        var x: CGFloat = 160
        while x < 924 {
            ctx.fillEllipse(in: CGRect(x: x - 7, y: y - 7, width: 14, height: 14))
            x += 88
        }
        y += 88
    }

    // Yellow highlighter swash.
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setBlendMode(.multiply)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0.77, blue: 0.24, alpha: 0.55))
    ctx.setLineWidth(110)
    ctx.move(to: CGPoint(x: 250, y: 330))
    ctx.addLine(to: CGPoint(x: 780, y: 330))
    ctx.strokePath()

    // Blue pen squiggle.
    ctx.setBlendMode(.normal)
    ctx.setStrokeColor(CGColor(srgbRed: 0.0, green: 0.48, blue: 0.95, alpha: 1))
    ctx.setLineWidth(46)
    ctx.move(to: CGPoint(x: 230, y: 560))
    ctx.addCurve(to: CGPoint(x: 470, y: 600), control1: CGPoint(x: 280, y: 820), control2: CGPoint(x: 430, y: 820))
    ctx.addCurve(to: CGPoint(x: 790, y: 640), control1: CGPoint(x: 520, y: 360), control2: CGPoint(x: 720, y: 380))
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output]
try task.run()
task.waitUntilExit()
exit(task.terminationStatus)
