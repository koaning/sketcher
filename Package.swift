// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sketcher",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Sketcher", targets: ["Sketcher"]),
        .executable(name: "sketcher-render", targets: ["SketcherRender"]),
    ],
    dependencies: [
        // Native LaTeX typesetting (an iosMath port). Vendored so its fonts load from a signed .app.
        .package(path: "Vendor/SwiftMath"),
    ],
    targets: [
        .target(name: "SketcherCore", dependencies: [.product(name: "SwiftMath", package: "SwiftMath")]),
        .executableTarget(name: "Sketcher", dependencies: ["SketcherCore"]),
        // Renders a board, a selection or a region to PNG from the command line (for coding agents).
        .executableTarget(name: "SketcherRender", dependencies: ["SketcherCore"]),
        .testTarget(name: "SketcherCoreTests", dependencies: ["SketcherCore"]),
        .testTarget(name: "SketcherTests", dependencies: ["Sketcher", "SketcherCore"]),
    ]
)
