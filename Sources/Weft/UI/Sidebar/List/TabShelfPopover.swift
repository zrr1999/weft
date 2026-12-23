import AppKit

/// A transient AppKit surface inside the sidebar so its tip follows the dock
/// even in a floating sidebar. Only the list scrolls, never the group actions.
final class TabShelfPopover: NSView {
    let back = SpaceFooterButton()
    let send = SpaceFooterButton()
    let grip = SpaceFooterButton()
    private static let gripImage: NSImage = {
        let image = NSImage(size: NSSize(width: 11, height: 14), flipped: false) { _ in
            NSColor.black.setFill()
            for x in [2, 7] {
                for y in [1, 6, 11] {
                    NSBezierPath(ovalIn: CGRect(x: x, y: y, width: 2, height: 2)).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
    private let surface = CAShapeLayer()
    private(set) var ink = SidebarColors()
    private(set) var accent = NSColor.controlAccentColor
    private(set) var lifted = false
    private let rule = NSBox()
    private let scroll = SidebarListScrollView()
    private let list = FlippedView()
    private var rows: [(icon: TabShelfIcon, action: SpaceFooterButton, back: SpaceFooterButton)] = []
    private var metrics = TabShelf.Popover(count: 0, showsActions: false, width: 0, available: 0)
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = false
        layer?.masksToBounds = false
        surface.lineWidth = 0.5
        surface.shadowColor = NSColor.black.cgColor
        surface.shadowRadius = 10
        surface.shadowOffset = CGSize(width: 0, height: -4)
        surface.actions = ["position": NSNull(), "bounds": NSNull(), "path": NSNull(), "shadowPath": NSNull(),
                           "fillColor": NSNull(), "strokeColor": NSNull()]
        layer?.addSublayer(surface)
        rule.boxType = .separator
        addSubview(rule)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = list
        addSubview(scroll)
        grip.refusesFirstResponder = true
        grip.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        send.font = .systemFont(ofSize: 12, weight: .semibold)
        for button in [grip, back, send] { addSubview(button) }
        setAccessibilityRole(.group)
        setAccessibilityLabel(String(localized: "Stashed"))
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(ids: [UUID], shelf: TabShelfView, tones: TabShelf.Tones, colors: SidebarColors, original: String?,
                destination: String, configure: (UUID, TabShelfIcon, SpaceFooterButton, SpaceFooterButton) -> Void) {
        appearance = NSAppearance(named: colors.isDark ? .darkAqua : .aqua)
        // No backdrop-dependent vibrancy. The arrow, edge and cast shadow
        // share one silhouette, including the tip over the dock.
        let dark = colors.isDark
        ink = colors
        ink.textPrimary = NSColor(white: dark ? 0.96 : 0.155, alpha: 1)
        ink.textSecondary = NSColor(white: dark ? 0.77 : 0.36, alpha: 1)
        ink.pillHoverFill = ink.textPrimary.withAlphaComponent(dark ? 0.10 : 0.052)
        ink.selectedFill = NSColor(srgbRed: tones.selected.r, green: tones.selected.g, blue: tones.selected.b, alpha: 1)
        accent = NSColor(srgbRed: tones.accent.r, green: tones.accent.g, blue: tones.accent.b, alpha: 1)
        surface.fillColor = NSColor(srgbRed: tones.paper.r, green: tones.paper.g, blue: tones.paper.b, alpha: 1).cgColor
        surface.strokeColor = ink.textPrimary.withAlphaComponent(dark ? 0.20 : 0.18).cgColor
        surface.shadowOpacity = dark ? 0.32 : 0.19
        while rows.count > ids.count {
            let row = rows.removeLast()
            row.icon.removeFromSuperview()
            row.action.removeFromSuperview()
            row.back.removeFromSuperview()
        }
        while rows.count < ids.count {
            let icon = TabShelfIcon(shelf: shelf, row: true)
            let action = SpaceFooterButton(), back = SpaceFooterButton()
            list.addSubview(icon)
            list.addSubview(back)
            list.addSubview(action)
            rows.append((icon, action, back))
        }
        for (row, id) in zip(rows, ids) {
            if row.icon.id != id {
                row.action.setHover(false)
                row.back.setHover(false)
            }
            configure(id, row.icon, row.action, row.back)
            row.icon.showsReturn = !row.back.isHidden
        }
        let n = ids.count
        back.isHidden = original == nil
        send.isHidden = n < 2
        rule.isHidden = send.isHidden
        grip.isHidden = send.isHidden
        if n > 1 {
            grip.show(nil, text: "\(n)", label: String(localized: "Drag \(n) Tabs to a Space or the Tab List"), colors: ink)
            grip.image = Self.gripImage
            grip.imagePosition = .imageLeading
            if let original {
                back.show("arrow.uturn.backward", text: original, label: String(localized: "Put All Back in “\(original)”"), colors: ink)
            }
            let help = String(localized: "Place All \(n) Tabs in the Current Space “\(destination)”")
            send.show("arrow.up.to.line", text: destination, label: help, colors: ink, style: .filled, tint: accent)
        }
        needsLayout = true
    }

    func icon(for id: UUID) -> TabShelfIcon? { rows.first { $0.icon.id == id }?.icon }

    func debugHoverAction(_ index: Int) {
        for (i, row) in rows.enumerated() { row.action.setHover(i == index) }
    }

    func highlight(_ id: UUID?) {
        for row in rows { row.icon.match(id) }
    }

    func place(above anchor: CGRect, width: CGFloat) {
        let bottom = anchor.minY - 6
        metrics = TabShelf.Popover(count: rows.count, showsActions: !rule.isHidden, width: width, available: bottom - 6)
        frame = CGRect(x: floor(anchor.midX - metrics.width / 2), y: bottom - metrics.height,
                       width: metrics.width, height: metrics.height)
    }

    func reveal() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let rise = CABasicAnimation(keyPath: "transform.translation.y")
        rise.fromValue = 6
        rise.toValue = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let group = CAAnimationGroup()
        group.animations = [rise, fade]
        group.duration = 0.18
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.85, 0.25, 1)
        layer?.add(group, forKey: "open")
    }

    /// Keep the panel attached for the entire drag. Its scroll position and
    /// mouse target survive cancellation, and the list can take drops under it.
    func setLifted(_ value: Bool) {
        guard value != lifted else { return }
        lifted = value
        if value {
            for row in rows {
                row.action.setHover(false)
                row.back.setHover(false)
            }
            grip.setHover(false)
            back.setHover(false)
            send.setHover(false)
        }
        layer?.removeAnimation(forKey: "open")
        let start = layer?.presentation()?.opacity ?? layer?.opacity ?? 1
        alphaValue = value ? 0 : 1
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = start
        fade.toValue = value ? 0 : 1
        fade.duration = 0.12
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer?.add(fade, forKey: "lift")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        lifted ? nil : super.hitTest(point)
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height - TabShelf.Popover.tail
        guard h > 32, w > 32 else { return }
        let path = CGMutablePath()
        let x = w / 2
        path.move(to: CGPoint(x: 16, y: 0))
        path.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: h), radius: 16)
        path.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: x, y: h), radius: 16)
        path.addLine(to: CGPoint(x: x + 11, y: h))
        path.addCurve(to: CGPoint(x: x, y: h + TabShelf.Popover.tail), control1: CGPoint(x: x + 6, y: h),
                      control2: CGPoint(x: x + 3, y: h + TabShelf.Popover.tail))
        path.addCurve(to: CGPoint(x: x - 11, y: h), control1: CGPoint(x: x - 3, y: h + TabShelf.Popover.tail),
                      control2: CGPoint(x: x - 6, y: h))
        path.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: .zero, radius: 16)
        path.addArc(tangent1End: .zero, tangent2End: CGPoint(x: w, y: 0), radius: 16)
        path.closeSubpath()
        surface.frame = bounds
        surface.path = path
        surface.shadowPath = path
        let rowH = TabShelf.Popover.rowHeight
        scroll.frame = CGRect(x: 6, y: 6, width: max(0, w - 12), height: metrics.listHeight)
        let width = scroll.contentSize.width
        list.frame = CGRect(x: 0, y: 0, width: width, height: CGFloat(rows.count) * rowH)
        for (i, row) in rows.enumerated() {
            let frame = TabShelf.Popover.Row(width: width, showsReturn: row.icon.showsReturn)
            let y = CGFloat(i) * rowH
            row.icon.frame = frame.bounds.offsetBy(dx: 0, dy: y)
            row.action.frame = frame.action.offsetBy(dx: 0, dy: y)
            if let back = frame.back { row.back.frame = back.offsetBy(dx: 0, dy: y) }
        }
        guard !send.isHidden else { return }
        let y = 6 + metrics.listHeight
        rule.frame = CGRect(x: 9, y: y + 1, width: w - 18, height: 5)
        let frames = TabShelf.Popover.Actions(width: w, countWidth: grip.attributedTitle.size().width,
                                              destinationWidth: send.attributedTitle.size().width,
                                              sourceWidth: back.isHidden ? nil : back.attributedTitle.size().width)
        grip.frame = frames.grip.offsetBy(dx: 0, dy: y)
        send.frame = frames.place.offsetBy(dx: 0, dy: y)
        if let original = frames.back {
            back.imagePosition = original.width < 46 ? .imageOnly : .imageLeading
            back.frame = original.offsetBy(dx: 0, dy: y)
        }
    }
}
