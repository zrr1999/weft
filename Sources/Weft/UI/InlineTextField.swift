import AppKit

/// The name fields in the sidebar and the two editable addresses borrow the window's
/// field editor. Give both its caret and selection back before the next field takes it.
final class InlineTextField: NSTextField {
    private let ink: NSColor
    private let selection: NSColor
    private var saved: (selection: [NSAttributedString.Key: Any], caret: NSColor)?

    init(_ text: String, font: NSFont?, ink: NSColor, selection: NSColor? = nil) {
        self.ink = ink
        self.selection = selection ?? ink.withAlphaComponent(0.2)
        super.init(frame: .zero)
        stringValue = text
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        self.font = font
        textColor = ink
        cell?.isScrollable = true
        cell?.wraps = false
    }

    required init?(coder: NSCoder) { fatalError() }

    func focus() {
        guard let window else { return }
        window.makeKey()
        window.makeFirstResponder(self)
        guard let editor = currentEditor() as? NSTextView else { return }
        if saved == nil { saved = (editor.selectedTextAttributes, editor.insertionPointColor) }
        editor.selectedTextAttributes = [.backgroundColor: selection, .foregroundColor: ink]
        editor.insertionPointColor = ink
    }

    override func textDidEndEditing(_ notification: Notification) {
        restoreColours(of: notification.object as? NSTextView)
        super.textDidEndEditing(notification)
    }

    // AppKit skips textDidEndEditing when it aborts an edit.
    override func abortEditing() -> Bool {
        let editor = currentEditor() as? NSTextView
        guard super.abortEditing() else { return false }
        restoreColours(of: editor)
        return true
    }

    private func restoreColours(of editor: NSTextView?) {
        guard let saved else { return }
        editor?.selectedTextAttributes = saved.selection
        editor?.insertionPointColor = saved.caret
        self.saved = nil
    }
}
