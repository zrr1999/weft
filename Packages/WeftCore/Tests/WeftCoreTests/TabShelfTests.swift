import Foundation
import Testing
import WeftCore

struct TabShelfTests {
    let a = UUID(), b = UUID(), c = UUID()
    let work = UUID(), design = UUID(), home = UUID()

    @Test func stagingKeepsOrderAndCannotDuplicateOrStealAnEntry() {
        var shelf = TabShelf()
        #expect(shelf.action(in: work, picked: []) == .stage(0))
        #expect(shelf.action(in: work, picked: [a, b]) == .stage(2))
        shelf.stage([a, b, a], in: work)
        #expect(shelf.commonSource == work)
        shelf.stage([a, c], in: design)
        #expect(shelf.commonSource == nil)
        #expect(shelf.ids == [a, b, c])
        #expect(shelf.action(in: work, picked: []) == .move(3))
        #expect(shelf.action(in: design, picked: []) == .move(3))
        #expect(shelf.action(in: home, picked: []) == .move(3))
        shelf.remove(c)
        #expect(shelf.action(in: work, picked: [a, b]) == .held(2))
        #expect(shelf.action(in: work, picked: [b, c]) == .stage(1))
    }

    @Test func onlyAnUnambiguousForeignSourceOffersReturnAlongsidePlacement() {
        var shelf = TabShelf()
        shelf.stage([a, b], in: work)
        #expect(shelf.returnSource(in: work) == nil)
        #expect(shelf.returnSource(in: design) == work)
        shelf.stage([c], in: design)
        #expect(shelf.returnSource(in: design) == nil)
        #expect(shelf.returnSource(in: home) == nil)
        #expect(shelf.returnSource(in: design, only: c) == nil)
        #expect(shelf.returnSource(in: design, only: a) == work)
    }

    @Test func droppingInTheOriginalSlotLeavesTheTreeUntouched() throws {
        let siblings = [a, b, c]
        let rows = try siblings.map { try #require(TabShelf.Reversal.Row(id: $0, space: work, parent: home, siblings: siblings)) }
        #expect(TabShelf.isInPlace([rows[1]], parent: home, index: 1))
        #expect(TabShelf.isInPlace([rows[1]], parent: home, index: 2))
        #expect(TabShelf.isInPlace(rows, parent: home, index: 2))
        #expect(!TabShelf.isInPlace([rows[1]], parent: home, index: 0))
        #expect(!TabShelf.isInPlace([rows[0], rows[2]], parent: home, index: 1))
        #expect(!TabShelf.isInPlace(rows, parent: design, index: 1))
    }

    @Test func placeHereCompletesLocalEntriesEvenWithoutMovingAnyRows() {
        var shelf = TabShelf()
        shelf.stage([a, b], in: work)
        #expect(shelf.afterMove(to: work, only: a) { _ in work }.ids == [b])
        #expect(shelf.afterMove(to: work) { _ in work }.ids.isEmpty)
        shelf.stage([c], in: design)
        #expect(shelf.afterMove(to: work, only: b) { $0 == c ? design : work }.ids == [a, c])
    }

    @Test func moveAllReleasesLocalTabsInPlaceAndKeepsFailedMovesOnTheShelf() {
        var shelf = TabShelf()
        shelf.stage([a], in: work)
        shelf.stage([b], in: design)
        shelf.stage([c], in: home)
        #expect(shelf.batches(to: design, pinned: { _ in false }) == [[c], [a]])
        let partial = [a: design, b: design, c: home]
        #expect(shelf.afterMove(to: design, only: a) { partial[$0] }.ids == [b, c])
        #expect(shelf.afterMove(to: design) { partial[$0] }.ids == [c])
        #expect(shelf.afterMove(to: design) { _ in design }.ids.isEmpty)
        let unchanged = [a: work, b: design, c: home]
        #expect(shelf.afterMove(to: design) { unchanged[$0] } == shelf)
    }

    @Test func pickingTogglesOnlyThatTabAndReservesSpaceForDone() {
        var shelf = TabShelf()
        shelf.stage([a], in: work)
        shelf.toggle(b, in: design)
        shelf.toggle(c, in: design)
        shelf.toggle(b, in: design)
        #expect(shelf.ids == [a, c])
        for width: CGFloat in [96, 131, 180, 244] {
            for count in [0, 1, 6, 100] {
                let layout = TabShelf.Layout(count: count, width: width, picking: true)
                let controls = [layout.toggle] + layout.icons + [layout.more].compactMap { $0 }
                let doneWidth: CGFloat = width >= 180 ? 46 : 24
                let done = CGRect(x: width - doneWidth - 2, y: 2, width: doneWidth, height: 24)
                #expect(layout.done == done)
                #expect(layout.picker == nil && layout.more == nil)
                #expect(layout.firstIcon + layout.icons.count == count)
                if width == 244 { #expect(layout.icons.count == min(4, count)) }
                #expect(controls.allSatisfy { $0.maxX <= done.minX })
                #expect(layout.icons.count + layout.moreCount == count)
            }
        }
    }

    @Test func aClosedOrMovedTabDisappearsButAFailedMoveStays() {
        var shelf = TabShelf()
        shelf.stage([a, b, c], in: work)
        let current = [a: design, b: work]
        shelf = shelf.validated { current[$0] }
        #expect(shelf.batches(to: work, pinned: { _ in false }).isEmpty)
        #expect(shelf.batches(to: design, pinned: { _ in false }) == [[b]])
        #expect(shelf.ids == [b])
    }

    @Test func eachMoveHasOneSourceAndKeepsShelfOrderInBothSections() {
        let d = UUID(), e = UUID(), f = UUID()
        var shelf = TabShelf()
        shelf.stage([a, b, c], in: work)
        shelf.stage([d, e], in: design)
        shelf.stage([f], in: work)
        let pinned = [a, d]
        // Pinned appends and Today prepends. Keep b and c together.
        #expect(shelf.batches(to: home, pinned: pinned.contains) == [[a], [d], [f], [e], [b, c]])
        #expect(shelf.batches(to: work, pinned: pinned.contains) == [[d], [e]])
        #expect(shelf.batches(to: home, only: b, pinned: pinned.contains) == [[b]])
        #expect(shelf.batches(to: home, only: UUID(), pinned: pinned.contains).isEmpty)
    }

    @Test func theCounterAndFirstSiteStayPutWhenAddingAnotherTab() {
        let dock = TabShelf.Dock(bounds: CGRect(x: 0, y: 0, width: 308, height: 36))
        #expect(dock.library.width == 32 && dock.plus.width == 32)
        #expect(dock.library.midY == dock.tray.midY && dock.plus.midY == dock.tray.midY)
        #expect(dock.library.maxX + 2 == dock.tray.minX && dock.tray.maxX + 2 == dock.plus.minX)
        let one = TabShelf.Layout(count: 1, width: dock.tray.width)
        let pair = TabShelf.Layout(count: 2, width: 244)
        #expect(one.toggle == CGRect(x: 3, y: 2, width: 39, height: 24))
        #expect(pair.toggle == one.toggle)
        #expect(pair.picker == CGRect(x: 213, y: 2, width: 28, height: 24))
        #expect(one.picker == pair.picker)
        #expect(one.icons.first == CGRect(x: 49, y: 2, width: 24, height: 24))
        #expect(one.icons.first == pair.icons.first)
        #expect(pair.icons.last?.midX == 87)
    }

    @Test func siteIconsAndOverflowFitBesideThePermanentControls() {
        for width: CGFloat in [0, 82, 97, 110, 154, 179, 245, 342] {
            for count in 0...16 {
                let layout = TabShelf.Layout(count: count, width: width)
                #expect(layout.done == nil)
                #expect(layout.icons.count <= 5)
                #expect(layout.moreCount + layout.icons.count == count)
                #expect((layout.picker == nil) == (count == 0))
                let frames = [layout.toggle] + layout.icons + [layout.more, layout.picker].compactMap { $0 }
                #expect(frames.allSatisfy { $0.minX >= 0 && $0.maxX <= width })
                for (left, right) in zip(frames, frames.dropFirst()) {
                    #expect(left.maxX <= right.minX)
                }
                if width >= 97 && count > 0 { #expect(!layout.icons.isEmpty) }
                if count > 0 && layout.moreCount > 0 && width >= 97 { #expect(layout.more != nil) }
                if count == 0 { #expect(layout.toggle.width == width) }
            }
        }
        let six = TabShelf.Layout(count: 6, width: 245)
        #expect(six.icons.count == 5 && six.moreCount == 1)
    }

    @Test func undoFollowsTheTopOfTheDrawerAndStaysVisibleInAShortWindow() {
        let page = CGRect(x: 328, y: 8, width: 940, height: 780)
        let dock = CGRect(x: 10, y: 6, width: 308, height: 36)
        let drawer = CGRect(x: 22, y: 44, width: 284, height: 155)
        #expect(TabShelf.undoOrigin(dock: dock, popover: drawer, page: page, height: 42) == CGPoint(x: 22, y: 207))
        #expect(TabShelf.undoOrigin(dock: dock, popover: nil, page: page, height: 42) == CGPoint(x: 12, y: 50))
        #expect(TabShelf.undoOrigin(dock: nil, popover: nil, page: page, height: 42) == CGPoint(x: 340, y: 20))
        let short = CGRect(x: 328, y: 8, width: 940, height: 225)
        #expect(TabShelf.undoOrigin(dock: dock, popover: drawer, page: short, height: 42) == CGPoint(x: 340, y: 20))
    }

    @Test func popoverStaysInTheSidebarAndScrollsWithManyTabs() {
        let one = TabShelf.Popover(count: 1, showsActions: false, width: 328, available: 450)
        let several = TabShelf.Popover(count: 3, showsActions: true, width: 328, available: 450)
        #expect(one.width == 284 && one.controls == 0)
        #expect(several.controls > 0 && several.listHeight == 3 * TabShelf.Popover.rowHeight)
        let many = TabShelf.Popover(count: 11, showsActions: true, width: 180, available: 185)
        #expect(many.width <= 172 && many.height <= 185 && many.listHeight >= TabShelf.Popover.rowHeight)
        #expect(TabShelf.Popover(count: 20, showsActions: true, width: 400, available: 900).listHeight == 5 * TabShelf.Popover.rowHeight)
    }

    @Test func groupGripAndShortDestinationStayAlignedEvenWithTwoLongSpaceNames() {
        for width: CGFloat in [164, 204, 284] {
            for countWidth: CGFloat in [8, 24] {
                let single = TabShelf.Popover.Actions(width: width, countWidth: countWidth, destinationWidth: 26, sourceWidth: nil)
                #expect(single.place.width == 63 && single.place.maxX == width - 9)
                let paired = TabShelf.Popover.Actions(width: width, countWidth: countWidth, destinationWidth: 270, sourceWidth: 200)
                #expect(paired.grip.maxX + 4 <= (paired.back?.minX ?? 0))
                #expect(paired.back?.maxX == paired.place.minX - 4)
                #expect(paired.place.minX >= paired.grip.maxX && paired.place.width >= 58)
                #expect(paired.grip.midY == paired.place.midY && paired.back?.midY == paired.place.midY)
            }
        }
    }

    @Test func aSaturatedSpaceCannotFloodThePopoverOrWashOutTheAction() {
        for hex in ["#C87350", "#4ACE92", "#0528FF", "#FFFFFF", "#171B20"] {
            let day = TabShelf.Tones(themeColor: hex, dark: false)
            let night = TabShelf.Tones(themeColor: hex, dark: true)
            #expect(min(day.paper.r, day.paper.g, day.paper.b) > 0.93)
            #expect(max(night.paper.r, night.paper.g, night.paper.b) < 0.30)
            #expect(day.paper != day.selected && night.paper != night.selected)
            #expect(day.accent != day.selected && night.accent != night.selected)
        }
    }

    @Test func aRowUsesOneSurfaceWithATrailingActionAndAStableIconColumn() {
        for width: CGFloat in [146, 178, 250, 272] {
            let row = TabShelf.Popover.Row(width: width)
            #expect(row.bounds == CGRect(x: 0, y: 0, width: width, height: 48))
            #expect(row.action.maxX == width - 6)
            #expect(row.icon.midY == row.action.midY && row.action.midY == row.bounds.midY)
            #expect(row.icon.width == 18 && row.icon.height == 18)
            #expect(row.text.minX == row.icon.maxX + (width < 180 ? 6 : 10))
            #expect(row.text.maxX + 6 == row.action.minX)
            #expect(row.back == nil)
            let paired = TabShelf.Popover.Row(width: width, showsReturn: true)
            #expect(paired.icon == row.icon && paired.action == row.action)
            #expect(paired.text.width >= 46)
            #expect(paired.back?.minX == paired.text.maxX + 6)
            #expect(paired.back?.maxX == paired.action.minX - 2)
        }
    }

    @Test func trayInsertionAndCancellationShareTimingAndRespectReducedMotion() {
        let arrival = TabShelf.InsertionMotion(entering: true, leaving: false, reduceMotion: false)
        #expect(arrival?.rows == 0.12 && arrival?.line == 0.105)
        #expect(TabShelf.InsertionMotion(entering: true, leaving: true, reduceMotion: false) == arrival)
        #expect(TabShelf.InsertionMotion(entering: false, leaving: true, reduceMotion: false) == arrival)
        #expect(TabShelf.InsertionMotion(entering: false, leaving: false, reduceMotion: false) == nil)
        let reduced = TabShelf.InsertionMotion(entering: true, leaving: false, reduceMotion: true)
        #expect(reduced?.rows == 0 && reduced?.line == 0)
    }

    @Test func dragPreviewsCenterOnTheCursorWithoutCoveringTheCount() {
        let pointer = CGPoint(x: 91.5, y: -12.25)
        for (width, height) in [(180, 32), (267, 37), (328, 40)] {
            let card = TabShelf.Lift(width: CGFloat(width), height: CGFloat(height), at: pointer)
            #expect(card.frame.midX == pointer.x && card.frame.midY == pointer.y)
            #expect(card.frame.size == CGSize(width: min(width - 16, 284), height: height))
            #expect(card.favicon.size == CGSize(width: 16, height: 16))
        }
        let symbol = CGSize(width: 18, height: 13)
        for width: CGFloat in [8, 16, 31.5] {
            let badge = TabShelf.Badge(iconSize: symbol, countSize: CGSize(width: width, height: 15))
            let middle = badge.size.width / 2
            #expect(badge.icon.size == symbol && badge.icon.midY == badge.count.midY)
            #expect(badge.icon.maxX <= middle - 12)
            #expect(badge.count.minX >= middle + 12)
            #expect(badge.count.width >= width && badge.count.maxX < badge.size.width)
        }
    }

    @MainActor @Test func pageUpdatesLeaveStashUndoAvailableUntilTheNextTreeEdit() throws {
        let table = ItemTable()
        var folder = SidebarItem.folder("Work", parent: nil)
        var item = SidebarItem.tab("https://example.test", parent: folder.id)
        folder.children = [item.id, b]
        table[folder.id] = folder
        table[item.id] = item
        var shelf = TabShelf()
        shelf.stage([item.id], in: work)
        let edit = try #require(TabShelf.Reversal(before: TabShelf(), after: shelf, changes: table.structureChangeCount,
                                                  at: Date(), moved: []))
        var tab = try #require(item.tab)
        tab.faviconKey = "updated"
        tab.savedTitle = "Loaded"
        item.data = .tab(tab)
        table[item.id] = item
        table.notify(item.id)
        #expect(edit.applies(to: shelf, changes: table.structureChangeCount, lastClose: nil))
        folder.children.reverse()
        table[folder.id] = folder
        #expect(!edit.applies(to: shelf, changes: table.structureChangeCount, lastClose: nil))
    }

    @Test func consecutiveStashUndosOnlyAcceptTheTreeRestoredByThePreviousStep() throws {
        var history = TabShelf.History()
        var shelf = TabShelf()
        shelf.stage([a], in: work)
        let now = Date()
        let staged = try #require(TabShelf.Reversal(before: TabShelf(), after: shelf, changes: 3, at: now, moved: []))
        let row = try #require(TabShelf.Reversal.Row(id: a, space: work, parent: UUID(), siblings: [a]))
        let placed = try #require(TabShelf.Reversal(before: shelf, after: TabShelf(), changes: 6, at: now, moved: [row]))
        history.record(staged, startingAt: 3, lastClose: nil)
        history.record(placed, startingAt: 3, lastClose: nil)
        // Restoring a moved tab increments the structure counter again.
        history.didUndo(placed, restored: shelf, changes: 9)
        let previous = try #require(history.latest)
        #expect(previous.id == staged.id)
        #expect(previous.applies(to: shelf, changes: 9, lastClose: nil))
        #expect(!previous.applies(to: shelf, changes: 10, lastClose: nil))
        history.didUndo(previous, restored: TabShelf(), changes: 9)
        #expect(history.latest == nil)

        // An unrelated reorder, a later close or a partial restoration breaks the chain.
        for (start, close, restored) in [(4, nil, shelf), (3, now.addingTimeInterval(1), shelf), (3, nil, TabShelf())] {
            history.record(staged, startingAt: 3, lastClose: nil)
            history.record(placed, startingAt: start, lastClose: close)
            history.didUndo(placed, restored: restored, changes: 9)
            #expect(history.latest == nil)
        }
    }

    @Test func undoRestoresInSiblingOrderAndNeverOverridesANewerEditOrClose() throws {
        var before = TabShelf()
        before.stage([a, b, c], in: work)
        var after = before
        after.remove(a)
        after.remove(c)
        let parent = UUID()
        let now = Date()
        let siblings = [b, c, a]
        let moved = [c, a].compactMap {
            TabShelf.Reversal.Row(id: $0, space: work, parent: parent, siblings: siblings)
        }
        let undo = try #require(TabShelf.Reversal(before: before, after: after, changes: 12, at: now, moved: moved))
        #expect(undo.rows.map(\.id) == [a, c])
        #expect(undo.rows[0].insertionIndex(in: [a, c, b]) == 3)
        // Both earlier and later insertions may leave siblings in the original parent.
        for var current in [[a, c, b], [c, a, b], [b, a], [b]] {
            for row in undo.rows {
                var slot = row.insertionIndex(in: current)
                if let index = current.firstIndex(of: row.id) {
                    current.remove(at: index)
                    if index < slot { slot -= 1 }
                }
                current.insert(row.id, at: slot)
            }
            #expect(current == siblings)
        }
        #expect(TabShelf.Reversal.Row(id: a, space: work, parent: parent, siblings: [b]) == nil)
        #expect(undo.applies(to: after, changes: 12, lastClose: nil))
        #expect(!undo.applies(to: before, changes: 12, lastClose: nil))
        #expect(!undo.applies(to: after, changes: 13, lastClose: nil))
        #expect(!undo.applies(to: after, changes: 12, lastClose: now.addingTimeInterval(1)))
        #expect(TabShelf.Reversal(before: before, after: before, changes: 12, at: now, moved: []) == nil)
    }
}
