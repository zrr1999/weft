import AppKit

/// The read-only contents of the selected version. The table asks for icons only for visible rows.
final class SpaceRecoveryPreview: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private let favicons: FaviconCache
    private let table = NSTableView()
    private let badge = RecoverySpaceBadge()
    private let name = NSTextField(labelWithString: "")
    private let counts = NSTextField(labelWithString: "")
    private let notice = NSTextField(wrappingLabelWithString: String(localized: "Saved favorites will appear in a pinned folder in the new space."))
    private let status = NSTextField(wrappingLabelWithString: "")
    private let statusIcon = NSImageView()
    private let header = NSStackView()
    private let message = NSStackView()
    private let body = NSView()
    private var selection: UUID?
    private(set) var preview: SpaceSnapshot.Preview?

    init(favicons: FaviconCache) {
        self.favicons = favicons
        super.init(frame: .zero)
        wantsLayer = true
        name.font = .systemFont(ofSize: 20, weight: .semibold)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        counts.font = .systemFont(ofSize: 12)
        counts.textColor = .secondaryLabelColor
        let labels = NSStackView(views: [name, counts])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 3
        header.addArrangedSubview(badge)
        header.addArrangedSubview(labels)
        header.spacing = 12
        header.alignment = .centerY
        table.style = .plain
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(String(localized: "Space Preview"))
        let scroll = SpaceRecoveryView.scroll(for: table)

        status.alignment = .center
        status.font = .systemFont(ofSize: 13, weight: .medium)
        status.textColor = .secondaryLabelColor
        statusIcon.symbolConfiguration = .init(pointSize: 23, weight: .light)
        statusIcon.contentTintColor = .secondaryLabelColor
        statusIcon.setAccessibilityElement(false)
        message.orientation = .vertical
        message.spacing = 8
        message.addArrangedSubview(statusIcon)
        message.addArrangedSubview(status)
        for view in [scroll, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(view)
        }
        notice.font = .systemFont(ofSize: 12)
        notice.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [header, body, notice])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            header.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            badge.widthAnchor.constraint(equalToConstant: 44), badge.heightAnchor.constraint(equalTo: badge.widthAnchor),
            body.widthAnchor.constraint(equalTo: stack.widthAnchor),
            notice.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.topAnchor.constraint(equalTo: body.topAnchor), scroll.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: body.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            message.centerXAnchor.constraint(equalTo: body.centerXAnchor), message.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo: body.widthAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { nil }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor }

    func showMessage(_ title: String, symbol: String) {
        preview = nil
        header.isHidden = true
        notice.isHidden = true
        table.reloadData()
        message.isHidden = false
        status.stringValue = title
        statusIcon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }

    func show(_ snapshot: SpaceSnapshot, contents: SpaceSnapshot.Preview, sharedFavorites: Bool) {
        selection = snapshot.selection
        preview = contents
        name.stringValue = snapshot.space.title
        name.toolTip = snapshot.space.title
        badge.show(snapshot.space)
        let tabs = contents.tabCount, splits = contents.splitCount
        let tabCount = tabs == 1 ? String(localized: "\(tabs) tab") : String(localized: "\(tabs) tabs")
        let splitCount = splits == 1 ? String(localized: "\(splits) split view") : String(localized: "\(splits) split views")
        counts.stringValue = splits > 0 ? "\(tabCount)  ·  \(splitCount)" : tabCount
        header.isHidden = false
        notice.isHidden = !(sharedFavorites && snapshot.items.first(where: { $0.id == snapshot.space.favoritesContainerID })?.children.isEmpty == false)
        message.isHidden = !contents.rows.isEmpty
        if contents.rows.isEmpty {
            statusIcon.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: nil)
            status.stringValue = String(localized: "This version has no tabs or folders.")
        }
        table.reloadData()
        if !contents.rows.isEmpty { table.scrollRowToVisible(0) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { preview?.rows.count ?? 0 }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard let item = preview?.rows[row].item else { return 0 }
        if item.container != nil { return 27 }
        return item.isTab && !item.isEmptyTab ? 39 : 31
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let entry = preview?.rows[row] else { return nil }
        let key = NSUserInterfaceItemIdentifier("recoveryItem")
        let cell = tableView.makeView(withIdentifier: key, owner: self) as? RecoveryItemCell ?? RecoveryItemCell()
        cell.identifier = key
        cell.show(entry, selected: selection, favicons: favicons)
        return cell
    }
}

private final class RecoverySpaceBadge: NSImageView {
    private var theme: SpaceTheme?
    private var palette: SpaceTheme? {
        theme?.resolved(systemDark: effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
    }

    func show(_ space: Space) {
        theme = space.theme
        image = space.iconImage.flatMap { SpaceIconImage.image($0, points: 24) }
            ?? SpaceMenuIcon.image(emoji: space.emoji, symbol: space.symbol, size: 23)
            ?? NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
        symbolConfiguration = .init(pointSize: 22, weight: .medium)
        imageScaling = .scaleNone
        setAccessibilityElement(false)
        updateTint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
    }

    private func updateTint() {
        contentTintColor = image?.isTemplate == true ? (palette?.isDark == true ? .white : .black.withAlphaComponent(0.80)) : nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if let palette {
            let colors = palette.colors.map(NSColor.init(hex:))
            let side = min(bounds.width, bounds.height)
            let tile = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
            let path = NSBezierPath(roundedRect: tile, xRadius: 11, yRadius: 11)
            (colors.first ?? .windowBackgroundColor).setFill()
            path.fill()
            if colors.count > 1 { NSGradient(colors: colors)?.draw(in: path, angle: -45) }
        }
        super.draw(dirtyRect)
    }
}

private final class RecoveryItemCell: NSTableCellView {
    private let glyph = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let address = NSTextField(labelWithString: "")
    private let marker = NSImageView()
    private let rule = NSBox()
    private var leading: NSLayoutConstraint!
    private var markerWidth: NSLayoutConstraint!
    private var url: String?

    override init(frame: NSRect) {
        super.init(frame: frame)
        for field in [title, address] {
            field.lineBreakMode = .byTruncatingTail
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        textField = title
        address.font = .systemFont(ofSize: 11)
        address.textColor = .secondaryLabelColor
        glyph.imageScaling = .scaleProportionallyDown
        glyph.setAccessibilityElement(false)
        marker.setAccessibilityElement(false)
        let labels = NSStackView(views: [title, address])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 1
        rule.boxType = .separator
        for view in [glyph, labels, marker, rule] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        leading = glyph.leadingAnchor.constraint(equalTo: leadingAnchor)
        markerWidth = marker.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            leading, glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
            glyph.widthAnchor.constraint(equalToConstant: 17), glyph.heightAnchor.constraint(equalTo: glyph.widthAnchor),
            labels.leadingAnchor.constraint(equalTo: glyph.trailingAnchor, constant: 9),
            labels.centerYAnchor.constraint(equalTo: centerYAnchor),
            labels.trailingAnchor.constraint(lessThanOrEqualTo: marker.leadingAnchor, constant: -6),
            marker.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            marker.centerYAnchor.constraint(equalTo: centerYAnchor), markerWidth,
            rule.leadingAnchor.constraint(equalTo: labels.trailingAnchor, constant: 9),
            rule.trailingAnchor.constraint(equalTo: marker.trailingAnchor),
            rule.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { nil }

    func show(_ row: SpaceSnapshot.Preview.Row, selected: UUID?, favicons: FaviconCache) {
        let item = row.item
        leading.constant = item.container == nil ? 11 + CGFloat(min(row.depth, 6)) * 15 : 2
        title.stringValue = item.displayTitle
        title.font = .systemFont(ofSize: 13, weight: item.isTab ? .regular : .medium)
        title.textColor = .labelColor
        glyph.contentTintColor = .secondaryLabelColor
        glyph.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        address.isHidden = true
        rule.isHidden = item.container == nil
        marker.image = nil
        marker.contentTintColor = nil
        marker.toolTip = nil
        markerWidth.constant = 0
        url = nil
        menu = nil
        toolTip = nil
        var focus = ""
        var symbol: String
        switch item.data {
        case .container(let kind):
            switch kind {
            case .favorites: title.stringValue = String(localized: "Favorites"); symbol = "star"
            case .pinned: title.stringValue = String(localized: "Pinned"); symbol = "pin"
            case .today: title.stringValue = String(localized: "Today"); symbol = "sun.max"
            }
            title.font = .systemFont(ofSize: 12, weight: .semibold)
            title.textColor = .secondaryLabelColor
            glyph.symbolConfiguration = .init(pointSize: 11, weight: .medium)
        case .folder:
            symbol = "folder"
        case .split(let split):
            let vertical = split.orientation == .vertical
            let orientation = vertical ? String(localized: "Vertical Split") : String(localized: "Horizontal Split")
            title.stringValue = item.title.flatMap { $0.isEmpty ? nil : $0 }.map { "\($0) · \(orientation)" } ?? orientation
            symbol = vertical ? "rectangle.split.1x2" : "rectangle.split.2x1"
            markerWidth.constant = 54
            let pane = selected.flatMap { item.children.contains($0) ? $0 : nil } ?? split.focusTabID
            marker.image = Self.diagram(item.children, split: split, focus: pane)
            if let pane, let index = item.children.firstIndex(of: pane) {
                focus = String(localized: "Focused pane \(index + 1) of \(item.children.count)")
                marker.toolTip = focus
            }
        case .tab(let tab):
            symbol = item.isEmptyTab ? "plus.square" : "globe"
            if !item.isEmptyTab {
                url = tab.url
                // The scheme stays in Copy URL and the tooltip; related pages keep their distinct paths.
                let display = tab.url.hasPrefix("https://") ? String(tab.url.dropFirst(8)) : tab.url
                address.stringValue = display
                address.isHidden = false
                toolTip = tab.url
                let copy = NSMenuItem(title: String(localized: "Copy URL"), action: #selector(copyURL), keyEquivalent: "")
                copy.target = self
                let actions = NSMenu()
                actions.addItem(copy)
                menu = actions
            }
            if item.id == selected {
                focus = String(localized: "Selected Tab")
                markerWidth.constant = 18
                marker.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
                marker.contentTintColor = .controlAccentColor
                marker.toolTip = focus
            }
        }
        let localIcon = item.tab.flatMap { favicons.image(forKey: $0.iconKey) } ?? item.folderSymbol?.image
        glyph.image = localIcon ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        if localIcon?.isTemplate == false { glyph.contentTintColor = nil }
        setAccessibilityLabel([title.stringValue, url, focus].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
    }

    @objc private func copyURL() {
        guard let url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }

    private static func diagram(_ ids: [UUID], split: SplitData, focus: UUID?) -> NSImage {
        let factors = SplitPaneLayout.normalizedFactors(ids: ids, stored: split.widthFactors)
        let size = NSSize(width: 54, height: 22)
        var layout = SplitPaneLayout(panes: ids.map { .init(id: $0, factor: factors[$0] ?? 0) },
                                     orientation: split.orientation, containerSize: size)
        layout.gap = 2
        layout.minimumPaneLength = 4
        let frames = layout.compute().frames
        return NSImage(size: size, flipped: false) { _ in
            for id in ids {
                guard let frame = frames[id], !frame.isEmpty else { continue }
                let path = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
                let color = id == focus ? NSColor.controlAccentColor : .secondaryLabelColor
                color.withAlphaComponent(id == focus ? 0.22 : 0.09).setFill()
                path.fill()
                color.setStroke()
                path.stroke()
                if id == focus {
                    color.setFill()
                    let side = min(4, frame.width - 2, frame.height - 2)
                    if side > 0 {
                        NSBezierPath(ovalIn: NSRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)).fill()
                    }
                }
            }
            return true
        }
    }
}
