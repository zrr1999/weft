import CryptoKit
import Foundation

/// Arc and Weft both use Chromium's bookmarks file. Only the three local bookmark trees cross
/// profiles. Destination IDs, sync metadata and folders edited in Weft stay with their owner.
enum ArcBookmarkImport {
    private typealias Object = [String: Any]
    private static let roots = ["bookmark_bar", "other", "synced"]

    private struct Node: Codable {
        var type: String
        var name: String
        var url: String?
        var guid: String?
        var date_added: String?
        var children: [Node]?

        var isImportableBookmark: Bool {
            guard type == "url", let url else { return false }
            return !AppLinks.isRetiredEaselURL(url)
        }
    }
    private struct Document: Decodable { var roots: [String: Node] }

    static func stage(from profile: URL, in folder: URL) throws -> Int? {
        let fm = FileManager.default
        var incoming: [String: [Node]] = [:]
        var count = 0
        func stageNodes(_ nodes: [Node]) -> [Node] {
            nodes.compactMap { node in
                if node.type == "folder" {
                    var folder = node
                    folder.children = stageNodes(node.children ?? [])
                    return folder
                }
                guard node.isImportableBookmark else { return nil }
                count += 1
                return node
            }
        }
        for file in ["Bookmarks", "AccountBookmarks"] {
            let url = profile.appendingPathComponent(file)
            guard fm.fileExists(atPath: url.path) else { continue }
            let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
            for root in roots {
                incoming[root, default: []] += stageNodes(document.roots[root]?.children ?? [])
            }
        }
        guard incoming.values.contains(where: { !$0.isEmpty }) else { return nil }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appendingPathComponent(UUID().uuidString + ".bookmarks")
        try JSONEncoder().encode(incoming).write(to: file, options: .atomic)
        return count
    }

    static func merge(_ batch: URL, into file: URL) throws {
        let incoming = try JSONDecoder().decode([String: [Node]].self, from: Data(contentsOf: batch))
        let fm = FileManager.default
        var document: Object = ["version": 1, "roots": Object()]
        if fm.fileExists(atPath: file.path) {
            guard let existing = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Object,
                  existing["version"] as? Int == 1, existing["roots"] is Object else { throw CocoaError(.fileReadCorruptFile) }
            document = existing
        }
        var trees = document["roots"] as? Object ?? [:]
        var lastID: Int64 = 3
        var known: Set<String> = []
        func inventory(_ item: Object) {
            if let id = item["id"] as? String, let n = Int64(id) { lastID = max(lastID, n) }
            if let guid = item["guid"] as? String { known.insert(guid.lowercased()) }
            for child in item["children"] as? [Object] ?? [] { inventory(child) }
        }
        for case let root as Object in trees.values { inventory(root) }
        var changed = false

        func merge(_ nodes: [Node], into parent: inout Object) throws {
            var children = parent["children"] as? [Object] ?? []
            for node in nodes {
                let folder = node.type == "folder"
                guard folder || node.isImportableBookmark else { continue }
                let guid = node.guid.flatMap(UUID.init(uuidString:))?.uuidString.lowercased()
                if let index = children.firstIndex(where: { child in
                    if let guid, (child["guid"] as? String)?.lowercased() == guid { return true }
                    return child["type"] as? String == node.type && child["name"] as? String == node.name && (folder || child["url"] as? String == node.url)
                }) {
                    if folder, children[index]["type"] as? String == "folder" { try merge(node.children ?? [], into: &children[index]) }
                    continue
                }
                if let guid, known.contains(guid) { continue }
                guard lastID < Int64.max else { throw CocoaError(.fileReadCorruptFile) }
                lastID += 1
                let id = guid ?? UUID().uuidString.lowercased()
                known.insert(id)
                var item: Object = ["type": node.type, "id": String(lastID), "guid": id, "name": node.name]
                if let date = node.date_added { item["date_added"] = date }
                if folder { try merge(node.children ?? [], into: &item) } else { item["url"] = node.url }
                children.append(item)
                changed = true
            }
            parent["children"] = children
        }

        for (i, name) in roots.enumerated() {
            var root = trees[name] as? Object ?? ["id": String(i + 1), "type": "folder", "name": ["Bookmarks bar", "Other bookmarks", "Mobile bookmarks"][i], "children": []]
            try merge(incoming[name] ?? [], into: &root)
            trees[name] = root
        }
        guard changed else { return }
        document["roots"] = trees
        // BookmarkCodec hashes ID, UTF-16 title, type, then URL or children, in permanent-root order.
        var md5 = Insecure.MD5(), sha = SHA256()
        func feed(_ bytes: Data) { md5.update(data: bytes); sha.update(data: bytes) }
        func checksum(_ item: Object) throws {
            guard let id = item["id"] as? String, let type = item["type"] as? String else { throw CocoaError(.fileReadCorruptFile) }
            feed(Data(id.utf8)); feed((item["name"] as? String ?? "").data(using: .utf16LittleEndian) ?? Data()); feed(Data(type.utf8))
            if type == "url" { feed(Data((item["url"] as? String ?? "").utf8)) }
            for child in item["children"] as? [Object] ?? [] { try checksum(child) }
        }
        for name in roots { if let root = trees[name] as? Object { try checksum(root) } }
        document["checksum"] = md5.finalize().map { String(format: "%02x", $0) }.joined()
        document["checksum_sha256"] = sha.finalize().map { String(format: "%02x", $0) }.joined()
        try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]).write(to: file, options: .atomic)
    }
}
