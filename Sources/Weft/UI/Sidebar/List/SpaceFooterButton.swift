import AppKit

/// Icon controls expose their full action as a tooltip and VoiceOver label.
final class SpaceFooterButton: NSButton {
    enum Style { case plain, selected, subtle, filled }

    var contextMenu: () -> NSMenu? = { nil }
    var onPress: () -> Void = {}
    private var colors = SidebarColors()
    private var hovering = false
    private var style: Style = .plain
    var onHover: (Bool) -> Void = { _ in }
    var onDrag: ((NSEvent) -> Void)? {
        didSet { if (oldValue == nil) != (onDrag == nil) { window?.invalidateCursorRects(for: self) } }
    }
    private var tint: NSColor?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        isBordered = false
        imageHugsTitle = true
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.imageDimsWhenDisabled = false
        cell?.lineBreakMode = .byTruncatingTail
        layer?.cornerRadius = 7
        font = .systemFont(ofSize: 12, weight: .medium)
        target = self
        action = #selector(press)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func press() { onPress() }
    override func menu(for event: NSEvent) -> NSMenu? { contextMenu() }

    func show(_ symbol: String?, text: String = "", label: String, colors: SidebarColors,
              style: Style = .plain, tint: NSColor? = nil) {
        self.colors = colors
        self.style = style
        self.tint = tint
        title = symbol == nil || text.isEmpty ? text : "\u{2005}" + text
        image = symbol.flatMap { SidebarSymbols.image($0, size: 12, weight: .medium) }
        imagePosition = symbol == nil ? .noImage : text.isEmpty ? .imageOnly : .imageLeading
        toolTip = label
        setAccessibilityLabel(label)
        refresh()
    }

    /// Match the two checks and three short strokes in the 16 pt tray icon.
    private static let checklist: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            NSColor.black.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1.25
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            for y: CGFloat in [4, 8, 12] {
                path.move(to: CGPoint(x: 7, y: y))
                path.line(to: CGPoint(x: 14, y: y))
                path.move(to: CGPoint(x: 1.5, y: y))
                path.line(to: CGPoint(x: 2.75, y: y + (y == 12 ? 0 : 1.25)))
                if y < 12 { path.line(to: CGPoint(x: 5, y: y - 1)) }
            }
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }()

    func showChecklist(text: String = "", label: String, colors: SidebarColors) {
        show(nil, text: text, label: label, colors: colors)
        image = Self.checklist
        imagePosition = text.isEmpty ? .imageOnly : .imageLeading
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if onDrag != nil { addCursorRect(bounds, cursor: .openHand) }
    }

    private var down: CGPoint?
    private var lifted = false

    override func mouseDown(with event: NSEvent) {
        guard onDrag != nil else { super.mouseDown(with: event); return }
        down = event.locationInWindow
        lifted = false
        highlight(true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down else { return }
        let p = event.locationInWindow
        guard lifted || hypot(p.x - down.x, p.y - down.y) >= 3 else { return }
        lifted = true
        highlight(false)
        onDrag?(event)
    }

    override func mouseUp(with event: NSEvent) {
        guard down != nil else { return }
        down = nil
        highlight(false)
        if lifted { onDrag?(event) }
        else if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    func setHover(_ value: Bool) {
        guard isEnabled, value != hovering else { return }
        hovering = value
        onHover(value)
        refresh()
    }

    private func refresh() {
        let active = style == .filled || (hovering && tint != nil)
        let ink = active ? (colors.isDark ? NSColor(white: 0.10, alpha: 1) : .white)
            : (tint ?? (hovering || style != .plain ? colors.textPrimary : colors.textSecondary))
        attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: ink, .font: font ?? NSFont.systemFont(ofSize: 12)])
        contentTintColor = ink
        let fill: NSColor
        if active {
            fill = (tint ?? .controlAccentColor).withAlphaComponent(style == .filled && hovering ? 0.88 : 1)
        } else if style == .subtle {
            fill = hovering ? colors.pillHoverFill : colors.pillFill
        } else if style == .selected {
            fill = NSColor.white.withAlphaComponent(colors.isDark ? 0.14 : 0.43)
        } else {
            fill = hovering ? colors.pillHoverFill : .clear
        }
        layer?.backgroundColor = fill.cgColor
    }
}
