// swift-tools-version:5.10
import PackageDescription

// Weft's decisions that need no window and no Chromium: models, Arc import mapping, layout
// arithmetic. A package of its own so `swift test --package-path Packages/WeftCore` builds
// and runs without vendor/cef (a target in the root package would build CEF first).
let package = Package(
    name: "WeftCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "WeftCore", targets: ["WeftCore"]),
    ],
    targets: [
        .target(name: "WeftCore"),
        .testTarget(name: "WeftCoreTests", dependencies: ["WeftCore"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageVersions: [.v5]
)
