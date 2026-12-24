import Foundation
import Testing
import WeftCore

struct SpaceSwitcherLayoutTests {
    let order = (0..<5).map { _ in UUID() }

    @Test func wrapsEverySpaceInDockOrderAndDoesNotReshuffleOnSelection() throws {
        for (count, expected) in [(2, [2]), (3, [3]), (4, [2, 2]), (5, [3, 2]), (7, [3, 3, 1]), (8, [3, 3, 2])] {
            let ids = (0..<count).map { _ in UUID() }
            let layout = try #require(SpaceSwitcherLayout(order: ids, active: ids[0], width: 246))
            #expect(layout.height == CGFloat(expected.count * 30 + 6))
            #expect(layout.order == ids)
            #expect(layout.frame(for: UUID()) == nil)
            var start = 0
            for (row, columns) in expected.enumerated() {
                let frames = ids[start..<(start + columns)].compactMap { layout.frame(for: $0) }
                #expect(frames.count == columns)
                #expect(frames.first?.minX == 0)
                if columns == expected[0] { #expect(frames.last?.maxX == 246) }
                for (column, frame) in frames.enumerated() {
                    #expect(frame.minX == layout.frame(for: ids[column])?.minX)
                    #expect(frame.width == layout.frame(for: ids[column])?.width)
                }
                #expect(frames.allSatisfy { $0.minY == CGFloat(3 + 30 * row) && $0.height == 30 })
                for (lhs, rhs) in zip(frames, frames.dropFirst()) { #expect(lhs.maxX == rhs.minX) }
                start += columns
            }
            let last = try #require(SpaceSwitcherLayout(order: ids, active: ids.last!, width: 246))
            for id in ids { #expect(layout.frame(for: id) == last.frame(for: id)) }
        }
    }

    @Test func narrowerWidthsWrapAndTallGridsKeepRoomForTabs() throws {
        for (width, rows) in [(312, 2), (204, 2), (203, 3), (148, 3), (110, 5)] {
            let layout = try #require(SpaceSwitcherLayout(order: order, active: order[4], width: CGFloat(width)))
            #expect(layout.height == CGFloat(6 + rows * 30))
            #expect(layout.frame(for: order[4])?.maxY == layout.height - 3)
            #expect(layout.displayHeight(available: 600) == layout.height)
            #expect(layout.displayHeight(available: 134) == 36)
        }
    }

    @Test func unequalFavoritesKeepTheGridAtTheSameHeightWithoutPushingTabsOffscreen() throws {
        let grid = try #require(SpaceSwitcherLayout(order: order, active: order[0], width: 246))
        let heights: [CGFloat] = [47, 102, 97, 47]
        for current in heights {
            #expect(grid.favoritesBottom(current: current, heights: heights, available: 570) == 102)
        }
        #expect(grid.favoritesBottom(current: nil, heights: [], available: 570) == nil)
        #expect(grid.favoritesBottom(current: 47, heights: [47, 680], available: 570) == 47)
    }

    @Test func emptyFavoritesCardKeepsTabRowGlyphsOnWholePoints() throws {
        let grid = try #require(SpaceSwitcherLayout(order: order, active: order[0], width: 312))
        for height: CGFloat in [47, 97.5] {
            #expect(grid.favoritesBottom(current: height, heights: [47, 97.5], available: 570) == 97)
        }
    }

    @Test func iconMatchesFoldersAndTextCentersIndependently() {
        // The segment is two points inside the cell, which starts at the tab row's edge.
        for width: CGFloat in [78, 104, 152] {
            let segment = CGRect(x: 2, y: 5, width: width, height: 26)
            for name: CGFloat in [18, 26, 62, 240] {
                let content = SpaceSwitcherLayout.content(in: segment, titleWidth: name)
                #expect(content.icon.minX == 10)
                if name <= 26 {
                    #expect(content.title.midX == segment.midX + 5)
                }
                #expect(content.title.minX >= content.icon.maxX + 5)
                #expect(content.icon.midY == segment.midY)
                #expect(content.title.midY == segment.midY - 0.5)
                #expect(content.title.maxX <= segment.maxX - 5)
            }
        }
    }

    @Test func shorterNamesAndPartialRowsKeepTheirColumn() throws {
        let grid = try #require(SpaceSwitcherLayout(order: order, active: order[1], width: 312))
        let first = try #require(grid.frame(for: order[1]))
        let last = try #require(grid.frame(for: order[4]))
        let short = SpaceSwitcherLayout.content(in: first.insetBy(dx: 2, dy: 2), titleWidth: 18)
        let long = SpaceSwitcherLayout.content(in: last.insetBy(dx: 2, dy: 2), titleWidth: 60)
        #expect(short.icon.midX == long.icon.midX)
        #expect(short.title.midX == first.midX + 5)
        #expect(long.title.minX == long.icon.maxX + 5)
    }

    @Test func narrowCellsPreserveTheIconAndTwoChineseCharacters() {
        let segment = CGRect(x: 2, y: 5, width: 64, height: 26)
        let content = SpaceSwitcherLayout.content(in: segment, titleWidth: 260)
        #expect(content.icon.minX == 10)
        #expect(content.title.minX - content.icon.maxX >= 5)
        #expect(content.title.width >= 26)
        #expect(content.title.maxX <= segment.maxX - 5)
    }

    @Test func dragUsesOriginalSlotsAndCanAppendInAPartialRow() throws {
        let grid = try #require(SpaceSwitcherLayout(order: order, active: order[0], width: 245))
        #expect(grid.destination(at: CGPoint(x: 81, y: 32)) == order[0])
        #expect(grid.destination(at: CGPoint(x: 82, y: 32)) == order[1])
        #expect(grid.destination(at: CGPoint(x: 82, y: 33)) == order[4])
        #expect(grid.destination(at: CGPoint(x: 222, y: 46)) == order[4])
        #expect(grid.destination(at: CGPoint(x: 245, y: 20)) == nil)
        #expect(grid.destination(at: CGPoint(x: -1, y: 20)) == nil)
        #expect(grid.destination(at: CGPoint(x: 110, y: 66)) == nil)
        #expect(grid.moving(order[3], to: order[1]) == [order[0], order[3], order[1], order[2], order[4]])
        #expect(grid.moving(order[0], to: order[4]) == Array(order.dropFirst()) + [order[0]])
        #expect(grid.moving(order[4], to: order[4]) == order)
        #expect(grid.moving(UUID(), to: order[3]) == order)
    }

    @Test func handlesTwoSpacesAndLeavesSingleAndStandaloneHeadersAlone() {
        let pair = Array(order.prefix(2))
        #expect(SpaceSwitcherLayout(order: pair, active: pair[1], width: 312)?.order == pair)
        #expect(SpaceSwitcherLayout(order: [pair[0]], active: pair[0], width: 312) == nil)
        #expect(SpaceSwitcherLayout(order: order, active: UUID(), width: 312) == nil)
        #expect(SpaceSwitcherLayout(order: [], active: UUID(), width: 312) == nil)
        #expect(SpaceSwitcherLayout(order: order, active: pair[0], width: 0) == nil)
    }
}
