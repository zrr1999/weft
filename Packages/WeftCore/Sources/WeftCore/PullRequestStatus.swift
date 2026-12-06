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

/// Both fields are read in one pass, but either can fail without invalidating the other.
public struct PullRequestRowStatus: Codable, Equatable {
    public private(set) var conflicts: Bool?
    public private(set) var checks: PullRequestChecks?
    public private(set) var conflictsAt: Date?
    public private(set) var checksAt: Date?
    public private(set) var failedAt: Date?
    /// Hover detail lasts only until the next rollup. An empty array records an unsuccessful lookup.
    public private(set) var failureNames: [String]?

    public init(conflicts: Bool? = nil, checks: PullRequestChecks? = nil) {
        self.conflicts = conflicts
        self.checks = checks
    }

    private enum CodingKeys: String, CodingKey { case conflicts, checks, conflictsAt, checksAt, failedAt }
    private enum Legacy: String, CodingKey { case fetchedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        conflicts = try? c.decode(Bool.self, forKey: .conflicts)
        checks = try? c.decode(PullRequestChecks.self, forKey: .checks)
        let legacy = try? decoder.container(keyedBy: Legacy.self).decode(Date.self, forKey: .fetchedAt)
        if conflicts != nil { conflictsAt = (try? c.decode(Date.self, forKey: .conflictsAt)) ?? legacy }
        if checks != nil { checksAt = (try? c.decode(Date.self, forKey: .checksAt)) ?? legacy }
        failedAt = try? c.decode(Date.self, forKey: .failedAt)
    }

    public var lastAttempt: Date? { failedAt ?? checksAt ?? conflictsAt }

    public var hasStaleValues: Bool {
        guard let failedAt else { return false }
        return (conflicts == true && conflictsAt != failedAt) || (checks != nil && checksAt != failedAt)
    }

    public mutating func update(_ reply: Self, at now: Date) {
        if let conflicts = reply.conflicts {
            self.conflicts = conflicts
            conflictsAt = now
        }
        if let checks = reply.checks {
            self.checks = checks
            checksAt = now
            failureNames = nil
        }
        failedAt = reply.conflicts == nil || reply.checks == nil ? now : nil
    }

    var needsFailureNames: Bool {
        guard let checks, checks.failed > 0, checks.failing.isEmpty, failureNames == nil else { return false }
        return checksAt == lastAttempt
    }

    public mutating func addFailureNames(_ details: PullRequestChecks?) {
        guard needsFailureNames else { return }
        failureNames = details?.failed == checks?.failed ? details?.failing : []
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
        if !parts.isEmpty && hasStaleValues { parts.append(String(localized: "Last known")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
