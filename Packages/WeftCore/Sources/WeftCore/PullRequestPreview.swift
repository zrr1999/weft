import Foundation

extension LiveFolderPluginSnapshot {
    /// All snapshots must come from the same GitHub profile. Without a version a result
    /// belongs only to its original list, even when the PR URL survives a refresh.
    public mutating func reusePullRequestStatuses(from snapshots: [Self], profile: String) {
        var cached: [PullRequestKey: PullRequestRowStatus] = [:]
        for snapshot in snapshots {
            for item in snapshot.items {
                guard let status = item.rowStatus else { continue }
                let key = PullRequestKey(item, profile: profile)
                guard key.isVersioned else { continue }
                if let saved = cached[key], (saved.lastAttempt ?? .distantPast) >= (status.lastAttempt ?? .distantPast) { continue }
                cached[key] = status
            }
        }
        for index in items.indices {
            items[index].rowStatus = cached[PullRequestKey(items[index], profile: profile)]
        }
    }
}

public enum PullRequestPreview {
    public struct Label: Equatable {
        public var name: String
        public var color: RGB?
        public var textColor: RGB? { color.map { PullRequestPreview.labelTextColor($0) } }
    }
    public struct Checks: Equatable {
        public enum State { case passed, failed, pending, skipped }
        public var state: State
        public var passed: Int
        public var total: Int
    }
    public struct Card: Equatable {
        public var repo: String
        public var number: String
        public var title: String
        public var author: String?
        public var draft: Bool
        public var age: String?
        public var conflicts: Bool
        public var hasStaleValues: Bool
        public var reservesChecksSlot: Bool
        public var checks: Checks?
        public var failing: [String]
        public var extraFailing: Int
        public var commentCount: Int?
        public var tasks: LiveFolderPluginItem.Details.Tasks?
        public var labels: [Label]
        public var extraLabels: Int
        public var showsStatusRow: Bool {
            reservesChecksSlot || conflicts || draft || commentCount != nil || tasks != nil
        }
    }

    public static func card(item: LiveFolderPluginItem, now: Date) -> Card {
        let status = item.rowStatus
        let identity = PullRequestKey.identity(for: item.url)?.components(separatedBy: " #") ?? []
        let labels = item.details?.labels ?? []
        var card = Card(repo: identity.first ?? "", number: identity.last ?? "", title: item.title,
                        author: item.subtitle.flatMap { $0.isEmpty ? nil : $0 }, draft: item.details?.draft == true,
                        age: item.updatedAt.map { age(seconds: max(0, now.timeIntervalSince($0))) },
                        conflicts: status?.conflicts == true, hasStaleValues: status?.hasStaleValues == true,
                        reservesChecksSlot: status == nil, failing: [], extraFailing: 0,
                        commentCount: item.details?.commentCount.flatMap { $0 > 0 ? $0 : nil }, tasks: item.details?.tasks,
                        labels: labels.prefix(3).map { Label(name: $0.name, color: rgb($0.color)) },
                        extraLabels: max(0, labels.count - 3))
        if let checks = status?.checks {
            let done = checks.passed + checks.skipped
            let total = done + checks.failed + checks.pending
            if total > 0 {
                card.reservesChecksSlot = true
                card.checks = Checks(state: checks.failed > 0 ? .failed : checks.pending > 0 ? .pending : checks.passed > 0 ? .passed : .skipped,
                                     passed: done, total: total)
            }
            if checks.failed > 0 {
                card.failing = Array((status?.failureNames ?? checks.failing).prefix(min(3, checks.failed)))
                card.extraFailing = card.failing.isEmpty ? 0 : max(0, checks.failed - card.failing.count)
            }
        }
        return card
    }

    private static func rgb(_ hex: String?) -> RGB? {
        guard let hex else { return nil }
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.allSatisfy(\.isHexDigit), let color = HexColor.components(digits) else { return nil }
        return RGB(color.r, color.g, color.b)
    }

    private static func labelTextColor(_ color: RGB) -> RGB {
        func luminance(_ c: RGB) -> Double {
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
        }
        let target = 4.5 * (luminance(RGB(25 / 255, 24 / 255, 23 / 255)) + 0.05) - 0.05
        guard luminance(color) < target else { return color }
        let (h, s, l) = SpaceTheme.hsl(color)
        let hue = SpaceTheme.rgb(h: h, s: 1, v: 1)
        func at(_ lightness: Double) -> RGB {
            let chroma = (1 - abs(2 * lightness - 1)) * s, m = lightness - chroma / 2
            return RGB(m + hue.0 * chroma, m + hue.1 * chroma, m + hue.2 * chroma)
        }
        var low = l, high = 1.0
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if luminance(at(middle)) < target { low = middle } else { high = middle }
        }
        return at(high)
    }

    private static func age(seconds: TimeInterval) -> String {
        if seconds < 60 { return String(localized: "just now") }
        if seconds >= 86400 && seconds < 172800 { return String(localized: "yesterday") }
        let units: [(TimeInterval, Calendar.Component)] = [(31536000, .year), (2592000, .month), (604800, .weekOfMonth),
                                                           (86400, .day), (3600, .hour), (60, .minute)]
        let (duration, unit) = units.first { seconds >= $0.0 }!
        var components = DateComponents()
        components.setValue(-Int(seconds / duration), for: unit)
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = .weftInterface
        return formatter.localizedString(from: components)
    }
}
