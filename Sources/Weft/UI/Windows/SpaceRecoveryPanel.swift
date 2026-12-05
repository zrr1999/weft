import AppKit

extension MainWindowController {
    func showSpaceRecovery() {
        guard let window, window.attachedSheet == nil, !isStandalone else { return }
        let bounds = window.contentLayoutRect
        let size = NSSize(width: min(704, bounds.width - 20), height: min(510, bounds.height - 28))
        let panel = SpaceRecoveryPanel(store: store, favicons: app.favicons, space: focusedSpaceID, size: size)
        window.beginSheet(panel) { [weak self] answer in
            guard answer == .OK, let self, let version = panel.selectedVersion else { return }
            // A second window may have cleared history or deleted this profile while the sheet was open.
            if store.restoreSpaceVersion(version, window: windowID) == nil {
                showToast(String(localized: "This Space Version Is Unavailable"))
            }
        }
    }
}

final class SpaceRecoveryPanel: NSPanel, NSTableViewDelegate, NSTableViewDataSource {
    private enum Entry {
        case day(String), version(SpaceHistory.Version)
    }

    private let spaces = NSPopUpButton()
    private let timeline = RecoveryTimeline()
    private let detail: SpaceRecoveryPreview
    private let restore = NSButton(title: String(localized: "Restore as New Space"), target: nil, action: nil)
    private let store: SidebarStore
    private var versions: [SpaceHistory.Version] = []
    private var entries: [Entry] = []
    var preview: SpaceSnapshot.Preview? { detail.preview }
    var selectedTimeFits: Bool {
        guard timeline.selectedRow >= 0,
              let cell = timeline.view(atColumn: 0, row: timeline.selectedRow, makeIfNecessary: false) as? NSTableCellView,
              let field = cell.textField else { return false }
        return field.bounds.width >= field.intrinsicContentSize.width - 0.5
    }

    var selectedVersion: Int64? {
        guard entries.indices.contains(timeline.selectedRow), case .version(let version) = entries[timeline.selectedRow] else { return nil }
        return version.id
    }

    init(store: SidebarStore, favicons: FaviconCache, space: UUID, size: NSSize) {
        self.store = store
        detail = SpaceRecoveryPreview(favicons: favicons)
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        title = String(localized: "Space History")
        isReleasedWhenClosed = false
        let root = SpaceRecoveryView()
        root.wantsLayer = true
        contentView = root
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 21, weight: .semibold)
        spaces.target = self
        spaces.action = #selector(selectSpace)
        spaces.cell?.lineBreakMode = .byTruncatingTail
        spaces.setAccessibilityLabel(String(localized: "Space"))
        spaces.isEnabled = false
        let bar = NSStackView(views: [heading, NSView(), spaces])
        timeline.style = .plain
        timeline.floatsGroupRows = false
        timeline.allowsEmptySelection = false
        timeline.allowsTypeSelect = false
        timeline.setAccessibilityLabel(String(localized: "Saved Versions"))
        timeline.dataSource = self
        timeline.delegate = self
        let timelineScroll = SpaceRecoveryView.scroll(for: timeline)
        timelineScroll.drawsBackground = true
        timelineScroll.backgroundColor = .labelColor.withAlphaComponent(0.045)
        let cancel = NSButton(title: String(localized: "Cancel"), target: self, action: #selector(cancelRecovery))
        cancel.keyEquivalent = "\u{1b}"
        restore.target = self
        restore.action = #selector(confirm)
        restore.keyEquivalent = "\r"
        restore.bezelStyle = .rounded
        restore.bezelColor = .controlAccentColor
        if #available(macOS 26, *) { restore.tintProminence = .primary }
        restore.isEnabled = false
        defaultButtonCell = restore.cell as? NSButtonCell
        let buttons = NSStackView(views: [cancel, restore])
        buttons.spacing = 8
        let top = NSBox(), bottom = NSBox(), divider = NSBox()
        for separator in [top, bottom, divider] { separator.boxType = .separator }
        for view in [bar, top, timelineScroll, divider, detail, bottom, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            bar.topAnchor.constraint(equalTo: root.topAnchor),
            bar.heightAnchor.constraint(equalToConstant: 62),
            spaces.widthAnchor.constraint(lessThanOrEqualToConstant: 220),
            top.topAnchor.constraint(equalTo: bar.bottomAnchor),
            top.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            timelineScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            timelineScroll.topAnchor.constraint(equalTo: top.bottomAnchor),
            timelineScroll.bottomAnchor.constraint(equalTo: bottom.topAnchor),
            timelineScroll.widthAnchor.constraint(equalTo: root.widthAnchor, multiplier: 0.245),
            divider.leadingAnchor.constraint(equalTo: timelineScroll.trailingAnchor),
            divider.topAnchor.constraint(equalTo: timelineScroll.topAnchor),
            divider.bottomAnchor.constraint(equalTo: timelineScroll.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            detail.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            detail.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            detail.topAnchor.constraint(equalTo: timelineScroll.topAnchor),
            detail.bottomAnchor.constraint(equalTo: timelineScroll.bottomAnchor),
            bottom.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -56),
            buttons.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            buttons.centerYAnchor.constraint(equalTo: bottom.bottomAnchor, constant: 28),
        ])
        initialFirstResponder = timeline
        detail.showMessage(String(localized: "Loading Content"), symbol: "clock")
        let history = store.spaceHistory, now = store.clock.now
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let versions = history.versions(at: now)
            DispatchQueue.main.async { [weak self] in self?.show(versions, preferred: space) }
        }
    }

    private func show(_ versions: [SpaceHistory.Version]?, preferred: UUID) {
        self.versions = versions ?? []
        var seen = Set<UUID>()
        let latest = self.versions.filter { seen.insert($0.spaceID).inserted }
        let names = Dictionary(grouping: latest, by: \.title)
        for version in latest {
            let name = names[version.title]?.count == 1 ? version.title : "\(version.title) · \(version.spaceID.uuidString.prefix(6))"
            let row = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            row.representedObject = version.spaceID
            row.image = store.space(version.spaceID).flatMap(SpaceMenuIcon.image(for:))
            spaces.menu?.addItem(row)
            if version.spaceID == preferred { spaces.select(row) }
        }
        spaces.isEnabled = !latest.isEmpty
        if latest.isEmpty {
            detail.showMessage(versions == nil ? String(localized: "Couldn’t Read Space History") : String(localized: "No Saved Versions"),
                               symbol: versions == nil ? "exclamationmark.circle" : "clock.arrow.circlepath")
        } else {
            selectSpace()
            makeFirstResponder(timeline)
        }
    }

    @objc private func selectSpace() {
        entries = []
        let calendar = Calendar.current
        let day = DateFormatter()
        day.dateStyle = .medium
        day.doesRelativeDateFormatting = true
        var lastDay: Date?
        for version in versions where version.spaceID == spaces.selectedItem?.representedObject as? UUID {
            let start = calendar.startOfDay(for: version.date)
            if lastDay != start {
                entries.append(.day(day.string(from: start)))
                lastDay = start
            }
            entries.append(.version(version))
        }
        timeline.reloadData()
        if entries.count > 1 {
            timeline.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            timeline.scrollRowToVisible(0)
        }
        // The row index can stay the same when switching Spaces.
        loadSelectedVersion()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .day = entries[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .version = entries[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .day = entries[row] { return 33 }
        return 31
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = RecoveryTimelineRow()
        if case .version = entries[row] { view.isVersion = true }
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let label = NSTextField(labelWithString: "")
        switch entries[row] {
        case .day(let day):
            label.stringValue = day
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = .secondaryLabelColor
            return RecoveryTimelineCell(label, inset: 15)
        case .version(let version):
            label.stringValue = DateFormatter.localizedString(from: version.date, dateStyle: .none, timeStyle: .medium)
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            let cell = RecoveryTimelineCell(label, inset: 32, latest: row == 1)
            cell.toolTip = DateFormatter.localizedString(from: version.date, dateStyle: .full, timeStyle: .medium)
            cell.setAccessibilityLabel(cell.toolTip)
            return cell
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) { loadSelectedVersion() }

    private var requestedVersion: Int64?
    private func loadSelectedVersion() {
        let id = selectedVersion
        guard id != requestedVersion else { return }
        requestedVersion = id
        restore.isEnabled = false
        detail.showMessage(String(localized: "Loading Content"), symbol: "clock")
        guard let id else { return }
        let history = store.spaceHistory, now = store.clock.now
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let saved = history.snapshot(id, at: now).map { ($0, $0.preview) }
            DispatchQueue.main.async { [weak self] in
                guard let self, selectedVersion == id else { return }
                guard let (snapshot, contents) = saved, snapshot.space.profileID == nil || store.profile(snapshot.space.profileID) != nil else {
                    detail.showMessage(String(localized: "This Space Version Is Unavailable"), symbol: "exclamationmark.circle")
                    return
                }
                detail.show(snapshot, contents: contents, sharedFavorites: store.settings.sharedFavorites)
                restore.isEnabled = true
            }
        }
    }

    @objc private func cancelRecovery() { sheetParent?.endSheet(self, returnCode: .cancel) }
    override func cancelOperation(_ sender: Any?) { cancelRecovery() }
    @objc func confirm() { if restore.isEnabled { sheetParent?.endSheet(self, returnCode: .OK) } }
}

private final class RecoveryTimeline: NSTableView {
    // A table normally consumes Return to edit a cell. This list previews read-only versions.
    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76),
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           let panel = window as? SpaceRecoveryPanel {
            panel.confirm()
        } else {
            super.keyDown(with: event)
        }
    }
}

private final class RecoveryTimelineCell: NSTableCellView {
    private let inset: CGFloat
    private let latest: NSTextField?

    init(_ label: NSTextField, inset: CGFloat, latest: Bool = false) {
        self.inset = inset
        self.latest = latest ? NSTextField(labelWithString: String(localized: "Latest")) : nil
        super.init(frame: .zero)
        textField = label
        addSubview(label)
        if let tag = self.latest {
            tag.font = .systemFont(ofSize: 10, weight: .medium)
            tag.textColor = .secondaryLabelColor
            addSubview(tag)
        }
    }
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        guard let textField else { return }
        let size = textField.intrinsicContentSize
        let right = bounds.maxX - 15
        let available = max(0, right - inset)
        textField.frame = NSRect(x: inset, y: floor(bounds.midY - size.height / 2),
                                 width: min(available, ceil(size.width)), height: size.height)
        if let latest {
            let tag = latest.intrinsicContentSize
            latest.isHidden = available < ceil(size.width) + 5 + ceil(tag.width)
            latest.frame = NSRect(x: right - ceil(tag.width), y: floor(bounds.midY - tag.height / 2),
                                  width: ceil(tag.width), height: tag.height)
        }
    }
}

private final class RecoveryTimelineRow: NSTableRowView {
    var isVersion = false
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isVersion, !isSelected else { return }
        NSColor.secondaryLabelColor.setStroke()
        indicator.stroke()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let fill = NSBezierPath(roundedRect: bounds.insetBy(dx: 7, dy: 1), xRadius: 7, yRadius: 7)
        NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
        fill.fill()
        NSColor.controlAccentColor.setFill()
        indicator.fill()
    }

    private var indicator: NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: 18, y: bounds.midY - 3, width: 6, height: 6))
    }
}

final class SpaceRecoveryView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }

    static func scroll(for table: NSTableView) -> NSScrollView {
        let column = NSTableColumn(identifier: .init("content"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        return scroll
    }
}
