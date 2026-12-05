import Foundation
import WeftCore
import Testing

/// A press on Picture in Picture's window with Weft in the background brings Weft forward, as Arc 1.173.1's does, so a
/// pinch after it reaches the window (#741: macOS gives a pinch only to the app in front, and Weft's non-activating
/// window left Weft behind on a click).
struct PictureInPictureFrontTests {
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/741"))
    func aPressWithWeftBehindBringsItForward() {
        var front = PictureInPictureFront()
        #expect(front.pressed(weftActive: false) == .comeForward)
        #expect(front.inFrontForWindow)
    }

    /// Weft already in front: a press is only a press.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/741"))
    func aPressWithWeftInFrontChangesNothing() {
        var front = PictureInPictureFront()
        #expect(front.pressed(weftActive: true) == .none)
        #expect(!front.inFrontForWindow)
        #expect(front.browserKeyIsUse)
    }

    /// In front for the window only, a browser window AppKit gives the keyboard isn't the user in it: an automatic
    /// Picture in Picture's video stays out. Once the user uses Weft, or Weft goes behind, it counts again.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/741"))
    func theBrowserWindowCountsOnceWeftIsUsedOrLeft() {
        var front = PictureInPictureFront()
        _ = front.pressed(weftActive: false)
        #expect(!front.browserKeyIsUse)
        front.weftUsed()
        #expect(front.browserKeyIsUse)

        var left = PictureInPictureFront()
        _ = left.pressed(weftActive: false)
        left.weftLeft()
        #expect(left.browserKeyIsUse)
    }
}
