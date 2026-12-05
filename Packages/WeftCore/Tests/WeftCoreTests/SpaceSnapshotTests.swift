import WeftCore
import Foundation
import Testing

struct SpaceSnapshotTests {
    @Test func previewKeepsSidebarOrderAndShowsOnlySectionsWithContents() throws {
        let doc = SidebarDocument.fresh(), space = doc.spaces[0]
        var items = Dictionary(uniqueKeysWithValues: doc.items.map { ($0.id, $0) })
        let empty = try #require(SpaceSnapshot(space: space, selection: nil, item: { items[$0] }))
        #expect(empty.preview.rows.isEmpty)
        var split = SidebarItem.split(parent: space.pinnedContainerID)
        let left = SidebarItem.tab("https://example.org/left", parent: split.id)
        let right = SidebarItem.tab("https://example.org/right", parent: split.id)
        let folder = SidebarItem.folder("Read later", parent: space.pinnedContainerID)
        split.children = [left.id, right.id]
        for row in [split, left, right, folder] { items[row.id] = row }
        items[space.pinnedContainerID]?.children = [folder.id, split.id]
        let saved = try #require(SpaceSnapshot(space: space, selection: right.id, item: { items[$0] }))
        let preview = saved.preview
        #expect(preview.rows.map(\.item.id) == [space.pinnedContainerID, folder.id, split.id, left.id, right.id])
        #expect(preview.rows.map(\.depth) == [0, 0, 0, 1, 1])
        #expect(preview.tabCount == 2 && preview.splitCount == 1)
    }

    @Test func eachVisibleSpaceUsesTheSelectionOfTheWindowShowingIt() {
        let home = UUID(), work = UUID(), a = UUID(), b = UUID()
        let first = WindowSession(focusedSpaceID: home, selectedTabPerSpace: [home: a, work: a])
        var second = WindowSession(focusedSpaceID: work, selectedTabPerSpace: [work: b])
        var prefs = WindowPrefs()
        prefs.windows = [first, second]
        #expect(prefs.recoverySelections(for: [home, work], preferred: first.id) == [home: a, work: b])
        second.selectedTabPerSpace.removeAll()
        prefs.windows = [first, second]
        #expect(prefs.recoverySelections(for: [home, work], preferred: second.id) == [home: a])
    }

    @Test func restoringRekeysTheWholeTreeAndPreservesPaneRelationships() throws {
        let doc = SidebarDocument.fresh(), space = doc.spaces[0]
        var rows = Dictionary(uniqueKeysWithValues: doc.items.map { ($0.id, $0) })
        var folder = SidebarItem.folder("Reading", parent: space.pinnedContainerID)
        folder.liveFolder = LiveFolderData()
        var split = SidebarItem.split(parent: folder.id)
        let a = SidebarItem.tab("https://example.org/left", parent: split.id)
        var b = SidebarItem.tab("https://example.org/right", parent: split.id)
        var tab = try #require(b.tab)
        tab.referrerID = a.id
        tab.activeTabBeforeCreationID = UUID()
        b.data = .tab(tab)
        var panes = SplitData()
        panes.widthFactors = [a.id: 0.35, b.id: 0.65]
        panes.focusTabID = b.id
        panes.orientation = .vertical
        split.children = [a.id, b.id]
        split.data = .split(panes)
        folder.children = [split.id]
        let favorite = SidebarItem.tab("https://example.org/favorite", parent: space.favoritesContainerID)
        let today = SidebarItem.tab("https://example.org/today", parent: space.todayContainerID)
        for row in [folder, split, a, b, favorite, today] { rows[row.id] = row }
        rows[space.favoritesContainerID]?.children = [favorite.id]
        rows[space.pinnedContainerID]?.children = [folder.id]
        rows[space.todayContainerID]?.children = [today.id]
        let saved = try #require(SpaceSnapshot(space: space, selection: b.id, item: { rows[$0] }))
        #expect(saved.items.allSatisfy { $0.liveFolder == nil })
        let now = Date(timeIntervalSince1970: 9_000_000)
        let regular = try #require(saved.restored(at: now, title: "Copy", sharedFavorites: nil, favoritesTitle: "Old Favorites"))
        let shared = UUID()
        let second = try #require(saved.restored(at: now, title: "Another", sharedFavorites: shared, favoritesTitle: "Old Favorites"))
        #expect(Set(regular.items.map(\.id)).isDisjoint(with: rows.keys))
        #expect(Set(regular.items.map(\.id)).isDisjoint(with: second.items.map(\.id)))
        #expect(regular.space.id != space.id && regular.space.id != second.space.id)
        for copy in [regular, second] {
            let byID = Dictionary(uniqueKeysWithValues: copy.items.map { ($0.id, $0) })
            let split = try #require(copy.items.first { $0.isSplit })
            let left = split.children[0], right = split.children[1]
            #expect(split.split?.widthFactors == [left: 0.35, right: 0.65])
            #expect(split.split?.focusTabID == right && copy.selection == right)
            #expect(split.split?.orientation == .vertical)
            #expect(byID[right]?.tab?.referrerID == left)
            #expect(byID[right]?.tab?.activeTabBeforeCreationID == nil)
            #expect(byID[split.parentID!]?.title == "Reading")
            let todayID = try #require(byID[copy.space.todayContainerID]?.children.first)
            #expect(byID[todayID]?.tab?.timeLastActiveAt == now)
        }
        let oldFavorites = try #require(second.items.first { $0.title == "Old Favorites" })
        #expect(oldFavorites.isFolder && oldFavorites.parentID == second.space.pinnedContainerID)
        #expect(second.items.first { $0.id == second.space.pinnedContainerID }?.children.first == oldFavorites.id)
        #expect(second.space.favoritesContainerID == shared && !second.items.contains { $0.id == shared })
        #expect(regular.items.first { $0.id == regular.space.favoritesContainerID }?.children.count == 1)
    }

    @Test func standaloneOrInconsistentTreesCannotBecomeRecoveryVersions() {
        let doc = SidebarDocument.fresh()
        var space = doc.spaces[0], rows = Dictionary(uniqueKeysWithValues: doc.items.map { ($0.id, $0) })
        space.standaloneWindowID = UUID()
        #expect(SpaceSnapshot(space: space, selection: nil, item: { rows[$0] }) == nil)
        space.standaloneWindowID = nil
        rows[space.pinnedContainerID]?.children = [space.todayContainerID]
        #expect(SpaceSnapshot(space: space, selection: nil, item: { rows[$0] }) == nil)
        rows[space.pinnedContainerID]?.children = [UUID()]
        #expect(SpaceSnapshot(space: space, selection: nil, item: { rows[$0] }) == nil)
    }
}
