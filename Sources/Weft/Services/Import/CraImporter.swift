import Foundation

/// A one-way import from Cra, including profiles used by earlier versions of Weft.
/// Never open the source with JSONStore (recovery there renames unreadable files).
enum CraImporter {
    /// Read a single snapshot of each file, falling back to its previous atomic save.
    private static func read<T: Decodable>(_ type: T.Type, at file: URL) -> T? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        for url in [file, file.appendingPathExtension("bak")] {
            guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,
                  let data = try? Data(contentsOf: url) else { continue }
            if let value = try? decoder.decode(type, from: data) { return value }
        }
        return nil
    }

    /// Only the parts of the sidebar needed by the credential picker.
    static func profileNames(in folder: URL) -> [String: String] {
        struct Names: Decodable {
            var defaultProfileName: String?
            var profiles: [BrowserProfile]?
        }
        guard let names = read(Names.self, at: folder.appendingPathComponent("sidebar.json")) else { return [:] }
        var result = ["Default": names.defaultProfileName ?? "Default"]
        for profile in names.profiles ?? [] { result[profile.directoryName] = profile.name }
        return result
    }

    static func plan(in folder: URL) throws -> ImportPlan {
        let file = folder.appendingPathComponent("sidebar.json")
        guard DataFolderPath.resolved(folder) != DataFolderPath.resolved(AppPaths.supportDir) else {
            throw ImportError.unreadable("Cra")
        }
        guard let document = read(SidebarDocument.self, at: file) else {
            if FileManager.default.fileExists(atPath: file.path) { throw ImportError.unreadable("Cra") }
            throw ImportError.notFound("Cra")
        }
        let items = Dictionary(document.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let spaces = Dictionary(document.spaces.filter { $0.standaloneWindowID == nil }.map { ($0.id, $0) },
                                uniquingKeysWith: { first, _ in first })
        let profiles = Dictionary((document.profiles ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func icon(_ tab: TabData) -> String? {
            guard let key = tab.iconKey ?? FaviconKey.key(for: tab.url) else { return nil }
            let url = folder.appendingPathComponent("Favicons").appendingPathComponent(FaviconKey.fileName(key))
            guard FileManager.default.fileExists(atPath: url.path),
                  DataFolderPath.resolved(url).path.hasPrefix(DataFolderPath.resolved(folder).path + "/") else { return nil }
            return url.path
        }

        func children(of container: UUID, pinned: Bool, kind: ImportKind, skipped: inout [ImportSkip]) -> [ImportedItem] {
            var seen = Set<UUID>()
            func convert(_ id: UUID, depth: Int) -> ImportedItem? {
                guard depth < 128, seen.insert(id).inserted, let item = items[id] else { return nil }
                switch item.data {
                case .tab(let tab):
                    let url = pinned && !tab.savedURL.isEmpty ? tab.savedURL : tab.url
                    guard ImportedAddress.keeps(url) else {
                        if let skip = ImportSkip.leftOut(url, title: item.title ?? tab.savedTitle, kind: kind) { skipped.append(skip) }
                        return nil
                    }
                    return ImportedItem(customTitle: item.title, pageTitle: pinned ? tab.homeTitle ?? tab.savedTitle : tab.savedTitle,
                                        url: url, createdAt: item.createdAt, faviconPath: icon(tab))
                case .folder:
                    // Bring over visible contents, never activate a source browser's plugins.
                    return ImportedItem(customTitle: item.title, pageTitle: item.title ?? String(localized: "Folder"), isFolder: true,
                                        children: item.children.compactMap { convert($0, depth: depth + 1) }, createdAt: item.createdAt)
                case .split(let layout):
                    let panes = item.children.compactMap { child -> (id: UUID, item: ImportedItem)? in
                        guard items[child]?.tab != nil, let tab = convert(child, depth: depth + 1) else { return nil }
                        return (child, tab)
                    }
                    guard panes.count > 1 else { return panes.first?.item }
                    let split = ImportedSplit(orientation: layout.orientation, widthFactors: panes.map { layout.widthFactors[$0.id] },
                                              focusIndex: panes.firstIndex { $0.id == layout.focusTabID })
                    return ImportedItem(customTitle: item.title, pageTitle: String(localized: "Split View"), isFolder: true,
                                        children: panes.map(\.item), createdAt: item.createdAt, split: split)
                case .container:
                    return nil
                }
            }
            return (items[container]?.children ?? []).compactMap { convert($0, depth: 0) }
        }

        var plan = ImportPlan(source: "Cra")
        var added = Set<UUID>()
        for id in BlankWindow.spaceOrder(saved: document.spaceOrder, spaces: document.spaces) {
            guard added.insert(id).inserted, let space = spaces[id] else { continue }
            var imported = ImportedSpace(title: space.title, emoji: space.emoji, symbol: space.symbol, theme: space.theme)
            if let profile = space.profileID.flatMap({ profiles[$0] }) {
                imported.profile = ImportedProfile(folder: profile.directoryName, name: profile.name)
            }
            let favorites = document.favoritesContainerID ?? space.favoritesContainerID
            imported.favoritesList = favorites.uuidString
            imported.favorites = children(of: favorites, pinned: true, kind: .favorites, skipped: &imported.skipped)
            imported.pinned = children(of: space.pinnedContainerID, pinned: true, kind: .tabs, skipped: &imported.skipped)
            imported.today = children(of: space.todayContainerID, pinned: false, kind: .tabs, skipped: &imported.skipped)
            plan.spaces.append(imported)
        }
        for entry in read([ArchivedItem].self, at: folder.appendingPathComponent("archive.json")) ?? [] {
            guard let tab = entry.item.tab else { continue }
            guard ImportedAddress.keeps(tab.url) else {
                if let skip = ImportSkip.leftOut(tab.url, title: entry.item.title ?? tab.savedTitle, kind: .archive) {
                    plan.archiveSkipped.append(skip)
                }
                continue
            }
            plan.archive.append(ImportedArchiveEntry(customTitle: entry.item.title, pageTitle: tab.savedTitle, url: tab.url,
                                                      archivedAt: entry.archivedAt, reason: entry.reason,
                                                      spaceTitle: entry.sourceSpaceID.flatMap { spaces[$0]?.title }, faviconPath: icon(tab)))
        }
        plan.settings = settings(in: folder, spaces: spaces, profiles: profiles)
        ImportFavicons.attach(to: &plan, folder: "weft-cra-favicons",
                              from: ImportSource.Kind.cra.iconStores(dataDir: folder.appendingPathComponent("Chromium")))
        return plan
    }

    /// Import only settings the picker offers. Never bring over sync destinations,
    /// external integrations, local paths, startup flags or permission grants.
    private static func settings(in folder: URL, spaces: [UUID: Space], profiles: [UUID: BrowserProfile]) -> ImportedSettings {
        struct WindowSettings: Decodable {
            var sidebarWidth: Double?
            var siteProfiles: [String: String]?
        }
        var result = ImportedSettings()
        if let prefs = read(WindowSettings.self, at: folder.appendingPathComponent("windows.json")) {
            result.sidebarWidth = prefs.sidebarWidth
            for (site, key) in (prefs.siteProfiles ?? [:]).sorted(by: { $0.key < $1.key }) {
                let profile = UUID(uuidString: key).flatMap { profiles[$0]?.directoryName }
                if let source = key == CommandBarProfileScope.key(nil) ? "Default" : profile {
                    result.siteProfiles.append(ImportedSiteProfile(site: site, folder: source))
                }
            }
        }
        guard let settings = read(AppSettings.self, at: folder.appendingPathComponent("settings.json")) else { return result }
        func destination(_ target: LinkDestination) -> ImportedLinkDestination? {
            switch target {
            case .mostRecentSpace: return .mostRecentSpace
            case .space(let id): return spaces[id].map { .space(title: $0.title) }
            case .littleWindow(let id): return .littleWindow(spaceTitle: id.flatMap { spaces[$0]?.title })
            }
        }
        result.autoArchive = settings.autoArchive
        result.autoArchiveEnabled = settings.autoArchiveEnabled
        result.showToolbar = settings.showToolbar
        result.toolbarShowsFullURL = settings.toolbarShowsFullURL
        result.defaultLinkDestination = destination(settings.defaultLinkDestination)
        result.linkRoutes = settings.linkRoutes.compactMap { route in
            destination(route.destination).map { ImportedLinkRoute(match: route.match, text: route.text, destination: $0) }
        }
        return result
    }
}
