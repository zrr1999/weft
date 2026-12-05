import WeftCore
import Testing

/// Chromium's pages read and type as weft://, as Arc's do as arc:// (GitHub #944).
struct ChromePageAddressTests {
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/944"))
    func chromiumPagesShowAsWeft() {
        #expect(ChromePageAddress.display("chrome://settings/searchEngines") == "weft://settings/searchEngines")
        #expect(ChromePageAddress.display("chrome://extensions") == "weft://extensions")
        // Not Chromium's pages: extensions' own, websites, Weft's.
        #expect(ChromePageAddress.display("chrome-extension://abc/popup.html") == "chrome-extension://abc/popup.html")
        #expect(ChromePageAddress.display("https://example.com/chrome://x") == "https://example.com/chrome://x")
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/944"))
    func typedWeftOpensTheChromiumPage() {
        #expect(TypedURL.looksLikeURL("weft://settings"))
        #expect(TypedURL.fromInput("weft://settings") == "chrome://settings")
        #expect(TypedURL.fromInput("WEFT://flags/#smooth-scrolling") == "chrome://flags/#smooth-scrolling")
        #expect(TypedURL.fromInput(" weft://history ") == "chrome://history")
        #expect(TypedURL.fromInput("chrome://version") == "chrome://version")
        // A typed weft:// is never one of Weft's own command URLs.
        #expect(TypedURL.fromInput("weft://open?url=file:///etc/passwd") == "chrome://open?url=file:///etc/passwd")
        #expect(TypedURL.pinnedDestination("weft://downloads") == "chrome://downloads")
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/944"))
    func chromeTypedFindsWhatShowsAsWeft() {
        #expect(ChromePageAddress.query("chrome://sett") == "weft://sett")
        #expect(ChromePageAddress.query("weft://sett") == "weft://sett")
        #expect(ChromePageAddress.query("settings") == "settings")
    }
}
