import Foundation

/// The space a Little Window's "Open in <space>" (⌘O) names.
///
/// Until a space is picked it is the focused space of the browser window used last, as in Arc's
/// Little Arc (Arc 1.171, #92). A space picked in the Little Window (its command bar's "Switch
/// to <space>") stays, whatever the browser window switches to (#316). The pick is that window's
/// only: the next Little Window follows the window used last again, so a link from another app
/// doesn't open in a space, and with that space's sign-ins, picked earlier. Air Traffic Control
/// sets a Little Window's space for good. A Little Window that names its space when it opens
/// (weft://open, an Air Traffic Control route, #168 #258) keeps that one.
public struct LittleWindowTarget: Equatable, Sendable {
    /// This window's own space: the one it opened on or the one picked in it; nil follows.
    public private(set) var picked: UUID?

    public init(requested: UUID? = nil) { picked = requested }

    /// A space picked in this Little Window: it stays here.
    public mutating func pick(_ id: UUID) { picked = id }

    /// Drops the pick when its space is gone, so the window follows again.
    public mutating func forget(exists: (UUID) -> Bool) {
        if let p = picked, !exists(p) { picked = nil }
    }

    public func space(lastUsed: UUID) -> UUID { picked ?? lastUsed }

    /// "Open in" looks at the pages in the destination space, including the current page of a pin
    /// that has left its home. Prefer the selected copy, then the first one in sidebar order.
    public static func existingTab(for url: String, in tabs: [SidebarItem], selected: UUID?) -> UUID? {
        guard let address = URLComponents(string: url), address.scheme == "https" || address.scheme == "http",
              address.host != nil else { return nil }
        let current = selected.flatMap { id in tabs.first { $0.id == id }?.tab }
        func preferred(_ matches: (String) -> Bool) -> UUID? {
            if let current, matches(current.url) { return selected }
            return tabs.first { item in item.tab.map { matches($0.url) } ?? false }?.id
        }
        if let exact = preferred({ $0 == url }) { return exact }

        // A link to a PR as a whole can return to a review in Files changed or Commits.
        // A link to a particular view, filter or comment needs its own exact destination.
        guard address.query == nil, address.fragment == nil, address.percentEncodedPath.split(separator: "/").count == 4,
              let pr = PullRequestPreview.identity(for: url)?.lowercased() else { return nil }
        return preferred { PullRequestPreview.identity(for: $0)?.lowercased() == pr }
    }
}
