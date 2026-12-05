import Foundation

extension FileManager {
    /// The app and share extension receive the same group from their signed build configuration.
    var weftShareInbox: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "WeftAppGroup") as? String, !group.isEmpty else { return nil }
        return containerURL(forSecurityApplicationGroupIdentifier: group)
    }
}
