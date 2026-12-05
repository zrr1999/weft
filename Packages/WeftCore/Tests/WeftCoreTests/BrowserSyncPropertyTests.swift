import WeftCore
import Foundation
import Testing

struct BrowserSyncPropertyTests {
    @Test(.bug("https://github.com/yetanotherbrowser/yab/issues/363"), arguments: 0..<24)
    func syncingTwoMacsNeverCollapsesEqualURLsInDifferentPlaces(seed: Int) throws {
        let fixtures = SidebarMergeTests()
        let f = SidebarMergeTests.Fixture()
        let parents = [f.doc.spaces[0].todayContainerID, f.doc.spaces[0].pinnedContainerID, f.folder.id]
        let url = "https://example.org/shared"
        var rng = SplitMix(seed: UInt64(seed))
        var local = f.doc
        var remote = f.doc
        var copies: [SidebarItem] = []
        for index in 0..<8 {
            let parent = parents[Int.random(in: parents.indices, using: &rng)]
            let copy = SidebarItem.tab(url, title: "Same title", parent: parent)
            copies.append(copy)
            if index.isMultiple(of: 2) {
                local = fixtures.added(copy, under: parent, local)
            } else {
                remote = fixtures.added(copy, under: parent, remote)
            }
        }
        let first = SidebarMerge.merge(base: f.doc, local: local, remote: remote)
        let onDisk = try JSONDecoder().decode(SidebarDocument.self, from: JSONEncoder().encode(first))
        let removed = copies[seed % copies.count]
        let edited = fixtures.without(removed.id, onDisk)
        // After first sync a second device may publish the same document again while one copy is removed.
        let second = SidebarMerge.merge(base: onDisk, local: edited, remote: onDisk)
        for (document, expected) in [(first, copies), (second, copies.filter { $0.id != removed.id })] {
            let matching = document.items.filter { $0.tab?.url == url }
            #expect(Set(matching.map(\.id)) == Set(expected.map(\.id)))
            #expect(matching.count == expected.count)
            for copy in expected {
                let owners = document.items.filter { $0.children.contains(copy.id) }
                #expect(owners.map(\.id) == [try #require(copy.parentID)])
            }
        }
    }

    @Test(.bug("https://github.com/yetanotherbrowser/yab/issues/909"), arguments: 0..<18)
    func phoneAndMacAgreeOnPinIdentityAfterRepeatedDeliveries(seed: Int) {
        let s = PhonePinsTests.Sidebar()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let folders: [UUID?] = [nil, s.docs.id, s.specs.id]
        let folder = folders[seed % folders.count]
        let url = "https://example.org/shared"
        let first = PhonePins.Request.pin(url: url, title: "Same", spaceID: s.work.id, folderID: folder, at: now.addingTimeInterval(-3))
        let second = PhonePins.Request.pin(url: url, title: "Same", spaceID: s.play.id, at: now.addingTimeInterval(-2))
        let target = seed.isMultiple(of: 2) ? first : second
        let kept = seed.isMultiple(of: 2) ? second : first
        let removal = PhonePins.Request.unpin(tabID: target.id, at: now.addingTimeInterval(-1))
        var deliveries = [first, second, first, removal, second, removal]
        var rng = SplitMix(seed: UInt64(seed))
        deliveries.shuffle(using: &rng)

        var doc = s.doc
        let plan = PhonePins.plan(deliveries, in: doc, handled: [], now: now)
        for step in plan.steps { PhonePins.apply(step, to: &doc) }
        let expectedParent = kept.id == second.id ? s.play.pinnedContainerID : (folder ?? s.work.pinnedContainerID)
        #expect(doc.items.filter { $0.tab?.url == url }.map(\.id) == [kept.id])
        #expect(doc.items.first { $0.id == kept.id }?.parentID == expectedParent)
        #expect(doc.items.first { $0.id == s.mail.id } == s.mail)
        let retried = PhonePins.plan(deliveries.reversed(), in: doc, handled: Set(plan.handled), now: now)
        #expect(retried.steps.isEmpty && retried.handled.isEmpty)
    }
}
