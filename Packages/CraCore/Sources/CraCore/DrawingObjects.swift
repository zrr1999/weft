import Foundation

/// What Arc 1.172 puts on an CaptureDrawing besides pictures, text and plain shapes (its DrawingObject.Content:
/// image, text, richText, shape, webCard, browser, link; read from Arc's Swift metadata and its
/// ARC_EaselUI.bundle export viewer, 11 Nov 2026), and the colours it draws them in.
extension CaptureDrawing {
    /// Arc's DrawingColor: eleven colours, each drawn from the drawing's palette.
    public enum Shade: String, Codable, CaseIterable, Sendable {
        case black, gray, white, pink, red, yellow, lightGreen, darkGreen, lightBlue, darkBlue, purple
    }

    /// Arc's DrawingPalette, picked on the canvas's menu (Color Palette ▸ Vibrant, Chill; Arc 1.172.2
    /// starts on Vibrant). Arc's enum also has `theme`, which its menu doesn't offer; Cra reads it
    /// as Vibrant.
    public enum Palette: String, Codable, CaseIterable, Sendable {
        case vibrant, chill, theme
        public var title: String {
            switch self {
            case .chill: String(localized: "Chill")
            case .vibrant: String(localized: "Vibrant")
            case .theme: String(localized: "Theme")
            }
        }
        /// The rows of Arc's Color Palette menu, in its order.
        public static let menu: [Palette] = [.vibrant, .chill]
    }

    /// A shade as #RRGGBB in `palette` (Arc's ARCClients_BaseAssets colour sets Chill.CaptureDrawing* and
    /// Vibrant.CaptureDrawing*; nil is Vibrant). Black and white swap in the dark, as Arc's assets do.
    public static func hex(_ shade: Shade, palette: Palette?, dark: Bool) -> String {
        let vibrant = palette != .chill
        switch shade {
        case .black: return dark ? "#FFFFFF" : "#000000"
        case .white: return dark ? "#000000" : "#FFFFFF"
        case .gray: return "#BBBBBB"
        case .pink: return vibrant ? "#FF994E" : "#F2C2AC"
        case .red: return vibrant ? "#F53714" : "#D74807"
        case .yellow: return vibrant ? "#FFD335" : "#C2A12A"
        case .lightGreen: return vibrant ? "#34E895" : "#D0D87F"
        case .darkGreen: return vibrant ? "#107A00" : "#1D5914"
        case .lightBlue: return vibrant ? "#00C7F3" : "#55A2BD"
        case .darkBlue: return "#3139FB"
        case .purple: return vibrant ? "#C0009F" : "#A6729D"
        }
    }

    /// Arc keeps light green and light blue in Display P3 (its colour assets); the others are sRGB.
    public static func isDisplayP3(_ shade: Shade) -> Bool { shade == .lightGreen || shade == .lightBlue }

    /// The shade a new shape takes before one is picked (Arc's DEFAULT_SHAPE_COLORS).
    public static func defaultShade(_ kind: Item.Kind) -> Shade? {
        switch kind {
        case .rectangle: .lightGreen
        case .ellipse: .red
        case .arrow: .lightBlue
        case .freehand: .black
        default: nil
        }
    }

    /// Arc's colour picker over a picked shape (ColorPickerGrid, 11 Nov 2026): two rows, the second
    /// half a step in.
    public static let pickerRows: [[Shade]] = [[.black, .yellow, .pink, .red, .lightGreen, .darkGreen],
                                               [.white, .gray, .purple, .lightBlue, .darkBlue]]

    /// Whether the colour picker applies: shapes, arrows and strokes, and text. Text is Cra's own (GitHub
    /// #658): Arc's text pill has only +, Aa and −. A text with no colour picked is drawn in the canvas's
    /// ink, as before.
    public static func takesShade(_ kind: Item.Kind) -> Bool {
        if case .text = kind { return true }
        return defaultShade(kind) != nil
    }

    /// Whether the colour picker shows over these picks: every one takes a colour, and they are all
    /// shapes or all text (#658). Text among shapes keeps it hidden, as #580 shipped it: a colour
    /// for both would paint a shape's fill and a text's ink at once.
    public static func pickerApplies(to kinds: [Item.Kind]) -> Bool {
        guard !kinds.isEmpty, kinds.allSatisfy(takesShade) else { return false }
        let texts = kinds.filter { if case .text = $0 { return true } else { return false } }.count
        return texts == 0 || texts == kinds.count
    }

    /// How a shape is painted: Arc fills rectangles and ellipses at 75 % and strokes everything
    /// 2.5 pt in the same colour.
    public static let shapeFillOpacity = 0.75
    public static let shapeStroke = 2.5

    /// A click (no drag) with the rectangle or ellipse tool places one this size, centred on it.
    public static let placedShapeSide: Double = 200

    /// What a shape tool makes from a press at `a` and a release at `b`: a drag draws the box it
    /// spans, a click places Arc's 200 pt shape there; arrows need a drag.
    public static func shape(_ tool: Tool, from a: Point, to b: Point) -> Item? {
        if abs(a.x - b.x) + abs(a.y - b.y) > 6 { return Item.drawn(tool, from: a, to: b) }
        guard tool == .rectangle || tool == .ellipse else { return nil }
        let h = placedShapeSide / 2
        return Item.drawn(tool, from: Point(a.x - h, a.y - h), to: Point(a.x + h, a.y + h))
    }

    // MARK: Layering (Arc's object menu: Bring to Front, Send to Back)

    /// The item drawn above all the others.
    public mutating func bringToFront(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items.append(items.remove(at: i))
    }

    /// The item drawn below all the others.
    public mutating func sendToBack(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items.insert(items.remove(at: i), at: 0)
    }

    public func isFront(_ id: UUID) -> Bool { items.last?.id == id }
    public func isBack(_ id: UUID) -> Bool { items.first?.id == id }

    /// A copy of `item` to paste or duplicate: a new id, `offset` down and right.
    public static func copy(of item: Item, offset: Double = 20) -> Item {
        var c = item.moved(by: Point(offset, offset))
        c.id = UUID()
        return c
    }
}
