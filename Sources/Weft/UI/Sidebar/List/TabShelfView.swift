import AppKit

/// A drop anywhere between Library and + stages a reference in this window.
/// No other window, shared Favorite or standalone space participates.
final class TabShelfView: NSView, NSDraggingSource {
    private let store: SidebarStore
    private let ui: SidebarUIState
    private let actions: SidebarActions
    private let favicons: FaviconCache
    private let button = SpaceFooterButton()
    private let more = SpaceFooterButton()
    private let picker = SpaceFooterButton()
    private let pickerDivider = CALayer()
    private var icons: [TabShelfIcon] = []
    private var colors = SidebarColors()
    private var targeted = false {
        didSet {
            guard targeted != oldValue else { return }
            popover?.setLifted(targeted)
            refresh()
        }
    }
    private var liftedID: UUID?
    private var inFlight: Bool { liftedID != nil || badge != nil }
    /// Neither the drop indicator nor the badge under the cursor may intercept a drop.
    private final class DragImage: NSImageView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    private let dropMark = DragImage()
    private var displayedIDs: [UUID] = []

    init(store: SidebarStore, ui: SidebarUIState, actions: SidebarActions, favicons: FaviconCache) {
        self.store = store
        self.ui = ui
        self.actions = actions
        self.favicons = favicons
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        registerForDraggedTypes([.weftSidebarItem])
        button.onPress = { [weak self] in self?.press() }
        button.contextMenu = { [weak self] in self?.shelfMenu() }
        more.onPress = { [weak self] in self?.togglePopover() }
        picker.onPress = { [weak self] in self?.beginPicking() }
        picker.contextMenu = button.contextMenu
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        addSubview(picker)
        done.onPress = { [weak self] in self?.dismiss() }
        outline.lineCap = .round
        outline.fillColor = nil
        for line in [divider, pickerDivider, outline] {
            line.actions = ["position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(line)
        }
        // Inset the visible button, keeping the full 24 pt target for Done.
        doneMask.backgroundColor = NSColor.black.cgColor
        doneMask.cornerRadius = 6
        doneMask.actions = ["position": NSNull(), "bounds": NSNull()]
        done.layer?.mask = doneMask
        addSubview(done)
        more.contextMenu = button.contextMenu
        more.font = .systemFont(ofSize: 11, weight: .medium)
        addSubview(button)
        addSubview(more)
        dropMark.image = SidebarSymbols.image("tray.and.arrow.down.fill", size: 15, weight: .medium)
        dropMark.alphaValue = 0
        dropMark.setAccessibilityElement(false)
        addSubview(dropMark)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var space: UUID { store.focusedSpaceID(window: ui.windowID) }

    private func origin(_ id: UUID) -> UUID? {
        guard store.item(id)?.isTab == true, !store.isFavorite(id), store.splitContaining(id) == nil,
              let source = store.spaceID(ofItem: id), !store.isStandalone(space: source) else { return nil }
        return source
    }

    private var picked: [UUID] {
        guard ui.multiSelection.count > 1 else { return [] }
        return store.listedTabIDs(in: space).filter(ui.multiSelection.contains)
    }

    private var selection: [UUID] {
        let ids = picked
        if !ids.isEmpty { return ids }
        guard let id = store.selectedTabID(window: ui.windowID), origin(id) == space else { return [] }
        return [id]
    }

    /// Used for the menu readout. The count itself always opens the list,
    /// even while the sidebar has an explicit selection.
    private func action(for shelf: TabShelf) -> TabShelf.Action {
        shelf.action(in: space, picked: shelf.ids.isEmpty ? selection : picked)
    }

    /// Read through the dock's observation subscription. Apply invalidations
    /// after tracking so a closed tab can never be revived by Undo.
    func observe() -> TabShelf {
        let shelf = ui.tabShelf.validated(origin: origin)
        _ = store.openTabID(window: ui.windowID)
        _ = ui.libraryPage
        if !shelf.ids.isEmpty { _ = favicons.imageRevision }
        return shelf
    }

    private var popover: TabShelfPopover?
    private var shownSpace: UUID?
    private var monitor: Any?
    private let done = SpaceFooterButton()
    private let doneMask = CALayer()
    private let divider = CALayer()
    private let outline = CAShapeLayer()
    var isExpanded: Bool { popover != nil }
    var popoverFrame: CGRect? { popover.map { $0.convert($0.bounds, to: nil) } }
    var isPicking: Bool { ui.stashPicker === self }

    func show(_ shelf: TabShelf?, colors: SidebarColors) {
        isHidden = shelf == nil
        let empty = shelf?.ids.isEmpty != false
        if empty || ui.libraryPage != nil { endGroupDrag() }
        // The picker belongs to the window. Only the popover targets a specific space.
        if shelf == nil || ui.libraryPage != nil || (isExpanded && (empty || shownSpace != space)) {
            dismiss()
        }
        shownSpace = space
        guard let shelf else { return }
        if ui.tabShelf != shelf { ui.tabShelf = shelf }
        self.colors = colors
        refresh()
        if let popover { populate(popover) }
    }

    private var actionLabel: String {
        switch action(for: ui.tabShelf) {
        case .stage(0): return String(localized: "Drop Tabs Here")
        case .stage(let n): return n > 1 ? String(localized: "Stash \(n) Tabs") : String(localized: "Stash Tab")
        case .held(let n): return String(localized: "\(n) Stashed")
        case .move(let n): return String(localized: "Place \(n) Here")
        }
    }

    private func refresh() {
        let count = ui.tabShelf.ids.count
        let empty = count == 0
        layer?.backgroundColor = (targeted || isPicking ? colors.selectedFill : empty ? .clear : colors.hoverFill).cgColor
        outline.isHidden = !isPicking && !empty && !targeted && !inFlight
        outline.lineDashPattern = isPicking ? nil : [4, 3.5]
        outline.strokeColor = colors.textPrimary.withAlphaComponent(targeted ? 0.60 : isPicking || inFlight ? 0.36 : 0.17).cgColor
        dropMark.contentTintColor = colors.textPrimary
        divider.backgroundColor = colors.separator.cgColor
        pickerDivider.backgroundColor = colors.separator.cgColor
        if isPicking {
            button.onDrag = nil
            needsLayout = true
            return
        }
        if empty {
            button.show("tray.and.arrow.down", label: String(localized: "Select Tabs to Stash"), colors: colors)
            button.toolTip = String(localized: "Drag tabs here or click to select tabs to stash")
        } else {
            button.show("tray", text: "\(count)", label: String(localized: "\(count) Stashed"), colors: colors,
                        style: isExpanded ? .selected : .plain)
            button.toolTip = String(localized: "Drag to the tab list or a space to place all tabs, or click to manage them")
            picker.showChecklist(label: String(localized: "Continue Selecting Tabs"), colors: colors)
        }
        if targeted { button.setAccessibilityLabel(String(localized: "Drop to Stash")) }
        button.onDrag = empty ? nil : { [weak self] event in self?.dragGroup(event) }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let ids = ui.tabShelf.ids
        let changed = displayedIDs != ids
        let animate = changed && window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let old: [UUID: CGRect] = animate
            ? Dictionary(uniqueKeysWithValues: icons.compactMap { view in view.id.map { ($0, view.frame) } }) : [:]
        displayedIDs = ids
        let layout = TabShelf.Layout(count: ids.count, width: bounds.width, picking: isPicking)
        outline.frame = bounds
        outline.path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 8, cornerHeight: 8, transform: nil)
        button.frame = layout.toggle
        picker.isHidden = layout.picker == nil
        if let frame = layout.picker {
            picker.frame = frame
            pickerDivider.frame = CGRect(x: frame.minX - 4, y: 7.5, width: 1, height: 13)
            button.imagePosition = layout.toggle.width < 36 && ids.count > 9 ? .noImage : .imageLeading
        }
        if isPicking {
            let count = ids.count
            let text = layout.toggle.width < 80 ? String(count) : String(localized: "Selecting \(count)")
            button.showChecklist(text: text, label: String(localized: "Finish Selecting Tabs (Esc)"), colors: colors)
        }
        dropMark.frame = CGRect(x: floor(bounds.midX) - 11, y: 3, width: 22, height: 22)
        divider.isHidden = targeted || !layout.showsDividers
        pickerDivider.isHidden = divider.isHidden || picker.isHidden
        divider.frame = CGRect(x: layout.toggle.maxX + 3, y: 7.5, width: 1, height: 13)
        while icons.count > layout.icons.count { icons.removeLast().removeFromSuperview() }
        while icons.count < layout.icons.count {
            let icon = TabShelfIcon(shelf: self)
            icons.append(icon)
            addSubview(icon)
        }
        for (i, icon) in icons.enumerated() {
            let id = ids[layout.firstIcon + i]
            guard let item = store.item(id) else { continue }
            icon.frame = layout.icons[i]
            icon.isPicking = isPicking
            icon.show(id, item: item, favicons: favicons, colors: colors, selected: store.openTabID(window: ui.windowID) == id)
            if animate { slide(icon, from: old[id]) }
        }
        more.isHidden = layout.more == nil
        if let frame = layout.more {
            more.frame = frame
            more.show(nil, text: "+\(layout.moreCount)", label: String(localized: "\(layout.moreCount) More Tabs"), colors: colors)
        }
        done.isHidden = layout.done == nil
        if let frame = layout.done {
            done.frame = frame
            doneMask.frame = done.bounds.insetBy(dx: 2, dy: 2)
            let compact = frame.width <= 24
            done.show(compact ? "checkmark" : nil, text: compact ? "" : String(localized: "Done"),
                      label: String(localized: "Finish Selecting Tabs (Esc)"), colors: colors, style: .subtle)
        }
        // Never dismantle the chips under a live drag. Leaving the target
        // brings back the same views in the exact same slots.
        fade(dropMark, to: targeted ? 1 : 0)
        for v in [button, more, done, picker] { fade(v, to: targeted ? 0 : badge != nil ? 0.42 : 1) }
        for icon in icons {
            fade(icon, to: targeted ? 0 : badge != nil || liftedID == icon.id ? 0.32 : 1)
        }
        positionPopover()
    }

    private func fade(_ view: NSView, to alpha: CGFloat) {
        guard alpha != view.alphaValue else { return }
        let old = view.layer?.presentation()?.opacity ?? Float(view.alphaValue)
        view.alphaValue = alpha
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = old
        a.toValue = alpha
        a.duration = 0.12
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        view.layer?.add(a, forKey: "shelfDrag")
    }

    private func slide(_ view: NSView, from previous: CGRect?) {
        let a = CABasicAnimation(keyPath: previous == nil ? "transform.scale" : "transform.translation.x")
        a.fromValue = previous.map { $0.midX - view.frame.midX } ?? 0.82
        a.toValue = previous == nil ? 1 : 0
        a.duration = 0.17
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.85, 0.25, 1)
        view.layer?.add(a, forKey: "shelfPosition")
    }

    private func press() {
        if isPicking {
            dismiss()
        } else if ui.tabShelf.ids.isEmpty {
            beginPicking()
        } else {
            togglePopover()
        }
    }

    override func mouseUp(with event: NSEvent) {
        if !isPicking, bounds.contains(convert(event.locationInWindow, from: nil)) { press() }
    }

    private func beginPicking() {
        guard !isPicking, !isHidden, !inFlight, let window else { return }
        dismiss()
        // Honor an explicit multi-selection, never implicitly include the open tab.
        let initial = picked
        if !initial.isEmpty { stage(initial) }
        ui.clearPicks()
        ui.keyboardFocusID = nil
        ui.stashTarget = nil
        ui.stashPicker = self
        watchDismissal(in: window)
        refresh()
    }

    func togglePick(_ id: UUID) {
        guard isPicking, space == shownSpace, origin(id) == space else { return }
        let before = ui.tabShelf.validated(origin: origin)
        var updated = before
        updated.toggle(id, in: space)
        ui.tabShelf = updated
        remember(before)
    }

    func finishPicking(with event: NSEvent) -> Bool {
        guard isPicking, event.type == .keyDown, [53, 36, 76].contains(event.keyCode),
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
        dismiss()
        return true
    }

    private func togglePopover() {
        if isPicking { dismiss() }
        if isExpanded { dismiss(); return }
        guard !ui.tabShelf.ids.isEmpty, let host = superview?.superview, let window else { return }
        let panel = TabShelfPopover()
        panel.grip.onDrag = { [weak self] in self?.dragGroup($0) }
        popover = panel
        host.addSubview(panel, positioned: .above, relativeTo: nil)
        populate(panel)
        positionPopover()
        panel.reveal()
        refresh()
        watchDismissal(in: window)
    }

    private func watchDismissal(in window: NSWindow) {
        NotificationCenter.default.addObserver(self, selector: #selector(dismiss), name: NSWindow.didResignKeyNotification, object: window)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
            guard let self, let window = self.window else { return e }
            if e.type == .keyDown {
                guard e.window === window || window.parent.map({ $0 === e.window }) == true else { return e }
                if self.finishPicking(with: e) { return nil }
                if self.isExpanded && !self.inFlight && e.keyCode == 53 {
                    self.dismiss()
                    return nil
                }
                return e
            }
            // Undo is part of the open drawer even though the toast has its own panel.
            if let target = e.window, target === self.actions.stashToastWindow() { return e }
            if e.window === window {
                let p = e.locationInWindow
                if self.bounds.contains(self.convert(p, from: nil)) { return e }
                if let panel = self.popover, panel.bounds.contains(panel.convert(p, from: nil)) { return e }
                if self.isPicking, e.type == .leftMouseDown, let content = window.contentView,
                   let hit = content.hitTest(p), sequence(first: hit, next: { $0.superview }).contains(where: {
                       $0 is TabRowView || $0 is FolderRowView || $0 is SpaceHeaderView || $0 is NSScroller
                   }) { return e }
            }
            self.dismiss()
            return e
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { dismiss(); endGroupDrag() }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func dismiss() {
        guard isPicking || isExpanded else { return }
        if isPicking { ui.stashPicker = nil }
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        popover?.removeFromSuperview()
        popover = nil
        actions.repositionStashToast()
        highlight(nil)
        ui.stashTarget = nil
        refresh()
    }

    func positionPopover() {
        defer { actions.repositionStashToast() }
        guard let panel = popover, let host = panel.superview else { return }
        let anchor = convert(bounds, to: host)
        panel.place(above: anchor, width: host.bounds.width)
    }

    private func populate(_ panel: TabShelfPopover) {
        let shelf = ui.tabShelf
        let source = shelf.commonSource
        let target = space
        let name = store.space(target)?.title ?? ""
        let count = shelf.ids.count
        let returnTo = count > 1 ? shelf.returnSource(in: target) : nil
        let original = returnTo.flatMap { store.space($0)?.title }
        let theme = store.focusedSpace(window: ui.windowID).theme.shown
        let tones = TabShelf.Tones(themeColor: theme.paletteSource, dark: colors.isDark)
        panel.update(ids: shelf.ids, shelf: self, tones: tones, colors: colors, original: original,
                     destination: name) { id, icon, action, back in
            guard let item = store.item(id), let from = origin(id) else { return }
            let title = store.space(from)?.title ?? ""
            let host = item.tab.flatMap { URL(string: $0.url)?.host }
            let sourceLabel = from == target && source == nil ? String(localized: "\(title) (Current)") : title
            let showSource = source == nil || count == 1
            let detail = [showSource ? sourceLabel : nil, host].compactMap { $0 }.joined(separator: " · ")
            // In a narrow drawer, the shared return button may only have room for an icon.
            let compactDetail = showSource || from != target ? sourceLabel : nil
            icon.show(id, item: item, favicons: favicons, colors: panel.ink,
                      selected: store.openTabID(window: ui.windowID) == id, detail: detail, compactDetail: compactDetail)
            action.show("arrow.up.to.line", label: String(localized: "Place in “\(name)”"), colors: panel.ink, tint: panel.accent)
            action.onHover = { [weak self] over in
                self?.ui.stashTarget = over ? target : nil
                if over { self?.highlight(id) }
            }
            action.onPress = { [weak self] in
                guard let self, self.space == target else { return }
                self.move(only: id)
            }
            back.isHidden = shelf.returnSource(in: target, only: id) == nil
            if !back.isHidden {
                back.show("arrow.uturn.backward", label: String(localized: "Put Back in “\(title)”"), colors: panel.ink)
                back.onHover = { [weak self] over in
                    self?.ui.stashTarget = over ? from : nil
                    if over { self?.highlight(id) }
                }
                back.onPress = { [weak self] in self?.putBack(only: id) }
            }
        }
        panel.back.onPress = { [weak self] in self?.putBack() }
        panel.back.onHover = { [weak self] over in self?.ui.stashTarget = over ? returnTo : nil }
        panel.send.onPress = { [weak self] in self?.move(to: target) }
        panel.send.onHover = { [weak self] over in self?.ui.stashTarget = over ? target : nil }
    }

    func highlight(_ id: UUID?) {
        for icon in icons { icon.match(id) }
        popover?.highlight(id)
    }

    private func remember(_ before: TabShelf, moved: [TabShelf.Reversal.Row] = [], startingAt: Int? = nil,
                          message: String? = nil) {
        guard let edit = TabShelf.Reversal(before: before, after: ui.tabShelf, changes: store.items.structureChangeCount,
                                           at: store.clock.now, moved: moved) else { return }
        actions.recordStashEdit(edit, startingAt ?? store.items.structureChangeCount, message)
    }

    private func putBack(only id: UUID? = nil) {
        let before = ui.tabShelf.validated(origin: origin)
        guard let source = before.returnSource(in: space, only: id), let name = store.space(source)?.title else { return }
        ui.stashTarget = nil
        ui.tabShelf = before.afterMove(to: source, only: id, origin: origin)
        remember(before, message: String(localized: "Put back in “\(name)”"))
    }

    @discardableResult
    private func stage(_ ids: [UUID], fromDrag: Bool = false) -> Bool {
        guard let first = ids.first, let source = origin(first), ids.allSatisfy({ origin($0) == source }) else { return false }
        let before = ui.tabShelf.validated(origin: origin)
        var shelf = before
        shelf.stage(ids, in: source)
        ui.tabShelf = shelf
        let added = shelf.ids.count - before.ids.count
        let message = added == 1 ? String(localized: "Tab stashed") : String(localized: "Tabs stashed")
        remember(before, message: fromDrag ? message : nil)
        ui.clearPicks()
        return true
    }

    private func move(to destination: UUID? = nil, only id: UUID? = nil) {
        ui.stashTarget = nil
        let target = destination ?? space
        let shelf = ui.tabShelf.validated(origin: origin)
        let batches = shelf.batches(to: target, only: id, pinned: store.isPinned)
        let original = batches.joined().compactMap(originalRow)
        let changes = store.items.structureChangeCount
        for batch in batches {
            store.moveTabs(batch, toSpace: target)
        }
        ui.tabShelf = shelf.afterMove(to: target, only: id, origin: origin)
        rememberMove(shelf, moved: original.filter { origin($0.id) == target }, to: target, startingAt: changes)
    }

    private func originalRow(_ id: UUID) -> TabShelf.Reversal.Row? {
        guard let space = origin(id), let item = store.item(id), let parent = item.parentID,
              let siblings = store.item(parent)?.children else { return nil }
        return .init(id: id, space: space, parent: parent, siblings: siblings,
                     selected: store.selectedTabID(in: space, window: ui.windowID) == id, tab: item.tab)
    }

    private func rememberMove(_ before: TabShelf, moved: [TabShelf.Reversal.Row], to target: UUID, startingAt: Int) {
        guard before != ui.tabShelf, let name = store.space(target)?.title else { return }
        let all = before.ids.count > 1 && ui.tabShelf.ids.isEmpty
        let message = all ? String(localized: "Placed all tabs in “\(name)”") : String(localized: "Placed in “\(name)”")
        remember(before, moved: moved, startingAt: startingAt, message: message)
    }

    func canDrop(in owner: SidebarUIState) -> Bool { ui === owner }

    /// Capture the original rows before the list mutates the store. By the end
    /// of an AppKit drag the shelf may already have pruned cross-space tabs.
    func dropOnList(_ list: SpaceListView, drop: SidebarListDrop) -> Bool {
        guard list.ui === ui, list.spaceID == space, let target = drop.target else { return false }
        let before = ui.tabShelf.validated(origin: origin)
        let ids = drop.stashGroup ?? [drop.draggedID]
        if drop.stashGroup != nil {
            guard badge != nil, ids == before.ids else { return false }
        } else {
            guard liftedID == drop.draggedID, before.ids.contains(drop.draggedID) else { return false }
        }
        let original = ids.compactMap(originalRow)
        guard original.count == ids.count else { return false }
        if case .insert(let parent, let index) = target, TabShelf.isInPlace(original, parent: parent, index: index) {
            list.dragExited()
            dismiss()
            move(to: list.spaceID, only: drop.stashGroup == nil ? drop.draggedID : nil)
            return true
        }
        let changes = store.items.structureChangeCount
        list.commitDrop(drop)
        let moved = original.filter { row in
            switch target {
            case .insert(let parent, _), .into(let parent): store.item(row.id)?.parentID == parent
            case .split: store.splitContaining(row.id) != nil
            }
        }
        guard !moved.isEmpty else { return false }
        var remaining = before
        for row in moved { remaining.remove(row.id) }
        ui.tabShelf = remaining
        dismiss()
        rememberMove(before, moved: moved, to: list.spaceID, startingAt: changes)
        return true
    }

    func activate(_ id: UUID) {
        guard ui.tabShelf.validated(origin: origin).ids.contains(id) else { return }
        dismiss()
        ui.clearPicks()
        store.selectTab(id, window: ui.windowID)
    }

    override func menu(for event: NSEvent) -> NSMenu? { shelfMenu() }

    func shelfMenu(for id: UUID? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func addPlacementActions() {
            let all = id == nil && ui.tabShelf.ids.count > 1
            let title = all ? String(localized: "Place All in This Space") : String(localized: "Place in This Space")
            MenuItems.add(menu, title) { [weak self] in self?.move(only: id) }
            if let source = ui.tabShelf.returnSource(in: space, only: id), let name = store.space(source)?.title {
                MenuItems.add(menu, String(localized: "Put Back in “\(name)”")) { [weak self] in self?.putBack(only: id) }
            } else if all, ui.tabShelf.commonSource == nil {
                MenuItems.add(menu, String(localized: "Unstash All")) { [weak self] in
                    guard let self else { return }
                    let before = self.ui.tabShelf
                    self.ui.tabShelf = TabShelf()
                    self.remember(before, message: String(localized: "Stash cleared"))
                }
            }
        }
        if id != nil {
            addPlacementActions()
            return menu
        }

        let ids = ui.tabShelf.ids
        if let undo = actions.stashUndoAction() {
            MenuItems.add(menu, String(localized: "Undo Stash Action"), undo).keyEquivalent = "z"
            menu.addItem(.separator())
        }
        if isPicking {
            MenuItems.add(menu, String(localized: "Finish Selecting Tabs (Esc)")) { [weak self] in self?.dismiss() }
            return menu
        }
        MenuItems.add(menu, String(localized: "Select Tabs to Stash")) { [weak self] in self?.beginPicking() }
        if ids.isEmpty, selection.isEmpty {
            MenuItems.add(menu, String(localized: "Drop Tabs Here"), enabled: false) {}
            menu.addItem(.separator())
        }
        if !ids.isEmpty {
            addPlacementActions()
            menu.addItem(.separator())
        }
        let tabs = selection
        if tabs.contains(where: { !ids.contains($0) }) {
            MenuItems.add(menu, String(localized: "Add to Stash")) { [weak self] in self?.stage(tabs) }
            menu.addItem(.separator())
        }
        if tabs.count > 1 {
            SidebarMenus.addPickedDestinations(to: menu, ids: tabs, store: store, ui: ui, actions: actions)
            menu.addItem(.separator())
        }
        MenuItems.add(menu, String(localized: "Manage Spaces")) { [actions] in actions.manageSpaces() }
        return menu
    }

    // MARK: Sidebar drags

    // The group is local to this sidebar, like a Space reorder. It has no
    // pasteboard representation that a page or ordinary row could accept.
    private var badge: DragImage?
    private weak var hoveredList: SpaceListView?
    private var escape: Any?
    private var cancelled = false

    private func groupBadge() -> DragImage {
        let count = NSAttributedString(string: String(ui.tabShelf.ids.count), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: colors.textPrimary,
        ])
        let tray = SidebarSymbols.image("tray.full.fill", size: 12, weight: .medium)?
            .withSymbolConfiguration(.init(paletteColors: [colors.textPrimary]))
        let layout = TabShelf.Badge(iconSize: tray?.size ?? .zero, countSize: count.size())
        let pill = DragImage(frame: CGRect(origin: .zero, size: layout.size))
        pill.image = SpaceListView.dragCard(size: layout.size, dark: colors.isDark) { _ in
            tray?.draw(in: layout.icon)
            count.draw(at: layout.count.origin)
        }
        pill.wantsLayer = true
        pill.layer?.shadowOpacity = 0.2
        pill.layer?.shadowRadius = 6
        pill.layer?.shadowOffset = CGSize(width: 0, height: -2)
        pill.setAccessibilityElement(false)
        return pill
    }

    private func dragGroup(_ event: NSEvent) {
        let ending = event.type == .leftMouseUp
        defer {
            if ending { endGroupDrag() }
        }
        guard !cancelled, let host = superview?.superview, let window else { return }
        if badge == nil {
            guard !ending else { return }
            popover?.setLifted(true)
            let pill = groupBadge()
            host.addSubview(pill, positioned: .above, relativeTo: nil)
            badge = pill
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let lift = CABasicAnimation(keyPath: "transform.scale")
                lift.fromValue = 0.9
                lift.toValue = 1
                lift.duration = 0.12
                lift.timingFunction = CAMediaTimingFunction(name: .easeOut)
                pill.layer?.add(lift, forKey: "lift")
            }
            highlight(nil)
            refresh()
            NSCursor.closedHand.push()
            escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] key in
                guard key.keyCode == 53 else { return key }
                self?.endGroupDrag()
                self?.cancelled = true
                return nil
            }
        }
        let p = event.locationInWindow
        let local = host.convert(p, from: nil)
        guard let badge else { return }
        badge.frame = TabShelf.centeredFrame(size: badge.frame.size, at: local)
        let hit = window.contentView?.hitTest(p)
        let list = hit.flatMap { view in
            sequence(first: view, next: { $0.superview }).first { $0 is SpaceListView } as? SpaceListView
        }
        let active = list?.ui === ui && list?.spaceID == space ? list : nil
        if hoveredList !== active {
            hoveredList?.dragExited()
            hoveredList = active
        }
        if let active {
            if ui.stashTarget != nil { ui.stashTarget = nil }
            if let drop = active.offerStash(ui.tabShelf.ids, at: p, ending: ending), ending {
                _ = dropOnList(active, drop: drop)
            }
            return
        }
        let header = (hit as? SpaceHeaderView) ?? ((hit as? SpaceHeaderShortcut)?.superview as? SpaceHeaderView)
        let target = header.flatMap { $0.switcher?.destination(at: $0.convert(p, from: nil)) }
        if ui.stashTarget != target { ui.stashTarget = target }
        guard ending, let target else { return }
        dismiss()
        move(to: target)
    }

    private func endGroupDrag() {
        cancelled = false
        guard let badge else { return }
        hoveredList?.dragExited()
        hoveredList = nil
        badge.removeFromSuperview()
        self.badge = nil
        popover?.setLifted(false)
        refresh()
        if let escape { NSEvent.removeMonitor(escape); self.escape = nil }
        NSCursor.pop()
        ui.stashTarget = nil
    }

    private func draggedTab(_ sender: NSDraggingInfo) -> UUID? {
        guard let source = sender.draggingSource as? SpaceListView, source.ui === ui,
              let id = ui.draggingID, origin(id) != nil else { return nil }
        return id
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        targeted = draggedTab(sender) != nil
        return targeted ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { targeted ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { targeted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { targeted = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        targeted = false
        guard let id = draggedTab(sender) else { return false }
        return drop(id)
    }

    func drop(_ id: UUID) -> Bool {
        stage(ui.group(for: id, in: store), fromDrag: true)
    }

    /// AppKit applies the dragging frame to the entire image. Render a
    /// one-line card at that size, never stretch a square favicon to fill it.
    private func lift(_ id: UUID, from icon: TabShelfIcon, at pointer: CGPoint) -> (CGRect, NSImage)? {
        guard liftedID == nil, let item = store.item(id), ui.tabShelf.validated(origin: origin).ids.contains(id),
              let host = superview?.superview else { return nil }
        let layout = TabShelf.Lift(width: host.bounds.width, height: WeftMetrics.rowHeight, at: pointer)
        let image = icon.card(title: item.displayTitle, layout: layout)
        liftedID = id
        ui.clearPicks()
        ui.draggingID = id
        ui.stashTarget = nil
        highlight(nil)
        popover?.setLifted(true)
        refresh()
        return (layout.frame, image)
    }

    func drag(_ id: UUID, from icon: TabShelfIcon, event: NSEvent) {
        let pointer = convert(event.locationInWindow, from: nil)
        guard let data = try? JSONEncoder().encode(SidebarDragItem(id: id)),
              let (frame, image) = lift(id, from: icon, at: pointer) else { return }
        let pb = NSPasteboardItem()
        pb.setData(data, forType: .weftSidebarItem)
        let item = NSDraggingItem(pasteboardWriter: pb)
        // The stable dock owns the session. A spring-loaded Space switch
        // can remove the popover and the row which started it.
        item.setDraggingFrame(frame, unscaled: image)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .generic, .private] : []
    }

    /// Dropping on the original Space releases the reference without
    /// re-pinning the tab or changing its original folder.
    func canPlaceInOrigin(_ id: UUID, in destination: UUID, ui owner: SidebarUIState) -> Bool {
        ui === owner && liftedID == id && origin(id) == destination
    }

    func dropOnSpace(_ id: UUID, destination: UUID) -> Bool {
        guard liftedID == id, ui.tabShelf.validated(origin: origin).ids.contains(id) else { return false }
        move(to: destination, only: id)
        return origin(id) == destination
    }

    private func finishLift(accepted: Bool) {
        guard let id = liftedID else { return }
        liftedID = nil
        ui.draggingID = nil
        ui.listDrop = nil
        if accepted {
            dismiss()
            // A list drop can finish in the same Space. The source tab is
            // still there, so validation alone would keep it on the shelf.
            if let source = origin(id), ui.tabShelf.ids.contains(id) { move(to: source, only: id) }
        } else {
            popover?.setLifted(false)
        }
        refresh()
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        finishLift(accepted: !operation.isEmpty)
    }

    // The scenario process cannot drive a WindowServer drag. Exercise the
    // same preview, target and cancellation paths in the background window.
    // Match the flipped sidebar host for component snapshots.
    private final class TabShelfDragPreview: NSView {
        override var isFlipped: Bool { true }
    }
    private var debugCard: TabShelfDragPreview?

    func debugFeedback(_ label: String, hover: Int?, lift index: Int?, land: String?) {
        hoveredList?.debugStashInsertion(label)
        if let hover { popover?.debugHoverAction(hover) }
        if let index, ui.tabShelf.ids.indices.contains(index), let host = superview?.superview {
            let id = ui.tabShelf.ids[index]
            let pointer = CGPoint(x: host.bounds.midX, y: convert(bounds, to: host).minY - 90)
            if let view = popover?.icon(for: id) ?? icons.first(where: { $0.id == id }),
               let (frame, image) = lift(id, from: view, at: pointer) {
                let card = TabShelfDragPreview(frame: frame)
                let imageView = NSImageView(image: image)
                imageView.frame = card.bounds
                card.addSubview(imageView)
                host.addSubview(card)
                debugCard = card
            }
        }
        if let land {
            debugCard?.removeFromSuperview()
            debugCard = nil
            let accepted: Bool
            if land.hasPrefix("before:") {
                accepted = SpaceListView.debugStashDrop(self, ui: ui, space: space, before: String(land.dropFirst(7)))
            } else {
                accepted = land == "here" && liftedID.map { dropOnSpace($0, destination: space) } == true
            }
            finishLift(accepted: accepted)
        }
        if hover != nil || index != nil || land != nil {
            WeftLog.note("stash feedback \(label): lifted=\(popover?.lifted == true ? 1 : 0)")
        }
    }

    var debugLine: String {
        "\(actionLabel) staged=\(ui.tabShelf.ids.count) icons=\(icons.count)"
    }
}
