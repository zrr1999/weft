import SwiftUI

/// Settings ▸ Tabs. Dia draws this pane as a two-column form of checkboxes, whose titles didn't
/// say what each one did. Weft gives every setting a line saying what it changes, and the ones
/// that change how Weft looks a picture of it, the way Arc's Max pane draws a feature. The address
/// bar picks between onboarding's two layout pictures. Links have a pane of their own, as in Arc.
struct TabsPane: View {
    @Environment(SidebarStore.self) private var store
    @State private var showsKeepActiveSites = false

    var body: some View {
        @Bindable var store = store
        SettingsCardPane {
            // #305: onboarding's "Choose where the address bar goes". Arc keeps it in View ▸ Show Toolbar.
            SettingsHeader(String(localized: "Address bar"))
            SettingsFeatureCard {
                HStack(spacing: 12) {
                    ForEach(AddressBarPlacement.allCases, id: \.self) { placement in
                        AddressBarTile(placement: placement, selection: $store.settings.addressBarPlacement)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
            }
            SettingsFootnote(String(localized: "\(KeyBindingRegistry.shared.action("toggleToolbar")?.primary?.display ?? "⇧⌘D") in any window, or the View menu’s Show Toolbar, switches it too."))
            SettingsFeatureCard {
                // GitHub #344, not in Arc: Arc's address opens its address panel on a click (#663).
                // It applies to the toolbar's address as well (Discord #help, 25 Nov).
                SettingsToggleRow(String(localized: "Edit the address in place"),
                                  detail: String(localized: "Clicking the address, at the top of the sidebar or in the toolbar, lets you edit it right there instead of opening the command bar. \(KeyBindingRegistry.shared.action("editURL")?.primary?.display ?? "⌘L") still opens the command bar."),
                                  isOn: $store.settings.editAddressInPlace)
            }
            .padding(.top, 12)

            // Settings that change how Weft looks carry a picture of the change.
            SettingsHeader(String(localized: "Sidebar")).padding(.top, 20)
            SettingsFeatureCard {
                SettingsSwitchRow(String(localized: "New tabs at the top"),
                                  detail: String(localized: "A new tab goes above your other tabs instead of below them."),
                                  isOn: $store.settings.newTabsAtTop) { SettingsArt.newTabsAtTop }
                SettingsCardDivider()
                SettingsSwitchRow(String(localized: "New Tab button above tabs"),
                                  detail: String(localized: "The + New Tab row sits at the top of the tab list, where you can always reach it."),
                                  isOn: $store.settings.newTabButtonAtTop) { SettingsArt.newTabButtonAtTop }
                SettingsCardDivider()
                // Discussions #637 and SherpaScott on Discord, not in Arc: the sidebar's rows and their titles (TabSize).
                SettingsFeatureRow(String(localized: "Tab height"),
                                   detail: String(localized: "How tall tabs and folders are in the sidebar, from 28 pt to Arc’s 40 pt. Lower fits more of them before the sidebar scrolls."),
                                   picture: { SettingsArt.tabSize(store.settings.tabSize) },
                                   trailing: { SettingsPointsSlider(String(localized: "Tab height"), value: $store.settings.tabHeight,
                                                                    range: TabSize.heightRange, clamp: TabSize.clampedHeight) })
                SettingsCardDivider()
                SettingsFeatureRow(String(localized: "Text size"),
                                   detail: String(localized: "How large the names of tabs and folders are in the sidebar, from 11 pt to Arc’s 14 pt."),
                                   picture: { SettingsArt.tabSize(store.settings.tabSize) },
                                   trailing: { SettingsPointsSlider(String(localized: "Text size"), value: $store.settings.tabTextSize,
                                                                    range: TabSize.textRange, clamp: TabSize.clampedText) })
                SettingsCardDivider()
                // GitHub #971, not in Arc (Dia has it): open folders on cards (SidebarFolderCards).
                SettingsSwitchRow(String(localized: "Open folders on cards"),
                                  detail: String(localized: "An open folder and its tabs sit on a rounded card, as in Dia, so you can see where the folder ends. A folder open inside it gets a card of its own."),
                                  isOn: $store.settings.folderCards) { SettingsArt.folderCards }
                SettingsCardDivider()
                SettingsSwitchRow(String(localized: "Colorful favorite outline"),
                                  detail: String(localized: "The open favorite gets a rim in its logo’s colors instead of a plain one."),
                                  isOn: $store.settings.favoriteLogoOutline) { SettingsArt.favoriteLogoOutline }
                SettingsCardDivider()
                // Not in Arc (SherpaScott on Discord): no space header at the top of the tabs (SpaceHeaderVisibility).
                SettingsSwitchRow(String(localized: "Space header"),
                                  detail: String(localized: "Show the space’s name above your tabs. Off, your tabs start right under your favorites; switch spaces with the icons at the bottom of the sidebar."),
                                  isOn: $store.settings.showSpaceHeader) { SettingsArt.spaceHeaderAnySpaces }
                SettingsCardDivider()
                // Arc's single-space mode ("Hide Space Header" on the space's menu), for people who
                // don't use spaces.
                SettingsSwitchRow(String(localized: "Space header with one space"),
                                  detail: String(localized: "Show the space’s name at the top and its icon at the bottom of the sidebar, even while you have only one space."),
                                  isOn: $store.settings.showSpaceHeaderOnSingleSpace) { SettingsArt.spaceHeader }
                SettingsCardDivider()
                // GitHub #464, not in Arc: the window's layout in a mirror (SidebarSide).
                SettingsSwitchRow(String(localized: "Sidebar on the right"),
                                  detail: String(localized: "The sidebar, with the window’s close, minimize and zoom buttons, sits on the right of the window. Hidden, it slides in from the right edge."),
                                  isOn: Binding(get: { store.settings.sidebarSide == .right },
                                                set: { store.settings.sidebarSide = $0 ? .right : .left })) { SettingsArt.sidebarOnRight }
                SettingsCardDivider()
                // Ideas #366, not in Arc: the space's colours thin over a glass (SidebarGlass).
                SettingsSwitchRow(String(localized: "Translucent sidebar"),
                                  detail: String(localized: "The sidebar and the window around your pages turn to glass, so what’s behind the window shows through, darkened on a dark theme. The floating sidebar lets the page under it show through, and the now-playing player turns to glass with it."),
                                  isOn: $store.settings.translucentSidebar) { SettingsArt.translucentSidebar }
                SettingsCardDivider()
                // Ideas #366, not in Arc: the now-playing cards in the sidebar's colour (NowPlayingTint).
                SettingsSwitchRow(String(localized: "Player in the space’s colour"),
                                  detail: String(localized: "The now-playing player at the bottom of the sidebar takes your space’s colour, like a selected tab, instead of Arc’s white or black. With a translucent sidebar it is glass either way."),
                                  isOn: Binding(get: { store.settings.nowPlayingTint == .theme },
                                                set: { store.settings.nowPlayingTint = $0 ? .theme : .arc })) { SettingsArt.nowPlayingTint }
                SettingsCardDivider()
                // Discussion #761, not in Arc: the island player (NowPlayingStyle), after Yab's.
                SettingsSwitchRow(String(localized: "Player with artwork"),
                                  detail: String(localized: "The now-playing player becomes a slim bar with the artwork, title and artist of what’s playing. Hover it for a progress bar and 15-second skips."),
                                  isOn: Binding(get: { store.settings.nowPlayingStyle == .island },
                                                set: { store.settings.nowPlayingStyle = $0 ? .island : .arc })) { SettingsArt.nowPlayingIsland }
            }

            SettingsHeader(String(localized: "Pages")).padding(.top, 20)
            SettingsFeatureCard {
                // Ideas #366, not in Arc: the room round the pages (PageMargin); Edge to edge is its zero.
                SettingsFeatureRow(String(localized: "Margin"),
                                   detail: String(localized: "How much room is left around your pages, from 1 pt to Arc’s 10 pt. Edge to edge takes it away."),
                                   picture: { SettingsArt.pageMargin(store.settings.pageMargin) },
                                   trailing: { SettingsMarginSlider(margin: $store.settings.pageMargin, enabled: !store.settings.edgeToEdgeContent) })
                SettingsCardDivider()
                SettingsSwitchRow(String(localized: "Edge to edge"),
                                  detail: String(localized: "Pages fill the window, with no margin around them and square corners, unless Rounded corners is on."),
                                  isOn: $store.settings.edgeToEdgeContent) { SettingsArt.edgeToEdge }
                SettingsCardDivider()
                // Ideas #582, not in Arc: edge to edge keeps the round (CardFill.cornerRadius).
                SettingsSwitchRow(String(localized: "Rounded corners"),
                                  detail: String(localized: "Edge to edge, pages keep rounded corners, still with no margin or shadow around them. In a split every page is rounded."),
                                  isOn: $store.settings.edgeToEdgeRoundedCorners,
                                  enabled: store.settings.edgeToEdgeContent) { SettingsArt.edgeToEdgeRounded }
                SettingsCardDivider()
                // Not in Arc (#404): the toolbar floats over the page (ToolbarAutoHide).
                SettingsSwitchRow(String(localized: "Hide the toolbar until you need it"),
                                  detail: String(localized: "The page takes the toolbar’s room. Move the pointer to the top of the page and the toolbar slides in over it."),
                                  isOn: $store.settings.autoHideToolbar,
                                  enabled: store.settings.addressBarPlacement == .toolbar) { SettingsArt.autoHideToolbar }
            }

            SettingsHeader(String(localized: "Tabs and Favorites")).padding(.top, 20)
            SettingsFeatureCard {
                // #154: Arc's favorites, one set per profile.
                SettingsToggleRow(String(localized: "Share Favorites across Spaces"),
                                  detail: String(localized: "Spaces on the same profile show the same Favorites, as in Arc. Turning it on combines their Favorites; turning it off gives each Space its own copy."),
                                  isOn: Binding(get: { store.settings.sharedFavorites }, set: { store.setFavoritesShared($0) }))
                SettingsCardDivider()
                // GitHub #601, not in Arc: Arc's ⇧⌘T switches to the space of the tab closed last.
                SettingsToggleRow(String(localized: "Reopen tabs from this Space only"),
                                  detail: String(localized: "Restore Last Closed Tab (⇧⌘T) brings back the tab you closed last in the Space you’re in, instead of switching to another Space."),
                                  isOn: $store.settings.reopenClosedTabCurrentSpaceOnly)
                SettingsCardDivider()
                // GitHub #1015, not in Arc: Arc's first click from behind another app only brings it forward (PageFirstClick).
                SettingsToggleRow(String(localized: "Switch tabs from behind other apps"),
                                  detail: String(localized: "While another app is in front, one click on a tab in the sidebar brings Weft forward and opens that tab. Off, as in Arc, that click only brings Weft forward and the next one opens the tab."),
                                  isOn: $store.settings.switchTabsFromBehind)
            }

            SettingsHeader(String(localized: "Memory")).padding(.top, 20)
            SettingsFeatureCard {
                // Tab sleeping (GitHub #153): Arc's 4 hours and nothing more unless you ask.
                SettingsToggleRow(String(localized: "Free memory from unused tabs"),
                                  detail: String(localized: "A tab you haven’t used for a while is forced out of memory and reloads when you open it."),
                                  isOn: $store.settings.tabSleepTimerEnabled) {
                    SettingsInlinePicker(label: String(localized: "After"), selection: $store.settings.tabSleepAfter, enabled: store.settings.tabSleepTimerEnabled) {
                        ForEach(TabSleepThreshold.allCases) { Text($0.label).tag($0) }
                    }
                }
                SettingsCardDivider()
                SettingsToggleRow(String(localized: "Free memory when the Mac runs short"),
                                  detail: String(localized: "While macOS is short of memory, the tabs hidden longest are forced out of it, a few at a time."),
                                  isOn: $store.settings.tabSleepOnMemoryPressure)
                SettingsCardDivider()
                // #458: Arc's (and Chrome's) list at arc://settings/performance.
                SettingsPlainRow(String(localized: "Always keep these sites active"), detail: keepActiveDetail) {
                    Button("Sites…") { showsKeepActiveSites = true }
                }
            }
            SettingsFootnote(tabSleepNote)
        }
        .sheet(isPresented: $showsKeepActiveSites) {
            KeepActiveSitesView().environment(store)
        }
    }

    private var keepActiveDetail: String {
        let lead = String(localized: "Tabs on these sites stay in memory and keep running, however long they’re hidden.")
        switch store.settings.keepActiveSites.count {
        case 0: return lead
        case 1: return lead + String(localized: " 1 site listed.")
        case let n: return lead + String(localized: " \(n) sites listed.")
        }
    }

    /// Says which tabs stay in memory, before the user finds out.
    private var tabSleepNote: String {
        let s = store.settings
        var note = String(localized: "Tabs playing sound, recording or holding text you typed stay in memory.")
        if s.tabSleepTimerEnabled, TabSleepPolicy.timer(s.tabSleepAfter).keepsRecentTabs {
            note += s.tabSleepOnMemoryPressure ? String(localized: " So do the 10 tabs you used last, unless the Mac is short of memory.") : String(localized: " So do the 10 tabs you used last.")
        }
        // #458: Chrome's urgent discarding takes kept sites after every other tab; say so where it applies.
        if !s.keepActiveSites.isEmpty, s.tabSleepOnMemoryPressure {
            note += String(localized: " Sites you keep active are the last to go when the Mac is short of memory.")
        }
        return note
    }
}

/// One of the two address bar layouts: onboarding's picture (Dia's TabLayout artwork) with a
/// ring when picked, its name and where that puts the address bar underneath.
private struct AddressBarTile: View {
    let placement: AddressBarPlacement
    @Binding var selection: AddressBarPlacement
    @Environment(\.colorScheme) private var scheme

    private static let width: CGFloat = 150

    var body: some View {
        let selected = selection == placement
        let k = Self.width / 230
        VStack(spacing: 4) {
            LayoutArt(toolbar: placement == .toolbar, selected: selected, dark: scheme == .dark)
                .frame(width: 230, height: 180)
                .scaleEffect(k, anchor: .topLeading)
                .frame(width: 230 * k, height: 180 * k, alignment: .topLeading)
            Text(placement.title).font(.system(size: 13, weight: selected ? .semibold : .regular))
            Text(placement.detail).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { selection = placement } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(placement.title): the address bar \(placement.detail.lowercased())")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selection = placement }
    }
}
