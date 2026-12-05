// swift-tools-version:5.10
import PackageDescription
import Foundation

// CEF (Chromium Embedded Framework) lives in vendor/cef, fetched by
// scripts/fetch-cef.sh, with its C++ wrapper built by CMake into
// vendor/cef/build/libcef_dll_wrapper. WEFT_CEF_DIR can point to a local arm64 distribution.
let cefRoot = Context.environment["WEFT_CEF_DIR"] ?? "\(Context.packageDirectory)/vendor/cef"

// Same flags CEF uses for its own wrapper (vendor/cef/cmake/cef_variables.cmake),
// so the ABI of the wrapper classes matches.
let cefCXXFlags: [String] = [
    "-fno-exceptions", "-fno-rtti", "-fno-threadsafe-statics",
    "-fobjc-call-cxx-cdtors", "-fno-strict-aliasing",
    "-Wno-unused-parameter", "-Wno-deprecated-declarations",
    "-I", cefRoot,
]

let cefLinkerFlags: [String] = [
    "-L\(cefRoot)/build/libcef_dll_wrapper",
]

// Weft builds on Chrome's own framework (docs/chromium-engine.md; WEFT_ENGINE=cef builds on CEF instead): WeftCEF is
// then only its header, implemented inside the framework, which WEFT_ENGINE_FRAMEWORKS holds (vendor/engine from
// scripts/fetch-engine.sh by default, or the Weft.app/Contents/Frameworks of a scripts/build-chromium.sh build).
// No WeftHelper: Chrome's own helpers come with the framework.
let chromiumEngine = Context.environment["WEFT_ENGINE"] != "cef"
let engineFrameworks = Context.environment["WEFT_ENGINE_FRAMEWORKS"] ?? "\(Context.packageDirectory)/vendor/engine"

// The upstream binary predates the Weft bridge names. A source-built framework exports them directly.
let upstreamEngine = chromiumEngine && !FileManager.default.fileExists(atPath: "\(engineFrameworks)/Weft Framework.framework")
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
    ] + (chromiumEngine ? [] : [.executable(name: "WeftHelper", targets: ["WeftHelper"])]) + [
        .executable(name: "WeftPluginHost", targets: ["WeftPluginHost"]),
        // Loaded by the Dock, not by Weft; scripts/build.sh wraps it in
        // Weft.app/Contents/PlugIns/WeftDockTile.docktileplugin.
        .library(name: "WeftDockTile", type: .dynamic, targets: ["WeftDockTile"]),
    ],
    // Models and decisions that need no AppKit or CEF, with tests that run without vendor/cef.
    dependencies: [.package(path: "Packages/WeftCore")],
    targets: [
        .executableTarget(name: "WeftPluginHost", path: "Sources/WeftPluginHost",
                          linkerSettings: [.linkedFramework("JavaScriptCore")]),
    ] + (chromiumEngine ? [
        // The bridge lives in Chrome's framework (engine/chromium/weft/bridge.mm); this target is its header.
        .target(
            name: "WeftCEF",
            path: "Sources/WeftCEF",
            exclude: ["WeftCEF.mm", "WeftContentBlocker.h"],
            sources: ["ChromiumEngine.m"],
            publicHeadersPath: "include",
            cSettings: upstreamEngine ? [.define("WEFT_UPSTREAM_ENGINE")] : [],
            linkerSettings: [
                .unsafeFlags(["-F", engineFrameworks, "-Xlinker", "-needed_framework", "-Xlinker", engineName]),
                .linkedFramework("AppKit"),
            ]
        ),
    ] : [
        // Objective-C++ bridge between Swift and CEF.
        .target(
            name: "WeftCEF",
            path: "Sources/WeftCEF",
            exclude: ["ChromiumEngine.m"],
            publicHeadersPath: "include",
            cxxSettings: [.unsafeFlags(cefCXXFlags + ["-fobjc-arc"])],
            linkerSettings: [
                // Weft links the framework at launch, like the helpers (Sources/WeftHelper/main.cc).
                .unsafeFlags(cefLinkerFlags + ["-F", "\(cefRoot)/Release", "-Xlinker", "-needed_framework",
                                               "-Xlinker", "Chromium Embedded Framework"]),
                .linkedLibrary("cef_dll_wrapper"),
                .linkedFramework("AppKit"),
                .linkedFramework("IOSurface"),
            ]
        ),
        // Subprocess executable (renderer, GPU, utility...). Bundled five
        // times as "Weft Helper*.app" inside Weft.app/Contents/Frameworks.
        .executableTarget(
            name: "WeftHelper",
            path: "Sources/WeftHelper",
            exclude: ["ChromiumEmbeddedFramework.tbd"],
            cxxSettings: [.unsafeFlags(cefCXXFlags)],
            linkerSettings: [
                // The framework is a launch-time dependency, not a dlopen (main.cc says why).
                .unsafeFlags(cefLinkerFlags + ["-Xlinker", "-needed_library", "-Xlinker",
                    "\(Context.packageDirectory)/Sources/WeftHelper/ChromiumEmbeddedFramework.tbd"]),
                .linkedLibrary("cef_dll_wrapper"),
                .linkedFramework("AppKit"),
                .linkedFramework("IOSurface"),
            ]
        ),
    ]) + [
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
    swiftLanguageVersions: [.v5],
    cxxLanguageStandard: .cxx20
)
