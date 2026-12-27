import AppKit

/// The same activation and drag behavior in the dock and the expanded list.
final class TabShelfIcon: NSView {
    private let mark = SidebarFaviconView(size: 16)
    private(set) var id: UUID?
    private var colors = SidebarColors()
    private var down: NSPoint?
    private weak var shelf: TabShelfView?
    var isPicking = false {
        didSet { if oldValue != isPicking { setAccessibilityElement(!isPicking) } }
    }
    private var selected = false
    private var focused: UUID?

    func match(_ other: UUID?) {
        guard other != focused else { return }
        focused = other
        refresh()
    }

    var showsReturn = false {
        didSet { if oldValue != showsReturn { needsLayout = true } }
    }

    private var titleLabel: NSTextField?
    private var subtitle: NSTextField?
    private var detailText = ""
    private var compactDetail = ""
    override var isFlipped: Bool { true }

    init(shelf: TabShelfView, row: Bool = false) {
        self.shelf = shelf
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = row ? 10 : 7
        layer?.cornerCurve = .continuous
        mark.frame = row ? TabShelf.Popover.Row(width: 0).icon : CGRect(x: 4, y: 4, width: 16, height: 16)
        addSubview(mark)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ id: UUID, item: SidebarItem, favicons: FaviconCache, colors: SidebarColors, selected: Bool,
              detail: String? = nil, compactDetail: String? = nil) {
        if self.id != id { focused = nil }
        self.id = id
        self.selected = selected
        let action = String(localized: "Show Original Tab")
        let help = [detail, action].compactMap { $0 }.joined(separator: " · ")
        toolTip = "\(item.displayTitle) · \(help)"
        setAccessibilityLabel(item.displayTitle)
        setAccessibilityHelp(help)
        let key = item.tab?.iconKey
        mark.show(favicons.image(forKey: key), flip: favicons.glyphIsDark(forKey: key) == colors.isDark, colors: colors)
        self.colors = colors
        if let detail {
            if titleLabel == nil {
                let title = NSTextField.sidebarLabel(size: 13, weight: .semibold)
                let host = NSTextField.sidebarLabel(size: 11)
                addSubview(title)
                addSubview(host)
                titleLabel = title
                subtitle = host
            }
            titleLabel?.stringValue = item.displayTitle
            titleLabel?.textColor = colors.textPrimary
            detailText = detail
            self.compactDetail = compactDetail ?? detail
            needsLayout = true
            subtitle?.textColor = colors.textSecondary
        }
        refresh()
    }

    override func layout() {
        super.layout()
        guard let titleLabel else {
            mark.frame.origin = CGPoint(x: floor(bounds.midX) - 8, y: floor(bounds.midY) - 8)
            return
        }
        let row = TabShelf.Popover.Row(width: bounds.width, showsReturn: showsReturn)
        mark.frame = row.icon
        titleLabel.frame = CGRect(x: row.text.minX, y: row.text.minY, width: row.text.width, height: 17)
        let text = row.compact ? compactDetail : detailText
        if subtitle?.stringValue != text { subtitle?.stringValue = text }
        subtitle?.frame = CGRect(x: row.text.minX, y: row.text.maxY - 15, width: row.text.width, height: 15)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isPicking || super.hitTest(point) == nil ? nil : self }

    private func refresh() {
        let lit = !isPicking && (focused.map { $0 == id } ?? selected)
        let fill = colors.selectedFill
        layer?.backgroundColor = (lit ? fill : .clear).cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { if !isPicking { shelf?.highlight(id) } }
    override func mouseExited(with event: NSEvent) {
        if focused == id { shelf?.highlight(nil) }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { shelf?.shelfMenu(for: id) }
    override var mouseDownCanMoveWindow: Bool { false }

    func card(title: String, layout: TabShelf.Lift) -> NSImage {
        let rep = mark.bitmapImageRepForCachingDisplay(in: mark.bounds)
        if let rep { mark.cacheDisplay(in: mark.bounds, to: rep) }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let label = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: WeftMetrics.titleSize, weight: .medium),
            .foregroundColor: colors.textPrimary, .paragraphStyle: style,
        ])
        let textHeight = ceil(label.size().height)
        return SpaceListView.dragCard(size: layout.frame.size, dark: colors.isDark) { rect in
            // Preserve the card under the transparent pixels of a round site icon.
            rep?.draw(in: layout.favicon, from: .zero, operation: .sourceOver,
                      fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high])
            let x = layout.favicon.maxX + 10
            label.draw(in: CGRect(x: x, y: floor(rect.midY - textHeight / 2),
                                  width: max(0, rect.width - x - 10), height: textHeight))
        }
    }

    override func mouseDown(with event: NSEvent) { down = event.locationInWindow }
    override func mouseDragged(with event: NSEvent) {
        guard let down, let id,
              hypot(event.locationInWindow.x - down.x, event.locationInWindow.y - down.y) >= 3 else { return }
        self.down = nil
        shelf?.drag(id, from: self, event: event)
    }
    override func mouseUp(with event: NSEvent) {
        defer { down = nil }
        if down != nil, bounds.contains(convert(event.locationInWindow, from: nil)) { _ = accessibilityPerformPress() }
    }
    override func accessibilityPerformPress() -> Bool {
        guard let id, let shelf else { return false }
        shelf.activate(id)
        return true
    }
}
