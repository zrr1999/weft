import Foundation

// Netscape bookmarks HTML restores one space (#928). Arc's Markdown export describes a tree for each space.

enum BookmarksFileError: LocalizedError {
    case unsupported, empty
    var errorDescription: String? {
        switch self {
        case .unsupported: return String(localized: "Choose a bookmarks HTML file or an Arc Markdown export.")
        case .empty: return String(localized: "The file has no bookmarks in it. Please try another one.")
        }
    }
}

enum BookmarksFileImporter {
    static func read(_ url: URL) throws -> SafariExport {
        if ["md", "markdown"].contains(url.pathExtension.lowercased()) {
            let spaces = ArcSidebarMarkdown.spaces(in: try String(contentsOf: url, encoding: .utf8))
            var plan = ImportPlan(source: "Arc")
            for space in spaces {
                var skipped: [ImportSkip] = []
                func convert(_ item: ArcSidebarMarkdown.Item) -> ImportedItem? {
                    switch item {
                    case .link(let title, let url):
                        guard ImportedAddress.keeps(url) else {
                            ImportSkip.leftOut(url, title: title).map { skipped.append($0) }
                            return nil
                        }
                        return ImportedItem(customTitle: title, pageTitle: title, url: url)
                    case .folder(let title, let children):
                        return ImportedItem(customTitle: title, pageTitle: title, isFolder: true, children: children.compactMap(convert))
                    }
                }
                let favorites = space.favorites.compactMap(convert)
                skipped = skipped.map { var item = $0; item.kind = .favorites; return item }
                let pinned = space.pinned.compactMap(convert), today = space.today.compactMap(convert)
                plan.spaces.append(ImportedSpace(title: space.title, emoji: "", theme: nil, favorites: favorites, pinned: pinned, today: today, skipped: skipped))
            }
            guard !plan.spaces.isEmpty else { throw BookmarksFileError.empty }
            return SafariExport(plan: plan, logins: [], topSites: [])
        }
        guard ["html", "htm"].contains(url.pathExtension.lowercased()) else { throw BookmarksFileError.unsupported }
        guard let data = try? Data(contentsOf: url) else { throw SafariExportError.invalid }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw SafariExportError.invalid }
        var skipped: [ImportSkip] = []
        let (favorites, folders) = SafariImporter.bookmarks(html: html, barLeads: true, skip: { skipped.append($0) })
        let pinned = favorites + folders
        guard !pinned.isEmpty else { throw BookmarksFileError.empty }
        var plan = ImportPlan(source: String(localized: "Bookmarks File"))
        plan.spaces.append(ImportedSpace(title: String(localized: "Bookmarks"), emoji: "🔖", theme: nil, pinned: pinned, skipped: skipped))
        return SafariExport(plan: plan, logins: [], topSites: [])
    }
}
