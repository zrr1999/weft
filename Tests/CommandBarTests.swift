import AppKit
import WeftCEF

enum WeftMetrics { static let commandBarWidth: CGFloat = 680 }
final class CommandBarView: NSView { func deleteSelectedSuggestion() {} }
@MainActor enum InstantLinksService {
    static let shared = Self.self
    static func prewarm(_ store: SidebarStore) {}
    static func isAvailable(_ store: SidebarStore) -> Bool { false }
}

/// Let the harness choose when each build finishes, independently of host speed and data size.
private actor Builds {
    struct Start {
        let rows: SuggestionEngine.IndexRows
        let release: CheckedContinuation<Void, Never>
    }

    private let starts = AsyncStream.makeStream(of: Start.self)
    private(set) var count = 0

    func build(_ rows: SuggestionEngine.IndexRows) async -> SuggestionEngine.SearchIndex {
        count += 1
        await withCheckedContinuation { starts.continuation.yield(Start(rows: rows, release: $0)) }
        return SuggestionEngine.index(rows)
    }

    func next() async -> Start {
        var iterator = starts.stream.makeAsyncIterator()
        return await iterator.next()!
    }
}

@main @MainActor
enum CommandBarTests {
    private static var checks = 0

    private static func expect(_ ok: Bool, _ message: String, line: Int = #line) {
        checks += 1
        if !ok { print("FAIL line \(line): \(message)"); exit(1) }
    }

    static func main() async {
        _ = NSApplication.shared
        let backgroundPanel = CommandBarPanel(background: true)
        let regularPanel = CommandBarPanel(background: false)
        expect(!backgroundPanel.styleMask.contains(.nonactivatingPanel),
               "a background test panel cannot take the foreground application's keyboard")
        expect(regularPanel.styleMask.contains(.nonactivatingPanel) && regularPanel.canBecomeKey,
               "the regular command panel still accepts keys without activating its app")

        let store = SidebarStore(clock: ManualScheduler())
        store.settings.searchSuggestions = false
        store.settings.commandBarCurrentSpaceOnly = false
        let builds = Builds()
        let engine = SuggestionEngine(store: store, bindings: .shared) { rows in
            dispatchPrecondition(condition: .notOnQueue(.main))
            return await builds.build(rows)
        }
        let bar = CommandBarController(engine: engine, store: store)
        var commits: [(Suggestion?, String)] = []
        bar.onCommit = { row, query, _ in commits.append((row, query)) }
        store.adoptHistory((0..<5000).map {
            var entry = HistoryEntry(url: "https://page\($0).example/", title: "Page \($0)", lastVisit: Date(timeIntervalSince1970: Double($0)), visitCount: 1)
            entry.visited(in: nil)
            entry.typedCount = 1
            return entry
        })
        let home = store.focusedSpaceID
        let tab = store.createTab(url: "https://needle.example/docs", title: "Needle", select: false)
        bar.focusedSpaceID = home
        bar.open(mode: .newTab, prefill: nil)
        expect(bar.result.items.contains { $0.tabID == tab.id }, "recent tabs appear immediately")
        let first = await builds.next()
        expect(first.rows.history.count == 5000, "the build sees all local visits")
        bar.setQuery("p")
        expect(bar.query == "p" && bar.result.items.isEmpty && bar.result.inlineCompletion == nil, "first key returns without stale rows")
        bar.setQuery("page4998")
        bar.commit()
        bar.setQuery("page4999")
        let obsolete = bar.listing
        expect(commits.isEmpty && bar.isOpen, "an early Return cannot run the previous list")
        WeftCEFRuntime.searches.last?([["url": "https://page4999.example/", "title": "Duplicate"]])
        expect(bar.result.items.isEmpty, "an early Chromium answer cannot build the local index")
        bar.close()
        bar.open(mode: .editURL, prefill: "page4999")
        expect(bar.fieldText == "page4999" && bar.fieldTextSelected && bar.result.items.isEmpty, "prefill is immediately editable")
        first.release.resume()
        await bar.listing?.value
        await obsolete?.value
        expect(await builds.count == 1, "one worker for open, edits, history, close and reopen")
        expect(bar.result.items.first?.url == "https://page4999.example/" && bar.result.inlineCompletion == nil, "only prefill published")
        expect(commits.isEmpty, "abandoned Return stayed cancelled")
        bar.setQuery("needle")
        expect(bar.listing == nil && bar.result.items.first?.tabID == tab.id && bar.result.inlineCompletion == "needle.example/docs",
               "warm lookup keeps the open tab ahead of the typed row and completes its path")
        bar.commit()
        expect(commits.count == 1 && commits.last?.0?.tabID == tab.id, "Return switches to the completed tab")

        // An identical query after reopening is still a different Chromium request.
        bar.open(mode: .newTab, prefill: nil)
        bar.setQuery("latevisit")
        let oldAnswer = WeftCEFRuntime.searches.last!
        bar.close()
        bar.open(mode: .newTab, prefill: nil)
        bar.setQuery("latevisit")
        oldAnswer([["url": "https://latevisit.example/old"]])
        expect(!bar.result.items.contains { $0.url == "https://latevisit.example/old" }, "reject a previous opening's identical answer")
        WeftCEFRuntime.searches.last?([["url": "https://latevisit.example/new"]])
        expect(bar.result.items.contains { $0.url == "https://latevisit.example/new" }, "accept the current answer")
        bar.close()

        store.recordTyped(url: "https://newword.example/", profile: nil)
        bar.open(mode: .newTab, prefill: "page1")
        let edit = await builds.next()
        bar.setQuery("%")
        expect(bar.enterScope() && bar.scope == .tabs, "Tab can scope the bar while history is held")
        bar.setQuery("needle")
        expect(bar.result.items.first?.tabID == tab.id, "scoped tabs do not wait for history")
        bar.leaveScope()
        bar.setQuery("page4999")
        bar.setQuery("newword")
        bar.moveSelection(by: 1)
        bar.commit()
        bar.commit()
        expect(commits.count == 1 && bar.isOpen, "Return waits for ranking")
        edit.release.resume()
        await bar.listing?.value
        expect(commits.count == 2 && commits.last?.0?.id == "typed" && commits.last?.1 == "newword" && !bar.isOpen,
               "queued Down and Return run once on the latest text")
        bar.open(mode: .newTab, prefill: nil)
        bar.setQuery("newword")
        expect(bar.result.inlineCompletion == "newword.example", "a history-only edit invalidates completion")
        expect(bar.delete(row: 0), "delete the history row")
        let deletion = await builds.next()
        deletion.release.resume()
        await bar.listing?.value
        expect(!bar.result.items.contains { $0.url == "https://newword.example/" }, "deletion survives the rebuild")

        store.updateTab(tab.id, url: "https://edited.example/", title: "Edited")
        bar.setQuery("edited")
        let changedTab = await builds.next()
        store.updateTab(tab.id, url: "https://edited.example/final", title: "Edited Final")
        changedTab.release.resume()
        let newer = await builds.next()
        expect(bar.result.items.isEmpty, "a changed tab invalidates the running snapshot")
        newer.release.resume()
        await bar.listing?.value
        expect(bar.result.items.first?.url == "https://edited.example/final", "rank the replacement snapshot")
        store.updateTab(tab.id, url: "https://moved.example/", title: "Moved")
        bar.commit()
        expect(bar.isOpen && commits.count == 2, "a tab cannot be activated at an address it no longer shows")
        bar.close()

        var background: String?, split: String?
        bar.onOpenInBackground = { row, _ in background = row?.url; return true }
        bar.onOpenInSplit = { row, _ in split = row?.url; return true }
        bar.open(mode: .newTab, prefill: "moved")
        let beforeClose = await builds.next()
        bar.commitInSplit()
        let abandoned = bar.listing
        bar.close()
        beforeClose.release.resume()
        await abandoned?.value
        expect(split == nil && !bar.isOpen, "closing cancels a queued split even without reopening")
        store.recordTyped(url: "https://background.example/", profile: nil)
        bar.open(mode: .newTab, prefill: nil)
        bar.setQuery("background")
        let backgroundBuild = await builds.next()
        bar.commitInBackground()
        backgroundBuild.release.resume()
        await bar.listing?.value
        expect(background == "https://background.example/" && bar.isOpen, "Command-Return opens the ranked page and leaves the bar open")
        bar.commitInSplit()
        expect(split == background && !bar.isOpen, "Option-Return opens that page in a split and closes the bar")

        let work = store.createSpace(title: "Work", emoji: "W", focus: false)
        let profile = store.createProfile(name: "Work")
        store.setProfile(profile.id, forSpace: work.id)
        store.recordVisit(url: "https://workonly.example/", title: "Workonly", profile: profile.id)
        let workTab = store.createTab(url: "https://worktab.example/", title: "Worktab", in: work.id, select: false)
        bar.spaceShown = work.id
        bar.open(mode: .newTab, prefill: "workonly")
        let little = await builds.next()
        expect(little.rows.profile == profile.id, "warm the Little Window's target profile")
        bar.commit()
        let prior = bar.listing
        bar.close()
        bar.spaceShown = nil
        bar.open(mode: .newTab, prefill: "workonly")
        let regular = await builds.next()
        let count = await builds.count
        bar.close()
        bar.spaceShown = work.id
        bar.open(mode: .newTab, prefill: "workonly")
        bar.close()
        bar.spaceShown = nil
        bar.open(mode: .newTab, prefill: "workonly")
        regular.release.resume()
        await bar.listing?.value
        little.release.resume()
        await prior?.value
        expect(await builds.count == count, "returning to either scope joins its in-flight work")
        expect(!bar.result.items.contains { $0.url == "https://workonly.example/" } && commits.count == 2,
               "a delayed answer for a different profile cannot publish or commit")
        bar.setQuery("worktab")
        expect(bar.result.items.first?.tabID == workTab.id, "all-space tabs are still searchable")
        let oldRow = bar.result.items[0]
        store.settings.commandBarCurrentSpaceOnly = true
        bar.setQuery("worktab")
        let homeOnly = await builds.next()
        bar.commit(oldRow)
        bar.commit()
        store.focusSpace(work.id)
        bar.follow(space: work.id)
        let workOnly = await builds.next()
        expect(!homeOnly.rows.tabs.contains { $0.id == workTab.id } && workOnly.rows.tabs.contains { $0.id == workTab.id },
               "a setting change and then a space change each use the correct tab scope")
        workOnly.release.resume()
        await bar.listing?.value
        homeOnly.release.resume()
        expect(bar.isOpen && commits.count == 2 && bar.result.items.first?.tabID == workTab.id, "following a space cancels pending input")
        bar.setQuery("workonly")
        expect(bar.result.items.contains { $0.url == "https://workonly.example/" }, "the profile's own history is visible")
        bar.moveSelection(by: 1)
        let frozen = bar.result.items
        WeftCEFRuntime.searches.last?([["url": "https://workonly.example/older"]])
        expect(bar.result.items == frozen && bar.selectedIndex == 1, "a late history answer does not replace an arrowed list")
        bar.close()

        store.activeWindowID = store.addIncognitoWindow(frame: nil, profileID: profile.id).id
        bar.focusedSpaceID = store.focusedSpaceID
        bar.open(mode: .newTab, prefill: "workonly")
        let incognito = await builds.next()
        expect(incognito.rows.history.isEmpty && incognito.rows.archive.isEmpty && incognito.rows.tabs.isEmpty, "private input snapshot")
        incognito.release.resume()
        await bar.listing?.value
        expect(!bar.result.items.contains { $0.kind == .history }, "normal history never appears in private results")
        bar.close()
        await panelObservation(bar, rows: frozen)
        print("Command bar: \(checks) checks passed")
    }

    private static func panelObservation(_ bar: CommandBarController, rows: [Suggestion]) async {
        var heights: [Int] = []
        func watch() {
            bar.observePanelLayout { [weak bar] in
                if let bar { heights.append(bar.rowPlaces) }
            }
        }
        func settle() async {
            for _ in 0..<10 { await Task.yield() }
        }
        bar.isOpen = true
        bar.result.items = []
        watch()
        watch()
        bar.result.items = rows
        await settle()
        let expanded = bar.rowPlaces
        expect(heights == [expanded], "opening again does not add a second observer")
        bar.result.items = []
        await settle()
        expect(heights == [expanded, bar.rowPlaces] && expanded != bar.rowPlaces,
               "the open panel keeps following new results")
        bar.close()
        await settle()
        bar.result.items = rows
        await settle()
        expect(heights.count == 2, "a closed panel does not resize")
        bar.isOpen = true
        watch()
        bar.result.items = []
        await settle()
        expect(heights.count == 3, "opening again restarts observation")
        bar.close()
    }
}
