import WeftCore
import Foundation
import Testing

/// The space a Little Window's "Open in" names (#316).
struct LittleWindowTargetTests {
    let personal = UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!
    let random = UUID(uuidString: "A0000000-0000-0000-0000-000000000002")!
    let work = UUID(uuidString: "A0000000-0000-0000-0000-000000000003")!

    /// Nothing picked: the space of the window used last, as Arc's Little Arc does (#92).
    @Test func followsTheWindowUsedLastUntilASpaceIsPicked() {
        let t = LittleWindowTarget()
        #expect(t.space(lastUsed: personal) == personal)
        #expect(t.space(lastUsed: random) == random)
        #expect(t.picked == nil)
    }

    /// A space picked in the Little Window stays, whichever space the browser window switches to
    /// (#316). It is that window's only: the next Little Window follows the window used last again,
    /// so a link from another app doesn't open in a space (and its sign-ins) picked earlier. A
    /// Little Window that names its space (weft://open, an Air Traffic Control route) keeps it.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/316"))
    func aPickedSpaceStaysInItsWindowOnly() {
        var first = LittleWindowTarget()
        first.pick(random)
        #expect(first.space(lastUsed: personal) == random)
        #expect(first.space(lastUsed: work) == random)
        #expect(LittleWindowTarget().space(lastUsed: personal) == personal)
        #expect(LittleWindowTarget(requested: work).space(lastUsed: personal) == work)
    }

    /// A picked space that was deleted: back to the window used last.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/316"))
    func aDeletedSpaceIsForgotten() {
        var t = LittleWindowTarget()
        t.pick(random)
        t.forget { $0 != random }
        #expect(t.space(lastUsed: personal) == personal)
    }

    @Test func openInMatchesTheCurrentPageAndPrefersTheSelectedCopy() {
        let url = "https://example.test/search?q=swift#results"
        let first = SidebarItem.tab(url, parent: nil)
        let second = SidebarItem.tab(url, parent: nil)
        let tabs = [first, second]
        #expect(LittleWindowTarget.existingTab(for: url, in: tabs, selected: second.id) == second.id)
        #expect(LittleWindowTarget.existingTab(for: url, in: tabs, selected: nil) == first.id)
        for other in ["https://example.test/search?q=rust#results", "https://example.test/search?q=swift#more",
                      "https://example.test/search", "https://example.test/Search?q=swift#results"] {
            #expect(LittleWindowTarget.existingTab(for: other, in: tabs, selected: first.id) == nil)
        }

        var away = first
        var page = TabData(url: url)
        page.url = "https://example.test/elsewhere"
        away.data = .tab(page)
        #expect(LittleWindowTarget.existingTab(for: url, in: [away], selected: nil) == nil)
        #expect(LittleWindowTarget.existingTab(for: page.url, in: [away], selected: nil) == away.id)
    }

    @Test func internalPagesAndEmptyPanesKeepTheirOwnBrowser() {
        for url in ["", "about:blank", "chrome://settings/", "data:text/html,hello"] {
            let tab = SidebarItem.tab(url, parent: nil)
            #expect(LittleWindowTarget.existingTab(for: url, in: [tab], selected: tab.id) == nil)
        }
    }

    @Test func aPullRequestLinkReturnsToTheReviewButSpecificLinksKeepTheirDestination() {
        let pr = "https://github.com/team/app/pull/9"
        let files = SidebarItem.tab("https://github.com/Team/App/pull/9/files", parent: nil)
        let commits = SidebarItem.tab(pr + "/commits", parent: nil)
        let exact = SidebarItem.tab(pr, parent: nil)
        #expect(LittleWindowTarget.existingTab(for: pr, in: [files], selected: nil) == files.id)
        #expect(LittleWindowTarget.existingTab(for: pr, in: [files, commits], selected: commits.id) == commits.id)
        #expect(LittleWindowTarget.existingTab(for: pr, in: [files, exact], selected: files.id) == exact.id)
        for other in [pr + "0", pr + "/checks", pr + "#issuecomment-42", pr + "?w=1",
                      "https://github.com/team/other/pull/9", "https://example.test/team/app/pull/9"] {
            #expect(LittleWindowTarget.existingTab(for: other, in: [files, exact], selected: nil) == nil)
        }
    }
}
