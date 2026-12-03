import AppKit
import UniformTypeIdentifiers

private extension NSPasteboard.PasteboardType {
    static let captureItems = Self("dk.kildahl.cra.capture-items")
}

private struct DrawingClip: Codable {
    var source: UUID
    var items: [CaptureDrawing.Item]
    var pictures: [String: Data]
}

@MainActor
final class DrawingSheetView: NSView, NSTextFieldDelegate, NSMenuItemValidation {
    private(set) var document: CaptureDrawing
    var tool: CaptureDrawing.Tool = .pointer { didSet { window?.invalidateCursorRects(for: self); placeColorPicker() } }
    var onToolDone: () -> Void = {}
    /// A tool's key was pressed (Arc: V, I, T, O, R, A, P), or Escape with a tool in hand.
    var onToolKey: (CaptureDrawing.Tool) -> Void = { _ in }
    private var texts: [UUID: NSTextField] = [:]
    /// The picked items, in the order they were picked (#580: ⌘- or ⇧-click and the drag box pick several).
    private(set) var picked: [UUID] = [] {
        didSet {
            guard picked != oldValue else { return }
            needsDisplay = true; placeSizePill(); window?.invalidateCursorRects(for: self)
        }
    }
    /// The one picked item, when only one is: it alone shows corner handles, the size pill and a live page.
    private var selected: UUID? {
        get { picked.count == 1 ? picked[0] : nil }
        set { picked = newValue.map { [$0] } ?? [] }
    }
    /// The box being drawn from empty canvas, and the picks from before it (#580).
    private(set) var band: CaptureDrawing.Rect?
    private var bandBefore: [UUID] = []
    /// ⌘ or ⇧ was held when the drag started.
    private var extending = false
    /// A plain click on an item of a picked group: it alone is picked if the click doesn't become a drag.
    private var soloOnUp: UUID?
    /// A corner of the picked item being dragged (Arc's AspectRatioControlPoints).
    private var resizing: (corner: CaptureDrawing.Corner, from: CaptureDrawing.Rect)?
    /// Arc's black pill beside a picked text box: +, Aa, − (text size).
    private let sizePill = DrawingSizePill()
    /// Arc's colour picker over a picked shape.
    let colorPicker = DrawingColorPicker()
    private var dragStart: CaptureDrawing.Point?
    private var dragLast: CaptureDrawing.Point?
    private var preview: CaptureDrawing.Item?
    private var stroke: [CaptureDrawing.Point] = []
    private let pasteboard: NSPasteboard
    private var images: [String: NSImage] = [:]
    /// Undo and Redo (Edit ▸ Undo ⌘Z): the drawing before each change.
    private(set) var history = DrawingHistory()
    /// The drawing before a drag that moves or resizes, recorded once the drag really moves.
    private var dragBefore: CaptureDrawing?
    /// Arc's alignment guides while an item moves.
    private var guides: [CaptureDrawing.Guide] = []
    static let guidesKey = "easelAlignmentGuides"
    static var usesGuides: Bool {
        get { UserDefaults.standard.object(forKey: guidesKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: guidesKey) }
    }
    /// The canvas is dark: Arc's palette swaps black and white.
    static let dark = true

    static let ink = NSColor(white: 1, alpha: 0.92)
    static let selection = NSColor(srgbRed: 0.47, green: 0.71, blue: 0.95, alpha: 1)
    static let arcSelection = NSColor(srgbRed: 127 / 255, green: 184 / 255, blue: 214 / 255, alpha: 1)

    init(document: CaptureDrawing, pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        self.document = document
        super.init(frame: .zero)
        sizePill.isHidden = true
        sizePill.onStep = { [weak self] step in self?.resizeSelectedText(by: step) }
        sizePill.onStyle = { [weak self] in self?.cycleSelectedStyle() }
        addSubview(sizePill)
        colorPicker.isHidden = true
        colorPicker.onPick = { [weak self] shade in self?.setShade(shade) }
        addSubview(colorPicker)
        // Boxes saved by Cra before #580 are one 240 pt line whatever their text: fit them to it.
        for i in self.document.items.indices {
            if case .text(let string, let size) = self.document.items[i].kind {
                self.document.items[i].frame = fittedTextFrame(self.document.items[i], string: string, size: size)
            }
        }
        for item in document.items { if case .text = item.kind { addTextField(for: item) } }
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    // The window moves by its background: a drag here draws instead.
    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if let field = hit as? DrawingTextField, field.currentEditor() == nil { return self }
        return hit
    }

    override func layout() {
        super.layout()
        for item in document.items { texts[item.id]?.frame = rect(item.frame) }
    }

    private func rect(_ r: CaptureDrawing.Rect) -> NSRect { NSRect(x: r.x, y: r.y, width: r.width, height: r.height) }

    /// Nothing picked and no text being typed: the drawing as it goes into a capture (#851).
    func clearPicks() {
        window?.makeFirstResponder(self)
        picked = []
        needsDisplay = true
    }

    private func point(_ e: NSEvent) -> CaptureDrawing.Point { let p = convert(e.locationInWindow, from: nil); return .init(p.x, p.y) }

    /// A change, undoable as `name` (Arc's undo labels: Move, Delete, Paste…).
    private func commit(_ name: String = String(localized: "Change"), record: Bool = true, _ change: (inout CaptureDrawing) -> Void) {
        let before = document
        change(&document)
        guard document != before else { return }
        if record { history.record(before, name) }
        needsDisplay = true
    }

    /// The drawing as it was or will be again (Undo, Redo): text boxes, pictures and live pages follow.
    private func show(_ drawing: CaptureDrawing) {
        document = drawing
        let ids = Set(drawing.items.map(\.id))
        for (id, f) in texts where !ids.contains(id) { f.removeFromSuperview(); texts[id] = nil }
        for item in drawing.items {
            guard case .text(let string, let size) = item.kind else { continue }
            if let f = texts[item.id] {
                if f.stringValue != string { f.stringValue = string }
                f.font = Self.font(item.style, size: size)
                f.textColor = textColor(of: item)
                f.frame = rect(item.frame)
            } else {
                addTextField(for: item)
            }
        }
        picked = picked.filter(ids.contains)
        placeSizePill()
        needsDisplay = true
    }

    @objc func undo(_ sender: Any?) {
        window?.makeFirstResponder(self)
        if let back = history.undo(document) { show(back) }
    }

    @objc func redo(_ sender: Any?) {
        if let next = history.redo(document) { show(next) }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        for item in document.items + [preview].compactMap({ $0 }) { draw(item) }
        if stroke.count > 1, let s = CaptureDrawing.freehand(stroke) { draw(s) }
        for item in document.items where picked.contains(item.id) {
            if CaptureDrawing.resizes(item.kind) {
                // Arc 1.172.1: a square 2 pt outline on the item's edge (#7FB8D6) and, at each corner,
                // a 7.5 pt ring of it round a 3 pt dark dot (8 Nov 2026, 2x stills). A text box keeps its rounded
                // outline, with the same four dots at its corners and none on its edges (Arc 1.174.1, #680).
                let isText: Bool = { if case .text = item.kind { return true }; return false }()
                let r = isText ? rect(item.frame).insetBy(dx: -4, dy: -4) : rect(item.frame)
                if isText {
                    Self.selection.setStroke()
                    let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
                    path.lineWidth = 2
                    path.stroke()
                } else {
                    Self.arcSelection.setStroke()
                    let path = NSBezierPath(rect: r.insetBy(dx: -1, dy: -1))
                    path.lineWidth = 2
                    path.stroke()
                }
                // Handles only when it is picked alone: a group doesn't resize.
                guard picked.count == 1 else { continue }
                for c in [NSPoint(x: r.minX, y: r.minY), NSPoint(x: r.maxX, y: r.minY), NSPoint(x: r.minX, y: r.maxY), NSPoint(x: r.maxX, y: r.maxY)] {
                    Self.arcSelection.setFill()
                    NSBezierPath(ovalIn: NSRect(x: c.x - 3.75, y: c.y - 3.75, width: 7.5, height: 7.5)).fill()
                    NSColor.black.setFill()
                    NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)).fill()
                }
            } else {
                let r = rect(item.frame).insetBy(dx: -4, dy: -4)
                Self.selection.setStroke()
                let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
                path.lineWidth = 2
                path.stroke()
            }
        }
        // The selection box a drag from empty canvas draws (#580), as Finder's: a light fill, a thin edge.
        if let band {
            let r = rect(band)
            Self.arcSelection.withAlphaComponent(0.15).setFill()
            r.fill()
            Self.arcSelection.withAlphaComponent(0.8).setStroke()
            let edge = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5))
            edge.lineWidth = 1
            edge.stroke()
        }
        // Arc's alignment guides: a thin line along the edge a moving item shares.
        Self.arcSelection.setStroke()
        for g in guides {
            let p = NSBezierPath()
            if g.axis == .vertical { p.move(to: NSPoint(x: g.position, y: g.from)); p.line(to: NSPoint(x: g.position, y: g.to)) }
            else { p.move(to: NSPoint(x: g.from, y: g.position)); p.line(to: NSPoint(x: g.to, y: g.position)) }
            p.lineWidth = 1
            p.stroke()
        }
    }

    /// A shade as Arc draws it: its hex in sRGB, or in Display P3 for the two Arc keeps there.
    static func color(_ shade: CaptureDrawing.Shade, palette: CaptureDrawing.Palette?, dark: Bool) -> NSColor {
        let hex = CaptureDrawing.hex(shade, palette: palette, dark: dark)
        guard CaptureDrawing.isDisplayP3(shade), let c = HexColor.components(hex) else { return NSColor(hexString: hex) ?? Self.ink }
        return NSColor(displayP3Red: c.r, green: c.g, blue: c.b, alpha: 1)
    }

    /// A shape's colour: its shade in the drawing's palette (an older drawing's #RRGGBB, else the default).
    private func color(of item: CaptureDrawing.Item) -> NSColor {
        if let shade = item.shade ?? (item.color == nil ? CaptureDrawing.defaultShade(item.kind) : nil) {
            return Self.color(shade, palette: document.palette, dark: Self.dark)
        }
        return item.color.flatMap { NSColor(hexString: $0) } ?? Self.ink
    }

    private func draw(_ item: CaptureDrawing.Item) {
        let color = color(of: item)
        let r = rect(item.frame)
        // Arc's shapes (DrawingShapeView, its export viewer's renderShape): filled at 75 % and stroked
        // 2.5 pt in the same colour, round joins and caps.
        func paint(_ p: NSBezierPath, fill: Bool) {
            if fill { color.withAlphaComponent(CaptureDrawing.shapeFillOpacity).setFill(); p.fill() }
            color.setStroke()
            p.lineWidth = CaptureDrawing.shapeStroke
            p.lineJoinStyle = .round
            p.lineCapStyle = .round
            p.stroke()
        }
        switch item.kind {
        case .rectangle:
            paint(NSBezierPath(rect: r), fill: true)
        case .ellipse:
            paint(NSBezierPath(ovalIn: r), fill: true)
        case .arrow(let a, let b):
            // Arc's CGPath+CaptureDrawing arrow: two flares at the tip, 45° off the line, min(32, 0.3 × length) long.
            let p = NSBezierPath()
            p.move(to: NSPoint(x: a.x, y: a.y)); p.line(to: NSPoint(x: b.x, y: b.y))
            let dx = a.x - b.x, dy = a.y - b.y, length = max(hypot(dx, dy), 1)
            let k = min(32, 0.3 * length) / length
            for angle in [Double.pi / 4, -Double.pi / 4] {
                let fx = dx * k * cos(angle) - dy * k * sin(angle), fy = dx * k * sin(angle) + dy * k * cos(angle)
                p.move(to: NSPoint(x: b.x + fx, y: b.y + fy)); p.line(to: NSPoint(x: b.x, y: b.y))
            }
            paint(p, fill: false)
        case .freehand(let pts):
            guard let first = pts.first else { return }
            let p = NSBezierPath()
            p.move(to: NSPoint(x: first.x, y: first.y))
            for q in pts.dropFirst() { p.line(to: NSPoint(x: q.x, y: q.y)) }
            paint(p, fill: false)
        case .image(let file):
            images[file]?.draw(in: r)
        case .text:
            break  // a text field of its own
        }
    }

    // MARK: Tools

    private func item(_ id: UUID?) -> CaptureDrawing.Item? { id.flatMap { id in document.items.first { $0.id == id } } }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = point(event)
        dragStart = p
        dragLast = p
        dragBefore = nil
        band = nil
        soloOnUp = nil
        switch tool {
        case .pointer:
            // ⌘ or ⇧ adds the clicked item to the picks or takes it out, as everywhere on the Mac (#580).
            extending = !event.modifierFlags.isDisjoint(with: [.command, .shift])
            let hit = document.item(at: p)
            if extending {
                picked = CaptureDrawing.picked(picked, click: hit?.id, extend: true)
                if hit == nil { band = CaptureDrawing.Rect(from: p, to: p); bandBefore = picked }
                // An item just taken out isn't dragged.
                if let hit, !picked.contains(hit.id) { dragStart = nil }
                return
            }
            // A corner of the picked picture, shape or text, or anywhere along a shape's or text box's edge (Arc's
            // ExtendedDragArea, #680), resizes it; anywhere else picks (and moves).
            if let item = item(selected), CaptureDrawing.resizes(item.kind), let corner = CaptureDrawing.corner(of: item.frame, at: p, kind: item.kind) {
                resizing = (corner, item.frame)
                return
            }
            // Empty canvas starts a selection box.
            if hit == nil {
                picked = []
                band = CaptureDrawing.Rect(from: p, to: p)
                bandBefore = []
                return
            }
            // A click on an item of a picked group keeps the group, to drag it; let go without a drag
            // and that item is picked alone.
            if let hit, picked.count > 1, picked.contains(hit.id), event.clickCount == 1 { soloOnUp = hit.id }
            picked = CaptureDrawing.picked(picked, click: hit?.id, extend: false)
            if event.clickCount == 2, let hit {
                selected = hit.id
                dragStart = nil
                dragLast = nil
                if let field = texts[hit.id] { field.selectText(nil) }
            }
        case .text:
            let item = CaptureDrawing.Item(kind: .text("", size: 18), frame: .init(x: p.x, y: p.y - 12, width: 240, height: 26))
            commit(String(localized: "Add Text")) { $0.items.append(item) }
            addTextField(for: item)
            selected = item.id
            window?.makeFirstResponder(texts[item.id])
            onToolDone()
        case .freehand:
            stroke = [p]
        default:
            break
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, let last = dragLast else { return }
        // A drag past the view's edge scrolls on: the canvas has no edge (#580).
        autoscroll(with: event)
        let p = point(event)
        dragLast = p
        switch tool {
        case .pointer:
            _ = last
            // The selection box: the items it touches are picked as it grows (#580).
            if band != nil {
                band = CaptureDrawing.Rect(from: start, to: p)
                picked = CaptureDrawing.picked(bandBefore, band: document.touching(band!), extend: extending)
                needsDisplay = true
                return
            }
            guard !picked.isEmpty else { return }
            soloOnUp = nil
            if dragBefore == nil { dragBefore = document }
            if let r = resizing, let id = selected, let i = document.items.firstIndex(where: { $0.id == id }) {
                if case .text(let string, let size) = document.items[i].kind {
                    // Arc: a corner or the left or right edge sets the width, the other side fixed, and the text
                    // wraps at it; the top and bottom edges move nothing, as the height is the text's (#680).
                    guard let w = CaptureDrawing.resizedText(r.from, corner: r.corner, to: p) else { return }
                    var item = document.items[i]
                    item.frame = CaptureDrawing.Rect(x: w.x, y: r.from.y, width: w.width, height: r.from.height)
                    item.fixedWidth = true
                    item.frame = fittedTextFrame(item, string: string, size: size)
                    document.items[i] = item
                    texts[id]?.frame = rect(item.frame)
                    placeSizePill()
                    placeColorPicker()
                    needsDisplay = true
                    return
                }
                let keep = CaptureDrawing.keepsRatio(document.items[i].kind) || event.modifierFlags.contains(.shift)
                document.items[i].frame = CaptureDrawing.resized(r.from, corner: r.corner, to: p, keepRatio: keep)
                placeColorPicker()
                needsDisplay = true
                return
            }
            // Where the drag puts the picked items, then onto their neighbours' edges as one box (Use
            // Alignment Guides; ⌘ held doesn't snap).
            guard let before = dragBefore else { return }
            let snap = Self.usesGuides && !event.modifierFlags.contains(.command)
            let moved = before.moving(picked, by: .init(p.x - start.x, p.y - start.y), snap: snap)
            document = moved.drawing
            guides = moved.guides
            for id in picked { if let item = item(id) { texts[id]?.frame = rect(item.frame) } }
            placeSizePill()
            needsDisplay = true
        case .freehand:
            stroke.append(p)
            needsDisplay = true
        default:
            preview = CaptureDrawing.Item.drawn(tool, from: start, to: p)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil; dragLast = nil; preview = nil; stroke = []; resizing = nil; dragBefore = nil; guides = []; band = nil; soloOnUp = nil }
        switch tool {
        case .pointer:
            if let solo = soloOnUp, dragBefore == nil { selected = solo }
            if let before = dragBefore, before != document {
                history.record(before, resizing == nil ? "Move" : "Resize")
                window?.invalidateCursorRects(for: self)
            }
        case .freehand:
            if stroke.count > 1, let item = CaptureDrawing.freehand(stroke) { commit(String(localized: "Draw")) { $0.items.append(item) }; selected = nil }
        default:
            // A drag draws the box it spans; a click places Arc's 200 pt rectangle or ellipse.
            if let start = dragStart, let item = CaptureDrawing.shape(tool, from: start, to: point(event)) {
                commit(String(localized: "Draw")) { $0.items.append(item) }
                selected = item.id
                onToolDone()
            }
        }
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117, !picked.isEmpty {  // Delete, Forward Delete
            deleteSelected()
        } else if event.keyCode == 53 {
            picked = []
            // Arc: Escape with a tool in hand goes back to the pointer.
            if tool != .pointer { onToolKey(.pointer) }
        } else if let picked = CaptureDrawing.Tool.picked(byKey: event.charactersIgnoringModifiers ?? "",
                                                 command: event.modifierFlags.contains(.command),
                                                 control: event.modifierFlags.contains(.control),
                                                 option: event.modifierFlags.contains(.option)) {
            onToolKey(picked)
        } else {
            super.keyDown(with: event)
        }
    }

    func deleteSelected() {
        let ids = picked
        guard !ids.isEmpty else { return }
        for id in ids { texts.removeValue(forKey: id)?.removeFromSuperview() }
        picked = []
        commit(String(localized: "Delete")) { $0.items.removeAll { ids.contains($0.id) } }
    }

    /// Edit ▸ Select All (⌘A) on the canvas: every item (#580).
    override func selectAll(_ sender: Any?) {
        window?.makeFirstResponder(self)
        picked = document.items.map(\.id)
    }

    // MARK: Menus (Arc's DrawingObjectMenuProvider and DrawingCanvasMenuProvider)

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = point(event)
        if let hit = document.item(at: p) {
            // A right click on one of several picked items acts on them all (#580).
            if !picked.contains(hit.id) { selected = hit.id }
            return objectMenu(for: hit)
        }
        picked = []
        return canvasMenu()
    }

    private func add(_ menu: NSMenu, _ title: String, key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, enabled: Bool = true, _ run: @escaping () -> Void) {
        let item = DrawingMenuItem(title: title, run: run)
        item.keyEquivalent = key
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        item.isEnabled = enabled
        menu.addItem(item)
    }

    func objectMenu(for item: CaptureDrawing.Item) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let id = item.id
        let group = picked.count > 1 && picked.contains(id) ? picked : [id]
        add(menu, String(localized: "Bring to Front"), enabled: !document.isFront(group)) { [weak self] in self?.commit(String(localized: "Bring to Front")) { $0.bringToFront(group) } }
        add(menu, String(localized: "Send to Back"), enabled: !document.isBack(group)) { [weak self] in self?.commit(String(localized: "Send to Back")) { $0.sendToBack(group) } }
        add(menu, String(localized: "Delete")) { [weak self] in self?.deleteSelected() }
        menu.addItem(.separator())
        add(menu, String(localized: "Cut"), key: "x") { [weak self] in self?.cut(nil) }
        add(menu, String(localized: "Copy"), key: "c") { [weak self] in self?.copy(nil) }
        add(menu, String(localized: "Paste"), key: "v", enabled: canPaste) { [weak self] in self?.paste(nil) }
        menu.addItem(.separator())
        add(menu, String(localized: "Duplicate")) { [weak self] in self?.duplicateSelected() }
        return menu
    }

    var canPaste: Bool {
        let pb = pasteboard
        return pb.data(forType: .captureItems) != nil || NSImage.canInit(with: pb)
    }

    func canvasMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(menu, String(localized: "Paste"), key: "v", enabled: canPaste) { [weak self] in self?.paste(nil) }
        menu.addItem(.separator())
        let palettes = NSMenu()
        let current: CaptureDrawing.Palette = document.palette == .chill ? .chill : .vibrant
        for palette in CaptureDrawing.Palette.menu {
            let row = DrawingMenuItem(title: palette.title) { [weak self] in
                self?.commit(String(localized: "Change Palette")) { $0.palette = palette == .vibrant ? nil : palette }
            }
            row.state = current == palette ? .on : .off
            palettes.addItem(row)
        }
        let paletteRow = NSMenuItem(title: String(localized: "Color Palette"), action: nil, keyEquivalent: "")
        paletteRow.submenu = palettes
        menu.addItem(paletteRow)
        menu.addItem(.separator())
        let guidesRow = DrawingMenuItem(title: String(localized: "Use Alignment Guides")) { Self.usesGuides.toggle() }
        guidesRow.state = Self.usesGuides ? .on : .off
        menu.addItem(guidesRow)
        return menu
    }

    static func shadeName(_ shade: CaptureDrawing.Shade) -> String {
        switch shade {
        case .black: String(localized: "Black")
        case .gray: String(localized: "Gray")
        case .white: String(localized: "White")
        case .pink: String(localized: "Pink")
        case .red: String(localized: "Red")
        case .yellow: String(localized: "Yellow")
        case .lightGreen: String(localized: "Light Green")
        case .darkGreen: String(localized: "Dark Green")
        case .lightBlue: String(localized: "Light Blue")
        case .darkBlue: String(localized: "Dark Blue")
        case .purple: String(localized: "Purple")
        }
    }

    static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
            color.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).fill()
            NSColor(white: 0.5, alpha: 0.5).setStroke()
            NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            return true
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): return history.canUndo
        case #selector(redo(_:)): return history.canRedo
        case #selector(copy(_:)), #selector(cut(_:)), #selector(delete(_:)): return !picked.isEmpty
        case #selector(selectAll(_:)): return !document.items.isEmpty
        case #selector(paste(_:)): return canPaste
        default: return true
        }
    }


    // MARK: Copy and paste (Arc's object menu: Cut, Copy, Paste, Duplicate)

    @objc func copy(_ sender: Any?) {
        // Every picked item, bottom to top (#580).
        let items = document.items.filter { picked.contains($0.id) }
        guard let item = items.first else { return }
        var pictures: [String: Data] = [:]
        for item in items {
            if case .image(let key) = item.kind { pictures[key] = images[key]?.tiffRepresentation }
        }
        guard let data = try? JSONEncoder().encode(DrawingClip(source: document.id, items: items, pictures: pictures)) else { return }
        let pb = pasteboard
        pb.clearContents()
        // Cra's own type for pasting on an drawing, and what other apps can take (for one item).
        var other: [NSPasteboard.PasteboardType: Data] = [:]
        if items.count == 1 {
            switch item.kind {
            case .image(let key): other[.tiff] = pictures[key]
            case .text(let s, _): other[.string] = Data(s.utf8)
            default: break
            }
        }
        pb.declareTypes([.captureItems] + Array(other.keys), owner: nil)
        pb.setData(data, forType: .captureItems)
        for (type, value) in other { pb.setData(value, forType: type) }
    }

    @objc func cut(_ sender: Any?) {
        guard !picked.isEmpty else { return }
        copy(sender)
        deleteSelected()
    }

    @objc func delete(_ sender: Any?) { deleteSelected() }

    @objc func paste(_ sender: Any?) {
        let pb = pasteboard
        if let data = pb.data(forType: .captureItems), let clip = try? JSONDecoder().decode(DrawingClip.self, from: data) {
            pasteItems(clip)
            return
        }
        guard let image = NSImage(pasteboard: pb) else { return }
        addPicture(image, at: nil)
    }

    private func pasteItems(_ clip: DrawingClip) {
        let visible = enclosingScrollView?.documentVisibleRect ?? bounds
        var pasted: [CaptureDrawing.Item] = []
        let items = clip.items
        // A copy pasted where its original is shows beside it; on another drawing, in view. Several
        // items keep their places among themselves (#580).
        var shift: CaptureDrawing.Point?
        if let box = CaptureDrawing.bounds(of: items.map(\.frame)), clip.source != document.id || !visible.intersects(rect(box)) {
            shift = .init(visible.midX - box.width / 2 - box.x, visible.midY - box.height / 2 - box.y)
        }
        for item in items {
            var copy = CaptureDrawing.copy(of: item)
            if let shift { copy = CaptureDrawing.copy(of: item, offset: 0).moved(by: shift) }
            if case .image(let key) = copy.kind {
                guard let bytes = clip.pictures[key], let image = NSImage(data: bytes) else { continue }
                let name = UUID().uuidString
                images[name] = image
                copy.kind = .image(file: name)
            }
            pasted.append(copy)
        }
        commit(String(localized: "Paste")) { $0.items.append(contentsOf: pasted) }
        for item in pasted { if case .text = item.kind { addTextField(for: item) } }
        picked = pasted.map(\.id)
    }

    /// Arc's Duplicate button: a copy of each picked item, 20 pt down and right, picked.
    func duplicateSelected() {
        let items = document.items.filter { picked.contains($0.id) }
        guard !items.isEmpty else { return }
        let copies = items.map { CaptureDrawing.copy(of: $0) }
        commit(String(localized: "Duplicate")) { $0.items.append(contentsOf: copies) }
        for copy in copies { if case .text = copy.kind { addTextField(for: copy) } }
        picked = copies.map(\.id)
    }

    func addPictureFromFile() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            for url in panel.urls { if let image = NSImage(contentsOf: url) { self.addPicture(image, at: nil) } }
        }
    }

    private func addPicture(_ image: NSImage, at point: NSPoint?) {
        let name = UUID().uuidString
        let scale = min(1, 420 / max(image.size.width, image.size.height, 1))
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let visible = enclosingScrollView?.documentVisibleRect ?? bounds
        let center = point ?? NSPoint(x: visible.midX, y: visible.midY)
        let item = CaptureDrawing.Item(kind: .image(file: name), frame: .init(x: center.x - size.width / 2, y: center.y - size.height / 2,
                                                                     width: size.width, height: size.height))
        images[name] = image
        commit(String(localized: "Add Image")) { $0.items.append(item) }
        selected = item.id
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let at = convert(sender.draggingLocation, from: nil)
        let pb = sender.draggingPasteboard
        let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingContentsConformToTypes: [UTType.image.identifier]]) as? [URL] ?? []
        let pictures = urls.compactMap(NSImage.init(contentsOf:)) + (urls.isEmpty ? [NSImage(pasteboard: pb)].compactMap { $0 } : [])
        if !pictures.isEmpty {
            for image in pictures { addPicture(image, at: at) }
            return true
        }
        return false
    }

    // MARK: Text

    /// The pill sits 20 pt left of the picked text box, level with its top (Arc: buttons 24 pt,
    /// 44 pt left of the title box).
    private func placeSizePill() {
        placeColorPicker()
        guard let id = selected, let item = document.items.first(where: { $0.id == id }), case .text = item.kind else {
            sizePill.isHidden = true
            return
        }
        sizePill.isHidden = false
        sizePill.frame = NSRect(x: item.frame.x - 44, y: item.frame.y, width: 24, height: 72)
    }

    /// The colour picker sits over the picked shapes, or the picked text, when it applies to every pick
    /// (CaptureDrawing.pickerApplies; not while one is being dragged or drawn). Several show the colour they share, if they do.
    private func placeColorPicker() {
        let items = document.items.filter { picked.contains($0.id) }
        guard tool == .pointer, !items.isEmpty, CaptureDrawing.pickerApplies(to: items.map(\.kind)),
              let box = CaptureDrawing.bounds(of: items.map(\.frame)) else { colorPicker.isHidden = true; return }
        let shades = Set(items.map { $0.shade ?? ($0.color == nil ? CaptureDrawing.defaultShade($0.kind) : nil) })
        colorPicker.palette = document.palette
        colorPicker.current = shades.count == 1 ? shades.first! : nil
        colorPicker.frame = DrawingColorPicker.frame(over: rect(box))
        colorPicker.isHidden = false
    }

    /// A colour from the picker for the picked shapes and text (#658).
    func setShade(_ shade: CaptureDrawing.Shade) {
        let ids = picked
        guard !ids.isEmpty else { return }
        commit(String(localized: "Change Color")) {
            for i in $0.items.indices where ids.contains($0.items[i].id) { $0.items[i].shade = shade; $0.items[i].color = nil }
        }
        for item in document.items where ids.contains(item.id) { texts[item.id]?.textColor = textColor(of: item) }
        placeColorPicker()
    }

    /// A text's colour: its shade in the drawing's palette (#658), else the canvas's white ink.
    private func textColor(of item: CaptureDrawing.Item) -> NSColor {
        item.shade.map { Self.color($0, palette: document.palette, dark: Self.dark) } ?? .white
    }

    /// Arc's four looks for the Aa button (CaptureDrawing.FontStyle) in macOS's own designs.
    static func font(_ style: CaptureDrawing.FontStyle?, size: Double) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .medium)
        switch style ?? .standard {
        case .standard: return base
        case .serif:
            let regular = NSFont.systemFont(ofSize: size, weight: .regular)
            return regular.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? regular
        case .wide: return NSFont.systemFont(ofSize: size, weight: .heavy, width: .expanded)
        case .mono: return NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        }
    }

    private func cycleSelectedStyle() {
        guard let id = selected, let i = document.items.firstIndex(where: { $0.id == id }), case .text(_, let size) = document.items[i].kind else { return }
        commit(String(localized: "Change Font")) { $0.items[i].style = ($0.items[i].style ?? .standard).next }
        texts[id]?.font = Self.font(document.items[i].style, size: size)
        refitText(id, record: false)
    }

    private func resizeSelectedText(by step: Double) {
        guard let id = selected, let i = document.items.firstIndex(where: { $0.id == id }),
              case .text(let string, let size) = document.items[i].kind else { return }
        let new = min(96, max(10, size + step))
        let frame = fittedTextFrame(document.items[i], string: string, size: new)
        commit(String(localized: "Change Text Size")) {
            $0.items[i].kind = .text(string, size: new)
            $0.items[i].frame = frame
        }
        texts[id]?.font = Self.font(document.items[i].style, size: new)
        texts[id]?.frame = rect(document.items[i].frame)
        placeSizePill()
    }

    private func addTextField(for item: CaptureDrawing.Item) {
        guard case .text(let string, let size) = item.kind else { return }
        let f = DrawingTextField(string: string)
        let id = item.id
        f.onFocus = { [weak self] in self?.selected = id }
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = Self.font(item.style, size: size)
        f.textColor = textColor(of: item)
        f.placeholderString = String(localized: "Type something")
        // Several lines that wrap in the box, as Arc's (#580).
        f.usesSingleLineMode = false
        f.cell?.wraps = true
        f.cell?.isScrollable = false
        f.lineBreakMode = .byWordWrapping
        f.maximumNumberOfLines = 0
        f.delegate = self
        f.identifier = NSUserInterfaceItemIdentifier(item.id.uuidString)
        f.frame = rect(item.frame)
        addSubview(f)
        texts[item.id] = f
    }

    /// A text box being typed in is the picked one: its size pill shows.
    func controlTextDidBeginEditing(_ obj: Notification) {
        guard let f = obj.object as? NSTextField else { return }
        // A whole typing session is one undo step.
        history.record(document, "Typing")
        guard let id = f.identifier.flatMap({ UUID(uuidString: $0.rawValue) }) else { return }
        selected = id
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        let key = DrawingTextKey(command: NSStringFromSelector(commandSelector))
        switch key {
        case .pass: return false
        case .newline:
            // A text box's Return and ⇧Return start a line (#580).
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        case .finish:
            window?.makeFirstResponder(self)
            return true
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let f = obj.object as? NSTextField else { return }
        guard let id = f.identifier.flatMap({ UUID(uuidString: $0.rawValue) }),
              let i = document.items.firstIndex(where: { $0.id == id }), case .text(_, let size) = document.items[i].kind else { return }
        // An editable field has no intrinsic width, so the box stayed 240 pt and cut the rest off (#580).
        let frame = fittedTextFrame(document.items[i], string: f.stringValue, size: size)
        commit(record: false) {
            $0.items[i].kind = .text(f.stringValue, size: size)
            $0.items[i].frame = frame
        }
        f.frame = rect(frame)
        placeSizePill()
    }

    /// `item`'s frame fitted to `string` at `size` in its font: as wide as its longest line up to CaptureDrawing's
    /// widest text (#580), or the width a drag set (#680), wrapped there, and as tall as its lines.
    private func fittedTextFrame(_ item: CaptureDrawing.Item, string: String, size: Double) -> CaptureDrawing.Rect {
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font(item.style, size: size)]
        let longest = string.components(separatedBy: "\n").map { ($0 as NSString).size(withAttributes: attrs).width }.max() ?? 0
        // A last empty line counts: it is where the caret is after Return.
        let measured = (string.isEmpty || string.hasSuffix("\n") ? string + " " : string) as NSString
        let width = CaptureDrawing.textBoxWidth(item, longestLine: Double(longest))
        let bounds = NSSize(width: width - CaptureDrawing.textPadding, height: .greatestFiniteMagnitude)
        let wrappedHeight = Double(measured.boundingRect(with: bounds, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs).height) + 4
        let height = CaptureDrawing.textHeight(wrappedHeight: wrappedHeight, size: size)
        return CaptureDrawing.Rect(x: item.frame.x, y: item.frame.y, width: width, height: height)
    }

    /// The text box `id` fitted to its text again, after its font changed.
    private func refitText(_ id: UUID, record: Bool) {
        guard let i = document.items.firstIndex(where: { $0.id == id }), case .text(let string, let size) = document.items[i].kind else { return }
        let frame = fittedTextFrame(document.items[i], string: string, size: size)
        guard frame != document.items[i].frame else { return }
        commit(record: record) { $0.items[i].frame = frame }
        texts[id]?.frame = rect(frame)
        placeSizePill()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: tool == .pointer ? .arrow : (tool == .text ? .iBeam : .crosshair))
        // The picked item's corners: the diagonal resize cursors. A shape's or text box's edges, along their whole
        // length: left-right or up-down, as Arc shows them (a text box's top and bottom too, which move nothing, #680).
        guard tool == .pointer, let id = selected, let item = document.items.first(where: { $0.id == id }), CaptureDrawing.resizes(item.kind) else { return }
        let f = rect(item.frame), g = CGFloat(CaptureDrawing.cornerGrab)
        if CaptureDrawing.resizesFromEdges(item.kind) {
            let tall = max(0, f.height - 2 * g), wide = max(0, f.width - 2 * g)
            addCursorRect(NSRect(x: f.minX - g, y: f.minY + g, width: 2 * g, height: tall), cursor: .resizeLeftRight)
            addCursorRect(NSRect(x: f.maxX - g, y: f.minY + g, width: 2 * g, height: tall), cursor: .resizeLeftRight)
            addCursorRect(NSRect(x: f.minX + g, y: f.minY - g, width: wide, height: 2 * g), cursor: .resizeUpDown)
            addCursorRect(NSRect(x: f.minX + g, y: f.maxY - g, width: wide, height: 2 * g), cursor: .resizeUpDown)
        }
        for (falling, x, y) in [(true, f.minX, f.minY), (false, f.maxX, f.minY), (false, f.minX, f.maxY), (true, f.maxX, f.maxY)] {
            addCursorRect(NSRect(x: x - g, y: y - g, width: 2 * g, height: 2 * g), cursor: falling == isFlipped ? Self.nwseCursor : Self.neswCursor)
        }
    }

    /// macOS's diagonal frame-resize cursors (macOS 15+), else the crosshair.
    static let nwseCursor: NSCursor = {
        if #available(macOS 15.0, *) { return NSCursor.frameResize(position: .topLeft, directions: .all) }
        return .crosshair
    }()
    static let neswCursor: NSCursor = {
        if #available(macOS 15.0, *) { return NSCursor.frameResize(position: .topRight, directions: .all) }
        return .crosshair
    }()
}

/// A text field that says when it takes the keyboard: clicking a text box picks it, and its
/// pill comes up before anything is typed.
final class DrawingTextField: NSTextField {
    var onFocus: () -> Void = {}
    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { onFocus() }
        return took
    }
}

/// Arc's text-size pill (AX "add", "FontIcon", "remove", 24 pt buttons on black).
@MainActor
final class DrawingSizePill: NSView {
    var onStep: (Double) -> Void = { _ in }
    var onStyle: () -> Void = {}
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold).applying(.init(paletteColors: [.white]))
        for (i, name) in ["plus", "textformat", "minus"].enumerated() {
            guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { continue }
            let r = NSRect(x: 0, y: CGFloat(i) * 24, width: 24, height: 24)
            img.draw(in: NSRect(x: r.midX - img.size.width / 2, y: r.midY - img.size.height / 2, width: img.size.width, height: img.size.height))
        }
    }

    override func mouseDown(with event: NSEvent) {
        let y = convert(event.locationInWindow, from: nil).y
        switch Int(y / 24) {
        case 0: onStep(4)
        case 1: onStyle()
        case 2: onStep(-4)
        default: break
        }
    }
}

/// Arc's CaptureDrawing toolbar: Pointer, Image, Text, Ellipse, Rectangle, Arrow, Freehand.
@MainActor
final class DrawingToolbar: NSView {
    var onPick: (CaptureDrawing.Tool) -> Void = { _ in }
    var tool: CaptureDrawing.Tool = .pointer { didSet { needsDisplay = true } }
    private static let symbols: [CaptureDrawing.Tool: String] = [
        .pointer: "cursorarrow", .image: "photo", .text: "character", .ellipse: "circle",
        .rectangle: "square", .arrow: "arrow.up.right", .freehand: "scribble",
    ]
    private static let names: [CaptureDrawing.Tool: String] = [
        .pointer: "Select", .image: "Image", .text: String(localized: "Text"), .ellipse: String(localized: "Ellipse"), .rectangle: String(localized: "Rectangle"), .arrow: String(localized: "Arrow"), .freehand: String(localized: "Draw"),
    ]
    // Measured on a gold space: bar #100D00 (backgroundExtra), picked #716328, glyphs #FAEEC2.
    private static let bar = NSColor(srgbRed: 0.06, green: 0.05, blue: 0.0, alpha: 0.96)
    private static let picked = NSColor(white: 1, alpha: 0.22)
    private static let glyph = NSColor(white: 1, alpha: 0.92)
    // Arc 1.173.1 on a purple space (17 Nov 2026): bar #080913, picked #4E4F7F, under the
    // pointer #393A58, the line before Duplicate #20212A. Here as the same steps over Cra's bar.
    private static let hover = NSColor(white: 1, alpha: 0.145)

    /// The button under the pointer (Arc: a darker fill than the picked tool's, and the tool's key).
    private(set) var hovered: CaptureDrawing.Tool? { didSet { if hovered != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        Self.bar.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold).applying(.init(paletteColors: [Self.glyph]))
        for item in CaptureDrawing.Tool.allCases {
            let r = DrawingToolbarLayout.rect(of: item)
            let look = DrawingToolbarLayout.look(of: item, picked: tool, hovered: hovered)
            if look.fill != .none {
                (look.fill == .picked ? Self.picked : Self.hover).setFill()
                NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).fill()
            }
            let symbol = Self.symbols[item]!, name = Self.names[item]!
            if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?.withSymbolConfiguration(config) {
                img.draw(in: NSRect(x: r.midX - img.size.width / 2, y: r.midY - img.size.height / 2, width: img.size.width, height: img.size.height))
            }
            if let hint = look.hint {
                let font = NSFont.systemFont(ofSize: DrawingToolbarLayout.hintSize, weight: .bold)
                let text = NSAttributedString(string: hint, attributes: [.font: font, .foregroundColor: Self.glyph])
                let baseline = r.maxY - DrawingToolbarLayout.hintBaseline
                text.draw(at: NSPoint(x: r.maxX - DrawingToolbarLayout.hintTrailing - text.size().width, y: baseline - font.ascender))
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let tool = DrawingToolbarLayout.item(at: convert(event.locationInWindow, from: nil)) { onPick(tool) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hovered = nil }

    /// The pointer at `point` (the toolbar's coordinates), or gone (nil). Also the test hook's way in.
    func hover(at point: NSPoint?) { hovered = point.flatMap { DrawingToolbarLayout.item(at: $0) } }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .toolbar }
    override func accessibilityLabel() -> String? { String(localized: "Capture tools") }
}

extension NSColor {
    convenience init?(hexString: String) {
        guard let c = HexColor.components(hexString) else { return nil }
        self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
    }
}

/// A menu row that runs a closure.
final class DrawingMenuItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
