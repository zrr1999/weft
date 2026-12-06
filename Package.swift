// swift-tools-version:5.10
import PackageDescription
import Foundation

// The bridge is built into Chrome's framework. Use the downloaded framework or a local Chromium build.
let engineFrameworks = Context.environment["WEFT_ENGINE_FRAMEWORKS"] ?? "\(Context.packageDirectory)/vendor/engine"

// The upstream binary predates the Weft bridge names. A source-built framework exports them directly.
let upstreamEngine = !FileManager.default.fileExists(atPath: "\(engineFrameworks)/Weft Framework.framework")
    && FileManager.default.fileExists(atPath: "\(engineFrameworks)/Cra Framework.framework")
let engineName = upstreamEngine ? "Cra Framework" : "Weft Framework"

// Sparkle, the updater framework Arc ships, lives in vendor/sparkle (scripts/fetch-sparkle.sh);
// scripts/build.sh copies Sparkle.framework into Weft.app/Contents/Frameworks.
let sparkleRoot = "\(Context.packageDirectory)/vendor/sparkle"

let package = Package(
    name: "Weft",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Weft", targets: ["Weft"]),
        .executable(name: "WeftPluginHost", targets: ["WeftPluginHost"]),
        // Loaded by the Dock, not by Weft; scripts/build.sh wraps it in
        // Weft.app/Contents/PlugIns/WeftDockTile.docktileplugin.
        .library(name: "WeftDockTile", type: .dynamic, targets: ["WeftDockTile"]),
    ],
    // WeftCore tests run without downloading the engine.
    dependencies: [.package(path: "Packages/WeftCore")],
    targets: [
        .executableTarget(name: "WeftPluginHost", path: "Sources/WeftPluginHost",
                          linkerSettings: [.linkedFramework("JavaScriptCore")]),
        // The bridge lives in Chrome's framework (engine/chromium/weft/bridge.mm); this target is its header.
        .target(
            name: "WeftCEF",
            path: "Sources/WeftCEF",
            exclude: ["WeftContentBlocker.h"],
            sources: ["ChromiumEngine.m"],
            publicHeadersPath: "include",
            cSettings: upstreamEngine ? [.define("WEFT_UPSTREAM_ENGINE")] : [],
            linkerSettings: [
                .unsafeFlags(["-F", engineFrameworks, "-Xlinker", "-needed_framework", "-Xlinker", engineName]),
                .linkedFramework("AppKit"),
            ]
        ),
        // Dock tile plug-in: keeps the icon picked in Settings after Weft quits.
        .target(
            name: "WeftDockTile",
            path: "Sources/WeftDockTile",
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        // The browser itself: AppKit window, SwiftUI sidebar and command bar.
        .executableTarget(
            name: "Weft",
            dependencies: ["WeftCEF", .product(name: "WeftCore", package: "WeftCore")],
            path: "Sources/Weft",
            swiftSettings: (upstreamEngine ? [.unsafeFlags(["-Xcc", "-DWEFT_UPSTREAM_ENGINE"])] : []) + [.unsafeFlags(["-F", sparkleRoot]), .unsafeFlags(["-Onone"], .when(configuration: .debug))],
            linkerSettings: [.unsafeFlags(["-F", sparkleRoot, "-framework", "Sparkle",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
