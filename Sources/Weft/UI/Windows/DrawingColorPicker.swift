import AppKit

@MainActor
final class DrawingColorPicker: NSView {
    var palette: CaptureDrawing.Palette?
    var current: CaptureDrawing.Shade? { didSet { needsDisplay = true } }
    var onPick: (CaptureDrawing.Shade) -> Void = { _ in }

    static let size = NSSize(width: 180, height: 75)  // the panel, 69 pt, and its 6 pt arrow
    static let panelHeight: CGFloat = 69
    static let dot: CGFloat = 20, pitch: CGFloat = 26

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Where the panel goes for a shape at `r`: centred above it, its arrow 7 pt off the shape.
    static func frame(over r: NSRect) -> NSRect {
        NSRect(x: r.midX - size.width / 2, y: r.minY - 7 - size.height, width: size.width, height: size.height)
    }

    func dotRect(row: Int, column: Int) -> NSRect {
        let count = CGFloat(CaptureDrawing.pickerRows[0].count)
        let left = (bounds.width - (count - 1) * Self.pitch - Self.dot) / 2 + (row == 1 ? Self.pitch / 2 : 0)
        let cy: CGFloat = row == 0 ? 21 : 47
        return NSRect(x: left + CGFloat(column) * Self.pitch, y: cy - Self.dot / 2, width: Self.dot, height: Self.dot)
    }

    func shade(at p: NSPoint) -> CaptureDrawing.Shade? {
        for (r, row) in CaptureDrawing.pickerRows.enumerated() {
            for (c, shade) in row.enumerated() where dotRect(row: r, column: c).insetBy(dx: -3, dy: -3).contains(p) { return shade }
        }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        let panel = NSRect(x: 0, y: 0, width: bounds.width, height: Self.panelHeight)
        NSBezierPath(roundedRect: panel, xRadius: 8, yRadius: 8).fill()
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: bounds.midX - 6, y: Self.panelHeight))
        arrow.line(to: NSPoint(x: bounds.midX, y: bounds.height))
        arrow.line(to: NSPoint(x: bounds.midX + 6, y: Self.panelHeight))
        arrow.close()
        arrow.fill()
        for (r, row) in CaptureDrawing.pickerRows.enumerated() {
            for (c, shade) in row.enumerated() {
                let d = dotRect(row: r, column: c)
                // The panel's own colours: black stays black and white white here.
                DrawingSheetView.color(shade, palette: palette, dark: false).setFill()
                NSBezierPath(ovalIn: d).fill()
                if shade == .black {
                    NSColor(white: 0.15, alpha: 1).setStroke()
                    let ring = NSBezierPath(ovalIn: d.insetBy(dx: 0.5, dy: 0.5)); ring.lineWidth = 1; ring.stroke()
                }
                if shade == current {
                    let mark = NSBezierPath()
                    mark.move(to: NSPoint(x: d.minX + 5.5, y: d.midY + 0.5))
                    mark.line(to: NSPoint(x: d.midX - 1, y: d.maxY - 6))
                    mark.line(to: NSPoint(x: d.maxX - 5, y: d.minY + 6))
                    mark.lineWidth = 2
                    mark.lineCapStyle = .round
                    mark.lineJoinStyle = .round
                    (shade == .white || shade == .yellow ? NSColor.black : NSColor.white).setStroke()
                    mark.stroke()
                }
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let shade = shade(at: convert(event.locationInWindow, from: nil)) { onPick(shade) }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { String(localized: "Color") }
}
