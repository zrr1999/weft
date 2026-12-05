import Foundation

/// The Chromium framework in Weft.app/Contents/Frameworks, whichever engine Weft is built on: CEF's ("Chromium
/// Embedded Framework") or Chrome's own with Weft's branding ("Weft Framework", docs/chromium-engine.md).
enum EngineFramework {
    static let names = ["Weft Framework", "Cra Framework", "Chromium Embedded Framework"]

    /// The framework bundle.
    static var bundleURL: URL? {
        guard let frameworks = Bundle.main.privateFrameworksURL else { return nil }
        return names.lazy.map { frameworks.appendingPathComponent("\($0).framework") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Built on Chrome's own framework (the engine), not on CEF.
    static let isChromiumEngine: Bool = bundleURL.map { $0.deletingPathExtension().lastPathComponent != "Chromium Embedded Framework" } ?? false

    /// The framework's binary.
    static var binaryURL: URL? {
        guard let bundle = bundleURL else { return nil }
        return bundle.appendingPathComponent(bundle.deletingPathExtension().lastPathComponent)
    }
}
