import AppKit

// What PictureInPictureChrome.swift takes from WeftCEF, for scripts/test-pip-overlay.sh.

@MainActor
public enum WeftCEFRuntime {
    /// Over another app's full-screen Space too (#206): nothing to do without Chromium.
    public static func floatOverFullScreenSpaces(_ window: NSWindow) {}
}

/// The next attaches that throw, as a macOS 27.0 beta's remote view did (crash-pip-attach-exception): set by the harness.
@MainActor public var weftAttachThrowsLeft = 0

/// WeftCEF.h's attach with AppKit's exceptions caught (crash-pip-attach-exception); Swift can't catch them. A throwing
/// attach leaves the child added but not on screen, and answers what was thrown, as the real one does.
@MainActor
public func weftAttachChildWindow(_ parent: NSWindow, _ child: NSWindow, ordered place: NSWindow.OrderingMode) -> String? {
    parent.addChildWindow(child, ordered: place)
    if weftAttachThrowsLeft > 0 {
        weftAttachThrowsLeft -= 1
        return "a view threw as its window showed"
    }
    child.orderFront(nil)
    return nil
}
