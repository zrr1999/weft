import Foundation

/// Who gets a shortcut's keys while a page has the keyboard and wants them too: Arc 1.172's choice
/// per shortcut in Settings ▸ Shortcuts (GitHub #374). The raw values are Arc's own
/// (`overrideWebView`, `promptAfterConsumedByWebView`, `low`), as keybindings.json stores them.
///
/// Weft hears a key twice around the page (engine/chromium/weft/bridge.mm): before the page sees it
/// (CEF's OnPreKeyEvent), and again if the page left it alone (OnKeyEvent). Prefer Weft takes it
/// at the first point; Prefer Websites only at the second; Use Both gives the page the first press
/// and takes the next one when the page kept the first (UseBothPresses).
public enum ShortcutPriority: String, CaseIterable, Codable, Hashable, Sendable {
    case preferWeft = "overrideWebView"
    case useBoth = "promptAfterConsumedByWebView"
    case preferWebsites = "low"

    /// The pop-up's item: Arc's names, with Weft for Arc.
    public var title: String {
        switch self {
        case .preferWeft: String(localized: "Prefer weft")
        case .useBoth: String(localized: "Use Both")
        case .preferWebsites: String(localized: "Prefer Websites")
        }
    }

    /// The line under the pop-up: Arc's wording, with Weft for Arc.
    public var subtitle: String {
        switch self {
        case .preferWeft: String(localized: "When shortcuts conflict, weft wins.")
        case .useBoth: String(localized: "Press this shortcut once to use the website’s shortcut. Press it twice to use weft’s shortcut.")
        case .preferWebsites: String(localized: "When shortcuts conflict, the website wins.")
        }
    }

    /// Does Weft take the press before the page sees it? `repeatOffered`: the press is the second
    /// one of a Use Both shortcut whose first press the page kept (UseBothPresses.beforePage).
    /// A press Weft doesn't take here goes to the page, and comes back to Weft if the page leaves it.
    public func takesBeforePage(repeatOffered: Bool = false) -> Bool {
        switch self {
        case .preferWeft: true
        case .useBoth: repeatOffered
        case .preferWebsites: false
        }
    }

    /// Whether a key-down with these modifiers is sent to the focused page before AppKit's menu
    /// equivalents and local monitors (`WeftApplication.sendEvent`). Command always was, matching
    /// Chrome. Control is too: Weft's menu binds ⌃ shortcuts (Toggle Developer Mode is ⌃D and
    /// prefers websites), and the key fallback would otherwise run the menu first.
    public static func sendToPageBeforeMenu(command: Bool, control: Bool, isSystemHotKey: Bool) -> Bool {
        !isSystemHotKey && (command || control)
    }

    /// The prebuilt engine already routes Command. For Control menu equivalents, give
    /// Chromium the first press whenever the page has a say, including Use Both.
    public func forwardsControlToPage(_ modifiers: KeyChord.Modifiers) -> Bool {
        modifiers.intersection([.command, .control]) == .control && !takesBeforePage()
    }

    /// The AppKit physical-key fallback (`AppDelegate` keyFallbackMonitor) is for Weft chrome
    /// (sidebar focused, no page). A page that has the keyboard is Chromium's: `takesBeforePage`
    /// decides there. Taking ⌃D here would steal it from a site that wants it.
    public static func keyFallbackRuns(pageHasKeyboard: Bool) -> Bool {
        !pageHasKeyboard
    }

    /// Each action's priority until the user picks one: what Weft did before the choice existed.
    /// The actions Weft took before the page (Chrome calls them reserved) prefer Weft, the rest prefer
    /// websites, as in Chrome.
    public static func defaultPriority(for action: String) -> ShortcutPriority {
        preferWeftByDefault.contains(action) ? .preferWeft : .preferWebsites
    }

    /// The shortcuts Weft took before the page saw them before #374 (AppDelegate.reservedActions).
    /// Copy URL is among them like Arc's: Google Docs takes ⇧⌘C for its word count (GitHub #194).
    public static let preferWeftByDefault: Set<String> = Set([
        "newTab", "newWindow", "newBlankWindow", "newIncognitoWindow", "closeTab", "closeWindow", "reopenClosedTab", "editURL",
        "toggleSidebar", "toggleToolbar", "nextTab", "previousTab", "recentTab", "recentTabBackward", "nextSpace", "previousSpace",
        "devTools", "jsConsole", "inspectElement", "viewArchive", "openLibrary", "settings", "clearToday", "newLittleWindow",
        "promoteLittleWindow", "addSplitView", "closeSplitPane", "copyURL", "copyURLMarkdown",
        // ⌥⌘V: a page that has the keys never hands it back, so Weft takes it first and pastes into a
        // text field itself (#610, PasteAndGo).
        "pasteAndGo",
    ] + (1...9).flatMap { ["item\($0)", "space\($0)", "moveTabToSpace\($0)"] })
}

/// Use Both's memory between key presses (Arc's `promptAfterConsumedByWebView`, #374). The first press
/// of a shortcut goes to the page. If the page leaves it, it comes back and Weft runs it as with Prefer
/// Websites. If the page keeps it (nothing came back `answerTime` after the press), Weft says so with
/// a toast ("Press ⌘W again to Close Tab"), and the next press of that shortcut while the offer stands
/// is Weft's, taken before the page sees it.
///
/// Chromium has no signal for a key the page used; a key it didn't use comes back through CEF's
/// OnKeyEvent right after the renderer answers, so a press that hasn't come back by `answerTime`
/// counts as kept. If a slow page's answer comes later after all, Weft still runs the shortcut then
/// and drops the offer (`pageLeft`).
public struct UseBothPresses: Equatable, Sendable {
    /// How long a page has to hand a press back before Weft counts it as the page's.
    public static let answerTime: TimeInterval = 0.5

    struct Press: Equatable, Sendable {
        var action: String
        var time: TimeInterval
    }

    /// The press the page has and hasn't handed back yet.
    private(set) var waiting: Press?
    /// The shortcut the page kept, and until when its next press is Weft's.
    private(set) var offered: Press?

    public init() {}

    /// A press of a Use Both `action` before the page sees it, at `time` (the event's timestamp):
    /// true when Weft takes it, the next press of a shortcut the page kept while the offer stands.
    /// A key held down repeats: its repeats aren't presses of their own and go where the first went.
    public mutating func beforePage(_ action: String, at time: TimeInterval, isRepeat: Bool = false) -> Bool {
        if isRepeat { return false }
        if let o = offered, o.action == action, time <= o.time {
            offered = nil
            waiting = nil
            return ShortcutPriority.useBoth.takesBeforePage(repeatOffered: true)
        }
        waiting = Press(action: action, time: time)
        return ShortcutPriority.useBoth.takesBeforePage(repeatOffered: false)
    }

    /// The page left the press of `action` alone (OnKeyEvent): Weft runs the shortcut, and there is
    /// nothing to offer.
    public mutating func pageLeft(_ action: String) {
        if waiting?.action == action { waiting = nil }
        if offered?.action == action { offered = nil }
    }

    /// `answerTime` after the press of `action` at `pressedAt`: true when the page kept it. Weft then
    /// offers the shortcut until `now + offerTime` (the toast's time on screen).
    public mutating func pageKept(_ action: String, pressedAt: TimeInterval, now: TimeInterval, offerTime: TimeInterval) -> Bool {
        guard let w = waiting, w == Press(action: action, time: pressedAt) else { return false }
        waiting = nil
        offered = Press(action: action, time: now + offerTime)
        return true
    }
}

/// keybindings.json: the shortcuts the user changed, by action id, and the priority they picked
/// (#374). The file is `{ "<action>": [ { "key", "modifiers", "priority"? }, … ] }`: the priority
/// rides on each of the action's chords, so Weft from before #374, which reads the file as
/// `[String: [KeyChord]]`, loads the same shortcuts and leaves the field alone. An action whose
/// priority the user changed keeps its shortcuts in the file even when they are the defaults.
public struct KeyBindingOverrides: Codable, Equatable, Sendable {
    public var shortcuts: [String: [KeyChord]]
    public var priorities: [String: ShortcutPriority]

    public init(shortcuts: [String: [KeyChord]] = [:], priorities: [String: ShortcutPriority] = [:]) {
        self.shortcuts = shortcuts
        self.priorities = priorities
    }

    /// The action's priority: the user's, else Weft's default for it.
    public func priority(for action: String) -> ShortcutPriority {
        priorities[action] ?? ShortcutPriority.defaultPriority(for: action)
    }

    /// Picks `priority` for an action whose shortcuts are now `current`, `defaults` being Weft's.
    /// Picking the default again over default shortcuts drops the action from the file, so
    /// "Reset Shortcut to Default" turns off again. An action without a shortcut has no keys to
    /// give anyone (Arc shows no pop-up for it), and the file has no chord to carry its priority.
    public mutating func setPriority(_ priority: ShortcutPriority, for action: String, current: [KeyChord], defaults: [KeyChord]) {
        if priority == ShortcutPriority.defaultPriority(for: action) || current.isEmpty {
            priorities[action] = nil
            if shortcuts[action] == defaults { shortcuts[action] = nil }
        } else {
            priorities[action] = priority
            shortcuts[action] = current
        }
    }

    /// One chord as the file holds it.
    struct StoredChord: Codable {
        var key: String
        var modifiers: UInt
        var priority: String?
    }

    public init(from decoder: Decoder) throws {
        let file = try [String: [StoredChord]](from: decoder)
        var shortcuts: [String: [KeyChord]] = [:]
        var priorities: [String: ShortcutPriority] = [:]
        for (action, chords) in file {
            shortcuts[action] = chords.map { KeyChord(key: $0.key, modifiers: $0.modifiers) }
            // A value a later Weft wrote that this one doesn't know: the default.
            if let p = chords.lazy.compactMap({ $0.priority.flatMap(ShortcutPriority.init(rawValue:)) }).first { priorities[action] = p }
        }
        self.init(shortcuts: shortcuts, priorities: priorities)
    }

    public func encode(to encoder: Encoder) throws {
        var file: [String: [StoredChord]] = [:]
        for (action, chords) in shortcuts {
            let p = priorities[action]?.rawValue
            file[action] = chords.map { StoredChord(key: $0.key, modifiers: $0.modifiers, priority: p) }
        }
        try file.encode(to: encoder)
    }
}
