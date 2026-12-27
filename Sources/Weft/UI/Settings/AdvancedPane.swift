import WeftCEF
import SwiftUI

/// Settings ▸ Advanced: Dia's Advanced pane (Automatically update, Address Bar routing, When
/// quitting) plus Arc's Advanced switches (sound effects, theme data, window dragging, Boosts)
/// and Weft's own (page engine, import and export, local agents). None of them changes how Weft
/// looks, so each is a plain row (name, what it does, control); About closes the pane.
struct AdvancedPane: View {
    let actions: SettingsActions
    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    @Environment(SidebarStore.self) private var store

    var body: some View {
        @Bindable var store = store
        @Bindable var updater = SoftwareUpdater.shared
        let newLittleWindow = KeyBindingRegistry.shared.action("newLittleWindow")?.primary?.display ?? "⌥⌘N"
        SettingsCardPane {
            // Arc's Advanced (Arc 1.172.2, GitHub #372): three cards of switches on coloured tiles, then buttons.
            // Its Shared Quotes switch isn't in Weft (the links it makes are arc.net's).
            SettingsCard {
                SettingsTileRow(String(localized: "Play weft sound effects"), symbol: "speaker.wave.2.fill", tile: .blue, isOn: $store.settings.soundEffects)
                SettingsCardDivider()
                SettingsTileRow(String(localized: "Haptic feedback when reordering tabs"), symbol: "hand.tap.fill", tile: .blue, isOn: $store.settings.hapticFeedbackOnReorder)
            }
            SettingsCard {
                SettingsTileRow(String(localized: "When opening weft, restore windows from previous session"), symbol: "macwindow", tile: .green, isOn: $store.settings.restoreWindows)
                SettingsCardDivider()
                SettingsTileRow(String(localized: "Allow window dragging from the top of webpages"), symbol: "rectangle.topthird.inset.filled", tile: .green, isOn: $store.settings.pageTopWindowDrag)
                SettingsCardDivider()
                SettingsTileRow(String(localized: "Show full URL when Toolbar is enabled"), symbol: "ellipsis.rectangle", tile: .red, isOn: $store.settings.toolbarShowsFullURL)
            }
            .padding(.top, 9)
            SettingsCard {
                SettingsTileRow(String(localized: "Enable Picture in Picture when you leave a video tab"), symbol: "play.square", tile: .purple, isOn: $store.settings.autoPictureInPicture)
                SettingsCardDivider()
                SettingsTileRow(String(localized: "Allow websites to get your theme data"), symbol: "paintpalette.fill", tile: .purple, isOn: $store.settings.shareThemeWithWebsites)
                SettingsCardDivider()
                SettingsTileRow(String(localized: "Enable Boosts on websites you visit"), symbol: "paintbrush.fill", tile: .purple, isOn: $store.settings.boostsEnabled)
            }
            .padding(.top, 9)
            HStack(spacing: 16) {
                Button("More Settings…") { actions.openURL("chrome://settings") }
                ResetTranslatedSitesButton(reset: actions.resetTranslatedSitePrompts)
                Spacer(minLength: 0)
            }
            .padding(.top, 14)

            SettingsHeader("weft").padding(.top, 20)
            SettingsFeatureCard {
                // The switch is Arc's General ▸ "Automatically update my Arc".
                SettingsPlainRow(String(localized: "Updates"),
                                 detail: String(localized: "weft downloads new versions in the background and installs them the next time it opens (General)."),
                                 trailing: { EmptyView() }) {
                    HStack(spacing: 8) {
                        Button("Check for Updates…") { updater.checkForUpdates(nil) }
                            .disabled(!updater.isAvailable)
                        Text(updater.lastCheckSummary).foregroundStyle(.secondary)
                    }
                }
                SettingsCardDivider()
                SettingsPlainRow(String(localized: "Update channel"),
                                 detail: String(localized: "Stable gets official releases. Nightly also gets daily builds when the code changes. Switching back won’t downgrade weft."),
                                 trailing: {
                                     Picker("Update channel", selection: $updater.channel) {
                                         ForEach(UpdateChannel.allCases, id: \.self) { Text($0.title).tag($0) }
                                     }
                                     .labelsHidden().fixedSize()
                                     .disabled(!updater.isAvailable)
                                 }) {
                    // Sparkle never installs an older version: going back to Stable now is a download.
                    if let stable = updater.olderStable, let diskImage = stable.diskImageURL {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Stable is weft \(stable.version). This Mac stays on weft \(Self.version) until Stable passes it, or you can install Stable now.")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button("Download weft \(stable.version)") { actions.openURL(diskImage) }
                        }
                    }
                }
                .onAppear { updater.lookUpStable() }
            }

            // The search engine and its suggestions are in Profiles, where Arc has them.
            SettingsHeader(String(localized: "Command bar")).padding(.top, 20)
            SettingsFeatureCard {
                // GitHub #457, not in Arc: Arc's bar stays neutral, with the site in the pill and a short wash.
                SettingsSwitchRow(String(localized: "Fill the command bar with the site’s color"),
                                  detail: String(localized: "When Tab starts a search on a site, like YouTube or GitHub, the command bar takes that site’s color until you leave the search."),
                                  isOn: $store.settings.commandBarSiteColor) { SettingsArt.commandBarSiteColor }
                SettingsCardDivider()
                // GitHub #307, not in Arc: ⌘T finds tabs in the window's space only.
                SettingsToggleRow(String(localized: "Only this space’s tabs"),
                                  detail: String(localized: "The command bar finds open tabs in the space you’re in, not in all your spaces."),
                                  isOn: $store.settings.commandBarCurrentSpaceOnly)
                    .settingsTextColumn()
            }

            SettingsHeader(String(localized: "Opening and quitting")).padding(.top, 20)
            SettingsFeatureCard {
                // Not in Arc (X DM 7 Nov 2026): Arc opens on the tab in use last.
                SettingsToggleRow(String(localized: "Start on a new tab"),
                                  detail: String(localized: "When weft opens, it starts on a new tab instead of the tab you used last."),
                                  isOn: $store.settings.startOnNewTab)
                SettingsCardDivider()
                // GitHub #231, not in Arc: ⌘Q puts Weft in the menu bar instead of quitting.
                SettingsToggleRow(String(localized: "Keep weft in the menu bar"),
                                  detail: String(localized: "⌘Q closes weft’s windows and pages but leaves it running in the menu bar, so \(newLittleWindow) opens a Little Window at once. Quit it from the menu bar."),
                                  isOn: $store.settings.keepInMenuBar)
            }

            SettingsHeader(String(localized: "Your data")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsPlainRow(String(localized: "Import from another browser"),
                                   detail: importDetail,
                                   trailing: { Button("Import…") { actions.importData() } })
                SettingsCardDivider()
                SettingsPlainRow(String(localized: "Export spaces and pinned tabs"),
                                   detail: String(localized: "Save every space’s favorites, pinned tabs and folders as a bookmarks file that Chrome, Safari, Firefox and other browsers can import."),
                                   trailing: { Button("Export…") { SidebarExport.run(store, in: NSApp.keyWindow) } })
            }

            if RillPagePicker.shared.available {
                SettingsHeader(String(localized: "Screenshots")).padding(.top, 20)
                SettingsFeatureCard {
                    SettingsToggleRow(String(localized: "Select webpage elements with Rill"),
                                      detail: String(localized: "Press Tab during a Rill screenshot. Only the area you click or drag on the current page goes to Rill. Private windows are excluded."),
                                      isOn: Binding(get: { RillPagePicker.shared.enabled }, set: { RillPagePicker.shared.setEnabled($0) })) {
                        if RillPagePicker.shared.failed { Text("Couldn’t connect to Rill. Try turning this on again.") }
                    }
                }
            }

            SettingsHeader(String(localized: "Agents")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsToggleRow(String(localized: "Allow local agents to control weft"),
                                  detail: String(localized: "AI agents on this Mac can read pages and act using your signed-in sessions, through MCP."),
                                  isOn: Binding(get: { MCPServer.shared.enabled }, set: { MCPServer.shared.setEnabled($0) })) {
                    Text(MCPServer.shared.status)
                    if MCPServer.shared.enabled {
                        Text("Last tool: \(MCPServer.shared.lastTool.isEmpty ? String(localized: "None") : MCPServer.shared.lastTool)")
                            .foregroundStyle(.secondary)
                    }
                }
                if MCPServer.shared.enabled {
                    SettingsCardDivider()
                    MCPAgentTiles()
                    SettingsCardDivider()
                    SettingsCardRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Let agents run JavaScript in pages").font(.system(size: 13))
                            Text("A script can read anything a page holds, including passwords weft fills in.")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    } trailing: {
                        Toggle("Let agents run JavaScript in pages", isOn: Binding(
                            get: { MCPServer.shared.allowsScripts }, set: { MCPServer.shared.allowsScripts = $0 }))
                            .toggleStyle(.arcSwitch).labelsHidden()
                    }
                    SettingsCardDivider()
                    SettingsCardRow {
                        Text("Let agents read your history").font(.system(size: 13))
                    } trailing: {
                        Toggle("Let agents read your history", isOn: Binding(
                            get: { MCPServer.shared.allowsHistory }, set: { MCPServer.shared.allowsHistory = $0 }))
                            .toggleStyle(.arcSwitch).labelsHidden()
                    }
                    SettingsCardDivider()
                    // Discussion #862: agents think for seconds between steps.
                    SettingsCardRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Keep an agent on screen for").font(.system(size: 13))
                            Text("How long the agent’s pill, cursor and face stay after its last step, so they don’t come and go while it thinks.")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } trailing: {
                        Picker("Keep an agent on screen for", selection: Binding(
                            get: { MCPServer.shared.linger }, set: { MCPServer.shared.linger = $0 })) {
                            ForEach(MCPAgentPresence.Linger.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    ForEach(MCPServer.shared.agents) { agent in
                        SettingsCardDivider()
                        SettingsCardRow {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(agent.via.isEmpty ? agent.name : String(localized: "\(agent.name) in \(agent.via)")).font(.system(size: 13))
                                Text(agent.allowed ? String(localized: "Allowed") : String(localized: "Not allowed")).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        } trailing: {
                            Button("Forget") { MCPServer.shared.forget(agent) }
                        }
                    }
                }
            }

            SettingsHeader(String(localized: "About")).padding(.top, 20)
            SettingsFeatureCard {
                HStack(spacing: 14) {
                    BrandMark(size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        // A click copies the version with its build and engine, for a bug report (GitHub #461).
                        Button(action: actions.copyVersion) {
                            Text("weft \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .help("Copy the weft version")
                        .editorPointer(.link)
                        Text(EngineVersion.label(chromium: WeftCEFRuntime.chromiumVersion()))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        Text(AppPaths.supportDir.path).font(.system(size: 11)).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
            }
        }
    }

    private var importDetail: String {
        let names = ImportSource.allCases.filter { !$0.kind.takesExportedFile && $0.isAvailable }.map(\.name)
        return names.isEmpty
            ? String(localized: "Bring bookmarks, open tabs, passwords and sign-ins over from Safari.")
            : String(localized: "Bring spaces, tabs, folders, favorites, passwords, sign-ins and extensions over from \(names.joined(separator: ", ")), Safari and more.")
    }
}

/// Chromium's default search engine, the one chrome://settings/searchEngines sets (Arc: Settings ▸
/// Profiles ▸ Default Search Engine, beside "Search Settings"): its built-in engines and whichever is
/// the default. The page adds, edits and removes the rest.
struct SearchEnginePicker: View {
    let store: SidebarStore
    @State private var engines: [ChromiumSearchEngine] = []
    @State private var selected = ""

    var body: some View {
        Picker("Search engine", selection: Binding(get: { selected }, set: pick)) {
            ForEach(engines, id: \.keyword) { Text($0.name).tag($0.keyword) }
        }
        .labelsHidden()
        .fixedSize()
        .onAppear(perform: reload)
    }

    private func reload() {
        let current = SearchEngines.shared.defaultEngine(profilePath: nil, legacy: store.settings.searchEngine)
        var list = SearchEngines.shared.keywords(profilePath: nil).filter(\.isBuiltIn)
        if !list.contains(where: { $0.keyword == current.keyword }) { list.insert(current, at: 0) }
        engines = list
        selected = current.keyword
    }

    private func pick(_ keyword: String) {
        guard let engine = engines.first(where: { $0.keyword == keyword }) else { return }
        SearchEngines.shared.setDefault(engine, store: store)
        selected = keyword
    }
}

/// Arc's "Reset Translated-site Prompts", which says nothing when it is done: the label turns to "Done"
/// for two seconds instead.
private struct ResetTranslatedSitesButton: View {
    let reset: () -> Void
    @State private var done = false

    var body: some View {
        Button(done ? String(localized: "Done") : String(localized: "Reset Translated-site Prompts")) {
            reset()
            done = true
            Task { try? await Task.sleep(for: .seconds(2)); done = false }
        }
        .disabled(done)
    }
}
