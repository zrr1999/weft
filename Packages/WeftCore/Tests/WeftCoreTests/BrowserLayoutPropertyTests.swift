import CoreGraphics
import WeftCore
import Foundation
import Testing

struct BrowserLayoutPropertyTests {
    @Test(.bug("https://github.com/amenophis/arbalete/commit/2c944c1ef8f3188b03fe423f58de5b2c004fb615"), arguments: 0..<32)
    func favoritesStayBalancedAndHittableAsTheSidebarChanges(seed: Int) {
        var random = SplitMix(seed: UInt64(seed))
        let count = Int.random(in: 1...32, using: &random)
        for width in [CGFloat.random(in: 92...360, using: &random), 101, 157, 212] {
            for density in [SidebarDensity.arc, .compact] {
                let grid = FavoritesLayout(count: count, width: width, density: density)
                let frames = (0..<count).map(grid.frame(at:))
                let rows = Dictionary(grouping: frames, by: \.minY)
                // Fewest rows that fit, then the smallest equal-width column count for that many rows.
                let capacity = max(1, min(4, Int((width + 8) / 55)))
                let rowCount = (count + capacity - 1) / capacity
                let columns = (count + rowCount - 1) / rowCount
                #expect(rows.count == rowCount && rows.values.map(\.count).max() == columns)
                for (slot, frame) in frames.enumerated() {
                    #expect(grid.slot(at: CGPoint(x: frame.midX, y: frame.midY)) == slot)
                    #expect(frame.minX >= 0 && frame.maxX <= width + 0.25 && frame.width == frames[0].width)
                }
            }
        }
    }

    @Test(.bug("https://github.com/amenophis/arbalete/commit/3e7a83bc9226f6ef2017ab4021b1615ab3241309"), arguments: 0..<32)
    func aDividerDragRedistributesOnlyItsTwoActualPanes(seed: Int) throws {
        var random = SplitMix(seed: UInt64(seed))
        let count = Int.random(in: 2...4, using: &random)
        let ids = (0..<count).map { _ in UUID() }
        let initial = ids.map { SplitPaneLayout.Pane(id: $0, factor: CGFloat.random(in: 1...3, using: &random)) }
        for orientation in [SplitOrientation.horizontal, .vertical] {
            var layout = SplitPaneLayout(panes: initial, orientation: orientation, containerSize: CGSize(width: 2400, height: 2400))
            let length: (CGRect) -> CGFloat = { orientation == .horizontal ? $0.width : $0.height }
            for _ in 0..<12 {
                let divider = Int.random(in: 0..<(count - 1), using: &random)
                let delta = CGFloat(Int.random(in: -30...30, using: &random))
                let before = layout.compute().frames
                let factors = layout.dragging(dividerAfter: divider, by: delta, snapDistance: 0).factors
                layout.panes = try ids.map { .init(id: $0, factor: try #require(factors[$0])) }
                let after = layout.compute().frames
                let left = length(try #require(before[ids[divider]]))
                let right = length(try #require(before[ids[divider + 1]]))
                // Away from the minimum-size clamp, the signed change is the actual pointer movement.
                for (i, id) in ids.enumerated() {
                    let old = length(try #require(before[id])), new = length(try #require(after[id]))
                    if i != divider && i != divider + 1 { #expect(abs(new - old) <= 0.5) }
                    if min(left, right) > 270 {
                        let change = i == divider ? delta : (i == divider + 1 ? -delta : 0)
                        #expect(abs(new - old - change) <= 0.5)
                    }
                }
                let pair = length(try #require(after[ids[divider]])) + length(try #require(after[ids[divider + 1]]))
                #expect(abs(pair - left - right) <= 0.5)
            }
        }
    }

    @Test(.bug("https://github.com/amenophis/arbalete/commit/5bb7c1cf0d9822b6b23dc5cce37afae1cac3086b"), arguments: 0..<32)
    func aSelectedPaletteRowStaysVisibleAcrossResultAndBannerChanges(seed: Int) {
        var random = SplitMix(seed: UInt64(seed))
        var first = 0
        for _ in 0..<48 {
            let count = Int.random(in: 1...CommandBarRowWindow.maxSuggestions, using: &random)
            let shown = CommandBarRowWindow.shown(count: count, banner: Bool.random(using: &random))
            let selected = Int.random(in: 0..<count, using: &random)
            let valid = (0...(count - shown)).filter { ($0..<($0 + shown)).contains(selected) }
            let expected = valid.min { abs($0 - first) < abs($1 - first) }
            first = CommandBarRowWindow.first(selected: selected, count: count, shown: shown, previous: first)
            #expect(first == expected)
        }
    }
}
