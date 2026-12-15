import Foundation

/// Each property uses the same store, clocks and importer as the application.
@MainActor
enum BrowserStorePropertyTests {
    static func run(arcFixture: URL, check: (Bool, String) -> Void) throws {
        try importedSpaceOrder(check)
        try importedPinAddresses(check)
        try readableChromeProfilesAreAllOffered(check)
        autoArchiveRespectsTheWholePinnedTree(check)
        splittingPinnedPages(check)
        reopeningAfterListEdits(check)
        closingForegroundChildren(check)
        pinsKeepTheirHomeAfterClosingAway(check)
        pinnedSplitsSurviveSpaceChangesAndReload(check)
        closingTheLastTabDoesNotRestoreEarlierClosures(check)
        movedTabsAreSharedByAllWindows(check)
        try neverAutoArchiveAlsoProtectsImportedTabs(check)
        try importingRoutesDoesNotBroadenTheirMatches(in: arcFixture, check)
    }

    // https://github.com/crest-browser/Crest/issues/275
    private static func readableChromeProfilesAreAllOffered(_ check: (Bool, String) -> Void) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("weft-chrome-profiles-\(UUID())", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let names = ["Default", "Profile 1", "Profile 4", "Profile 7", "Profile 10", "Profile 21", "Work renamed"]
        var cache: [String: [String: String]] = ["Empty profile": ["name": "Empty"]]
        var expected: [String: String] = [:]
        for (i, folder) in names.enumerated() {
            let dir = root.appendingPathComponent(folder, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            // Some readable profiles are missing from the cache. A renamed profile only appears there.
            if i.isMultiple(of: 2) { cache[folder] = ["name": "Person \(i)"] }
            expected[folder] = cache[folder]?["name"] ?? folder
            try Data("{}".utf8).write(to: dir.appendingPathComponent(i.isMultiple(of: 2) ? "Preferences" : "AccountBookmarks"))
            try JSONSerialization.data(withJSONObject: ["profile": ["info_cache": cache]]).write(to: root.appendingPathComponent("Local State"))
            let found = ChromiumImporter.profiles(userData: root)
            check(found.count == expected.count && Set(found.map(\.id)) == Set(expected.keys),
                  "Chrome discovery offers every readable profile once as the profile count grows to \(i + 1)")
            check(found.allSatisfy { $0.name == expected[$0.id] }, "discovered profiles retain their displayed names")
        }
    }

    // https://github.com/crest-browser/Crest/issues/1320
    private static func neverAutoArchiveAlsoProtectsImportedTabs(_ check: (Bool, String) -> Void) throws {
        let clock = ManualScheduler()
        let store = AppComposition(clock: clock).store
        let urls = (0..<5).map { "https://imported.example/\($0)" }
        var items: [Any] = []
        for (i, url) in urls.enumerated() { items += ["t\(i)", ["data": ["tab": ["savedURL": url]]]] }
        items += ["today", ["childrenIds": urls.indices.map { "t\($0)" }]]
        let spaces: [Any] = ["home", ["title": "Imported Today", "containerIDs": ["unpinned", "today"]]]
        let sidebar = try JSONSerialization.data(withJSONObject: ["sidebar": ["containers": [["spaces": spaces, "items": items]]]])
        let result = store.apply(try ArcImporter.plan(sidebar: sidebar, archive: nil), includeArchive: false, includeSettings: false)
        guard let space = result.spaceIDs.first.flatMap(store.space) else { return check(false, "the imported space exists") }
        let ids = Set(store.children(of: space.todayContainerID).map(\.id))
        check(ids.count == urls.count, "five ordinary tabs were actually imported into Today")
        store.settings.setAutoArchive(.never, profileID: space.profileID, otherProfiles: [])
        for days in [1, 7, 30, 365] {
            clock.advance(by: Double(days) * 86400)
            store.runAutoArchive()
            check(Set(store.children(of: space.todayContainerID).map(\.id)) == ids, "imported tabs with Never survive another \(days) days")
        }
        store.settings.setAutoArchive(.after(.twelveHours), profileID: space.profileID, otherProfiles: [])
        store.runAutoArchive()
        check(store.archive.contains { ids.contains($0.id) && $0.reason == .auto }, "the same imported tabs are subject to an explicitly enabled lifetime")
        store.deleteSpace(space.id)
    }

    // https://github.com/amenophis/arbalete/commit/5a3393985bf9c988c6ea15cf9e2a1b2abaf0f611
    private static func importingRoutesDoesNotBroadenTheirMatches(in fixture: URL, _ check: (Bool, String) -> Void) throws {
        let destination = ["littleArc": ["_0": ["mostRecent": [:] as [String: String]]]]
        let url = fixture.appendingPathComponent("StorableLinkRouting.json")
        let store = AppComposition(clock: ManualScheduler()).store
        let components = ["calendar", "personal", "events"]
        var misrouted: [String] = []
        for count in 1...components.count {
            for start in components.indices {
                let tokens = (0..<count).map { components[(start + $0) % components.count] }
                let conditions = tokens.map { ["componentType": ["urlMatch": ["_0": ["contains": [:]], "_1": $0] as [String: Any]]] }
                let rule: [String: Any] = ["sourceComponents": conditions, "destination": destination]
                try JSONSerialization.data(withJSONObject: ["rules": [rule]]).write(to: url, options: .atomic)
                let plan = try ArcImporter.plan()
                store.settings.linkRoutes = []
                store.settings.defaultLinkDestination = .mostRecentSpace
                _ = store.apply(plan, includeArchive: false, includeSettings: true)
                for mask in 0..<(1 << count) {
                    let subset = tokens.enumerated().compactMap { mask & (1 << $0.offset) != 0 ? $0.element : nil }
                    let address = "https://example.org/" + subset.joined(separator: "/")
                    let routed = store.settings.destination(forExternalURL: address).isLittleWindow
                    if subset.count < count && routed { misrouted.append("\(tokens) matched \(address)") }
                    if count == 1 && subset.count == 1 { check(routed, "a supported single-condition route still works: \(tokens)") }
                }
            }
        }
        check(misrouted.isEmpty, "Arc import widened \(misrouted.count) match(es). First counterexample: \(misrouted.first ?? "none")")
    }

    // https://github.com/amenophis/arbalete/commit/16383e315e26d41f0d036d864d5be014d944a1b9
    private static func importedSpaceOrder(_ check: (Bool, String) -> Void) throws {
        let store = AppComposition(clock: ManualScheduler()).store
        let folders: [String?] = [nil, "Profile 2", nil, "Profile 1", "Profile 2"]
        for start in folders.indices {
            for reverse in [false, true] {
                let rotated = Array(folders.indices.dropFirst(start)) + Array(folders.indices.prefix(start))
                let order = reverse ? Array(rotated.reversed()) : rotated
                // A busy recovery database can keep an earlier space alive. Give each
                // permutation its own names so collision suffixes cannot mask its order.
                let titles = order.map { "Imported-\(start)-\(reverse)-\($0)" }
                var pairs: [Any] = []
                for (id, name) in zip(order, titles) {
                    let profile: [String: Any] = folders[id].map { ["custom": ["_0": ["directoryBasename": $0]]] } ?? ["default": true]
                    pairs += [name, ["id": name, "title": name, "profile": profile] as [String: Any]]
                }
                let data = try JSONSerialization.data(withJSONObject: ["sidebar": ["containers": [["spaces": pairs]]]])
                let plan = try ArcImporter.plan(sidebar: data, archive: nil)
                check(plan.spaces.map(\.title) == titles, "Arc space order \(order) survives parsing")
                check(plan.spaces.map { $0.profile?.folder } == order.map { folders[$0] }, "Arc profile ownership follows its space \(order)")
                let result = store.apply(plan, includeArchive: false, includeSettings: false)
                let inserted = Set(result.spaceIDs)
                check(store.orderedSpaces.filter { inserted.contains($0.id) }.map(\.title) == titles, "Arc space order \(order) survives insertion")
                for id in result.spaceIDs { store.deleteSpace(id) }
            }
        }
    }

    // https://github.com/crest-browser/Crest/issues/753
    private static func importedPinAddresses(_ check: (Bool, String) -> Void) throws {
        let store = AppComposition(clock: ManualScheduler()).store
        let addresses = ["%22", "%2F", "%26", "%25", "%E4%B8%AD"].flatMap { escaped in
            ["{}", "[]", "{[]}"].map { punctuation in "https://example.org/search?q=\(punctuation)&value=\(escaped)#part" }
        }
        var items: [Any] = []
        let ids = addresses.indices.map { "pin-\($0)" }
        for (id, url) in zip(ids, addresses) {
            items += [id, ["data": ["tab": ["savedURL": url, "savedTitle": id]]]]
        }
        items += ["pins", ["childrenIds": ids]]
        let spaces: [Any] = ["source", ["title": "Escaped pins", "containerIDs": ["pinned", "pins"]]]
        let data = try JSONSerialization.data(withJSONObject: ["sidebar": ["containers": [["spaces": spaces, "items": items]]]])
        let plan = try ArcImporter.plan(sidebar: data, archive: nil)
        let result = store.apply(plan, includeArchive: false, includeSettings: false)
        guard let space = result.spaceIDs.first.flatMap(store.space) else { return check(false, "the imported space exists") }
        let pins = store.children(of: space.pinnedContainerID)
        check(pins.compactMap { $0.tab?.url } == addresses, "raw punctuation does not re-escape existing escapes during import")
        for (item, address) in zip(pins, addresses) {
            store.updateTab(item.id, url: "https://example.org/away")
            check(store.resetPinnedTab(item.id) == address, "reset restores the exact imported URL \(address)")
        }
        store.deleteSpace(space.id)
    }

    // https://github.com/kageroumado/refrax-browser/commit/078379f04265e19bc92b6959b0af49a29e066703
    private static func autoArchiveRespectsTheWholePinnedTree(_ check: (Bool, String) -> Void) {
        let clock = ManualScheduler()
        let store = AppComposition(clock: clock).store
        let space = store.createSpace(title: "Archive property", emoji: "")
        store.settings.autoArchiveEnabled = true
        store.settings.autoArchive = .twelveHours
        var parent = space.pinnedContainerID
        var protected: [UUID] = []
        for depth in 0..<5 {
            let tab = store.createTab(url: "https://example.org/protected/\(depth)", in: space.id, select: false, parent: parent)
            protected.append(tab.id)
            parent = store.createFolder(named: "Level \(depth)", in: parent).id
        }
        let control = store.createTab(url: "https://example.org/due", in: space.id, select: false)
        clock.advance(by: 13 * 3600)
        store.runAutoArchive()
        check(store.item(control.id) == nil && store.archive.contains { $0.id == control.id && $0.reason == .auto }, "the ordinary idle tab expired")
        for id in protected {
            check(store.item(id) != nil && !store.archive.contains { $0.id == id }, "every pinned ancestor protects its tab")
            store.moveItem(id, to: space.todayContainerID, index: nil)
            clock.advance(by: 13 * 3600)
            store.runAutoArchive()
            check(store.item(id) == nil && store.archive.contains { $0.id == id && $0.reason == .auto }, "moving a previously protected tab to Today makes it eligible")
        }
        store.deleteSpace(space.id)
    }

    // https://github.com/dpfaffenbauer/OpenArch/commit/a84031ea576e1b2f2e59ad1cce0742dcf2a49c0c
    // https://github.com/dpfaffenbauer/OpenArch/commit/3a9a1f447eb2fa760afc562bd115e8665f56d70c
    private static func splittingPinnedPages(_ check: (Bool, String) -> Void) {
        let store = AppComposition(clock: ManualScheduler()).store
        for favorite in [false, true] {
            for depth in 0...3 where !favorite || depth == 0 {
                let space = store.createSpace(title: "Split property", emoji: "")
                var parent = space.pinnedContainerID
                for level in 0..<depth { parent = store.createFolder(named: "Level \(level)", in: parent).id }
                let anchor = store.createTab(url: "https://example.org/home", in: space.id, select: true, parent: parent)
                if favorite { store.addToFavorites(anchor.id, in: space.id) }
                guard let home = store.item(anchor.id)?.parentID else { return check(false, "pinned page has a home") }
                let originalOrder = store.children(of: home).map(\.id)
                for visit in 0..<3 {
                    let current = "https://example.org/current/\(visit)"
                    let link = "https://example.org/next/\(visit)"
                    store.updateTab(anchor.id, url: current)
                    guard let page = store.openLinkInSplit(link, from: anchor.id), let split = store.splitContaining(page.id) else {
                        return check(false, "a link from a pin opens a split, favorite=\(favorite), depth=\(depth)")
                    }
                    let panes = store.children(of: split.id)
                    check(split.parentID == space.todayContainerID && panes.compactMap { $0.tab?.url } == [current, link], "the split owns copies of the current pages")
                    check(!panes.map(\.id).contains(anchor.id) && store.children(of: home).map(\.id) == originalOrder, "splitting never consumes or reorders the original pin")
                    check(store.item(anchor.id)?.tab?.savedURL == "https://example.org/home", "opening a split does not replace the pin's home")
                }
                store.deleteSpace(space.id)
            }
        }
    }

    // https://github.com/kageroumado/refrax-browser/commit/13195f63990cfff3d4d3015df11c7f09653273a0
    private static func reopeningAfterListEdits(_ check: (Bool, String) -> Void) {
        let clock = ManualScheduler()
        let store = AppComposition(clock: clock).store
        store.settings.reopenClosedTabCurrentSpaceOnly = true
        for rotation in 0..<6 {
            for atTop in [true, false] {
                store.settings.newTabsAtTop = atTop
                let space = store.createSpace(title: "Undo property", emoji: "")
                var model: [UUID] = []
                for i in 0..<6 {
                    let tab = store.createTab(url: "https://example.org/tab/\(i)", in: space.id, select: false)
                    model.insert(tab.id, at: atTop ? 0 : model.count)
                }
                var stack: [(UUID, Int)] = []
                for delta in [2, 0, 3] {
                    let index = (rotation + delta) % model.count
                    let id = model.remove(at: index)
                    clock.advance(by: 1)
                    store.archiveTab(id, reason: .manual)
                    stack.append((id, index))
                    check(store.children(of: space.todayContainerID).map(\.id) == model, "archiving removes exactly one row, rotation=\(rotation)")
                }
                let added = store.createTab(url: "https://example.org/new", in: space.id, select: false)
                model.insert(added.id, at: atTop ? 0 : model.count)
                for (id, index) in stack.reversed() {
                    check(store.reopenLastClosed() == .archived(id), "undo pops the latest tab in this space")
                    model.insert(id, at: min(index, model.count))
                    check(store.children(of: space.todayContainerID).map(\.id) == model, "undo restores the saved index after intervening edits, rotation=\(rotation), atTop=\(atTop)")
                }
                store.deleteSpace(space.id)
            }
        }
    }

    // https://github.com/red545/airc/releases/tag/v0.1.72
    private static func closingForegroundChildren(_ check: (Bool, String) -> Void) {
        let store = AppComposition(clock: ManualScheduler()).store
        for backgroundCount in 0...6 {
            for atTop in [true, false] {
                store.settings.newTabsAtTop = atTop
                let space = store.createSpace(title: "Opener property", emoji: "")
                let window = store.activeWindowID
                let opener = store.createTab(url: "https://example.org/list", in: space.id, window: window)
                store.hasPage = { $0 == opener.id }
                let child = store.createTab(url: "https://example.org/child", in: space.id, window: window, referrer: opener.id)
                for i in 0..<backgroundCount {
                    _ = store.createTab(url: "https://example.org/background/\(i)", in: space.id, select: false, window: window, referrer: child.id)
                }
                store.archiveTab(child.id, reason: .manual)
                check(store.selectedTabID(window: window) == opener.id, "closing a foreground link returns to its opener after \(backgroundCount) background opens, atTop=\(atTop)")
                store.deleteSpace(space.id)
            }
        }
    }

    // https://github.com/crest-browser/Crest/issues/1038
    // https://github.com/crest-browser/Crest/issues/41
    // https://github.com/amenophis/arbalete/commit/8b4ebd9cb643cc65f73429b1d0240c6819244f58
    private static func pinsKeepTheirHomeAfterClosingAway(_ check: (Bool, String) -> Void) {
        let store = AppComposition(clock: ManualScheduler()).store
        let space = store.createSpace(title: "Close and keep pinned", emoji: "")
        let other = store.createTab(url: "https://other.example/", in: space.id)
        let folder = store.createFolder(named: "Links", in: space.pinnedContainerID)
        for parent in [folder.id, space.pinnedContainerID, space.favoritesContainerID] {
            let home = "https://home.example/\(parent)"
            let pin = store.createTab(url: home, in: space.id, select: false, parent: parent)
            let siblings = store.children(of: parent).map(\.id)
            for visit in 0..<6 {
                let selected = visit.isMultiple(of: 2)
                store.selectTab(selected ? pin.id : other.id)
                store.updateTab(pin.id, url: "https://away.example/\(visit)")
                store.closePinnedTab(pin.id, wasOpen: selected)
                check(store.item(pin.id)?.tab?.url == home && store.item(pin.id)?.tab?.savedURL == home,
                      "a pin closed away from home resets, including while another tab is selected (visit \(visit))")
                check(store.children(of: parent).map(\.id) == siblings, "closing an open pin preserves its identity and position")
                if !selected { check(store.selectedTabID == other.id, "closing a background pin keeps the foreground selection") }
            }
        }
        store.deleteSpace(space.id)
    }

    // https://github.com/yetanotherbrowser/yab/issues/784
    private static func pinnedSplitsSurviveSpaceChangesAndReload(_ check: (Bool, String) -> Void) {
        let store = AppComposition(clock: ManualScheduler()).store
        let space = store.createSpace(title: "Pinned pairs", emoji: "")
        let other = store.createSpace(title: "Other space", emoji: "")
        let folder = store.createFolder(named: "Saved pairs", in: space.pinnedContainerID)
        for count in 2...4 {
            for parent in [space.pinnedContainerID, folder.id] {
                let ids = (0..<count).map {
                    store.createTab(url: "https://pair.example/\($0)", in: space.id, select: false, parent: parent).id
                }
                guard let split = store.createSplit(with: ids, inPlace: true) else { return check(false, "a pinned split was created") }
                for (i, id) in ids.enumerated() {
                    store.focusSpace(space.id)
                    store.selectTab(id)
                    store.updateTab(id, url: "https://pair.example/visited/\(i)")
                    store.focusSpace(other.id)
                }
                store.saveAll()
                let reopened = AppComposition(clock: ManualScheduler()).store
                check(reopened.item(split.id)?.parentID == parent && reopened.children(of: split.id).map(\.id) == ids,
                      "a \(count)-pane pinned split reopens in the same folder with the same ordered children")
                for id in ids {
                    check(reopened.splitContaining(id)?.id == split.id && reopened.isPinned(id), "each pane still belongs to the original pinned split")
                }
            }
        }
        store.deleteSpace(space.id)
        store.deleteSpace(other.id)
    }

    // https://github.com/crest-browser/Crest/issues/714
    private static func closingTheLastTabDoesNotRestoreEarlierClosures(_ check: (Bool, String) -> Void) {
        let clock = ManualScheduler()
        let store = AppComposition(clock: clock).store
        for count in 2...7 {
            let space = store.createSpace(title: "Closing the last tab", emoji: "")
            let tabs = (0..<count).map { store.createTab(url: "https://close.example/\($0)", in: space.id).id }
            let order = tabs.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
                      + tabs.enumerated().filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
            for (index, id) in order.enumerated() {
                clock.advance(by: 1)
                store.archiveTab(id, reason: .manual)
                let live = Set(order.dropFirst(index + 1))
                check(Set(store.children(of: space.todayContainerID).map(\.id)) == live, "closing \(id) cannot resurrect an earlier tab")
                if let selected = store.selectedTabID(in: space.id) { check(live.contains(selected), "the selection must name a live tab") }
            }
            store.saveAll()
            let reopened = AppComposition(clock: ManualScheduler()).store
            check(reopened.children(of: space.todayContainerID).isEmpty && reopened.selectedTabID(in: space.id) == nil,
                  "closing all \(count) tabs stays empty after restoring the session")
            let closed = reopened.archive.filter { tabs.contains($0.id) }
            check(closed.map(\.id) == Array(order.reversed()), "explicit undo can still find each closed tab once, in closing order")
            store.deleteSpace(space.id)
        }
    }

    // https://github.com/yetanotherbrowser/yab/issues/598
    // https://github.com/yetanotherbrowser/yab/issues/397
    private static func movedTabsAreSharedByAllWindows(_ check: (Bool, String) -> Void) {
        let store = AppComposition(clock: ManualScheduler()).store
        let from = store.createSpace(title: "Source", emoji: "")
        let to = store.createSpace(title: "Destination", emoji: "")
        let windows = [store.addWindow(spaceID: from.id, frame: nil).id, store.addWindow(spaceID: to.id, frame: nil).id]
        let sentinel = store.createTab(url: "https://observer.example/", in: to.id, window: windows[1]).id
        for visit in 0..<8 {
            let origin = visit.isMultiple(of: 2) ? from : to
            let target = visit.isMultiple(of: 2) ? to : from
            store.focusSpace(origin.id, window: windows[0])
            let id = store.createTab(url: "https://move.example/\(visit)", in: origin.id, window: windows[0]).id
            let moved = store.moveTabAndFollow(id, toSpace: target.id, window: windows[0])
            check(moved && store.selectedTabID(window: windows[0]) == id && store.focusedSpaceID(window: windows[0]) == target.id,
                  "Move and Follow moves the invoking window with the tab")
            check(!store.listedTabIDs(in: origin.id).contains(id) && store.listedTabIDs(in: target.id).filter { $0 == id }.count == 1,
                  "the shared sidebar shows exactly one copy in the destination and none in the source")
            let observerRows = store.listedTabIDs(in: store.focusedSpaceID(window: windows[1]))
            check(observerRows.contains(id) == (target.id == to.id), "the observing window sees each arrival and departure")
            check(store.focusedSpaceID(window: windows[1]) == to.id && store.selectedTabID(window: windows[1]) == sentinel,
                  "a move from another window does not take over the observer's selection")
        }
        for window in windows { store.removeWindow(window) }
        store.deleteSpace(from.id)
        store.deleteSpace(to.id)
    }
}
