import AppKit

@main
enum CaptureEditorTests {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        captureEditor()
        picturesSurviveClosingTheSourceEditor()
        longText()
        resizeLikeArc()
        severalItems()
    }

    /// Arc's image editor for a capture (Capture ▸ Edit, #851): the capture in a card in the middle at a point per
    /// pixel, seven annotation tools without Duplicate, and what is drawn on it goes into the capture, at its pixels, when
    /// a click lands on the dark page around the card. Closing with nothing drawn hands back the capture as it was.
    // promise: #851
    @MainActor
    static func captureEditor() {
        let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let capture = ctx.makeImage()!
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1000, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        func open() -> CaptureEditorView {
            let editor = CaptureEditorView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800), image: capture)
            window.contentView = NSView(frame: editor.frame)
            window.contentView!.addSubview(editor)
            editor.layoutSubtreeIfNeeded()
            return editor
        }
        let editor = open()
        precondition(editor.cardFrame == NSRect(x: 300, y: 250, width: 400, height: 300), "the capture is in the middle, a point per pixel")
        precondition(editor.toolbar.frame == NSRect(x: 12, y: 300 - 12 - 44, width: 272, height: 44),
                     "seven annotation tools at the card's bottom left")
        editor.sheet.tool = .rectangle
        func draw(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: editor.sheet.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [],
                               timestamp: 1, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        editor.sheet.mouseDown(with: draw(.leftMouseDown, x: 20, y: 20))
        editor.sheet.mouseDragged(with: draw(.leftMouseDragged, x: 120, y: 100))
        editor.sheet.mouseUp(with: draw(.leftMouseUp, x: 120, y: 100))
        editor.sheet.undo(nil)
        precondition(editor.sheet.document.items.isEmpty, "undo removes the annotation")
        editor.sheet.redo(nil)
        precondition(editor.sheet.document.items.count == 1, "redo restores the annotation")
        var out: CGImage?
        editor.onDone = { out = $0 }
        // A click on the dark page around the card closes the editor.
        let click = NSEvent.mouseEvent(with: .leftMouseDown, location: editor.convert(NSPoint(x: 10, y: 10), to: nil), modifierFlags: [],
                                       timestamp: 1, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
        editor.mouseDown(with: click)
        guard let out else { preconditionFailure("a click beside the card closes the editor with the capture") }
        precondition(out.width == 400 && out.height == 300 && editor.superview == nil, "the edited capture keeps its pixels and the editor goes")
        let rep = NSBitmapImageRep(cgImage: out)
        let inside = rep.colorAt(x: 70, y: 60)!.usingColorSpace(.deviceRGB)!, outside = rep.colorAt(x: 300, y: 250)!.usingColorSpace(.deviceRGB)!
        precondition(abs(inside.redComponent - 1) + abs(inside.greenComponent - 1) + abs(inside.blueComponent - 1) > 0.2,
                     "the rectangle is drawn into the capture")
        precondition(outside.redComponent > 0.98 && outside.greenComponent > 0.98 && outside.blueComponent > 0.98, "the rest of the capture is as taken")
        let untouched = open()
        var back: CGImage?
        untouched.onDone = { back = $0 }
        untouched.finish()
        precondition(back === capture, "with nothing drawn the capture comes back as it was")
        window.close()
        print("Capture ▸ Edit draws on the capture as Arc's editor does (#851)")
    }

    @MainActor
    static func picturesSurviveClosingTheSourceEditor() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let picture = NSImage(size: NSSize(width: 32, height: 16), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        board.writeObjects([picture])
        do {
            let sheet = DrawingSheetView(document: CaptureDrawing(), pasteboard: board)
            sheet.paste(nil)
            precondition(sheet.document.items.count == 1)
            sheet.copy(nil)
        }
        let destination = DrawingSheetView(document: CaptureDrawing(), pasteboard: board)
        destination.paste(nil)
        guard let item = destination.document.items.first, case .image = item.kind else {
            preconditionFailure("pasting into a second editor restores the image")
        }
        destination.duplicateSelected()
        precondition(destination.document.items.count == 2)
        destination.copy(nil)
        guard let tiff = board.data(forType: .tiff), let source = NSBitmapImageRep(data: tiff),
              let png = board.data(forType: .png), png.starts(with: [137, 80, 78, 71]),
              let bitmap = NSBitmapImageRep(data: png) else {
            preconditionFailure("a receiver that requests public.png can read the copied image")
        }
        precondition(bitmap.pixelsWide == source.pixelsWide && bitmap.pixelsHigh == source.pixelsHigh)
    }

    // promise: #580
    /// A long text widens its box up to 560 pt, then wraps and grows down; Return adds a line; a box saved
    /// by older Weft as one 240 pt line is fitted to its text when the editor opens (#580: "…hover over" lost "over").
    @MainActor
    static func longText() {
        let long = String(repeating: "Lorem ipsum dolor sit amet, hover over ", count: 4)
        let saved = CaptureDrawing.Item(kind: .text(long, size: 18), frame: .init(x: 40, y: 60, width: 240, height: 26))
        let sheet = DrawingSheetView(document: CaptureDrawing(items: [saved]))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = sheet
        sheet.layoutSubtreeIfNeeded()
        defer { window.close() }
        let field = sheet.subviews.compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == saved.id.uuidString }!
        var frame = sheet.document.items[0].frame
        precondition(frame.width == 560 && frame.height > 2 * 27, "an older box is fitted to its whole text when the editor opens: \(frame)")
        precondition(field.frame == NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height), "the text field shows the fitted box")
        precondition(field.cell?.wraps == true && field.cell?.isScrollable == false, "the text wraps in its box instead of scrolling out of it")

        precondition(window.makeFirstResponder(field), "the text box takes the keyboard")
        guard let editor = field.currentEditor() as? NSTextView else { fatalError("the text box edits") }
        editor.string = "Short"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        frame = sheet.document.items[0].frame
        precondition(frame.width == 240 && frame.height == 27, "a short text keeps one 240 pt line: \(frame)")
        editor.string = "Lorem ipsum dolor sit amet, consectetur"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        frame = sheet.document.items[0].frame
        precondition(frame.width > 240 && frame.width < 560 && frame.height == 27, "a longer line widens the box on one line: \(frame)")
        let oneLine = frame.height
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        precondition(sheet.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))), "Return is the text box's")
        frame = sheet.document.items[0].frame
        precondition(sheet.document.items[0].kind == .text("Lorem ipsum dolor sit amet, consectetur\n", size: 18), "Return adds a line to the text")
        precondition(frame.height > oneLine + 15, "the box grows down by the new line: \(frame)")
        precondition(field.frame.height == frame.height, "the text field grows with it")
        editor.string = long
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        frame = sheet.document.items[0].frame
        precondition(frame.width == 560 && frame.height > 2 * 27, "past 560 pt the text wraps and the box grows down: \(frame)")
        print("Capture annotations: long text widens, wraps and takes Return (#580)")
    }

    // promise: #680
    /// Arc 1.174.1's handles (22 Nov 2026): a shape resizes from anywhere along an edge, that side only; a text box takes
    /// its width from its left or right edge and wraps at it, stays as tall as its text (its bottom edge moves nothing),
    /// and keeps that width as it's typed in. Before, text didn't resize and shapes only from their corners.
    @MainActor
    static func resizeLikeArc() {
        let shape = CaptureDrawing.Item(kind: .rectangle, frame: .init(x: 100, y: 150, width: 200, height: 100))
        let note = CaptureDrawing.Item(kind: .text("Hello there, a note on the editor", size: 18), frame: .init(x: 100, y: 450, width: 240, height: 27))
        let sheet = DrawingSheetView(document: CaptureDrawing(items: [shape, note]))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = sheet
        sheet.layoutSubtreeIfNeeded()
        defer { window.close() }
        let field = sheet.subviews.compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == note.id.uuidString }!
        func event(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: sheet.convert(p, to: nil), modifierFlags: [], timestamp: 1,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
        }
        func click(_ p: NSPoint) { sheet.mouseDown(with: event(.leftMouseDown, p)); sheet.mouseUp(with: event(.leftMouseUp, p)) }
        func drag(_ from: NSPoint, _ to: NSPoint) {
            sheet.mouseDown(with: event(.leftMouseDown, from))
            sheet.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)))
            sheet.mouseDragged(with: event(.leftMouseDragged, to))
            sheet.mouseUp(with: event(.leftMouseUp, to))
        }
        func item(_ id: UUID) -> CaptureDrawing.Item { sheet.document.items.first { $0.id == id }! }

        // The shape: its right edge near the top (not its middle) widens it; its top edge raises it.
        click(NSPoint(x: 200, y: 200))
        drag(NSPoint(x: 300, y: 165), NSPoint(x: 400, y: 165))
        precondition(item(shape.id).frame == .init(x: 100, y: 150, width: 300, height: 100), "a shape's edge resizes that side: \(item(shape.id).frame)")
        drag(NSPoint(x: 330, y: 150), NSPoint(x: 330, y: 120))
        precondition(item(shape.id).frame == .init(x: 100, y: 120, width: 300, height: 130), "its top edge too: \(item(shape.id).frame)")

        // The text box: wider from its right edge, on one line, as tall as before.
        click(NSPoint(x: 150, y: 460))
        let fitted = item(note.id).frame
        drag(NSPoint(x: fitted.x + fitted.width, y: fitted.y + 4), NSPoint(x: fitted.x + fitted.width + 200, y: fitted.y + 4))
        let wide = item(note.id)
        precondition(wide.fixedWidth == true && wide.frame.x == fitted.x && wide.frame.width == fitted.width + 200 && wide.frame.height == fitted.height,
                     "a text box's right edge sets its width: \(fitted) → \(wide.frame)")
        // Narrower than its line: it wraps and grows down, its height still its text's.
        drag(NSPoint(x: wide.frame.x + wide.frame.width, y: wide.frame.y + 4), NSPoint(x: wide.frame.x + 120, y: wide.frame.y + 4))
        let narrow = item(note.id)
        precondition(narrow.frame.width == 120 && narrow.frame.height > fitted.height * 1.5, "narrowed, the text wraps: \(narrow.frame)")
        // Its bottom edge moves nothing.
        drag(NSPoint(x: narrow.frame.x + 60, y: narrow.frame.y + narrow.frame.height), NSPoint(x: narrow.frame.x + 60, y: narrow.frame.y + narrow.frame.height + 80))
        precondition(item(note.id).frame == narrow.frame, "a text box's bottom edge leaves it as tall as its text: \(item(note.id).frame)")
        // Typing keeps the width the drag set (CaptureDrawing.textBoxWidth): the box grows down, not across.
        field.stringValue = "Hello there, a note on the editor, now a good deal longer than before"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        precondition(item(note.id).frame.width == 120 && item(note.id).frame.height > narrow.frame.height, "typing keeps the width: \(item(note.id).frame)")
        // Undo goes back through the drags; the first one takes the box back to fitting its text.
        sheet.undo(nil); sheet.undo(nil); sheet.undo(nil)
        precondition(item(note.id).fixedWidth == nil && item(note.id).frame.width == fitted.width, "Undo takes the width back: \(item(note.id))")
        print("Capture annotations: shapes resize from their edges, text boxes take a dragged width and keep it (#680)")
    }

    // promise: #580
    /// Picking several items as on the rest of the Mac (#580): ⌘- and ⇧-click add and remove, a drag from
    /// empty canvas draws a box that picks what it touches, and the picked items move, snap, colour,
    /// layer, duplicate, copy, paste, delete and undo together. ⌘A picks them all.
    @MainActor
    static func severalItems() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let a = CaptureDrawing.Item(kind: .rectangle, frame: .init(x: 100, y: 150, width: 100, height: 100))
        let b = CaptureDrawing.Item(kind: .ellipse, frame: .init(x: 300, y: 150, width: 100, height: 100))
        let t = CaptureDrawing.Item(kind: .text("Note", size: 18), frame: .init(x: 100, y: 450, width: 240, height: 27))
        let sheet = DrawingSheetView(document: CaptureDrawing(items: [a, b, t]), pasteboard: board)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = sheet
        sheet.layoutSubtreeIfNeeded()
        defer { window.close() }
        let field = sheet.subviews.compactMap { $0 as? NSTextField }.first { $0.identifier?.rawValue == t.id.uuidString }!
        func event(_ type: NSEvent.EventType, _ p: NSPoint, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: sheet.convert(p, to: nil), modifierFlags: flags, timestamp: 1,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
        }
        func click(_ p: NSPoint, _ flags: NSEvent.ModifierFlags = []) {
            sheet.mouseDown(with: event(.leftMouseDown, p, flags))
            sheet.mouseUp(with: event(.leftMouseUp, p, flags))
        }
        func drag(_ from: NSPoint, _ to: NSPoint, _ flags: NSEvent.ModifierFlags = [], check: () -> Void = {}) {
            sheet.mouseDown(with: event(.leftMouseDown, from, flags))
            sheet.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2), flags))
            sheet.mouseDragged(with: event(.leftMouseDragged, to, flags))
            check()
            sheet.mouseUp(with: event(.leftMouseUp, to, flags))
        }
        func frame(_ id: UUID) -> CaptureDrawing.Rect { sheet.document.items.first { $0.id == id }!.frame }

        click(NSPoint(x: 150, y: 200))
        precondition(sheet.picked == [a.id], "a click picks one item")
        click(NSPoint(x: 350, y: 200), .command)
        precondition(sheet.picked == [a.id, b.id], "⌘-click adds an item to the picks")
        click(NSPoint(x: 150, y: 200), .shift)
        precondition(sheet.picked == [b.id], "⇧-click takes a picked item out")
        click(NSPoint(x: 150, y: 200), .shift)
        precondition(sheet.picked == [b.id, a.id], "⇧-click adds it back")
        precondition(!sheet.colorPicker.isHidden, "two shapes show the colour picker")
        sheet.setShade(.purple)
        precondition(sheet.document.items[0].shade == .purple && sheet.document.items[1].shade == .purple, "a colour goes to every picked shape")

        // Dragging one of them moves both by the same amount; the text box stays.
        drag(NSPoint(x: 150, y: 200), NSPoint(x: 170, y: 230))
        precondition(frame(a.id) == .init(x: 120, y: 180, width: 100, height: 100) && frame(b.id) == .init(x: 320, y: 180, width: 100, height: 100),
                     "the picked items move together: \(frame(a.id)) \(frame(b.id))")
        precondition(frame(t.id) == t.frame && sheet.picked == [b.id, a.id], "the others stay, and the group stays picked")
        sheet.undo(nil)
        precondition(frame(a.id) == a.frame && frame(b.id) == b.frame, "one Undo puts the whole group back")
        // The group snaps as one box: its left edge 4 pt off the text box's lands on it.
        drag(NSPoint(x: 150, y: 200), NSPoint(x: 154, y: 200))
        precondition(frame(a.id).x == 100 && frame(b.id).x == 300, "the group snaps onto the text box's left edge")

        // A plain click on one of the group, without dragging, picks it alone.
        click(NSPoint(x: 350, y: 200))
        precondition(sheet.picked == [b.id], "a click on one picked item, let go, picks it alone")

        // A drag from empty canvas draws a box; the items it touches are picked as it grows.
        drag(NSPoint(x: 60, y: 120), NSPoint(x: 320, y: 300)) {
            precondition(sheet.band == CaptureDrawing.Rect(x: 60, y: 120, width: 260, height: 180), "the drag draws the box it spans")
            precondition(sheet.picked == [a.id, b.id], "the box picks every item it touches: \(sheet.picked)")
        }
        precondition(sheet.band == nil && sheet.picked == [a.id, b.id], "letting go keeps the picks and drops the box")
        precondition(frame(a.id) == a.frame, "drawing the box moves nothing")
        // ⌘ held: the box's items flip in the picks from before.
        drag(NSPoint(x: 60, y: 420), NSPoint(x: 160, y: 500), .command)
        precondition(sheet.picked == [a.id, b.id, t.id], "a ⌘-drag box adds what it touches")
        precondition(sheet.colorPicker.isHidden, "a text box among the picks hides the colour picker")
        click(NSPoint(x: 700, y: 600))
        precondition(sheet.picked.isEmpty, "a click on empty canvas picks nothing")
        precondition(window.makeFirstResponder(sheet) && NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: sheet, from: nil),
                     "Select All reaches the canvas")
        precondition(sheet.picked == [a.id, b.id, t.id], "⌘A picks every item")

        // The object menu acts on the whole group.
        click(NSPoint(x: 700, y: 600))
        click(NSPoint(x: 150, y: 200)); click(NSPoint(x: 350, y: 200), .command)
        let menu = sheet.menu(for: event(.rightMouseDown, NSPoint(x: 150, y: 200)))!
        precondition(sheet.picked == [a.id, b.id], "a right click on a picked item keeps the group")
        precondition(menu.items.map(\.title) == ["Bring to Front", "Send to Back", "Delete", "", "Cut", "Copy", "Paste", "", "Duplicate"],
                     "the group's menu: \(menu.items.map(\.title))")
        let front = menu.items.first { $0.title == "Bring to Front" }!
        _ = front.target?.perform(front.action, with: front)
        precondition(sheet.document.items.map(\.id) == [t.id, a.id, b.id], "Bring to Front lifts the group, in its order")

        // Duplicate, copy and paste, and Delete work on every picked item.
        sheet.duplicateSelected()
        precondition(sheet.document.items.count == 5 && sheet.picked.count == 2 && !sheet.picked.contains(a.id), "Duplicate copies each picked item and picks the copies")
        precondition(frame(sheet.picked[0]) == a.frame.offset(by: .init(20, 20)), "each copy sits 20 pt down and right of its original")
        let delete = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 2, windowNumber: window.windowNumber,
                                      context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 51)!
        sheet.keyDown(with: delete)
        precondition(sheet.document.items.map(\.id) == [t.id, a.id, b.id] && sheet.picked.isEmpty, "Delete removes every picked item")
        click(NSPoint(x: 150, y: 200)); click(NSPoint(x: 150, y: 460), .command)
        precondition(sheet.picked == [a.id, t.id], "a text box can join the picks")
        sheet.copy(nil)
        sheet.paste(nil)
        let pasted = sheet.picked
        precondition(sheet.document.items.count == 5 && pasted.count == 2 && !pasted.contains(a.id), "paste adds every copied item and picks them")
        let pastedText = sheet.document.items.first { pasted.contains($0.id) && $0.kind == t.kind }!
        precondition(sheet.subviews.contains { ($0 as? NSTextField)?.identifier?.rawValue == pastedText.id.uuidString && $0 !== field },
                     "the pasted text box gets its own field")
        sheet.cut(nil)
        precondition(sheet.document.items.count == 3 && sheet.picked.isEmpty, "Cut removes every picked item")
        print("Capture annotations: several items picked, moved, layered, copied and deleted together (#580)")
    }
}
