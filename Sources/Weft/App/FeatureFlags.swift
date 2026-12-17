import Foundation

/// Scenario overrides for an isolated app. Unknown keys and values keep the defaults.
struct FeatureFlags {
    /// Live resizes the page throughout the slide (#613). Frozen sizes it once (#317).
    var sidebarSlide: SidebarSlidePages = .arcs

    init(parsing spec: String) {
        for pair in spec.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2, kv[0] == "sidebarSlide", let mode = SidebarSlidePages(rawValue: String(kv[1])) {
                sidebarSlide = mode
            }
        }
    }

    static let current = FeatureFlags(parsing: ProcessInfo.processInfo.environment["WEFT_FLAGS"] ?? "")
}
