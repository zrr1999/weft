import AppKit
import CoreText

extension FolderSymbol {
    var title: String {
        switch self {
        case .star: return String(localized: "Star")
        case .bookmark: return String(localized: "Bookmark")
        case .heart: return String(localized: "Heart")
        case .bolt: return String(localized: "Lightning")
        case .triangle: return String(localized: "Triangle")
        case .asterisk: return String(localized: "Asterisk")
        case .bell: return String(localized: "Bell")
        case .lightbulb: return String(localized: "Lightbulb")
        case .chat: return String(localized: "Chat")
        case .people: return String(localized: "People")
        case .tools: return String(localized: "Tools")
        case .egg: return String(localized: "Egg")
        case .circle: return String(localized: "Circle")
        case .moon: return String(localized: "Moon")
        case .planet: return String(localized: "Planet")
        case .leaf: return String(localized: "Leaf")
        case .cloud: return String(localized: "Cloud")
        case .paw: return String(localized: "Paw")
        case .cutlery: return String(localized: "Cutlery")
        case .airplane: return String(localized: "Airplane")
        case .music: return String(localized: "Music")
        case .video: return String(localized: "Video")
        case .code: return String(localized: "Code")
        case .skull: return String(localized: "Skull")
        }
    }

    var image: NSImage { Self.images[self]! }

    private var character: String {
        switch self {
        case .star: return "\u{f53b}"
        case .bookmark: return "\u{f193}"
        case .heart: return "\u{f33d}"
        case .bolt: return "\u{f2e3}"
        case .triangle: return "\u{f598}"
        case .asterisk: return "\u{f3f7}"
        case .bell: return "\u{f42d}"
        case .lightbulb: return "\u{f1a8}"
        case .chat: return "\u{f1f3}"
        case .people: return "\u{f451}"
        case .tools: return "\u{f262}"
        case .egg: return "\u{f29b}"
        case .circle: return "\u{f29e}"
        case .moon: return "\u{f40f}"
        case .planet: return "\u{f472}"
        case .leaf: return "\u{f373}"
        case .cloud: return "\u{f23b}"
        case .paw: return "\u{f448}"
        case .cutlery: return "\u{f4e1}"
        case .airplane: return "\u{f109}"
        case .music: return "\u{f415}"
        case .video: return "\u{f5a4}"
        case .code: return "\u{f24d}"
        case .skull: return "\u{f52c}"
        }
    }

    private static let font: NSFont = {
        guard let url = Bundle.main.url(forResource: "Ionicons", withExtension: "ttf", subdirectory: "fonts"),
              let provider = CGDataProvider(url: url as CFURL), let font = CGFont(provider) else {
            preconditionFailure("Missing or invalid Ionicons font")
        }
        return CTFontCreateWithGraphicsFont(font, 16, nil, nil) as NSFont
    }()

    private static let images: [FolderSymbol: NSImage] = Dictionary(uniqueKeysWithValues: allCases.map { symbol in
        let text = NSAttributedString(string: symbol.character, attributes: [.font: font, .foregroundColor: NSColor.black])
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let size = text.size()
            text.draw(at: NSPoint(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2))
            return true
        }
        image.isTemplate = true
        return (symbol, image)
    })
}
