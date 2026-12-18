import Foundation

enum EngineFramework {
    static var bundleURL: URL? {
        Bundle.main.privateFrameworksURL?.appendingPathComponent("Weft Framework.framework", isDirectory: true)
    }

    static var binaryURL: URL? {
        bundleURL?.appendingPathComponent("Weft Framework")
    }
}
