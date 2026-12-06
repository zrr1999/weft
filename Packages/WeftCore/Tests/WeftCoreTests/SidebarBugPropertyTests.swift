import Foundation
import Testing
import WeftCore

/// Sidebar decisions already locked by one example: child order, close, home, subtitles,
/// local Developer Mode, and a merge that keeps a move when the other Mac only looked.
struct SidebarBugPropertyTests {
    private let seen = Date(timeIntervalSince1970: 1_800_000_000)

    /// The stored index, including a repeated id's first one, in one lookup per id.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/618"))
    func childIndexesAreTheStoredOnesInOnePass() {
        BugPropertyRun.draw(618) { round, rng in
            for ids in [[] as [UUID], generatedIDs(&rng)] {
                let indexes = SidebarChildOrder.indexes(ids)
                for id in ids {
                    #expect(indexes[id] == ids.firstIndex(of: id), "\(BugPropertyRun.note(round, "\(ids.count) ids"))")
                }
                #expect(Set(indexes.keys) == Set(ids), "\(BugPropertyRun.note(round, "keys"))")
                var lookups = 0
                let missing = Set(ids.prefix(ids.count / 2))
                let listed = SidebarChildOrder.listed(ids) { (id: UUID) -> UUID? in
                    lookups += 1
                    return missing.contains(id) ? nil : id
                }
                let expected = ids.enumerated().compactMap { missing.contains($0.element) ? nil : $0.offset }
                #expect(lookups == ids.count && listed.map(\.index) == expected, "\(BugPropertyRun.note(round, "listed"))")
                #expect(listed.map(\.item) == expected.map { ids[$0] }, "\(BugPropertyRun.note(round, "items"))")
            }
        }
    }

    /// A Today tab archives. A pinned tab keeps its place while it is open, away, or peeked.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/139"))
    func closeKeepsAPinnedTabOnlyWhileItIsOpenAwayOrPeeked() {
        for pinned in [false, true] {
            for current in [false, true] {
                for away in [false, true] {
                    for peeked in [false, true] {
                        let keep = pinned && (current || away || peeked)
                        let help = (keep ? "Close and Keep Pinned" : "Archive this tab") + (current ? " (⌘W)" : "")
                        #expect(SidebarClose.tab(pinned: pinned, current: current, navigatedAway: away, peeked: peeked)
                            == .init(action: keep ? .keep : .archive, help: help))
                    }
                }
            }
            for current in [false, true] {
                let got = SidebarClose.split(pinned: pinned, current: current)
                if !pinned && current {
                    #expect(got == .perPane(.init(action: .archive, help: "Archive this item")))
                } else {
                    let keep = pinned && current
                    let help = (keep ? "Close this item" : "Archive this item") + (current ? " (⌘W)" : "")
                    #expect(got == .row(.init(action: keep ? .keep : .archive, help: help)))
                }
            }
        }
        #expect(SidebarClose.commandW(anyToday: true) == .archive)
        #expect(SidebarClose.commandW(anyToday: false) == .keep)
    }

    /// Back on the pinned page, its name and icon return. A title learned while away is not the home.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/139"))
    func goingHomeRestoresThePinnedPage() {
        BugPropertyRun.draw(139) { round, rng in
            let home = "https://\(BugPropertyRun.ascii(&rng, count: 6)).example/\(BugPropertyRun.ascii(&rng, count: 4))"
            let away = "https://away.example/\(BugPropertyRun.ascii(&rng, count: 4))"
            let titles: [String?] = [nil, "Home \(BugPropertyRun.ascii(&rng, count: 4))"]
            for homeTitle in titles {
                var there = TabData(url: away, title: "Seen")
                there.savedURL = home
                there.homeTitle = homeTitle
                there.faviconKey = "away.example"
                there.returnHome()
                let note = BugPropertyRun.note(round, home)
                #expect(there.url == home, "\(note)")
                #expect(there.savedTitle == (homeTitle ?? "Seen"), "\(note)")
                #expect(there.homeTitle == homeTitle, "\(note)")
                #expect(there.faviconKey == FaviconKey.key(after: "away.example", goingTo: home) && there.faviconKey != "away.example", "\(note)")
                var again = there
                again.returnHome()
                #expect(again == there, "\(note)")

                var here = TabData(url: home, title: "Seen")
                here.homeTitle = homeTitle
                here.faviconKey = "kept"
                let before = here
                here.returnHome()
                #expect(here == before, "\(note)")
            }
            var pinned = TabData(url: home, title: "")
            pinned.noteTitle("Home", pinned: true)
            #expect(pinned.homeTitle == "Home", "\(BugPropertyRun.note(round, "noted"))")
            pinned.url = away
            pinned.noteTitle("Elsewhere", pinned: true)
            #expect(pinned.homeTitle == "Home" && pinned.savedTitle == "Elsewhere", "\(BugPropertyRun.note(round, "away"))")
            pinned.noteTitle("", pinned: true)
            #expect(pinned.homeTitle == "Home", "\(BugPropertyRun.note(round, "empty"))")
            var today = TabData(url: home, title: "")
            today.noteTitle("Example", pinned: false)
            #expect(today.homeTitle == nil, "\(BugPropertyRun.note(round, "today"))")
        }
    }

    /// Developer Mode shows the host, without www and with a non-default port. Otherwise the line
    /// is a GitHub pull request's author, and a pinned tab that left its page shows no host.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/88"), .bug("https://github.com/VictorKildahl/cra/issues/139"))
    func theSubtitleIsTheHostInDeveloperModeOtherwiseAPullRequest() {
        BugPropertyRun.draw(88) { round, rng in
            let label = BugPropertyRun.ascii(&rng, count: 6)
            let author = "octo\(BugPropertyRun.ascii(&rng, count: 4))"
            let pages: [(url: String, line: String?)] = [
                ("https://www.\(label).example/\(label)", "\(label).example"),
                ("http://\(label).example:8443/a", "\(label).example:8443"),
                ("https://www.github.com/o/r/pull/1", "github.com"),
                ("https://github.com:8443/o/r/pull/1", "github.com:8443"),
                ("notes", nil),
            ]
            for page in pages {
                var tab = TabData(url: page.url, title: "Page")
                tab.savedURL = "https://pinned.example/"
                tab.liveSubtitle = author
                let dev = tab.sidebarSubtitle(developerMode: true)
                let plain = tab.sidebarSubtitle(developerMode: false)
                let note = BugPropertyRun.note(round, page.url)
                #expect(dev == page.line, "\(note)")
                if URL(string: page.url)?.host == "github.com" {
                    #expect(plain == author, "\(note)")
                } else {
                    #expect(plain == nil, "\(note)")
                }
            }
        }
    }

    /// localhost, 127.0.0.1 and *.localhost start in Developer Mode on every port. Turning one
    /// host off stays off, including www.localhost, and another host is left alone.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/228"))
    func localHostsStartInDeveloperModeUntilTurnedOff() throws {
        try BugPropertyRun.draw(228) { round, rng in
            let port = Int.random(in: 1...65_535, using: &rng)
            let label = "a" + BugPropertyRun.ascii(&rng, count: Int.random(in: 1...8, using: &rng))
            var settings = AppSettings()
            let on = ["http://localhost:\(port)/", "http://127.0.0.1:\(port)/api", "http://\(label).localhost:\(port)/",
                      "http://www.localhost:\(port)/"]
            let off = ["http://[::1]:\(port)/", "http://localhost.example.com:\(port)/", "http://\(label).example:\(port)/", "notes"]
            for url in on {
                #expect(settings.isDeveloperMode(url: url), "\(BugPropertyRun.note(round, url))")
            }
            for url in off {
                #expect(!settings.isDeveloperMode(url: url), "\(BugPropertyRun.note(round, url))")
            }
            settings.toggleDeveloperMode(url: "http://www.localhost:\(port)/")
            #expect(!settings.isDeveloperMode(url: "http://localhost:9/"), "\(BugPropertyRun.note(round, "toggled"))")
            #expect(settings.isDeveloperMode(url: "http://\(label).localhost:\(port)/"), "\(BugPropertyRun.note(round, "sibling"))")
            #expect(settings.isDeveloperMode(url: "http://127.0.0.1:\(port)/"), "\(BugPropertyRun.note(round, "loopback"))")
            let saved = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
            #expect(!saved.isDeveloperMode(url: "http://localhost:3000/"), "\(BugPropertyRun.note(round, "saved"))")
            settings.toggleDeveloperMode(url: "http://localhost/")
            #expect(settings.isDeveloperMode(url: "http://localhost:\(port)/"), "\(BugPropertyRun.note(round, "restored"))")
            #expect(settings.developerHosts.isEmpty && settings.disabledDefaultDeveloperHosts.isEmpty, "\(BugPropertyRun.note(round, "cleared"))")
            settings.toggleDeveloperMode(url: "notes")
            settings.toggleDeveloperMode(url: "http://\(label).example/")
            #expect(settings.isDeveloperMode(url: "http://\(label).example:1/") && settings.isDeveloperMode(url: "http://localhost/"),
                    "\(BugPropertyRun.note(round, "other host"))")
            settings.toggleDeveloperMode(url: "http://\(label).example/")
            #expect(!settings.isDeveloperMode(url: "http://\(label).example/") && settings.developerHosts.isEmpty,
                    "\(BugPropertyRun.note(round, "other off"))")
        }
    }

    /// A tab moved or navigated here stays that way when the other Mac only retitles or looks.
    /// A tab closed on either Mac stays closed. A split with fewer than two panes collapses.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/921"))
    func aMoveHereSurvivesALookThereAndThinSplitsCollapse() {
        BugPropertyRun.draw(921) { round, rng in
            let sample = sample(&rng)
            let moved = sample.tabs[0]
            let titled = "Renamed \(BugPropertyRun.ascii(&rng, count: 4))"
            let local = move(moved.id, to: sample.folder, sample.doc)
            let remote = edit(moved.id, sample.doc) { tab in
                tab.savedTitle = titled
                tab.timeLastActiveAt = seen
            }
            let merged = SidebarMerge.merge(base: sample.doc, local: local, remote: remote)
            let note = BugPropertyRun.note(round, titled)
            #expect(item(moved.id, in: merged)?.parentID == sample.folder, "\(note)")
            #expect(item(sample.folder, in: merged)?.children.contains(moved.id) == true, "\(note)")
            #expect(item(sample.today, in: merged)?.children.contains(moved.id) == false, "\(note)")
            #expect(item(moved.id, in: merged)?.tab?.savedTitle == titled, "\(note)")
            #expect(item(moved.id, in: merged)?.tab?.timeLastActiveAt == seen, "\(note)")
            #expect(item(moved.id, in: merged)?.tab?.url == moved.tab?.url, "\(note)")

            let opened = sample.tabs[1]
            let next = "https://example.com/next-\(BugPropertyRun.ascii(&rng, count: 4))"
            let here = edit(opened.id, sample.doc) { tab in
                tab.url = next
                tab.savedTitle = "Next"
            }
            let looked = edit(opened.id, sample.doc) { tab in tab.timeLastActiveAt = seen }
            let page = item(opened.id, in: SidebarMerge.merge(base: sample.doc, local: here, remote: looked))?.tab
            #expect(page?.url == next && page?.savedTitle == "Next" && page?.timeLastActiveAt == seen, "\(note)")

            let closedHere = sample.tabs[2]
            let closedThere = sample.tabs[3]
            let kept = sample.tabs[4]
            var gone = without(closedHere.id, sample.doc)
            let arrival = tab("https://example.com/here", title: "Here", parent: sample.today, &rng)
            gone = added(arrival, under: sample.today, gone)
            var there = without(closedThere.id, sample.doc)
            let fromThere = tab("https://example.com/there", title: "There", parent: sample.today, &rng)
            there = added(fromThere, under: sample.today, there)
            let both = SidebarMerge.merge(base: sample.doc, local: gone, remote: there)
            #expect(item(closedHere.id, in: both) == nil && item(closedThere.id, in: both) == nil, "\(note)")
            #expect(item(kept.id, in: both)?.parentID == sample.today, "\(note)")
            #expect(item(arrival.id, in: both) != nil && item(fromThere.id, in: both) != nil, "\(note)")

            var table = thinSplits(&rng)
            let parent = table.parent
            let before = table.items
            var items = table.items
            _ = ThinSplits.collapse(&items)
            #expect(items[parent]?.children == table.expectedChildren, "\(note)")
            for id in table.thin {
                #expect(items[id] == nil, "\(note)")
            }
            for id in table.panes {
                #expect(items[id]?.parentID == parent, "\(note)")
            }
            for id in table.keptSplits {
                #expect(items[id]?.children == before[id]?.children && items[id]?.parentID == parent, "\(note)")
            }
            var again = items
            #expect(ThinSplits.collapse(&again).isEmpty && again == items, "\(note)")
        }
    }

    private func generatedIDs(_ rng: inout SplitMix) -> [UUID] {
        var ids = (0..<Int.random(in: 1...12, using: &rng)).map { _ in BugPropertyRun.id(&rng) }
        ids.append(ids[0])
        ids.insert(ids[0], at: Int.random(in: 0...ids.count, using: &rng))
        return ids
    }

    private struct Sample {
        var doc: SidebarDocument
        var folder: UUID
        var today: UUID
        var tabs: [SidebarItem]
    }

    private func sample(_ rng: inout SplitMix) -> Sample {
        var doc = SidebarDocument.fresh()
        let space = doc.spaces[0]
        let folder = SidebarItem(id: BugPropertyRun.id(&rng), parentID: space.pinnedContainerID, title: "Work", children: [],
                                  isUnread: false, createdAt: seen, data: .folder)
        var tabs: [SidebarItem] = []
        for index in 0..<5 {
            tabs.append(tab("https://example.com/\(index)", title: "T\(index)", parent: space.todayContainerID, &rng))
        }
        doc.items.append(folder)
        doc.items += tabs
        doc.items = doc.items.map { item in
            var item = item
            if item.id == space.pinnedContainerID { item.children = [folder.id] }
            if item.id == space.todayContainerID { item.children = tabs.map(\.id) }
            return item
        }
        return Sample(doc: doc, folder: folder.id, today: space.todayContainerID, tabs: tabs)
    }

    private func tab(_ url: String, title: String, parent: UUID?, _ rng: inout SplitMix) -> SidebarItem {
        SidebarItem(id: BugPropertyRun.id(&rng), parentID: parent, title: nil, children: [], isUnread: false,
                    createdAt: seen, data: .tab(TabData(url: url, title: title)))
    }

    private func item(_ id: UUID, in doc: SidebarDocument) -> SidebarItem? {
        doc.items.first { $0.id == id }
    }

    private func without(_ id: UUID, _ doc: SidebarDocument) -> SidebarDocument {
        var doc = doc
        doc.items = doc.items.filter { $0.id != id }.map { item in
            var item = item
            item.children.removeAll { $0 == id }
            return item
        }
        return doc
    }

    private func added(_ tab: SidebarItem, under parent: UUID, _ doc: SidebarDocument) -> SidebarDocument {
        var doc = doc
        doc.items.append(tab)
        doc.items = doc.items.map { item in
            guard item.id == parent else { return item }
            var item = item
            item.children.append(tab.id)
            return item
        }
        return doc
    }

    private func move(_ id: UUID, to parent: UUID, _ doc: SidebarDocument) -> SidebarDocument {
        var doc = doc
        doc.items = doc.items.map { item in
            var item = item
            item.children.removeAll { $0 == id }
            if item.id == parent { item.children.append(id) }
            if item.id == id { item.parentID = parent }
            return item
        }
        return doc
    }

    private func edit(_ id: UUID, _ doc: SidebarDocument, _ change: (inout TabData) -> Void) -> SidebarDocument {
        var doc = doc
        doc.items = doc.items.map { item in
            guard item.id == id, var tab = item.tab else { return item }
            change(&tab)
            var item = item
            item.data = .tab(tab)
            return item
        }
        return doc
    }

    private struct Thin {
        var items: [UUID: SidebarItem]
        var parent: UUID
        var expectedChildren: [UUID]
        var thin: [UUID]
        var panes: [UUID]
        var keptSplits: [UUID]
    }

    private func thinSplits(_ rng: inout SplitMix) -> Thin {
        let parent = BugPropertyRun.id(&rng)
        var container = SidebarItem.container(.today(spaceID: BugPropertyRun.id(&rng)), id: parent)
        var items: [UUID: SidebarItem] = [:]
        var children: [UUID] = []
        var expected: [UUID] = []
        var thin: [UUID] = []
        var panes: [UUID] = []
        var kept: [UUID] = []
        for count in [0, 1, Int.random(in: 2...4, using: &rng)] {
            var split = SidebarItem(id: BugPropertyRun.id(&rng), parentID: parent, title: nil, children: [],
                                     isUnread: false, createdAt: seen, data: .split(SplitData()))
            var kids: [SidebarItem] = []
            for index in 0..<count {
                kids.append(tab("https://example.com/pane-\(index)-\(split.id.uuidString.prefix(4))", title: "P", parent: split.id, &rng))
            }
            split.children = kids.map(\.id)
            items[split.id] = split
            for kid in kids { items[kid.id] = kid }
            children.append(split.id)
            if count < 2 {
                thin.append(split.id)
                expected += kids.map(\.id)
                panes += kids.map(\.id)
            } else {
                kept.append(split.id)
                expected.append(split.id)
            }
        }
        let after = tab("https://example.com/after", title: "After", parent: parent, &rng)
        items[after.id] = after
        children.append(after.id)
        expected.append(after.id)
        container.children = children
        items[container.id] = container
        return Thin(items: items, parent: parent, expectedChildren: expected, thin: thin, panes: panes, keptSplits: kept)
    }
}
