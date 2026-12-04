import Foundation

/// The question Weft's permission sheet asks for a page's request. `kinds` is WeftCEF's bit set:
/// 1 camera, 2 microphone, 4 location, 8 notifications, 16 a type WeftCEF can't name, and from
/// 1 << 5 Chrome's other types. Notifications ask like the others (Arc asks too; Messenger and
/// the like need them), up to 0.1.27 they were denied without a sheet. Every type has Chrome's
/// own words, so the sheet says what Allow gives (#137: Calendar's sheet said only "a browser
/// permission").
public enum PermissionPrompt {
    /// Chrome's wording (its *_PERMISSION_FRAGMENT strings), in the order the sheet lists them.
    public static let requests: [(kind: UInt, wants: String)] = [
        (8, String(localized: "show notifications")),
        (1 << 5, String(localized: "see text and images copied to the clipboard")),
        (1 << 6, String(localized: "manage windows on all your displays")),
        (1 << 7, String(localized: "access other devices on your local network")),
        (1 << 8, String(localized: "access other apps and services on this device")),
        (1 << 9, String(localized: "use its cookies and site data on this page")),
        (1 << 10, String(localized: "let the sites it embeds use their cookies and site data")),
        (1 << 11, String(localized: "use the fonts on your computer")),
        (1 << 12, String(localized: "know when you're actively using this device")),
        (1 << 13, String(localized: "control and reprogram your MIDI devices")),
        (1 << 14, String(localized: "download multiple files")),
        (1 << 15, String(localized: "override some keys on your keyboard, like Esc")),
        (1 << 16, String(localized: "lock and use your mouse")),
        (1 << 17, String(localized: "play protected content")),
        (1 << 18, String(localized: "open a kind of link, like email or calendar links")),
        (1 << 19, String(localized: "create a 3D map of your surroundings and track camera position")),
        (1 << 20, String(localized: "use virtual reality devices and data")),
        (1 << 21, String(localized: "track your hands")),
        (1 << 22, String(localized: "use your motion sensors")),
        (1 << 23, String(localized: "store files on this device")),
        (1 << 24, String(localized: "use your accounts to log in to websites")),
        (1 << 25, String(localized: "scroll and zoom the contents of your shared tab")),
        (1 << 26, String(localized: "install web apps")),
        (1 << 27, String(localized: "edit files on this device")),
        (1 << 28, String(localized: "sign you in automatically")),
    ]

    public static func message(origin: String, kinds: UInt) -> String {
        var devices: [String] = []
        if kinds & 1 != 0 { devices.append(String(localized: "camera")) }
        if kinds & 2 != 0 { devices.append(String(localized: "microphone")) }
        if kinds & 4 != 0 { devices.append(String(localized: "location")) }
        var wants = devices.isEmpty ? [] : [String(localized: "use your \(list(devices))")]
        wants += requests.filter { kinds & $0.kind != 0 }.map(\.wants)
        if kinds & 16 != 0, !wants.isEmpty { wants.append(String(localized: "use another browser permission")) }
        return wants.isEmpty ? String(localized: "\(origin) is asking for a browser permission")
                             : String(localized: "\(origin) wants to \(list(wants))")
    }

    /// Arc 1.174's question in the popover that hangs from the address field's site controls (#943): "Allow
    /// meet.google.com to access your camera, microphone?". The camera, microphone and location are what it
    /// accesses, listed with commas as Arc does; every other kind keeps Chrome's words. The site is its host.
    public static func question(origin: String, kinds: UInt) -> String {
        var devices: [String] = []
        if kinds & 1 != 0 { devices.append(String(localized: "camera")) }
        if kinds & 2 != 0 { devices.append(String(localized: "microphone")) }
        if kinds & 4 != 0 { devices.append(String(localized: "location")) }
        var wants = devices.isEmpty ? [] : [String(localized: "access your \(devices.joined(separator: String(localized: ", ")))")]
        wants += requests.filter { kinds & $0.kind != 0 }.map(\.wants)
        if kinds & 16 != 0, !wants.isEmpty { wants.append(String(localized: "use another browser permission")) }
        let site = host(origin)
        return wants.isEmpty ? String(localized: "Allow \(site) to use a browser permission?") : String(localized: "Allow \(site) to \(list(wants))?")
    }

    /// The site as the popover names it: the origin's host, with its port when it has one.
    public static func host(_ origin: String) -> String {
        guard let parts = URLComponents(string: origin), let host = parts.host, !host.isEmpty else {
            return origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        }
        return parts.port.map { "\(host):\($0)" } ?? host
    }

    /// The SF Symbol in the popover's round badge: the first thing the request asks for (Arc: a camera).
    public static func symbol(kinds: UInt) -> String {
        let symbols: [(UInt, String)] = [(1, "camera.fill"), (2, "mic.fill"), (4, "location.fill"), (8, "bell.fill"),
                                         (1 << 13, "pianokeys"), (1 << 5, "doc.on.clipboard.fill"), (1 << 7, "network")]
        return symbols.first { kinds & $0.0 != 0 }?.1 ?? "hand.raised.fill"
    }

    /// "a", "a and b", "a, b and c".
    private static func list(_ items: [String]) -> String {
        guard let last = items.last, items.count > 1 else { return items.first ?? "" }
        return String(localized: "\(items.dropLast().joined(separator: String(localized: ", "))) and \(last)")
    }
}
