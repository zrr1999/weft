import Foundation

public struct LiveFolderPluginConfiguration: Codable, Equatable {
    public static func normalizedAddress(_ input: String, allowQuery: Bool = false) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, var url = URLComponents(string: text.contains("://") ? text : "https://\(text)"),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              allowQuery || url.query == nil, url.fragment == nil else { return nil }
        url.scheme = url.scheme?.lowercased()
        url.host = host.lowercased()
        if (url.scheme == "https" && url.port == 443) || (url.scheme == "http" && url.port == 80) { url.port = nil }
        if let port = url.port, !(1...65535).contains(port) { return nil }
        while url.path.hasSuffix("/") { url.path.removeLast() }
        return url.url?.absoluteString
    }

    /// Only bundled IDs changed. Third-party plugins own their identifiers.
    public static func currentID(_ id: String) -> String {
        switch id {
        case "cra.azure-devops": "weft.azure-devops"
        case "cra.github": "weft.github"
        case "cra.gitlab": "weft.gitlab"
        case "cra.jira": "weft.jira"
        case "cra.rss": "weft.rss"
        default: id
        }
    }

    public var id: String
    public var settings: [String: String]
    public var filters: [String]
    public var state: [String: String]
    public var sessionOrigins: [String]
    public var snapshot: LiveFolderPluginSnapshot?
    public var snapshotFilters: [String]?
    public var snapshotSettings: [String: String]?
    public var signIn: LiveFolderPluginSnapshot.Action?
    public var signInWarning: String?
    public var emptyText: String?
    public var failureText: String?
    public var failureURL: String?
    /// The initial name as written to the sidebar, so a later language change does not hide a feed's own title.
    public var initialFolderTitle: String?
    public var instanceLabel: String?
    public var detailLabel: String?

    public init(id: String, settings: [String: String], filters: [String],
                state: [String: String] = [:], sessionOrigins: [String]) {
        self.id = id
        self.settings = settings
        self.filters = filters
        self.state = state
        self.sessionOrigins = sessionOrigins
    }

    public func selectedOption(for group: LiveFolderPluginPresentation.OptionGroup) -> String? {
        if let value = settings[group.id], group.choices.contains(where: { $0.id == value }) {
            return value
        }
        return group.choices.first(where: { $0.enabledByDefault == true })?.id ?? group.choices.first?.id
    }
}
