import AppKit

/// The command list KeyBindingRegistry keeps: the built-in actions, the live folder plugins' commands
/// after New Folder, and the user's shortcuts on both, through every way the list is rebuilt.
@main
enum KeyBindingsTests {
    static var failures = 0
    static var checks = 0
    static func expect(_ condition: Bool, _ message: String) {
        checks += 1
        if !condition { failures += 1; print("FAIL: \(message)") }
    }

    @MainActor
    static func main() {
        recordedShortcuts()
        localizedCommandNames()
        let registry = KeyBindingRegistry.shared
        expect(registry.action("importData")?.triggers.contains("cra") == true, "searching for Cra finds the browser import command")
        let builtIn = registry.actions.count
        let github = KeyAction(id: "newGitHubLiveFolder", name: "New GitHub Live Folder", section: .file, shortcuts: [], triggers: ["github"])
        let jira = KeyAction(id: "liveFolderPlugin:weft.jira", name: "New Jira Live Folder", section: .file, shortcuts: [], triggers: ["jira"])
        registry.setPluginActions([github, jira])
        let ids = registry.actions.map(\.id)
        expect(registry.actions.count == builtIn + 2, "the plugins' commands join the list")
        if let folder = ids.firstIndex(of: "newFolder") {
            expect(Array(ids[(folder + 1)...(folder + 2)]) == [github.id, jira.id], "right after New Folder, in the plugins' order")
        } else { expect(false, "New Folder is a built-in action") }

        let chord = Shortcut("j", [.command, .option])
        registry.setShortcuts([chord], for: jira.id)
        expect(registry.action(jira.id)?.shortcuts == [chord], "a plugin command takes a shortcut")

        // keybindings.json written by another Mac (settings sync): the plugins' commands stay, with
        // the shortcuts that file gives them.
        let synced = Shortcut("k", [.command, .option])
        let file = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WEFT_DATA_DIR"]!).appendingPathComponent("keybindings.json")
        try! JSONEncoder().encode([jira.id: [synced]]).write(to: file)
        registry.reloadOverrides()
        expect(registry.action(github.id) != nil && registry.action(jira.id) != nil, "a synced keybindings.json keeps the plugins' commands")
        expect(registry.action(jira.id)?.shortcuts == [synced], "and their shortcuts from the synced file")

        registry.resetShortcuts(for: jira.id)
        expect(registry.action(jira.id)?.shortcuts == [], "a reset command goes back to no shortcut")
        registry.resetOverrides()
        expect(registry.action(github.id) != nil, "Reset All keeps the plugins' commands")

        registry.setPluginActions([])
        expect(registry.actions.count == builtIn && registry.action(github.id) == nil, "a disabled plugin's command goes")

        priorities(registry, file: file)
        openPasswordsKey(registry)
        siteDataKey(registry)

        print("Key bindings: \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func localizedCommandNames() {
        guard let chinese = Bundle(path: CommandLine.arguments[1] + "/zh-Hans.lproj"),
              let english = Bundle(path: CommandLine.arguments[1] + "/en.lproj") else {
            expect(false, "both app language resources exist")
            return
        }
        let command = KeyAction(id: "viewHistory", name: "View History", section: .archive,
                                shortcuts: [Shortcut("y", .command)], triggers: ["history"])
        let translated = command.localized(in: chinese)
        expect(translated.name == "查看历史记录", "the command shows its Chinese title")
        expect(translated.englishName == command.name && translated.triggers == command.triggers, "English searches still find it")
        expect(translated.id == command.id && translated.shortcuts == command.shortcuts, "saved bindings keep working")
        expect(command.localized(in: english) == command, "the English command keeps its original name")
        expect(String(localized: "Go to Tab \(7)", bundle: chinese) == "前往第 7 个标签页", "numbered commands keep their tab number")
    }

    // promise: #905
    /// Open Passwords has ⌥⌘P of its own (#905), and no other built-in command takes that chord.
    @MainActor
    static func openPasswordsKey(_ registry: KeyBindingRegistry) {
        let chord = Shortcut("p", [.command, .option])
        expect(registry.action("openPasswords")?.shortcuts == [chord], "Open Passwords is ⌥⌘P")
        let others = registry.actions.filter { $0.id != "openPasswords" && $0.shortcuts.contains(chord) }.map(\.id)
        expect(others.isEmpty, "no other command is ⌥⌘P: \(others)")
    }

    /// Clear Site Data and Refresh has no key of its own, so it can't clash with a hyper-key setup, and takes
    /// one from Settings ▸ Shortcuts like any other command (Discussion #518).
    @MainActor
    static func siteDataKey(_ registry: KeyBindingRegistry) {
        expect(registry.action("clearSiteData")?.shortcuts == [], "Clear Site Data and Refresh has no default shortcut")
        let chord = Shortcut("r", [.command, .option, .shift])
        registry.setShortcuts([chord], for: "clearSiteData")
        expect(registry.action("clearSiteData")?.shortcuts == [chord], "Clear Site Data and Refresh takes ⌥⇧⌘R when it's set")
        registry.resetShortcuts(for: "clearSiteData")
        expect(registry.action("clearSiteData")?.shortcuts == [], "and goes back to none on reset")
    }

    /// Who gets a shortcut's keys, Weft or the page (#374): today's split until the user picks, a pick
    /// saved on the action's chords in keybindings.json, kept through a synced reload, gone on Reset.
    @MainActor
    static func priorities(_ registry: KeyBindingRegistry, file: URL) {
        expect(registry.priority(of: "closeTab") == .preferWeft && registry.priority(of: "find") == .preferWebsites,
               "reserved shortcuts prefer Weft, the rest websites")
        registry.setPriority(.preferWebsites, for: "closeTab")
        expect(registry.priority(of: "closeTab") == .preferWebsites, "a pick takes")
        expect(registry.isOverridden("closeTab"), "a picked priority can be reset")
        expect(registry.action("closeTab")?.shortcuts == [Shortcut("w", .command)], "picking keeps the keys")
        registry.resetOverrides()
        try! JSONEncoder().encode(KeyBindingOverrides(shortcuts: ["find": [Shortcut("f", .command)]], priorities: ["find": .useBoth]))
            .write(to: file)
        registry.reloadOverrides()
        expect(registry.priority(of: "find") == .useBoth, "a synced keybindings.json brings its priorities")
        registry.resetShortcuts(for: "find")
        expect(registry.priority(of: "find") == .preferWebsites && !registry.isOverridden("find"), "Reset Shortcut to Default resets the priority")
        registry.setPriority(.preferWeft, for: "find")
        registry.setPriority(.preferWebsites, for: "find")
        expect(!registry.isOverridden("find"), "picking the default again leaves nothing to reset")
        registry.resetOverrides()
    }

    @MainActor
    static func recordedShortcuts() {
        let shifted: NSEvent.ModifierFlags = [.command, .shift]
        let digits: [(UInt16, String, String)] = [
            (18, "!", "1"), (19, "@", "2"), (20, "#", "3"), (21, "$", "4"), (23, "%", "5"),
            (22, "^", "6"), (26, "&", "7"), (28, "*", "8"), (25, "(", "9"), (29, ")", "0"),
            (19, "\"", "2"), (21, "¤", "4"),
        ]
        let cases = digits.map { ($0.0, $0.1, shifted, Optional($0.2)) } + [
            (19, "2", .command, "2"), (0, "A", shifted, "a"),
            (33, "{", shifted, "["), (24, "+", shifted, "="),
            (48, "\u{19}", .shift, Shortcut.tab), (0, "a", [], nil),
            (19, "@", .shift, nil),
        ]
        for (code, chars, flags, key) in cases {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                        timestamp: 0, windowNumber: 0, context: nil, characters: chars,
                                        charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
            let shortcut = Shortcut.from(event: event)
            expect(shortcut?.key == key, "record \(chars) with \(flags.rawValue) as \(key ?? "none")")
            guard let shortcut else { continue }
            expect(shortcut.flags == flags, "recording keeps the modifiers")
            expect(shortcut.matches(event), "the recorded shortcut matches its original press")
            let saved = try! JSONEncoder().encode(shortcut)
            expect(try! JSONDecoder().decode(Shortcut.self, from: saved) == shortcut, "the recorded shortcut survives saving")
            if let digit = digits.first(where: { $0.0 == code })?.2, flags.contains(.shift) {
                expect(shortcut.display == "⇧⌘\(digit)", "show the digit alongside Shift and Command")
            }
        }
    }
}
