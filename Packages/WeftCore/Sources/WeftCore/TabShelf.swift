import Foundation

/// A window's temporary references to sidebar rows. Staging never owns a page
/// and is deliberately absent from the saved sidebar and window session.
public struct TabShelf: Equatable, Sendable {
    private struct Entry: Equatable, Sendable {
        let id: UUID
        let source: UUID
    }

    private var entries: [Entry] = []
    public var ids: [UUID] { entries.map(\.id) }
    public init() {}

    public mutating func stage(_ tabs: [UUID], in source: UUID) {
        var seen = Set(ids)
        for id in tabs where seen.insert(id).inserted {
            entries.append(Entry(id: id, source: source))
        }
    }

    /// A picker click commits immediately. Deselecting leaves the other entries in order.
    public mutating func toggle(_ id: UUID, in space: UUID) {
        if entries.contains(where: { $0.id == id && $0.source == space }) {
            remove(id)
        } else {
            stage([id], in: space)
        }
    }

    public mutating func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
    }

    /// Also handles a partial move, a drag out to a different space, or a
    /// close in another window. A failed move leaves its reference intact.
    public func validated(origin: (UUID) -> UUID?) -> Self {
        var result = self
        result.entries.removeAll { origin($0.id) != $0.source }
        return result
    }

    /// Placing a local tab consumes its reference without touching the tree.
    /// In a mixed batch wait for a successful transfer before releasing locals.
    public func afterMove(to destination: UUID, only id: UUID? = nil, origin: (UUID) -> UUID?) -> Self {
        var result = validated(origin: origin)
        let incoming = entries.filter { $0.source != destination && (id == nil || $0.id == id) }
        if incoming.isEmpty || incoming.contains(where: { origin($0.id) == destination }) {
            result.entries.removeAll { $0.source == destination && (id == nil || $0.id == id) }
        }
        return result
    }

    public enum Action: Equatable, Sendable {
        case stage(Int), held(Int), move(Int)
    }

    public func action(in space: UUID, picked: [UUID]) -> Action {
        let staged = Set(ids)
        let new = picked.filter { !staged.contains($0) }.count
        if entries.isEmpty || new > 0 { return .stage(new) }
        return commonSource != space ? .move(entries.count) : .held(entries.count)
    }

    /// SidebarStore repairs selection for one source at a time. It appends
    /// pinned rows but prepends Today, so submit the Today runs last to first.
    public func batches(to space: UUID, only: UUID? = nil, pinned: (UUID) -> Bool) -> [[UUID]] {
        var pins: [[UUID]] = [], today: [[UUID]] = []
        var pinSource: UUID?, todaySource: UUID?
        for entry in entries where entry.source != space && (only == nil || entry.id == only) {
            if pinned(entry.id) {
                if pinSource != entry.source { pins.append([]); pinSource = entry.source }
                pins[pins.count - 1].append(entry.id)
            } else {
                if todaySource != entry.source { today.append([]); todaySource = entry.source }
                today[today.count - 1].append(entry.id)
            }
        }
        return pins + today.reversed()
    }

    public var commonSource: UUID? {
        guard let first = entries.first, entries.allSatisfy({ $0.source == first.source }) else { return nil }
        return first.source
    }

    /// Placing here is always the primary action. Returning is available only
    /// when the selection has one original space distinct from the current one.
    public func returnSource(in space: UUID, only id: UUID? = nil) -> UUID? {
        let source: UUID?
        if let id { source = entries.first { $0.id == id }?.source }
        else { source = commonSource }
        return source == space ? nil : source
    }

    /// A drop anywhere within the original contiguous run leaves its order intact.
    public static func isInPlace(_ rows: [Reversal.Row], parent: UUID, index: Int) -> Bool {
        guard let first = rows.first, (first.index...first.index + rows.count).contains(index) else { return false }
        return rows.enumerated().allSatisfy { offset, row in
            row.parent == parent && row.index == first.index + offset
        }
    }

    /// Restore right to left, before each tab's original successor. Absolute
    /// indices drift when part of the group moved within its original parent.
    public struct Reversal: Sendable {
        public struct Row: Sendable {
            public let id, space, parent: UUID
            fileprivate let index: Int
            private let successor: UUID?
            public let selected: Bool
            public let savedURL, homeTitle: String?

            public init?(id: UUID, space: UUID, parent: UUID, siblings: [UUID], selected: Bool = false, tab: TabData? = nil) {
                guard let index = siblings.firstIndex(of: id) else { return nil }
                self.id = id
                self.space = space
                self.parent = parent
                self.index = index
                self.selected = selected
                successor = siblings.indices.contains(index + 1) ? siblings[index + 1] : nil
                savedURL = tab?.savedURL
                homeTitle = tab?.homeTitle
            }

            /// moveItem expects a slot in the list before detaching the row,
            /// including the slot after its last sibling.
            public func insertionIndex(in siblings: [UUID]) -> Int {
                successor.flatMap { siblings.firstIndex(of: $0) } ?? siblings.count
            }
        }

        public let id = UUID()
        public let before: TabShelf
        public let rows: [Row]
        private let after: TabShelf
        fileprivate var changes: Int
        private let at: Date

        public init?(before: TabShelf, after: TabShelf, changes: Int, at: Date, moved: [Row]) {
            guard before != after else { return nil }
            self.before = before
            self.after = after
            self.changes = changes
            self.at = at
            rows = moved.sorted { $0.index > $1.index }
        }

        public func applies(to shelf: TabShelf, changes: Int, lastClose: Date?) -> Bool {
            shelf == after && changes == self.changes && (lastClose.map { $0 < at } ?? true)
        }
    }

    /// One undo step per stash action in this window. A placement can change
    /// the tree itself, so compare the preceding step against the tree before it ran.
    public struct History: Sendable {
        private var steps: [Reversal] = []
        public var latest: Reversal? { steps.last }
        public init() {}

        public mutating func record(_ edit: Reversal, startingAt changes: Int, lastClose: Date?) {
            if let latest, !latest.applies(to: edit.before, changes: changes, lastClose: lastClose) {
                steps.removeAll()
            }
            steps.append(edit)
            if steps.count > 100 { steps.removeFirst() }
        }

        /// Restoring rows advances the tree counter. Only carry the preceding
        /// step forward if all its tabs actually made it back.
        public mutating func didUndo(_ edit: Reversal, restored: TabShelf, changes: Int) {
            guard latest?.id == edit.id else { return }
            steps.removeLast()
            guard restored == edit.before else { steps.removeAll(); return }
            if !steps.isEmpty { steps[steps.count - 1].changes = changes }
        }
    }

    /// Window coordinates. Keep Undo just above the open drawer or the dock.
    /// The page corner remains available for floating sidebars and short windows.
    public static func undoOrigin(dock: CGRect?, popover: CGRect?, page: CGRect, height: CGFloat) -> CGPoint {
        let fallback = CGPoint(x: page.minX + 12, y: page.minY + 12)
        guard let dock else { return fallback }
        let top = (popover ?? dock).maxY + 8
        guard top + height <= page.maxY else { return fallback }
        return CGPoint(x: popover?.minX ?? (dock.minX + 2), y: top)
    }

    /// Between the edge buttons the tray is always 28 pt tall. The two
    /// buttons have 32 pt targets and the same 28 pt hover surface.
    public struct Dock: Equatable, Sendable {
        public let library, tray, plus: CGRect

        public init(bounds: CGRect) {
            let y = bounds.midY
            library = CGRect(x: bounds.minX - 2, y: y - 16, width: 32, height: 32)
            plus = CGRect(x: bounds.maxX - 30, y: y - 16, width: 32, height: 32)
            tray = CGRect(x: bounds.minX + 32, y: y - 14, width: max(0, bounds.width - 64), height: 28)
        }
    }

    /// Pin the count and checklist. Only the sites between them move as the
    /// stash grows. During selection keep the most recent sites beside the count.
    public struct Layout: Equatable, Sendable {
        public let toggle: CGRect
        public let icons: [CGRect]
        public let moreCount: Int
        public let more, picker, done: CGRect?
        public let firstIcon: Int
        public let showsDividers: Bool

        public init(count: Int, width: CGFloat, picking: Bool = false) {
            let compact = width < 130
            // Done keeps a 24 pt hit height, with room for four sites in a 328 pt sidebar.
            let inset: CGFloat = picking ? 2 : compact ? 0 : 3
            let trailing: CGFloat = picking ? (width >= 180 ? 46 : 24) : (compact ? 24 : 28)
            let end = max(0, width - inset - trailing)
            let control = CGRect(x: end, y: 2, width: min(width, trailing), height: 24)
            done = picking ? control : nil
            picker = !picking && count > 0 ? control : nil
            let pitch: CGFloat = picking ? 21 : compact ? 20 : 26
            let digits = String(count).count
            let lead: CGFloat = picking ? (width >= 180 ? 96 : 46)
                : compact ? 32 : 39 + 7 * CGFloat(digits - 1)
            let gap: CGFloat = compact ? 0 : 7
            let left = min(inset, end)
            let size = min(lead, max(0, end - left - (picking ? 4 : 0)))
            toggle = !picking && count == 0 ? CGRect(x: 0, y: 2, width: width, height: 24)
                : CGRect(x: left, y: 2, width: size, height: 24)
            let start = toggle.maxX + gap
            let slots = min(count, picking ? 4 : 6, Int(max(0, end - start - gap + (compact ? 0 : 2)) / pitch))
            let visible = picking ? slots : min(5, count > slots ? max(0, slots - 1) : slots)
            firstIcon = picking ? count - visible : 0
            showsDividers = !compact && slots > 0
            func slot(_ index: Int) -> CGRect {
                CGRect(x: start + CGFloat(index) * pitch, y: 2, width: compact ? pitch : pitch - 2, height: 24)
            }
            icons = (0..<visible).map(slot)
            moreCount = count - visible
            more = visible < slots ? slot(visible) : nil
        }
    }

    /// A popover needs predictable contrast even above a saturated glass
    /// sidebar. Keep most of the theme colour in the highlight and actions.
    public struct Tones: Equatable, Sendable {
        public let paper, selected, accent: RGB

        public init(themeColor: String?, dark: Bool) {
            let tint = SpaceTheme.tintedLight(themeColor)
            let shade = SpaceTheme.shadedDark(themeColor)
            if dark {
                paper = RGB(0.16, 0.17, 0.19).mixed(with: shade, 0.12)
                accent = SpaceTheme.midTone(themeColor).mixed(with: .white, 0.49)
            } else {
                paper = RGB.white.mixed(with: tint, 0.14)
                accent = shade.mixed(with: RGB(0.12, 0.18, 0.20), 0.12)
            }
            selected = paper.mixed(with: accent, dark ? 0.19 : 0.105)
        }
    }

    /// The line leads the two neighbouring rows slightly. Use the same
    /// timing on exit so that cancelling closes the gap smoothly.
    public struct InsertionMotion: Equatable, Sendable {
        public let rows, line: TimeInterval

        public init?(entering: Bool, leaving: Bool, reduceMotion: Bool) {
            guard entering || leaving else { return nil }
            rows = reduceMotion ? 0 : 0.12
            line = reduceMotion ? 0 : 0.105
        }
    }

    /// Center the preview at the current pointer, regardless of where the drag began.
    public static func centeredFrame(size: CGSize, at point: CGPoint) -> CGRect {
        CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
               width: size.width, height: size.height)
    }

    public struct Lift: Equatable, Sendable {
        public let frame: CGRect
        public let favicon: CGRect

        public init(width: CGFloat, height: CGFloat, at pointer: CGPoint) {
            let size = CGSize(width: max(0, min(284, width - 16)), height: height)
            frame = TabShelf.centeredFrame(size: size, at: pointer)
            favicon = CGRect(x: 10, y: floor(height / 2) - 8, width: 16, height: 16)
        }
    }

    /// Keep the closed hand between the tray symbol and the count, even for three digits.
    public struct Badge: Equatable, Sendable {
        public let size: CGSize
        public let icon, count: CGRect

        public init(iconSize: CGSize, countSize: CGSize) {
            let column = ceil(max(iconSize.width, countSize.width))
            let half = 8 + column + 12
            size = CGSize(width: half * 2, height: 28)
            let inset = 8 + column / 2
            icon = TabShelf.centeredFrame(size: iconSize, at: CGPoint(x: inset, y: size.height / 2))
            count = TabShelf.centeredFrame(size: countSize, at: CGPoint(x: size.width - inset, y: size.height / 2))
        }
    }

    public struct Popover: Equatable, Sendable {
        /// The body extends underneath the action. Only the text column
        /// reserves a gutter, keeping the hover shape unbroken.
        public struct Row: Equatable, Sendable {
            public let bounds, icon, text, action: CGRect

            public let back: CGRect?
            public let compact: Bool

            public init(width: CGFloat, showsReturn: Bool = false) {
                bounds = CGRect(x: 0, y: 0, width: width, height: Popover.rowHeight - 1)
                compact = width < 180
                let inset: CGFloat = compact ? 6 : 10
                icon = CGRect(x: inset, y: bounds.midY - 9, width: 18, height: 18)
                action = CGRect(x: width - 34, y: bounds.midY - 14, width: 28, height: 28)
                back = showsReturn ? action.offsetBy(dx: -action.width - 2, dy: 0) : nil
                let x = icon.maxX + inset
                text = CGRect(x: x, y: bounds.midY - 17, width: max(0, (back ?? action).minX - x - 6), height: 34)
            }
        }

        public static let rowHeight: CGFloat = 49
        public static let tail: CGFloat = 8
        public let width: CGFloat
        public let controls: CGFloat
        public let listHeight: CGFloat
        public var height: CGFloat { listHeight + controls + 12 + Self.tail }

        /// Preserve the destination name before spending space on the return label.
        public struct Actions: Equatable, Sendable {
            public let grip, place: CGRect
            public let back: CGRect?

            public init(width: CGFloat, countWidth: CGFloat, destinationWidth: CGFloat, sourceWidth: CGFloat?) {
                let handle = max(36, ceil(countWidth) + 26)
                let room = max(0, width - 18 - handle - 4)
                let reserve: CGFloat = sourceWidth == nil ? 0 : 32
                let desired = max(58, ceil(destinationWidth) + 37)
                let limit = room < 140 || sourceWidth == nil ? room - reserve : max(room - 108, floor(room * 0.55))
                let size = max(0, min(desired, limit))
                grip = CGRect(x: 9, y: 10, width: handle, height: 26)
                place = CGRect(x: width - 9 - size, y: 10, width: size, height: 26)
                if let sourceWidth {
                    let available = max(0, room - size - 4)
                    let backWidth = available < 46 ? min(28, available) : min(available, ceil(sourceWidth) + 31)
                    back = CGRect(x: place.minX - 4 - backWidth, y: 10, width: backWidth, height: 26)
                } else {
                    back = nil
                }
            }
        }

        public init(count: Int, showsActions: Bool, width: CGFloat, available: CGFloat) {
            self.width = max(0, min(284, width - 16))
            controls = showsActions ? 37 : 0
            listHeight = min(CGFloat(min(5, count)) * Self.rowHeight, max(0, available - controls - 12 - Self.tail))
        }
    }
}
