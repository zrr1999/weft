import Foundation

public struct PullRequestChecks: Codable, Equatable {
    public var passed: Int
    public var failed: Int
    public var pending: Int
    public var skipped: Int
    public var failing: [String]
    /// The most a count may be; GitHub's checks page lists far fewer jobs.
    public static let maxCount = 100_000

    public init(passed: Int = 0, failed: Int = 0, pending: Int = 0, skipped: Int = 0, failing: [String] = []) {
        self.passed = passed; self.failed = failed; self.pending = pending; self.skipped = skipped; self.failing = failing
    }

    private enum CodingKeys: String, CodingKey { case passed, failed, pending, skipped, failing }
    /// A plugin's answer: a count below zero or above `maxCount` is refused, so the card's sums can't overflow.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func count(_ key: CodingKeys) throws -> Int {
            let value = try c.decode(Int.self, forKey: key)
            guard (0...Self.maxCount).contains(value) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "Check count out of range")
            }
            return value
        }
        passed = try count(.passed); failed = try count(.failed); pending = try count(.pending); skipped = try count(.skipped)
        failing = try c.decode([String].self, forKey: .failing)
    }
}

/// The two independent parts of a GitHub PR's sidebar subtitle.
public struct PullRequestRowStatus: Codable, Equatable {
    public var conflicts: Bool?
    public var checks: PullRequestChecks?
    /// Stamped by the browser when the row request finishes, independently of the folder list.
    public var fetchedAt: Date?

    public init(conflicts: Bool? = nil, checks: PullRequestChecks? = nil) {
        self.conflicts = conflicts
        self.checks = checks
    }

    private enum CodingKeys: String, CodingKey { case conflicts, checks, fetchedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        conflicts = try? c.decode(Bool.self, forKey: .conflicts)
        checks = try? c.decode(PullRequestChecks.self, forKey: .checks)
        fetchedAt = try? c.decode(Date.self, forKey: .fetchedAt)
    }

    /// The GitHub list and the PR selected in the active window share this interval.
    static let refreshInterval: TimeInterval = 5 * 60

    public func isRefreshDue(now: Date, active: Bool) -> Bool {
        guard let fetchedAt, fetchedAt <= now else { return true }
        return now.timeIntervalSince(fetchedAt) >= (active ? Self.refreshInterval : 60 * 60)
    }

    public enum Indicator { case blocked, pending, passed, skipped }

    /// A merge conflict takes precedence even when every check passed.
    public var indicator: Indicator? {
        if conflicts == true { return .blocked }
        guard let checks else { return nil }
        if checks.failed > 0 { return .blocked }
        if checks.pending > 0 { return .pending }
        if checks.passed > 0 { return .passed }
        return checks.skipped > 0 ? .skipped : nil
    }

    public var summary: String? { summary(compact: false) }

    public func summary(compact: Bool) -> String? {
        var parts: [String] = []
        if conflicts == true { parts.append(String(localized: "Conflicts")) }
        if let checks {
            if compact && (checks.failed > 0 || checks.pending > 0) {
                let counts = [checks.failed > 0 ? "×\(checks.failed)" : nil,
                              checks.pending > 0 ? "◷\(checks.pending)" : nil].compactMap { $0 }
                parts.append((["CI"] + counts).joined(separator: " "))
            } else {
                if checks.failed > 0 { parts.append(String(localized: "CI \(checks.failed) failed")) }
                if checks.pending > 0 {
                    parts.append(checks.failed > 0 ? String(localized: "\(checks.pending) pending") : String(localized: "CI \(checks.pending) pending"))
                }
                if checks.failed == 0 && checks.pending == 0 {
                    if checks.passed > 0 { parts.append(String(localized: "CI passed")) }
                    else if checks.skipped > 0 { parts.append(String(localized: "CI skipped")) }
                }
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
