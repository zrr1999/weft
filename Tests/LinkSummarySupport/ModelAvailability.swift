@MainActor final class TidyTabsService {
    static let shared = TidyTabsService()
    static let fakeModel = false
    let modelAvailable = true
    var currentModelAvailable: Bool { modelAvailable }
}
enum WeftLog { static func note(_ message: String) {} }
