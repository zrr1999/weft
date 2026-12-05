import Foundation

/// The sidebar tree in Arc's standalone Markdown export. Space headings keep their file order.
public enum ArcSidebarMarkdown {
    public indirect enum Item: Equatable {
        case link(title: String, url: String)
        case folder(title: String, children: [Item])
    }

    public struct Space: Equatable {
        public var title: String
        public var favorites: [Item] = []
        public var pinned: [Item] = []
        public var today: [Item] = []
    }

    public static func spaces(in text: String) -> [Space] {
        var spaces: [Space] = []
        var spaceDepth: Int?
        var section = \Space.pinned
        var folders: [(depth: Int, title: String, items: [Item])] = []
        var items: [Item] = []

        func append(_ item: Item) {
            if folders.isEmpty { items.append(item) } else { folders[folders.count - 1].items.append(item) }
        }
        func closeFolders(at depth: Int) {
            while let folder = folders.last, folder.depth >= depth {
                folders.removeLast()
                append(.folder(title: folder.title, children: folder.items))
            }
        }
        func finishSection() {
            closeFolders(at: 0)
            if !spaces.isEmpty { spaces[spaces.count - 1][keyPath: section] += items }
            items = []
        }

        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let depth = trimmed.prefix(while: { $0 == "#" }).count
            if (1...6).contains(depth), trimmed.dropFirst(depth).first == " " {
                let title = trimmed.dropFirst(depth + 1).trimmingCharacters(in: .whitespaces)
                guard !title.isEmpty else { continue }
                if spaces.isEmpty && ["arc data export", "arc sidebar export"].contains(title.lowercased()) { continue }
                if depth <= (spaceDepth ?? 6) {
                    finishSection()
                    spaceDepth = depth
                    let name = title.hasPrefix("Space: ") ? String(title.dropFirst(7)) : title
                    spaces.append(Space(title: name))
                    section = \Space.pinned
                    continue
                }
                if let spaceDepth, depth == spaceDepth + 1 {
                    let key: WritableKeyPath<Space, [Item]>? = switch title.lowercased() {
                    case "favorites", "favourites": \Space.favorites
                    case "pinned", "pinned tabs": \Space.pinned
                    case "today", "unpinned", "unpinned tabs", "other tabs", "tabs": \Space.today
                    default: nil
                    }
                    if let key { finishSection(); section = key; continue }
                }
                closeFolders(at: depth)
                folders.append((depth, title, []))
                continue
            }
            guard !spaces.isEmpty else { continue }
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            // Markdown headings end at level six. A list belongs below its enclosing heading.
            let listDepth = 7 + indent
            closeFolders(at: listDepth)
            let bullet = ["- ", "* ", "+ "].contains(String(trimmed.prefix(2)))
            let value = bullet ? String(trimmed.dropFirst(2)) : trimmed
            if let link = link(in: value) { append(link) }
            else if bullet && !value.isEmpty { folders.append((listDepth, value, [])) }
        }
        finishSection()
        return spaces
    }

    private static func link(in value: String) -> Item? {
        if value.hasPrefix("["), value.hasSuffix(")"), let middle = value.range(of: "](", options: .backwards) {
            let title = String(value[value.index(after: value.startIndex)..<middle.lowerBound])
            let url = String(value[middle.upperBound..<value.index(before: value.endIndex)]).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            if URLComponents(string: url)?.scheme != nil { return .link(title: title.isEmpty ? url : title, url: url) }
        }
        let url = value.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        guard !url.contains(where: \.isWhitespace), URLComponents(string: url)?.scheme != nil else { return nil }
        return .link(title: url, url: url)
    }
}
