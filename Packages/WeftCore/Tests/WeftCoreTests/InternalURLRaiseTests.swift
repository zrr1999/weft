import WeftCore
import Testing

/// What a `weft://` URL brings to the front before it runs.
struct InternalURLRaiseTests {
    /// `weft://open?url=…&background=1` adds the tab without switching to it, so Weft stays behind
    /// the app in use. It came to the front anyway, showing the tab that was already open.
    @Test(arguments: [false, true])
    func aBackgroundOpenLeavesWeftWhereItIs(littleWindowIsKey: Bool) {
        #expect(!InternalURLRaise.raises(host: "open", little: false, background: true, littleWindowIsKey: littleWindowIsKey))
    }

    /// A plain open shows its tab, so the window and Weft come forward.
    @Test func anOpenBringsWeftForward() {
        #expect(InternalURLRaise.raises(host: "open", little: false, background: false, littleWindowIsKey: false))
    }

    /// A Little Window brings itself forward on the Space in use; the browser window stays (#186).
    @Test func aLittleWindowOpenLeavesTheBrowserWindowWhereItIs() {
        #expect(!InternalURLRaise.raises(host: "open", little: true, background: false, littleWindowIsKey: false))
    }

    /// New Window restores a window put away in the menu bar. Raising it first made
    /// the command see a visible window and open a second one.
    @Test(arguments: [false, true])
    func newWindowChoosesTheWindowItself(littleWindowIsKey: Bool) {
        #expect(!InternalURLRaise.raises(host: "action", action: "newWindow", little: false,
                                         background: false, littleWindowIsKey: littleWindowIsKey))
        #expect(InternalURLRaise.raises(host: "action", action: "newTab", little: false,
                                        background: false, littleWindowIsKey: littleWindowIsKey) == !littleWindowIsKey)
    }

    /// An action goes to the key Little Window when there is one; otherwise the browser window
    /// comes forward to take it, as do the command bar and dismiss.
    @Test func actionsAndTheCommandBarBringTheBrowserWindowForward() {
        #expect(!InternalURLRaise.raises(host: "action", little: false, background: false, littleWindowIsKey: true))
        #expect(InternalURLRaise.raises(host: "action", little: false, background: false, littleWindowIsKey: false))
        #expect(InternalURLRaise.raises(host: "commandbar", little: false, background: false, littleWindowIsKey: true))
        #expect(InternalURLRaise.raises(host: "dismiss", little: false, background: false, littleWindowIsKey: false))
    }

    /// A `weft://debug` readout or test gesture leaves the windows as they are: raising the browser
    /// window made it key, so a scenario asking which window had the keyboard always heard "the
    /// browser window" (#424).
    @Test func aDebugCommandMovesNoWindow() {
        #expect(!InternalURLRaise.raises(host: "debug", little: false, background: false, littleWindowIsKey: false))
    }
}
