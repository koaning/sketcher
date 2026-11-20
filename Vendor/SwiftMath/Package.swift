// swift-tools-version: 5.9
import PackageDescription

// Vendored subset of https://github.com/mgriebling/SwiftMath (MIT), see README.md.
let package = Package(
    name: "SwiftMath",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "SwiftMath", targets: ["SwiftMath"]),
    ],
    targets: [
        .target(name: "SwiftMath", resources: [.copy("mathFonts.bundle")]),
    ]
)
