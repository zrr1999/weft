import AppKit

/// A reorder previews a gap in the original grid. No store writes, page
/// changes or drag pasteboard sessions until mouse-up.
@MainActor
final class SpaceHeaderDrag {
    let id: UUID
    private let grid: SpaceSwitcherLayout
    private let cells: [UUID: SpaceHeaderShortcut]
    private let active: SpaceHeaderShortcut
    private let offset: CGPoint
    private let marker = CAShapeLayer()
    private var destination: UUID?
    private var escape: Any?
    private var scroll: Timer?
    private var pointer = CGPoint.zero
    private weak var header: SpaceHeaderView?

    init(header: SpaceHeaderView, grid: SpaceSwitcherLayout, id: UUID, start: CGPoint,
         active: SpaceHeaderShortcut, shortcuts: [UUID: SpaceHeaderShortcut], cancel: @escaping () -> Void) {
        self.header = header
        self.grid = grid
        self.id = id
        self.active = active
        var cells = shortcuts
        cells[active.spaceID] = active
        self.cells = cells
        let origin = grid.frame(for: id)?.origin ?? start
        offset = CGPoint(x: start.x - origin.x, y: start.y - origin.y)
        header.addSubview(active)
        for cell in cells.values {
            cell.reordering = cell.spaceID == id ? .lifted : .stationary
        }
        marker.lineDashPattern = [4, 3]
        marker.lineWidth = 1.5
        marker.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor
        marker.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor
        marker.actions = ["path": NSNull(), "hidden": NSNull()]
        header.layer?.insertSublayer(marker, at: 0)
        NSCursor.closedHand.push()
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            cancel()
            return nil
        }
    }

    func update(pointer: CGPoint) {
        self.pointer = pointer
        guard let header, let cell = cells[id] else { return }
        let p = header.convert(pointer, from: nil)
        let area = header.visibleRect
        let target = area.contains(p) ? grid.destination(at: p) : nil
        if destination != target || marker.path == nil {
            destination = target
            let slot = target ?? id
            let order = grid.moving(id, to: slot)
            for (position, item) in zip(grid.order, order) where item != id {
                guard let frame = grid.frame(for: position) else { continue }
                cells[item]?.slide(to: frame.insetBy(dx: 2, dy: 2))
            }
            marker.isHidden = target == nil
            if let gap = grid.frame(for: slot)?.insetBy(dx: 3, dy: 3) {
                marker.path = CGPath(roundedRect: gap, cornerWidth: 6, cornerHeight: 6, transform: nil)
            }
        }
        let x = min(max(area.minX + 2, p.x - offset.x + 2), area.maxX - cell.frame.width - 2)
        let y = min(max(area.minY + 2, p.y - offset.y), area.maxY - cell.frame.height - 2)
        cell.setFrameOrigin(CGPoint(x: x, y: y))
        // Holding the pointer at a clipped edge must keep scrolling even
        // when AppKit stops sending mouseDragged events.
        if scroll == nil, target != nil,
           (p.y < area.minY + 10 && area.minY > 0 || p.y > area.maxY - 10 && area.maxY < grid.height) {
            scroll = Timer.scheduledTimer(withTimeInterval: 0.24, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.scrollOneRow() }
            }
        }
    }

    private func scrollOneRow() {
        scroll = nil
        guard let header, let row = grid.frame(for: id) else { return }
        let p = header.convert(pointer, from: nil), area = header.visibleRect
        guard area.contains(p), p.y < area.minY + 10 || p.y > area.maxY - 10 else { return }
        header.scrollToVisible(area.offsetBy(dx: 0, dy: p.y < area.midY ? -row.height : row.height))
        update(pointer: pointer)
    }

    func finish(at point: CGPoint?) -> UUID? {
        if let escape { NSEvent.removeMonitor(escape) }
        scroll?.invalidate()
        NSCursor.pop()
        marker.removeFromSuperlayer()
        active.removeFromSuperview()
        for cell in cells.values { cell.reordering = nil }
        guard let point, header?.visibleRect.contains(point) == true else { return nil }
        return grid.destination(at: point)
    }
}
