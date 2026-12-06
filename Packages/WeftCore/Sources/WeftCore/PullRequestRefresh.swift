import Foundation

/// A list and a manually selected PR have the same lifetime. Hover never promotes a row.
public enum PullRequestDemand {
    case off, list, active, inactive

    public enum Plan { case keep, join, fetch }
    public var interval: TimeInterval { self == .inactive ? 3600 : 300 }

    public func plan(lastAttempt: Date?, now: Date, inFlight: Bool) -> Plan {
        if self == .off { return .keep }
        if inFlight { return .join }
        guard let lastAttempt, lastAttempt <= now else { return .fetch }
        return now.timeIntervalSince(lastAttempt) >= interval ? .fetch : .keep
    }
}

public struct PullRequestKey: Hashable {
    private enum Version: Hashable { case head(String), updated(Date), unversioned(UUID?) }
    private let profile: String
    private let identity: String
    private let version: Version

    public static func identity(for url: String) -> String? {
        guard let u = URLComponents(string: url), u.scheme == "https", u.host?.lowercased() == "github.com",
              u.user == nil, u.password == nil, u.port == nil else { return nil }
        let parts = u.path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 5, !parts[1].isEmpty, !parts[2].isEmpty, parts[3] == "pull",
              !parts[4].isEmpty, parts[4].allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return "\(parts[1])/\(parts[2]) #\(parts[4])"
    }

    public init(_ item: LiveFolderPluginItem, profile: String, folder: UUID? = nil) {
        self.profile = profile
        identity = Self.identity(for: item.url)?.lowercased() ?? item.url
        if let sha = item.revision { version = .head(sha) }
        else if let date = item.updatedAt { version = .updated(date) }
        else { version = .unversioned(folder) }
    }

    public var isVersioned: Bool {
        if case .unversioned = version { return false }
        return true
    }
}

/// A changed head invalidates both fields. An unreadable response invalidates neither.
public enum PullRequestUpdate {
    case status(PullRequestRowStatus)
    case failureNames(PullRequestChecks?)
    case headChanged

    public init(resource: PullRequestRequests.Ticket.Resource, data: Data?) {
        struct Response: Decodable {
            let status: PullRequestRowStatus
            let headChanged: Bool
            enum CodingKeys: CodingKey { case headChanged }
            init(from decoder: Decoder) throws {
                status = try PullRequestRowStatus(from: decoder)
                let c = try decoder.container(keyedBy: CodingKeys.self)
                headChanged = (try? c.decode(Bool.self, forKey: .headChanged)) == true
            }
        }
        let reply = data.flatMap { try? JSONDecoder().decode(Response.self, from: $0) }
        if reply?.headChanged == true { self = .headChanged }
        else if resource == .failureNames { self = .failureNames(reply?.status.checks) }
        else { self = .status(reply?.status ?? .init()) }
    }
}

/// One pool for all windows, including the optional request for failed job names.
public struct PullRequestRequests {
    public struct Ticket: Equatable {
        public enum Resource { case status, failureNames }
        public let resource: Resource
        fileprivate let key: PullRequestKey
        fileprivate let id = UUID()
    }

    private var pending: [PullRequestKey: Ticket] = [:]

    public init() {}

    public var hasCapacity: Bool { pending.count < 3 }

    public mutating func begin(_ key: PullRequestKey, status: PullRequestRowStatus?, demand: PullRequestDemand,
                               now: Date, hover: Bool) -> Ticket? {
        let resource: Ticket.Resource
        switch demand.plan(lastAttempt: status?.lastAttempt, now: now, inFlight: pending[key] != nil) {
        case .join: return nil
        case .fetch: resource = .status
        case .keep:
            guard demand != .off, hover, status?.needsFailureNames == true else { return nil }
            resource = .failureNames
        }
        guard hasCapacity else { return nil }
        let ticket = Ticket(resource: resource, key: key)
        pending[key] = ticket
        return ticket
    }

    public mutating func finish(_ ticket: Ticket) -> Bool {
        guard pending[ticket.key] == ticket else { return false }
        pending[ticket.key] = nil
        return true
    }
}
