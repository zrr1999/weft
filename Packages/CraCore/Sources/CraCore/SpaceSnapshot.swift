import Foundation

public extension WindowPrefs {
    /// Prefer the window in use for the Space it shows; another open Space has its own window's selection.
    func recoverySelections(for spaces: [UUID], preferred: UUID) -> [UUID: UUID] {
        let regular = windows.filter { !$0.isIncognito }
        let current = regular.first { $0.id == preferred }
        var selections: [UUID: UUID] = [:]
        for id in spaces {
            if current?.focusedSpaceID == id { selections[id] = current?.selectedTabPerSpace[id] }
            else if let showing = regular.first(where: { $0.focusedSpaceID == id }) { selections[id] = showing.selectedTabPerSpace[id] }
            else { selections[id] = current?.selectedTabPerSpace[id] ?? regular.lazy.compactMap { $0.selectedTabPerSpace[id] }.first }
        }
        return selections
    }
}

/// The three ordered sidebar trees of one regular Space. A version keeps what was visible in a
/// live folder, so restoring it cannot start its plugin or replace yesterday's rows on refresh.
public struct SpaceSnapshot: Codable, Equatable {
    public static let versionsPerSpace = 48
    public static let retention: TimeInterval = 7 * 24 * 3600

    public private(set) var space: Space
    public private(set) var items: [SidebarItem]
    public private(set) var selection: UUID?

    public init?(space: Space, selection: UUID?, item: (UUID) -> SidebarItem?) {
        guard space.standaloneWindowID == nil,
              let favorites = item(space.favoritesContainerID)?.container,
              favorites == .favorites(spaceID: space.id) || favorites == .favorites(spaceID: ContainerKind.sharedFavoritesSpaceID),
              item(space.pinnedContainerID)?.container == .pinned(spaceID: space.id),
              item(space.todayContainerID)?.container == .today(spaceID: space.id) else { return nil }
        self.space = space
        // sidebar.json writes ISO dates to whole seconds. A relaunch leaves an unchanged version identical.
        self.space.createdAt = Date(timeIntervalSince1970: floor(space.createdAt.timeIntervalSince1970))
        self.selection = nil
        items = []
        var visited = Set<UUID>()
        var pending: [(UUID, UUID?)] = [(space.todayContainerID, nil), (space.pinnedContainerID, nil), (space.favoritesContainerID, nil)]
        while let (id, parent) = pending.popLast() {
            guard visited.insert(id).inserted, var row = item(id), row.id == id, row.parentID == parent,
                  parent == nil || row.container == nil else { return nil }
            row.createdAt = Date(timeIntervalSince1970: floor(row.createdAt.timeIntervalSince1970))
            row.liveFolder = nil
            if var tab = row.tab {
                tab.timeLastActiveAt = nil
                tab.liveItemURL = nil
                tab.liveSubtitle = nil
                tab.liveGoneAt = nil
                row.data = .tab(tab)
                if id == selection { self.selection = id }
            } else if var split = row.split {
                split.timeLastActiveAt = nil
                row.data = .split(split)
            }
            items.append(row)
            pending.append(contentsOf: row.children.reversed().map { ($0, id) })
        }
    }

    public struct Preview {
        public struct Row {
            public let item: SidebarItem
            /// Indentation within its section. A direct child of a container sits at the leading edge.
            public let depth: Int
        }

        public fileprivate(set) var rows: [Row] = []
        public fileprivate(set) var tabCount = 0
        public fileprivate(set) var splitCount = 0
    }

    public var preview: Preview {
        var preview = Preview()
        var childDepth: [UUID: Int] = [:]
        for item in items {
            if item.container != nil && item.children.isEmpty { continue }
            let depth = item.parentID.flatMap { childDepth[$0] } ?? 0
            if !item.children.isEmpty { childDepth[item.id] = item.container == nil ? depth + 1 : 0 }
            preview.rows.append(.init(item: item, depth: depth))
            if item.isTab { preview.tabCount += 1 }
            if item.isSplit { preview.splitCount += 1 }
        }
        return preview
    }

    public struct Restored {
        public let space: Space
        public let items: [SidebarItem]
        public let selection: UUID?
    }

    /// A new Space has its own item IDs, including links between panes and tabs. With shared Favorites,
    /// historical tiles go in a pinned folder of the copy, leaving the profile's current tiles alone.
    public func restored(at now: Date, title: String, sharedFavorites: UUID?, favoritesTitle: String) -> Restored? {
        var originals: [UUID: SidebarItem] = [:]
        for row in items {
            guard originals.updateValue(row, forKey: row.id) == nil else { return nil }
        }
        guard let tree = SpaceSnapshot(space: space, selection: selection, item: { originals[$0] }) else { return nil }
        let ids = Dictionary(uniqueKeysWithValues: tree.items.map { ($0.id, UUID()) })
        let sid = UUID(), fav = ids[space.favoritesContainerID]!, pinned = ids[space.pinnedContainerID]!
        var copy = space
        copy.id = sid
        copy.title = title
        copy.createdAt = now
        copy.favoritesContainerID = sharedFavorites ?? fav
        copy.pinnedContainerID = pinned
        copy.todayContainerID = ids[space.todayContainerID]!
        let hasHistoricalFavorites = originals[space.favoritesContainerID]?.children.isEmpty == false
        let restoredItems = tree.items.compactMap { original -> SidebarItem? in
            var row = original
            row.id = ids[original.id]!
            row.parentID = original.parentID.flatMap { ids[$0] }
            row.children = original.children.compactMap { ids[$0] }
            switch original.data {
            case .container(.favorites):
                if sharedFavorites != nil {
                    guard hasHistoricalFavorites else { return nil }
                    row.data = .folder
                    row.title = favoritesTitle
                    row.parentID = pinned
                } else {
                    row.data = .container(.favorites(spaceID: sid))
                }
            case .container(.pinned):
                row.data = .container(.pinned(spaceID: sid))
                if sharedFavorites != nil, hasHistoricalFavorites { row.children.insert(fav, at: 0) }
            case .container(.today):
                row.data = .container(.today(spaceID: sid))
            case .tab(var tab):
                tab.referrerID = tab.referrerID.flatMap { ids[$0] }
                tab.activeTabBeforeCreationID = tab.activeTabBeforeCreationID.flatMap { ids[$0] }
                // Give a recovered Today tab a full auto-archive interval to be read again.
                tab.timeLastActiveAt = now
                row.data = .tab(tab)
            case .split(var split):
                split.focusTabID = split.focusTabID.flatMap { original.children.contains($0) ? ids[$0] : nil }
                split.widthFactors = Dictionary(uniqueKeysWithValues: original.children.compactMap { child in
                    split.widthFactors[child].map { (ids[child]!, $0) }
                })
                row.data = .split(split)
            case .folder: break
            }
            return row
        }
        return Restored(space: copy, items: restoredItems, selection: tree.selection.flatMap { ids[$0] })
    }
}
