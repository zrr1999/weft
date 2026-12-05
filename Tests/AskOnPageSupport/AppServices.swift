import Foundation
import Observation

@MainActor @Observable final class TidyTabsService {
    static let shared = TidyTabsService()
    static let fakeModel = ProcessInfo.processInfo.environment["WEFT_TIDY_FAKE_MODEL"] == "1"
    var modelAvailable = true
    var currentModelAvailable: Bool { modelAvailable }
}

@MainActor final class SidebarStore {}

/// What the service logged, for the checks that read it.
enum WeftLog {
    nonisolated(unsafe) static var notes: [String] = []
    static func note(_ message: String) { notes.append(message) }
}
