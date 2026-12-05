import WeftCore
import Testing

struct PageFirstClickTests {
    /// The click that brings Weft forward from behind another app only does that, as Arc's does: the page hears nothing.
    /// macOS makes Weft active before the click arrives, so it's the click made no later than that moment.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/947")) func theClickThatBringsWeftForwardOnlyDoesThat() {
        #expect(!PageFirstClick.reachesPage(weftIsActive: true, clickedAt: 100.00, activatedAt: 100.01, chromiumAnswer: true))
        #expect(!PageFirstClick.reachesPage(weftIsActive: true, clickedAt: 100.03, activatedAt: 100.00, chromiumAnswer: true))
        #expect(!PageFirstClick.reachesPage(weftIsActive: false, clickedAt: nil, activatedAt: nil, chromiumAnswer: true))
    }

    /// Inside Weft, Chromium's own answer stands: a click on the page right after the sidebar still reaches it.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/947")) func insideWeftChromiumDecides() {
        #expect(PageFirstClick.reachesPage(weftIsActive: true, clickedAt: 105, activatedAt: 100, chromiumAnswer: true))
        #expect(PageFirstClick.reachesPage(weftIsActive: true, clickedAt: 105, activatedAt: nil, chromiumAnswer: true))
        #expect(!PageFirstClick.reachesPage(weftIsActive: true, clickedAt: 105, activatedAt: 100, chromiumAnswer: false))
    }

    /// A sidebar tab clicked while another app is in front: Arc 1.17x (offline copy, real clicks, 30 Nov 2026, Finder in
    /// front) only came forward, 6 clicks out of 6, and switched on the next click. Weft switched on most such clicks
    /// and not on others, as macOS made Weft active before or after handing the click over (#1015).
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/1015")) func aSidebarRowIgnoresTheClickThatBroughtWeftForward() {
        #expect(PageFirstClick.broughtWeftForward(weftIsActive: false, clickedAt: 100, activatedAt: nil), "still in the background")
        #expect(PageFirstClick.broughtWeftForward(weftIsActive: true, clickedAt: 100.00, activatedAt: 100.01), "activated by it")
        #expect(PageFirstClick.broughtWeftForward(weftIsActive: true, clickedAt: 100.03, activatedAt: 100.00), "within the slack")
        #expect(!PageFirstClick.broughtWeftForward(weftIsActive: true, clickedAt: 105, activatedAt: 100), "the next click switches")
        #expect(!PageFirstClick.broughtWeftForward(weftIsActive: true, clickedAt: 105, activatedAt: nil))
    }

    /// Settings ▸ Tabs ▸ "Switch tabs from behind other apps" (#1015, Weft's own, off by default): the reporter wanted the
    /// click that brings Weft forward to open the tab too, every time. On, a row takes that click whether macOS made Weft
    /// active before or after handing it over (the row takes the first mouse, so it is handed over either way); off,
    /// Arc's rule above stands.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/1015")) func switchingFromBehindIsASettingThatTakesEveryClick() {
        #expect(!PageFirstClick.sidebarRowTakesFirstMouse(switchFromBehind: false), "off: Arc's, the click only brings Weft forward")
        #expect(PageFirstClick.sidebarRowTakesFirstMouse(switchFromBehind: true), "on: handed over even before Weft is active")
        #expect(!PageFirstClick.sidebarRowTakesClick(broughtWeftForward: true, switchFromBehind: false))
        #expect(PageFirstClick.sidebarRowTakesClick(broughtWeftForward: true, switchFromBehind: true))
        #expect(PageFirstClick.sidebarRowTakesClick(broughtWeftForward: false, switchFromBehind: false), "Weft in front: every click switches")
        #expect(PageFirstClick.sidebarRowTakesClick(broughtWeftForward: false, switchFromBehind: true))
        #expect(!AppSettings().switchTabsFromBehind, "off by default, as Arc")
        #expect(UsageStats.unreportedSettings.contains("switchTabsFromBehind"), "Weft's own: never in a report")
    }
}
