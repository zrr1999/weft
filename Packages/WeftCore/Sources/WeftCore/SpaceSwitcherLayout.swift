import Foundation

/// All spaces keep their dock order. Balance the rows so four spaces form two pairs.
public struct SpaceSwitcherLayout: Equatable, Sendable {
    public let order: [UUID]
    public let height: CGFloat
    public let width: CGFloat
    private let frames: [UUID: CGRect]
    private static let pitch: CGFloat = 30
    private static let tabRoom: CGFloat = 96

    public init?(order: [UUID], active: UUID, width: CGFloat) {
        guard order.count > 1, order.contains(active), width.isFinite, width > 0 else { return nil }
        let capacity = max(1, Int(min(width / 68, 3)))
        let rows = (order.count + capacity - 1) / capacity
        // Four spaces use two pairs. Partial rows keep the column edges above them.
        let columns = (order.count + rows - 1) / rows
        let cell = width / CGFloat(columns)
        var frames: [UUID: CGRect] = [:]
        for (index, id) in order.enumerated() {
            let col = index % columns
            let left = (CGFloat(col) * cell).rounded()
            let right = col == columns - 1 ? width : (CGFloat(col + 1) * cell).rounded()
            frames[id] = CGRect(x: left, y: 3 + CGFloat(index / columns) * Self.pitch,
                                width: right - left, height: Self.pitch)
        }
        self.order = order
        self.width = width
        self.frames = frames
        height = CGFloat(rows) * Self.pitch + 6
    }

    public func frame(for id: UUID) -> CGRect? { frames[id] }

    /// Keep a shared top edge even if two spaces have different numbers of favorites.
    /// One unusually tall collection should not obscure the tabs of every other space.
    public func favoritesBottom(current: CGFloat?, heights: [CGFloat], available: CGFloat) -> CGFloat? {
        let limit = available - 8 - 36 - Self.tabRoom
        let bottom = heights.reduce(current) { bottom, h in
            h <= limit && h > (bottom ?? 0) ? h : bottom
        }
        // The empty card ends at a half point. Keep the shared row origin on whole
        // points too, as the glyph buttons round their centres in window coordinates.
        return bottom.map { floor($0) }
    }

    /// Scroll only a tall grid, keeping at least one row of spaces and room for tabs.
    public func displayHeight(available: CGFloat) -> CGFloat {
        let rows = max(1, floor((available - Self.tabRoom - 6) / Self.pitch))
        return min(height, rows * Self.pitch + 6)
    }

    /// Hit-test the original grid even as neighbours make room. The unused end of
    /// a short final row is a valid place to append. Outside the grid cancels.
    public func destination(at point: CGPoint) -> UUID? {
        guard CGRect(x: 0, y: 0, width: width, height: height).contains(point) else { return nil }
        let p = CGPoint(x: point.x, y: min(height - 4, max(3, point.y)))
        return order.first { frames[$0]?.contains(p) == true } ?? order.last
    }

    /// Insert at the destination's original index, matching SidebarStore.moveSpace.
    public func moving(_ id: UUID, to destination: UUID) -> [UUID] {
        guard id != destination, let from = order.firstIndex(of: id),
              let to = order.firstIndex(of: destination) else { return order }
        var proposed = order
        proposed.remove(at: from)
        proposed.insert(id, at: to)
        return proposed
    }

    /// Flipped coordinates. The icon lines up with the folders below. Centre the
    /// name independently, allowing for the icon's weight and the text baseline.
    public static func content(in segment: CGRect, titleWidth: CGFloat) -> (icon: CGRect, title: CGRect) {
        let size: CGFloat = 16, margin: CGFloat = 5
        let icon = CGRect(x: segment.minX + 8, y: segment.midY - size / 2, width: size, height: size)
        let start = icon.maxX + margin, end = segment.maxX - margin
        let width = min(ceil(titleWidth), max(0, end - start))
        let centered = segment.midX + 5 - width / 2
        let x = max(start, min((centered * 2).rounded() / 2, end - width))
        return (icon, CGRect(x: x, y: segment.minY - 0.5, width: width, height: segment.height))
    }
}
