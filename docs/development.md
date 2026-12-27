# Developing Weft

Notes for working on the code. How to send a change is in
[CONTRIBUTING.md](../CONTRIBUTING.md); user-facing docs live in the help centre at
[the weft README](../README.md).

## Build

    scripts/build.sh          # fetches the engine on first run, builds build/weft.app
    scripts/build.sh debug    # debug build
    scripts/run.sh            # build if needed, then open; --rebuild [debug] forces a build
    scripts/dev.sh            # dev loop: debug WeftDev.app, rebuilds + relaunches on save (~4 s)
    scripts/dev.sh --once     # build and launch WeftDev.app once, logs in this terminal

`mise tasks` lists all of the tasks below with what each does (defined in
[mise.toml](../mise.toml), one task per script). `mise run build debug` runs
`scripts/build.sh debug`, and `mise run check` validates `mise.toml` and runs the `prek`
hook gates. CI calls the scripts and `mise` tasks directly, and so can you.

Requirements: macOS 14+ on Apple silicon, Xcode 16+, about 1 GB of disk for the engine and the
build products. The macOS app runs natively on Apple silicon.

Weft runs on Chrome's own framework with a thin layer of Weft's code built into it: the engine
([chromium-engine.md](chromium-engine.md)). `scripts/fetch-engine.sh` reads the published framework pin from
`engine/chromium/RELEASE` and downloads the framework into `vendor/engine` (not committed).
`scripts/build-chromium.sh` uses [the source pin](release.md#the-chromium-engine) to build it (~45 GB, 2–4 h) with the layer and the
Weft and ungoogled-chromium patches in `engine/chromium`. `apply.sh` rebuilds each affected file from
Chrome's original copy, so it can also run on a previously patched tree.
`WEFT_ENGINE_OUT=<out dir> scripts/build.sh` builds the app on such a local build. `scripts/check-engine-update.sh`
says when the engine lacks a security fix Chrome stable has shipped (each CVE in Chrome's release posts, traced
through Chromium's commits) or stable is newer; a release needs every fix.

The Swift module `WeftCEF` exposes the Chromium bridge in `Weft Framework.framework`.
The packaged helpers, bridge symbols and Keychain service must match the selected Weft engine.

The main-thread callbacks in [WeftCEF.apinotes](../Sources/WeftCEF/include/WeftCEF.apinotes)
import into Swift as `@MainActor`. Clang finds the notes next to the module map. When a block
signature changes in the shared `WeftCEF.h`, update the matching selector and parameter there,
rebuild the engine and run `python3 -I Tests/test_macos_architecture.py` for both sets of names.

## Interface localization

Edit the Apple String Catalogs in Xcode. Mac, iPhone, the widget and the share extension
use `resources/Localizable.xcstrings`. The Mac’s bundled plugins use
`resources/LiveFolderPlugins.xcstrings`. Each app has its own `InfoPlist.xcstrings`
for system prompts. Siri phrases belong in `iOS/Weft/Resources/AppShortcuts.xcstrings`.

Write complete English source messages and supply reviewed Simplified Chinese in the same
change. Use SwiftUI localizable literals, `String(localized:)` for native control labels,
and the catalog’s **Vary by Plural** for counts. Interpolate the count as a number.
Keep command IDs, user-entered names and website content separate from interface text.
Xcode extracts Swift literals. Keep Mac-only and dynamically looked-up entries in the
shared catalog marked **Manually Managed** so an iOS build can’t mark them stale.
To import keys emitted by the Mac build, run the native catalog sync from the repository root.

```sh
WEFT_LOCALIZATION_DIR="$PWD/build/mac-strings" scripts/build.sh debug
find build/mac-strings -name '*.stringsdata' -exec xcrun xcstringstool sync \
  resources/Localizable.xcstrings --skip-marking-strings-stale --stringsdata {} +
```

Run `python3 -I scripts/check-localization.py` to check translations and format arguments.
Both Apple builds also check the compiler’s extracted keys and the resources in each product.
On Mac, `scripts/scenario.sh simplified-chinese` exercises the Chinese interface and keyboard
shortcuts. `scripts/scenario.sh simplified-chinese-expanded` checks the command with Xcode’s
double-length pseudolanguage. The iPhone UI tests cover onboarding and Settings. Apple’s
[String Catalog guide](https://developer.apple.com/documentation/xcode/localizing-and-varying-text-with-a-string-catalog)
describes the editor and plural variations.

## Layout

- `Sources/Weft` — the app: `App` (delegate, key bindings), `Services` (sidebar store,
  persistence, import, updates, extensions, live folders), `UI` (sidebar, command bar, split
  view, windows, settings, onboarding)
- `Sources/WeftCEF` — Swift's interface to the Chromium framework and its AppKit shim
- `engine/chromium` — the engine's layer, Chrome hooks, patches and branding
- `Sources/Weft/Services/WebKit` — the WebKit page that DRM services open in
  ([protected-media.md](protected-media.md))
- `iOS/` — the iPhone app (UIKit on WebKit, matching Arc Search), its widgets, share
  extension and UI tests; [ios.md](ios.md) has its layout and `scripts/ios.sh`
- `Packages/WeftCore` — models and decisions with no AppKit or Chromium (the sidebar model,
  settings and the other data-folder files, Air Traffic Control, live folder data, key chords,
  space themes, Arc theme import, the favorites grid), visible in every `Sources/Weft` file.
  The layer rules are in [AGENTS.md](../AGENTS.md)
- `Tests/` — the harnesses that compile production files against fakes, and the smoke test
- `resources/` — app icon, brand PNGs, the ad and tracker blocklist with its licence notices
- `scripts/` — build, release, Chromium and test tooling; `scripts/clips` records release clips
- `docs/arc-reverse-engineering.md` — what was learned from Arc and how
- `docs/release.md` — signing, notarization and the release workflow
- `vendor/engine` — the engine (fetched, not committed)

Data lives in `~/Library/Application Support/Weft`: the sidebar and archive as JSON,
`keybindings.json`, each tab's back and forward list in `PageHistory/`, cached favicons, the logs
and a Chromium profile folder. Delete it to
start over.

Settings ▸ General ▸ Sync keeps `sidebar.json`, `settings.json` (minus each Mac's own fields,
`AppSettings.forSync`) and `keybindings.json` the same on the user's Macs, through iCloud
(`Documents/Weft` in the app's iCloud Documents container; docs/release.md says how the signed
build gets the entitlement) or through a folder a file provider syncs: `SettingsSyncService`
writes them with a `manifest.json` into a `Weft` folder there and applies a newer bundle another
Mac wrote (`SettingsSync` in WeftCore decides). A file still downloading is waited for; files
from different writes (hashes that don't match the manifest, #378) are waited for one to two
minutes (`SyncMixWait`), then the Mac writes a whole bundle again; a file the manifest names that
is gone with no placeholder is put right the same way, after one minute on the Mac that wrote the
manifest and ten on another. A Mac that hasn't synced in the folder yet never writes over another
Mac's bundle: it waits for that Mac, then asks. A newer Weft's bundle is never written over. Each
bundle's manifest names the bundles its Mac had written or applied, newest first (`parentIDs`); a
Mac that has one of them (`sync-history.json`, the last eight written or applied, `SyncHistory`)
merges the bundle with what changed here since the newest it has (`SidebarMerge` in WeftCore: a tab closed on either Mac stays
closed, a tab opened on either is on both, an item both changed takes the other Mac's) and writes
the merge back. A bundle from an older Weft, or from one too far back, is applied whole. Existing Easels files stay in place. When a Mac
updates an existing bundle, it carries the board index and adds one snapshot ID to its ancestry. An offline
older Mac can then merge edits from any sidebar snapshot it saw. The next write by a board-capable Mac
replaces that ancestry with its own. Fresh exports contain only the sidebar, settings, shortcuts and their manifest.

The iPhone pins into a Space without writing the bundle: each phone keeps its own `phone-pins-<device>.json` in the
folder, requests to pin or unpin (`PhonePins` in WeftCore, #829). A Mac whose sidebar holds the folder's latest carries
out the requests it hasn't handled at each look (`PhonePins.plan`, `SidebarStore.applyPhonePins`), remembers them in
`sync.json` and lists them in its next manifest (`phonePins`), written at once when the folder's manifest doesn't list
them yet. A pinned tab takes the request's id, so two Macs that carry out the same request make one tab.
`weft://debug?sync=<label>` logs what the last look found. `sync.json` in the data
folder holds the location, the last bundle written or applied and the phone requests handled. To try it on one Mac, run a second instance on another
`WEFT_DATA_DIR` with `WEFT_SYNC_DEVICE=<name>` (a Mac is known in the folder by a hash of its
hardware UUID and the macOS user, which two instances run by one user share; two users of one Mac are two Macs);
`WEFT_SYNC_ICLOUD_DIR=<folder>` makes both treat that folder as the iCloud container.

`weft.log` is Weft's own log: each tab's page opening, showing, loading, failing to load (with
the net error and the extension that set the proxy) and closing, and three seconds after a tab
comes on screen and its page has loaded, what the page holds (`blank`, `visibility`, element
and body child counts, `painted` for a first contentful paint, `frameRate` for the animation
frames it got in half a second, `video` for the first video's dropped/total frames) and where Weft put it (view size, `window=covered` when another
window hides it, `display=` the refresh rate of the display it is on). A visible page with
`frameRate=0` was never asked to draw; frames without `painted` never reached the screen. `chromium.log` holds Chromium's warnings,
failed page loads and crashed renderers. Each launch keeps the last one's as `*.previous.log`.
Logs name sites by host only. Help ▸ Export Diagnostics… zips both with the GPU report,
the displays and their refresh rates, whether Stage Manager is on, the on-screen pages' state, settings, extensions and the last week's crash reports, with
addresses cut to their host; `weft://debug?exportDiagnostics=<path>` does the same without
the save panel.

## Tests

    scripts/test.sh                  # everything below except the smoke test, in seconds
    scripts/test.sh core             # only Packages/WeftCore
    scripts/test-folder-glyph.sh      # folder emblems: layer projection, colors and Retina resolution
    Tests/smoke-launch.sh            # launches build/weft.app three times, about 30 s
    scripts/scenario.sh all          # user journeys in build/weft.app, about 6 minutes
    scripts/scenario.sh sleep-tabs   # one of them (Tests/Scenarios/<name>.scenario)
    python3 -I scripts/pr-scenarios.py --base origin/main   # changed scenarios and source associations
    scripts/coverage.py              # line coverage, and the changed-lines gate against origin/main
    scripts/coverage.py --base <ref> # the same against another base (CI passes the PR's)
    scripts/fuzz.sh                  # mutated importer fixtures under AddressSanitizer
    scripts/property.sh              # shipped-bug properties; WEFT_PROPERTY_ROUNDS for an overnight run
    scripts/mutate.py [word]         # mutation testing of the pure code, about an hour; a word limits it

[testing.md](testing.md) has the rules, the layers, the gates and how to write a scenario.

Repository checks (`All Required Checks Passed (Static Checks)`) run on Linux for pull requests, merge groups and pushes
to main. They run `mise run check` (`prek`), lint workflows with `jdx/arbitre`, check source
rules and the harness list, and verify the shipped-test lock. The Apple jobs (`All Required Checks Passed (Tests)`) run
the coverage gates, build the macOS arm64 app and iPhone simulator app, and run the smoke
test and required scenarios against the bundled framework. Documentation-only changes skip
the Apple jobs cleanly on pull requests and pushes while still reporting `All Required Checks Passed (Tests)`. The merge
queue tests the combined tree.

A harness that needs WeftCore sources `scripts/harness-weftcore.sh` and puts `"${WEFTCORE[@]}"` on
its `swiftc` line instead of WeftCore's files. WeftCore is then built once as a library, with the
harness's `WEFT_TEST_SWIFTC_FLAGS`, and kept in `build/harness-weftcore/` until its sources, those
flags or the compiler change. Compiling WeftCore's 370 files inside each harness took most of CI's
time, on one core.

- `Packages/WeftCore` (`swift test --package-path Packages/WeftCore`): a package of its own, so
  its tests build without the engine. Code that decides something without a window or a
  page belongs here, with a test: a layout rule, a mapping from Arc's or Chromium's files,
  a policy. Expected values for anything copied from Arc come from Arc's measurements in
  `docs/arc-reverse-engineering.md`; fixtures hold Arc's own JSON, trimmed to what is read.
  `Fixtures/Model` holds data-folder files, current and older shapes, each with what Weft
  saved after loading it (recorded before the model moved here, #51).
- `Tests/test-browser-manager.sh`, `scripts/test-floating-sidebar.sh`,
  `scripts/test-extension-popup-candidate.sh`, `scripts/test-extension-state.sh`: compile a
  few production files with `swiftc` against fakes (`Tests/BrowserManagerSupport` stands in
  for WeftCEF and the rest of the app). When the manager calls something new from the app, add
  a stub to `AppServices.swift`.
- `scripts/test-site-icons.sh`: `SiteIconLoader` and `FaviconCache` against an HTTP server on
  127.0.0.1: a site that never answers, a dropped connection, redirects, the candidate limit, an
  icon that claims 20000 px, and a PDF served as an icon.
- `scripts/test-store.sh`: the real `SidebarStore`, `AppComposition` and importers on a
  `ManualScheduler`, against the made-up Arc and Chromium profiles in `Tests/Fixtures`.
- `scripts/test-tidy-downloads.sh`: `TidyDownloadsService` and `TidyDownloadFiles` on real files
  with a fake model: renames, Revert, and a newer download at the same path while a rename or
  undo is waiting. No Chromium or windows.
- `scripts/test-tidy-tabs.sh`: Tidy Tabs' service on the real `SidebarStore` with a scripted
  model: the broom's minimum run, cancellation when the setting goes off or the space goes away,
  a failed run hiding Tidy like Arc's, undo. `scripts/test-tidy-tabs-model.sh` checks the
  on-device adapter's context fitting; `--real` also asks the Mac's own model (needs Apple
  Intelligence) and prints its groups.
- `scripts/test-tidy-titles.sh`: Tidy Tab Titles' service on the real `SidebarStore` with a
  scripted model and a manual clock: the pin's own window measures the name, a manual rename or a
  new home wins over a late answer, and turning the setting or the model off cancels.
  `scripts/test-tidy-title-layout.sh` checks the row's title width and font and the rename sweep's
  cleanup. `scripts/test-tidy-titles-model.sh` checks Arc's answer schema; `--real` also asks the
  Mac's own model (needs Apple Intelligence) for 18 sample titles and prints the names a 230 pt row
  would pick.
- `scripts/test-filter-group-card.sh`: opens and closes a filter group using its accessibility button and checks the visible rows and selected count. The harness accepts the standard coverage flags.
- `scripts/test-dns-provider-menu.sh`: hosts the DNS over HTTPS popup in AppKit and checks
  the selection binding, provider endpoint tooltips and managed (disabled) state. Runs from
  `scripts/test.sh` and accepts `WEFT_TEST_SWIFTC_FLAGS` and `WEFT_TEST_KEEP` for coverage.
- `scripts/test-policies.sh`: the decisions pulled out of the window controllers
  (`ExtensionLaunch`, `DevToolsToggle`, `FeatureFlags`).
- `scripts/test-skipped-list.sh`: the import window's skipped list (`SkippedList`) off screen: 8,500
  rows open in under 2 s, built as they scroll in, and the list is as tall as its rows up to 280 pt.
- `scripts/test-content-blocker.sh`: the engine's ad and tracker matching
  (`Sources/WeftCEF/WeftContentBlocker.h`) on Weft's own list, through a C shim: sites' own hosts
  stay first party, and what a site needs to load isn't on the list (Reddit, #586).
- `scripts/test-webkit-stores.sh`: `WebKitStores` in a process where nothing has started WebKit
  yet, as at launch: a deleted profile's WebKit data goes without crashing.
- `scripts/test-folder-glyph.sh`: the standalone folder component's real AppKit layers and image
  pixels: emblems follow the front panel's perspective, keep their colors and proportions, and
  update at 1x/Retina. No Chromium download or visible window; coverage uses the same harness as `scripts/test.sh`.
- `scripts/test-window-content-grabber.sh`: the page-top grabber on AppKit windows:
  clicks reach the page immediately, non-arrow cursors keep the gesture, native resize edges and rounded corners stay free,
  a child page's drag starts in its browser window's coordinates, and the page stays outside WindowServer's native drag region.
- `scripts/test-link-summary-share.sh`: 5-Second Previews' Copy as Image (`LinkSummaryShareImage`)
  against Arc's own copy of a card: size at 3x, the picture's inset, the dashed line's pattern and place,
  the footer colour.
- `scripts/test-mobile-popup.sh`: the iPhone app's popups (`WebPage`'s `createWebViewWith` callback and
  `TabStore` against stand-ins, no WebKit or simulator): a popup keeps WebKit's request (POST body included)
  and takes its source's privacy, closing it returns to its opener, private openers stay only while their
  popup is in front, and a closed opener's page is let go.
- `scripts/test-link-summary-panel.sh`: 5-Second Previews' card window (`LinkSummaryPanel`) off screen with
  a stub service: the loading card, the answer growing in under the link, the small card above its link, closing.
- Ask on Page (⌘F's find-or-ask card), four harnesses:
  `scripts/test-ask-on-page-service.sh` runs `AskOnPageService`, the card's controller and the find panel's
  Use Selection path on a `ManualScheduler` with a scripted model (streaming at ten updates a second, follow-ups
  as turns, an echoed request asked again, overflow and failures); `scripts/test-ask-on-page-lifecycle.sh` the
  same service on the real `SidebarStore` (Max switches, profiles, availability); `scripts/test-ask-on-page-content.sh`
  the page-text and quote scripts in a real WKWebView on `Tests/Fixtures/AskOnPage`; `scripts/test-ask-on-page-quotes.sh`
  the quote script on a scripted DOM in Node, and the Chromium bridge's isolated-world evaluation.
- `scripts/test-link-summary-service.sh`: 5-Second Previews' fetch and model lifecycle (`LinkSummaryFetch`,
  `LinkSummaryService`) on a manual clock: every redirect hop checked before it's requested (no hosts on the Mac
  or the local network), the byte and time limits, cancellation dropping late answers, the context-overflow retry,
  caches kept apart by profile, search and language.
- `scripts/test-link-summary-hooks.sh`: turning 5-Second Previews off, or Apple Intelligence becoming unavailable,
  stops the card and the work behind it.
- `scripts/test-link-summary-image.sh`: the card's picture over a local server: images only, at most 4 MB, every
  redirect checked, nothing kept and no cookies sent.
- `scripts/test-emoji-label.sh`: a space's emoji label in the dock and the space header, drawn
  clipped to its frame and with the cell's text cut at the baseline, as macOS 27 draws it: `EmojiLabel`
  shows the emoji's whole picture, in the same place (#399).
- `scripts/test-pip-corners.sh`: the Picture in Picture hover controls in a transparent window like the
  overlay, read back through the window server: shown, the dark layer stays inside the window's 6 pt
  corners at every size class (#463).
- `scripts/test-pip-overlay.sh`: the Picture in Picture overlay window and view over a stand-in for
  Chromium's window (transparent and click-through), handed trackpad events made as the window server
  makes them: a pinch resizes it also after the fingers rest first, and also when its magnify events
  come through the app's event monitors rather than the view (#573).
- `scripts/test-theme-noise.sh`: the theme's grain over the main window (`ThemeNoiseView`) is a pattern
  Core Animation tiles, with no window-sized backing store, and shows the grain the drawn view did at 1x and 2x.
- `scripts/test-music-notes.sh`: the production note sprites over fixed white and black backgrounds
  at 1x and 2x, checking light-theme contrast and the dark-theme tint without Chromium or a visible window.
- `scripts/test-live-folder-plugins.sh`: the real `WeftPluginHost` (sandboxed JavaScriptCore) and
  the bundled GitHub, GitLab and Jira providers in `resources/live-folder-plugins`, through
  `LiveFolderPluginProcess` with made-up session responses: permissions, timeouts, and each
  provider's parsing and sign-in cases (`Tests/LiveFolderProviderTests.swift`).
- `scripts/test-key-bindings.sh`: `KeyBindingRegistry`'s command list on a `keybindings.json` of its
  own: the live folder plugins' commands after New Folder, and shortcuts kept through a synced file,
  a reset and Reset All.
- `scripts/test-sidebar-creation-menu.sh`: the sidebar + menu's real window and view off screen:
  rows and keys, clicks on enabled and disabled rows, Arc's open and close timings, and the +
  turning into an × on its spring.
- `scripts/test-back-forward-menu.sh`: Back and Forward's history menu (#416) off screen: rows,
  keys, clicks, titles cut where Arc cuts them, the window growing from its tail, a click on the
  button closing it, and the button's hold (⌃-click stays a plain click).
- `scripts/test-capture-overlay.sh` exercises standalone Capture and Rill's selection-only
  path with off-screen AppKit windows and synthetic browser replies. `scripts/test-rill-capture.sh`
  exercises framing, identity refusal, timeout, cancellation and a single result on a private socket.
  Only `com.zrr1999.weft` without a `WEFT_DATA_DIR` override can opt into `capture.sock` in
  Advanced. The local, development and engine test bundles cannot inherit that preference.
  Both applications check the user, kernel audit token, signing team and peer identifier
  (`dev.zrr.Rill` on the Rill side and `com.zrr1999.weft` on the weft side). A v1 `pickVisible`
  message uses a four-byte big-endian length and up to 1,024 bytes of JSON. A `prepare` request
  names a window and a fresh UUID. Only after `ready` and a matching `begin` does weft take the
  page image. One `result` header carries the length of the following PNG (32 MiB encoded,
  128 MiB RGBA, 16,384 pixels per side). Cancellation or disconnect discards the reservation.
- `scripts/test-capture-editor.sh` drives the screenshot editor in an off-screen window.
  It checks the exported pixels, undo and redo, text wrapping, resizing, multi-selection,
  and pasting images between editors through a private pasteboard.
- `scripts/test-perf.sh`: the performance recorder on a real main run loop: injected stalls,
  hang files with a `sample` stack, the session marker, ownership, the recording switch
  ([performance.md](performance.md)).
- `MODES=procs scripts/perf/bench.sh` takes process memory snapshots.
  [speed.md](speed.md#measuring) describes the CPU Simulation policy and archived timing results.
- `python3 Tests/test_engine_download.py`: offline checks for direct downloads, API fallback,
  checksum and metadata failures, and custom URLs; included in `scripts/test.sh`.
- `scripts/lint.py`: Weft's own rules (testing.md), checked by `scripts/test.sh`.
- `Tests/smoke-launch.sh [app]`: starts the app on a throwaway data folder with no pages,
  with a page opened, then with it restored, and quits it like ⌘Q after a settings write.
  It fails on a crash, a hang, an error exit or a new crash report, which is how a `CHECK`
  inside Chromium shows up. Its own data folder lets it run next to your daily Weft.

What none of these see: compositing (the sidebar blur), fullscreen spaces, and how real sites
behave. Check those by hand, and say how in the PR.

Scenario hooks for a command file (`weft://debug?…`): `checkStore=1` logs a fault per broken
sidebar link, `pageJS=<js>` runs script in the focused page, `installExtension=<folder>` and
`removeExtension=<id>`, `extensionAction=<id>`, `sidePanelJS=<js>` (the value in the extension side panel's
page, to weft.log), `fullscreen=1|0`, `appActive=1|0` (the sidebar drawn as if
Weft were in front or behind, e.g. the download bin's dimming), `windowSize=1280x800`,
`snapshot=<ViewClass[,n]>&out=<png>`, `sleepTabs=<seconds>` (the 10 tabs used last too), `memoryPressure=warning|critical` (one
memory-pressure sweep at that level, if Settings ▸ Tabs has it on), `sleep=1` (what the Mac going to
sleep does: notes Chromium's audio service), `wake=1` (what waking the Mac does: the now-playing cards
re-read their tabs' sound, a tab-sleeping pass runs and weft.log says whether the audio service lived), `stall=<ms>` (blocks the main
thread), `perfReport=<path>` (the recorder's perf.json now), `systemAppearance=light|dark|system`
(the appearance Auto space themes follow, without changing the Mac's), `themeEditor=1` (Edit
Theme Color… for the focused space), `toolbar=out|in|sample|focus|blur|at:<x>,<y>|<label>` (the floating toolbar of Settings ▸ Tabs ▸ "Hide the toolbar until you need it": put it out or in, look at the pointer once, put the keyboard focus on its first button as Tab does with Full Keyboard Access or take it away, or say what a pointer at that point from the window's top left is to it, then log `toolbar <command>: floats=… out=… inset=… page=… hangs=… focus=…`; `littleToolbar=` takes the same for a Little Window's or Peek's bar, and `away` for one pointer sample off its bar), `findBar=<label>` (whether the find bar shows and how far its panel is from the focused page's top and trailing edges: `findBar <label>: visible=… top=… trailing=… size=…`), `littleFind=<label>` (the newest Little Window's or Peek's own find bar, #577: `little find <label>: visible=… top=… trailing=… child=… focused=… count=… active=… query=…`; `littleFindQuery=<text>` types into it, `key=…&target=littleFind` sends it a key), `littleRow=<text in an address>&typed=<text>` (the newest Little Window's ⌘L bar types `typed`, logs the row for that page, `little row <text>: kind=history|tab|archived trailing=…`, and picks it, #599), `littleKey=<n>` (the nth Little Window, oldest first, picked as Mission Control or App Exposé picks one: brought forward, made key, its page focused, #581), `littleOrder=<label>` (Weft's browser and Little Windows front to back as the window server has them: `little order <label>: little1 little0 main0`), `littleActivation=<label>` (whether the newest Little Window is a non-activating panel, its style and AppKit's own flag, and the kind of Space it is on: `little activation <label>: nonactivating=0 prevents=0 space=desktop`, #581), `appActivated=1` (AppKit's didBecomeActive, as when Weft comes forward; a background copy is refused the real thing), `sidebarShown=<label>` (whether the window shows its sidebar,
and the View menu's Hide/Show Sidebar row: its title and the key it answers to, an App Shortcut's
when one names it), `sidebarDensity=arc|compact` (0.1.60's "Compact tabs" switch: Tab height at Arc's 40 or 32, Discussions #637), `tabHeight=<pt>` and `tabTextSize=<pt>` (Settings ▸ Tabs ▸ Tab height / Text size moved there), `showSpaceHeader=on|off` (Settings ▸ Tabs ▸ "Space header" switched), `spaceHeader=<label>` (`space header <label>: header=shown|hidden icons=<n>`, the shown list's header and the dock's space icons), `folderCardsOn=1|0` (Settings ▸ Tabs ▸ "Open folders on cards" switched, #971), `folderCards=<label>` (the cards behind open folders in the shown list: `folder cards <label>: <folder> L<level> x,y wxh | … rows: <row>+<inset>, …`), `sidebarRowMetrics=<label>` (two tabs one under the other in the shown list and its first favorite tile as drawn: `sidebar rows <label>: row=… pitch=… corner=… tile=<w>x<h> text=<title pt>`), `relaunch=1`, `quit=1`, and `nowPlaying=state|toggle|next|previous|pip|dismiss` (the sidebar player's
newest card, then a `Weft nowPlaying[<label>] <host> playing=… prev=… next=… video=… pip=…` line per card
on stdout; `&label=` tells checks apart).

## Running a test instance

`scripts/dev.sh` builds a separate `WeftDev.app`, including Sparkle, without a production
update feed or URL registrations. The script runs it on `build/dev-data` (set `WEFT_DATA_DIR`
for another profile); opened directly from Finder, WeftDev uses `~/Library/Application
Support/WeftDev`, never the installed Weft's profile. Ad-hoc development builds use a mock
encryption key for fresh profiles; use test data and do not copy a daily browser profile
or real credentials into them.

The dev bundle records the engine download URL and Sparkle version. Changing either pin refreshes
the bundled frameworks, including a new build of the same Chromium version. A local framework
selected with `WEFT_ENGINE_OUT` is copied on each rebuild.
Compilation happens before the running dev instance stops; bundle replacement happens
only after it has quit. Quit any separately launched WeftDev before starting another dev
script, so it cannot overwrite a framework still in use.

Weft is single-instance and the installed copy receives every `weft://` URL, so test a
build next to your daily Weft with its own data folder and a command file:

    WEFT_DATA_DIR=/tmp/weft-test WEFT_COMMAND_FILE=/tmp/weft-test.cmd build/weft.app/Contents/MacOS/Weft &
    echo "weft://action/newTab" >> /tmp/weft-test.cmd

Every line appended to `WEFT_COMMAND_FILE` is handled like a `weft://` URL, including the
scripting hosts below.

To measure smoothness, add `WEFT_HITCH_LOG=/tmp/weft-hitch.log`: every main-thread stall of
8 ms or more is logged (`<seconds> stall <ms>`), with each command-file line as a
`mark` between them. The main thread is also Chromium's browser UI thread, so a stall
there delays input and scrolling too. Compare builds by running the same command
script against each.

`WEFT_TEST_BACKGROUND=1` keeps a test instance behind whatever you are using: its windows
open at the back and it ignores every request to activate (Chromium's included). Launch it
with `open -g -n --env …` so macOS doesn't bring it forward either. Two command-file hooks
drive the sidebar without touching the pointer: `weft://debug?swipe=-14,22` plays a space
swipe (22 trackpad samples of 14 pt) and `weft://debug?scroll=30,30,150,700` scrolls the
scroll view at x 150, y 700 of the window (from its top left) 30 pt a frame for 30 frames.
Measure them with `sample <pid> 6 1` and compare the main thread's busy time between builds.

`WEFT_TEST_SCREEN=<display>` opens every window of a test instance on that display instead of
the one you are using: `left`, `right`, `main` (the menu bar's) or a display's name as System
Settings ▸ Displays shows it (part of it is enough when only one display matches). Export it in
`~/.zshenv` and every launcher that runs the binary directly passes it on (`scenario.sh`,
`smoke-launch.sh`, `dev.sh`), so test copies started by agents stay on
one screen. Saved window frames keep their place relative to their display; `clip.sh` ignores it.
Unset, or naming no connected display, windows open as usual.

Tidy Tabs needs Apple Intelligence. `WEFT_TIDY_FAKE_MODEL=1` stands in a model that groups by
site (after a 1.6 s pause), so a test instance on any Mac shows the button, the squiggle and the
groups, Tidy Tab Titles names a pinned tab after its title's first part and Tidy Downloads tidies a
download's file name by hand; `WEFT_TIDY_FAKE_MODEL=off` (or `preparing`, `ineligible`, `not-offered`) shows Settings ▸ Max as a Mac
without Apple Intelligence would. `weft://debug?tidy=1` runs Tidy on the window's space without
hovering the divider, `weft://debug?undoTidy=1` is ⌘Z's undo and `weft://debug?settingsPane=max`
opens Settings on a pane.

Opening ⌘T with Instant Links on prewarms a model session, kept until the next Instant Links run. Instant Links (#407) uses the same test model: its plan is `InstantLinks.plainPlan`, the phrase as
one search, after the 1.6 s pause. `WEFT_INSTANT_LINKS_SEARCH=<url with {searchTerms}>` loads that page in the hidden
search page and reads it with Google's script, as if it were Google (`Tests/Fixtures/Pages/instant-links.html` is
shaped like Google's results). `WEFT_INSTANT_LINKS_FAIL=1` makes the model and the fallback both give no plan,
so the row shows its error, and `WEFT_INSTANT_LINKS_MODEL_FAIL=1` makes the test model throw, so the fallback runs.
While a scenario runs, `weft://debug?instantLinksFail=none|plan|model` changes both,
`weft://debug?instantLinksSetting=on|off` is Settings ▸ Max ▸ Instant Links and `weft://debug?instantLinksDismiss=1` is
the error row's ✕. `weft://debug?instantLinks=<label>` logs the row and the last run: rows, status, current (the
selected-row fill), plan (format/searches/counts), opened, fellback, and Today's and Pinned's items in order (a page's
`result=` number, `+` between a split's panes, `"title"{…}` for a folder, `*` on the selected tab).
`weft://debug?key=` now sends the key to the ⌘T bar's panel while it is open, so a scenario can press Shift-Return.

`weft://debug?dragEnd=<text>` ends a drag of the window's tab whose URL holds the text, let go
with nothing taking it, the way a drag out of the sidebar ends: outside every Weft window it opens
in a new Blank Window (`&at=x,y` picks the point, from the screen's top left).
`weft://debug?blankMoveTo=<n>` picks the nth space in the Blank Window's "Move to…".
`weft://debug?browserWindows=<label>` logs each browser window's kind (normal, blank, incognito),
space, tabs, open tab and frame; weft.log gets the kinds and counts only.

`weft://debug?menuAt=315,24` opens the menu a click at that window point would open (the
developer-mode ⌄ here), and `&button=right` the context menu, a tab row's for instance.
`&target=little` aims at the newest Little Window instead (its profile chip, for one).
Posted mouse events don't reach Weft's views and the rows have no AX menu action, so this is
the way to check a menu without the pointer. The menu shows up on screen. While it's open,
it is an AXMenu child of the app: each item's `AXMenuItemCmdChar`, `AXMenuItemCmdModifiers`
and `AXMenuItemMarkChar` give its shortcut and checkmark, and AXCancel closes it (a posted
Esc doesn't). The first menu after a launch can close before AX sees it, so open it again.
`weft://debug?spaceMenu=<label>` logs the rows of the open space's header menu without showing
it (`&window=incognito` for the newest incognito window's). Use `&shortcut=<name>` for another
space's context menu. `weft://debug?dropOnSpaceName=1&shortcut=<name>` drops the open tab
on that shortcut without a drag session. Use `dragAt=x,y&by=dx,dy` on a segment to
reorder spaces. `spaceFooter=<label>` reports the shelf action, number of stashed tabs,
visible favicons and context menu. Its second line reports the number of dashed rows,
whether the popover or picker is open, and how many rows show a checkbox. Click the
empty tray to enter the picker, then click rows to toggle their membership in the stash.
Escape or Return ends selection. A favicon or list title visits the original tab. The arrow
moves it to the current space or releases its reference when already there. Add `&run=<title>`
to choose a menu item, including a Move to destination after `pickedMenu=<n>`. Add
`&drop=<zero-based row>` to drop a listed tab and its selection on the shelf without a drag
session. In the popover, `&hoverAction=<row>` highlights a row's action. From the tray or
the popover, `&lift=<row>` centers the AppKit drag image on a simulated pointer over the
sidebar. `&land=cancel` restores the panel. `&land=here` exercises a drop on the current
space. Both row indices start at zero.

The sidebar's tab list, space pager, favorites, space header and dock use AppKit
(`UI/Sidebar/List`). Rows are plain layer-backed views rebuilt from the store when it changes.
The tab strip follows a swipe while Favorites and the Space grid stay in place. The window tint
(`PagedGradientView`) follows the same progress. `weft://debug?spaceSwipeFraction=0.25` holds
the lists a quarter of a page toward the next space for snapshots. Set the fraction to 0 to release.

Pages are embedded in their pane cards (`EmbeddedPages.swift`): Chromium's page views move
from their Chrome window into the card, like Arc and Dia, and the Chrome window stays behind
empty, click-through and never key. Pages go back into their window while DevTools is open.
`WEFT_EMBED_PAGES=0` (or `defaults write com.zrr1999.weft embedPages -bool NO`) keeps pages in
their own child windows, the hosting before 0.1.17, for comparing the two.

DevTools are a Chromium window too, made 10 pt square in a corner of the screen. Whoever owns
the page hangs it over the page's area and lays the page's window over the room the docked
frontend leaves (`DevToolsPlaceholder` in WeftCore, `DevToolsWindowChrome`): `MainWindowController`
for a pane, `LittleWindowController` for a Little Window and a Peek (#348).
`weft://debug?inspectAt=x,y` is Inspect in the page's right-click menu (`&target=little` for the
newest Little Window or Peek) and `weft://debug?devToolsShown=<label>` logs where each Little
Window's DevTools are.

### Cleaning up after test copies

A renamed test copy leaves files outside its own folder: a 300 MB–1 GB code sign clone in
the per-user temp folder when it's killed instead of quit, plus caches, preferences and
LaunchServices entries under its bundle id. Dozens of them filled a 460 GB disk. Give a
copy a bundle id starting with `com.zrr1999.weft.test.` (or a `dev.weft.` or `app.weft.` test id), quit it through its menu rather
than killing it, and delete it when you're done.

Run `scripts/clean-test-leftovers.sh --dry-run` to list unused code-sign clones, inactive
test-bundle data and stale LaunchServices registrations. Run it without the flag to remove
the listed leftovers. The cleanup protects the installed browser, WeftClip, running apps,
open files and recent changes.

### Separate data folders and importing from Cra

The Mac app uses `~/Library/Application Support/Weft` (`WeftDev` for the dev bundle).
Only `WEFT_DATA_DIR` overrides the destination. A link into Cra's data or Chromium profile
stops startup before the store opens. Pick a separate Weft folder for sync as well.

On iPhone, the Application Support directory is inside Weft's private app container.
Only there, an earlier Weft folder called `Cra` moves to `Weft` if the new folder is absent.
This preserves tabs, history and snapshots together. Other apps' containers are never opened.

Earlier versions could run directly in `~/Library/Application Support/Cra`. Choose **Cra** on
first launch or in **weft → Import from Another Browser…** to copy selected data. The picker
checks for the directory before selection. It reads snapshots only after selection and leaves the
source files, recovery copies and running browser lock alone. To test with disposable data, set
`WEFT_CRA_DIR` to the source fixture and `WEFT_DATA_DIR` to a separate empty directory, or run
`scripts/scenario.sh cra-import`. Passwords and cookies require a separate choice in the picker.
Imported extensions go through the extension picker. Sync paths and permission grants stay local.

A signed upgrade of an existing **Weft** directory may need one-time access to the old
Keychain item. See [the upgrade procedure](chromium-engine.md#profile-encryption).
WebKit data stores keep their existing identifiers within each Weft directory. For tools that
still launch `Contents/MacOS/Cra`, reconnect Weft in Settings. The MCP setup only adopts an
old entry when its executable and socket belong to this copy.

## Scripting hooks

Weft registers the `weft://` scheme so it can be driven from a shell:

    open "weft://action/newTab"              # any action id from KeyBindings.swift
    open "weft://commandbar?query=github"    # open the command bar with text
    open "weft://open?url=https://example.com&background=1"   # a tab behind; Weft stays where it is
    open "weft://open?url=https://example.com&little=1"   # in a Little Window
    open "weft://open?url=https://example.com&space=<space id>"   # in that space (its id in sidebar.json)
    open "weft://import?source=cra&browsingData=0"   # sidebar, archive and settings only
    open "weft://import?source=arc&archive=1&settings=1"  # headless import; also freezes that day's Arc sidebar
    open "weft://action/restoreArcSidebar"              # newest frozen Arc sidebar, as new spaces
    open "weft://action/restoreArcSidebar:2026-12-06"   # that day's freeze (…-2 for a later import the same day)
    open "weft://dismiss"                    # close sheets, command bar, find bar

Links from other apps and browsers only reach `commandbar`, `dismiss` and `open` with an
http(s) URL; pages inside Weft reach none of them. The rest (`action`, `navigate`, `key`,
`import`, `debug`) run scripts and DevTools Protocol commands, so they need either
`defaults write com.zrr1999.weft scriptingURLs -bool YES` or a test instance's
`WEFT_COMMAND_FILE`. See `AppDelegate.isUserFacing` before adding a host.

## Rendering calibration

`open "weft://debug?lift=0&liftInactive=0.75&alpha=1&material=13&state=follows&appearance=dark"`
changes the vibrancy parameters live (see `Sources/Weft/UI/Tuning.swift`). `material` is the
raw `NSVisualEffectView.Material` value, `alpha` scales the gradient opacity.

## Brand assets

The Mac and iPhone use the same editable W. See the [artwork sources and export commands](../brand/README.md) for the app icon, alternate palettes, menu bar mark, widgets and installer.

## Releasing

`scripts/release.sh` builds, signs with a Developer ID, notarizes, and packages a DMG and
zip into `build/dist`, for Apple silicon. Pushing a `v*` tag runs the same through GitHub Actions and
publishes a release. Releases with UI changes get short clips on the release notes first
(`scripts/clips`, `.agents/skills/release-clips`). See [release.md](release.md) for the
one-time certificate setup.

## MCP

See [Agents in Weft (MCP)](mcp.md) for setup, tools and access boundaries.
