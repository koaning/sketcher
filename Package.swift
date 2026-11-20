// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sketcher",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Sketcher", targets: ["Sketcher"]),
    ],
    targets: [
        .target(name: "SketcherCore"),
        .executableTarget(name: "Sketcher", dependencies: ["SketcherCore"]),
        .testTarget(name: "SketcherCoreTests", dependencies: ["SketcherCore"]),
        .testTarget(name: "SketcherTests", dependencies: ["Sketcher", "SketcherCore"]),
    ]
)
