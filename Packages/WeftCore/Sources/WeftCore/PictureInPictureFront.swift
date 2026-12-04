import Foundation

/// Weft in front for its Picture in Picture window (#741).
///
/// macOS gives a trackpad pinch only to the app in front: with another app in front, a pinch over the window went
/// nowhere (a probe app, 24 Nov 2026: no pinch event reached a background app's window, its app-wide monitors or a
/// global monitor; brought forward, every one did). Arc 1.173.1 is the same: a pinch over its window does nothing
/// until a click on the window brings Arc forward (its menu bar shows Arc), and then it resizes. Weft's window is a
/// non-activating panel (#206), so a click left Weft in the background and the pinch still went nowhere. Now a press
/// on the window brings Weft forward, as Arc's does, without its browser windows: they stay behind the app the user
/// was in, and one that AppKit gives the keyboard as Weft comes forward isn't the user in it, so an automatic Picture
/// in Picture's video stays out. That holds until the user uses another of Weft's windows or Weft goes behind again.
public struct PictureInPictureFront: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        /// Bring Weft forward now, for the window.
        case comeForward
        case none
    }

    /// Weft is in front for the window only: none of its other windows is in use.
    public private(set) var inFrontForWindow = false

    public init() {}

    /// A press on the window (its video or its controls).
    public mutating func pressed(weftActive: Bool) -> Step {
        guard !weftActive else { return .none }
        inFrontForWindow = true
        return .comeForward
    }

    /// A click or a key in another of Weft's windows: the user is using Weft.
    public mutating func weftUsed() {
        inFrontForWindow = false
    }

    /// Weft went behind another app.
    public mutating func weftLeft() {
        inFrontForWindow = false
    }

    /// Whether a browser window taking the keyboard means the user is back in it (its tab's automatic Picture in
    /// Picture video comes home then). Not while Weft came forward for the window only.
    public var browserKeyIsUse: Bool { !inFrontForWindow }
}
