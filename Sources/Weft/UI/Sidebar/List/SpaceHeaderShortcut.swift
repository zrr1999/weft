import AppKit

/// A full-size drop target and switch button beside the current space's name.
final class SpaceHeaderShortcut: SpaceSwitchButton {
    private let icon = NSImageView()
    private let name = NSTextField.sidebarLabel(size: 13, weight: .medium)
    private let actions: SidebarActions
    private var palette = SidebarColors()
    private var hovering = false

    var iconRect: NSRect { icon.frame }

    /// One renderer for either state. Unassigned spaces get a neutral outline at the
    /// same scale as a custom icon, without changing the stored icon or the dock.
    static func image(for space: Space) -> NSImage? {
        SpaceMenuIcon.image(for: space) ?? SidebarSymbols.image("rectangle.stack", size: 12, weight: .regular)
    }

    init(spaceID: UUID, store: SidebarStore, ui: SidebarUIState, actions: SidebarActions) {
        self.actions = actions
        super.init(spaceID: spaceID, store: store, ui: ui)
        layer?.cornerRadius = 7
        name.lineBreakMode = .byTruncatingMiddle
        addSubview(icon)
        addSubview(name)
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(space: Space, colors: SidebarColors) {
        palette = colors
        name.stringValue = space.title
        setAccessibilityLabel(space.title)
        icon.image = Self.image(for: space)
        needsLayout = true
        refresh()
    }

    override func updateDropHighlight() { refresh() }

    enum Reordering { case lifted, stationary }
    var reordering: Reordering? {
        didSet {
            let lifted = reordering == .lifted
            layer?.zPosition = lifted ? 1 : 0
            layer?.shadowOpacity = lifted ? 0.24 : 0
            layer?.shadowRadius = 5
            layer?.shadowOffset = CGSize(width: 0, height: -2)
            layer?.masksToBounds = false
            if selected { name.font = .systemFont(ofSize: 13, weight: .semibold) }
            refresh()
        }
    }

    /// A wrapped neighbour fades into its new row instead of flying
    /// diagonally across the names in between.
    func slide(to slot: CGRect) {
        let old = frame
        guard old != slot else { return }
        frame = slot
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let wrap = old.minY != slot.minY
        let animation = CABasicAnimation(keyPath: wrap ? "opacity" : "transform.translation.x")
        animation.fromValue = wrap ? 0.25 : old.midX - slot.midX
        animation.toValue = wrap ? 1 : 0
        animation.duration = 0.15
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer?.add(animation, forKey: "spaceReorder")
    }

    private func refresh() {
        let lifted = reordering == .lifted
        let lit = selected || lifted || targeted || (hovering && reordering == nil)
        name.textColor = lit ? palette.textPrimary : palette.textPrimary.withAlphaComponent(0.70)
        icon.contentTintColor = name.textColor
        let card = palette.isDark ? NSColor(white: 0.26, alpha: 0.98) : NSColor.white.withAlphaComponent(0.98)
        let fill = selected ? palette.selectedFill : lit ? palette.hoverFill : .clear
        layer?.backgroundColor = (lifted ? card : fill).cgColor
    }

    override func layout() {
        super.layout()
        let textWidth = name.attributedStringValue.size().width
        let content = SpaceSwitcherLayout.content(in: bounds, titleWidth: textWidth)
        toolTip = textWidth > content.title.width ? name.stringValue : nil
        icon.frame = content.icon
        let height = name.intrinsicContentSize.height
        name.frame = content.title.insetBy(dx: -SidebarText.inset, dy: (bounds.height - height) / 2)
    }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; refresh() }
    override func mouseExited(with event: NSEvent) { hovering = false; refresh() }
    override func mouseDown(with event: NSEvent) { superview?.mouseDown(with: event) }
    override func mouseDragged(with event: NSEvent) { superview?.mouseDragged(with: event) }
    override func mouseUp(with event: NSEvent) { superview?.mouseUp(with: event) }

    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    func contextMenu() -> NSMenu? {
        SpaceMenu.make(spaceID: spaceID, store: store, ui: ui, actions: actions, anchor: self, from: .dock) { [ui, spaceID] in
            ui.renamingSpaceID = spaceID
        }
    }
}
