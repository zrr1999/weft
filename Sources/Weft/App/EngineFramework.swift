import Foundation

/// A source build ships Weft Framework. The prebuilt Cra engine keeps its original bundle name.
enum EngineFramework {
    static let names = ["Weft Framework", "Cra Framework"]

    /// The framework bundle.
    static var bundleURL: URL? {
        guard let frameworks = Bundle.main.privateFrameworksURL else { return nil }
        return names.lazy.map { frameworks.appendingPathComponent("\($0).framework") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The framework's binary.
    static var binaryURL: URL? {
        guard let bundle = bundleURL else { return nil }
        return bundle.appendingPathComponent(bundle.deletingPathExtension().lastPathComponent)
    }
}
