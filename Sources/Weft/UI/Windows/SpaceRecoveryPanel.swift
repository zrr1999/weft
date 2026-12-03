import AppKit

extension MainWindowController {
    func showSpaceRecovery() {
        guard let window, window.attachedSheet == nil, !isStandalone else { return }
        let panel = SpaceRecoveryPanel(store: store, space: focusedSpaceID)
        window.beginSheet(panel) { [weak self] answer in
            guard answer == .OK, let self, let version = panel.selectedVersion else { return }
            // A second window may have cleared history or deleted this profile while the sheet was open.
            if store.restoreSpaceVersion(version, window: windowID) == nil {
                showToast(String(localized: "This Space Version Is Unavailable"))
            }
        }
    }
}

final class SpaceRecoveryPanel: NSPanel {
    private let spaces = NSPopUpButton()
    private let dates = NSPopUpButton()
    private let scroll = NSTextView.scrollableTextView()
    private var preview: NSTextView { scroll.documentView as! NSTextView }
    private let restore = NSButton(title: String(localized: "Restore as New Space"), target: nil, action: nil)
    private let store: SidebarStore
    private var versions: [SpaceHistory.Version] = []
    private(set) var previewTabCount: Int?
    var selectedVersion: Int64? { dates.selectedItem?.representedObject as? Int64 }

    init(store: SidebarStore, space: UUID) {
        self.store = store
        super.init(contentRect: NSRect(x: 0, y: 0, width: 480, height: 460), styleMask: [.titled], backing: .buffered, defer: false)
        title = String(localized: "Space History")
        isReleasedWhenClosed = false
        let root = SpaceRecoveryView()
        root.wantsLayer = true
        contentView = root
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 18, weight: .semibold)
        spaces.target = self
        spaces.action = #selector(selectSpace)
        dates.target = self
        dates.action = #selector(selectVersion)
        let spaceLabel = String(localized: "Space"), dateLabel = String(localized: "Saved Version")
        spaces.setAccessibilityLabel(spaceLabel)
        dates.setAccessibilityLabel(dateLabel)
        let choices = NSGridView(views: [[NSTextField(labelWithString: spaceLabel), spaces],
                                         [NSTextField(labelWithString: dateLabel), dates]])
        choices.column(at: 0).xPlacement = .leading
        choices.column(at: 1).xPlacement = .fill
        for picker in [spaces, dates] {
            picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
            picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            picker.cell?.lineBreakMode = .byTruncatingTail
        }
        preview.isEditable = false
        preview.textContainerInset = NSSize(width: 10, height: 8)
        preview.setAccessibilityLabel(String(localized: "Space Preview"))
        scroll.borderType = .bezelBorder
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        let cancel = NSButton(title: String(localized: "Cancel"), target: self, action: #selector(cancelRecovery))
        cancel.keyEquivalent = "\u{1b}"
        restore.target = self
        restore.action = #selector(confirm)
        restore.keyEquivalent = "\r"
        restore.bezelStyle = .rounded
        restore.isEnabled = false
        let buttons = NSStackView(views: [NSView(), cancel, restore])
        let stack = NSStackView(views: [heading, choices, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
            choices.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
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
            spaces.menu?.addItem(row)
            if version.spaceID == preferred { spaces.select(row) }
        }
        selectSpace()
        if latest.isEmpty {
            preview.string = versions == nil ? String(localized: "Couldn’t Read Space History") : String(localized: "No Saved Versions")
        }
    }

    @objc private func selectSpace() {
        dates.removeAllItems()
        for version in versions where version.spaceID == spaces.selectedItem?.representedObject as? UUID {
            let date = DateFormatter.localizedString(from: version.date, dateStyle: .medium, timeStyle: .medium)
            let row = NSMenuItem(title: date, action: nil, keyEquivalent: "")
            row.representedObject = version.id
            dates.menu?.addItem(row)
        }
        dates.selectItem(at: dates.numberOfItems > 0 ? 0 : -1)
        selectVersion()
    }

    @objc private func selectVersion() {
        restore.isEnabled = false
        previewTabCount = nil
        preview.string = ""
        guard let id = selectedVersion else { return }
        let history = store.spaceHistory, now = store.clock.now
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let snapshot = history.snapshot(id, at: now)
            DispatchQueue.main.async { [weak self] in
                guard let self, selectedVersion == id else { return }
                guard let snapshot, snapshot.space.profileID == nil || store.profile(snapshot.space.profileID) != nil else {
                    preview.string = String(localized: "This Space Version Is Unavailable")
                    return
                }
                render(snapshot)
                restore.isEnabled = true
            }
        }
    }

    private func render(_ snapshot: SpaceSnapshot) {
        let text = NSMutableAttributedString()
        var depths: [UUID: Int] = [:]
        func line(_ title: String, indent: Int, heading: Bool = false, secondary: Bool = false) {
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = CGFloat(indent * 15)
            style.headIndent = style.firstLineHeadIndent
            style.paragraphSpacingBefore = heading && text.length > 0 ? 7 : 0
            style.lineBreakMode = .byTruncatingTail
            text.append(NSAttributedString(string: title + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: secondary ? 11 : 13, weight: heading ? .semibold : .regular),
                .foregroundColor: secondary ? NSColor.secondaryLabelColor : .labelColor, .paragraphStyle: style,
            ]))
        }
        var tabCount = 0
        for row in snapshot.items {
            let depth = row.parentID.flatMap { depths[$0] }.map { $0 + 1 } ?? 0
            depths[row.id] = depth
            switch row.data {
            case .container(.favorites): line(String(localized: "Favorites"), indent: 0, heading: true)
            case .container(.pinned): line(String(localized: "Pinned"), indent: 0, heading: true)
            case .container(.today): line(String(localized: "Today"), indent: 0, heading: true)
            case .folder: line(row.displayTitle, indent: depth, heading: true)
            case .split(let split):
                let orientation = split.orientation == .vertical ? String(localized: "Vertical Split") : String(localized: "Horizontal Split")
                line(row.title.map { "\($0) · \(orientation)" } ?? orientation, indent: depth, heading: true)
            case .tab(let tab):
                line(row.displayTitle, indent: depth)
                if !row.isEmptyTab, tab.url != row.displayTitle { line(tab.url, indent: depth, secondary: true) }
                tabCount += 1
            }
        }
        if store.settings.sharedFavorites, snapshot.items.first?.children.isEmpty == false {
            line(String(localized: "Saved favorites will appear in a pinned folder in the new space."), indent: 0, secondary: true)
        }
        preview.textStorage?.setAttributedString(text)
        preview.scrollRangeToVisible(NSRange(location: 0, length: 0))
        previewTabCount = tabCount
    }

    @objc private func cancelRecovery() { sheetParent?.endSheet(self, returnCode: .cancel) }
    override func cancelOperation(_ sender: Any?) { cancelRecovery() }
    @objc func confirm() { if restore.isEnabled { sheetParent?.endSheet(self, returnCode: .OK) } }
}

final class SpaceRecoveryView: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
}
