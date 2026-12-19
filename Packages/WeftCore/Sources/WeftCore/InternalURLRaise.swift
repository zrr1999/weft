import Foundation

/// Whether a `weft://` URL (from another app, a shell's `open`, the command file) brings the
/// browser window and Weft to the front before it runs.
public enum InternalURLRaise {
    /// `action` names the command in a `weft://action/` URL. `little` and `background` are the
    /// flags on an open request. A key Little Window already has the keyboard.
    public static func raises(host: String?, action: String? = nil, little: Bool, background: Bool,
                              littleWindowIsKey: Bool) -> Bool {
        switch host {
        // New Window decides whether to restore a hidden window or create one. Showing
        // the hidden window here would make the command create an extra one.
        case "action": return action != "newWindow" && !littleWindowIsKey
        // A Little Window opens on the Space in use, over the app in use, by itself (#186).
        // background=1 adds the tab without switching to it: Weft stays behind the app in use.
        case "open": return !little && !background
        // A debug readout or test gesture reads the windows as they are: raising the browser window
        // first took the keyboard from the sidebar's panel it was asked about (#424).
        case "debug": return false
        default: return true
        }
    }
}
