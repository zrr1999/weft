import Foundation

/// Chromium's own pages under Weft's name, as Arc shows its `arc://` (giladgd, #944): `chrome://settings` reads
/// `weft://settings` wherever Weft writes an address, and `weft://settings` typed in the command bar opens it. Only
/// what is shown and what is typed change: the page is still Chromium's `chrome://` one, and a typed `weft://` never
/// reaches Weft's own command URLs (weft://open, weft://debug), which pages and typing can't use (2026-10-27).
public enum ChromePageAddress {
    public static let chromePrefix = "chrome://"
    public static let weftPrefix = "weft://"

    /// `url` as Weft shows it: a Chromium page under `weft://`, anything else as it is.
    public static func display(_ url: String) -> String {
        guard url.lowercased().hasPrefix(chromePrefix) else { return url }
        return weftPrefix + url.dropFirst(chromePrefix.count)
    }

    /// Typed `weft://<page>` is the Chromium page's address; anything else is left to the rest of the typed-URL rules.
    public static func typed(_ text: String) -> String {
        guard text.lowercased().hasPrefix(weftPrefix) else { return text }
        return chromePrefix + text.dropFirst(weftPrefix.count)
    }

    /// The command bar's query matched against shown addresses: a typed `chrome://` finds what shows as `weft://`.
    public static func query(_ q: String) -> String {
        q.lowercased().hasPrefix(chromePrefix) ? weftPrefix + q.dropFirst(chromePrefix.count) : q
    }
}
