# Web features

What a page asks its browser for (a file picker, print preview, a dialog, a permission, a device chooser, full
screen, a share sheet) and the tests that keep each one working. Chromium's own tests can't do this for Weft:
they run Chrome's own windows, and what breaks in Weft is the seam between Chrome's code and Weft's windows.

## Why Weft needs its own

On the engine (docs/chromium-engine.md) every page belongs to a Chrome `Browser` whose window is never seen.
Since 0.1.49 (#346) that window is a 1 pt strip along the top of Weft's window. Weft shows the page in its own
window. Chrome's code for what a page asks often reads that `Browser` window, and gets the wrong answer:

| What broke | What Chrome read | Fixed |
|---|---|---|
| Every upload button did nothing (#571) | the window's size (`WebContentsBasedCanceller::IsWindowTooSmall`: 400 × 300 at least) | engine -26, `weft-file-picker-window.patch` |
| Print preview 1000 × 3 pt (#574) | the window's size (`GetMaximumDialogSize`) | engine -27, `weft-page-dialogs.patch` |
| A split's right-pane alert over the left pane (#574) | the window's middle | engine -27, `weft-page-dialogs.patch` |
| Every `PaymentRequest.show()` turned down as from a background tab | whether the window is active (never) | `weft-payments-window.patch` |
| No "Page Unresponsive" for a hung page, ever | any DevTools session on the page (Weft's page scripts keep one on every page) | `weft-page-hang.patch` |
| `chrome.action.openPopup()` always failed ("inactive window") | whether the window is active (never) | `weft-extension-popup-window.patch` |
| Chrome's pointer-lock bubble at the top of Weft's window, none for a page's full screen (Arc: its toasts only) | the window's bubble; full screen is Weft's | Arc's toast: the pointer's from `weft-exclusive-access-notice.patch` (Chrome's bubble gets NONE), full screen's from Weft's own |
| The Cast dialog (View ▸ Cast…, the page menu's Cast…) at the window's top left, over the sidebar; a page's `PresentationRequest.start()` got Chrome 159's media controls dialog, not Arc's Cast dialog | the Browser's top container, in the strip | `weft-cast-dialog.patch`: Chrome's own placement for a page without a Browser, centred on the page's top edge, and the Cast dialog for a page's request, as in Arc |
| Closing a tab signed Discord out (#705): it writes its token back on `beforeunload`, and takes it out while it thinks DevTools are open (`outerWidth - innerWidth` > 160, which Weft's sidebar is) | nothing: Weft's close deleted the page without running its `beforeunload` or unload | engine -21, `weft-close-without-asking.patch`: Chrome's own tab close, its "Leave site?" answered Leave without showing. Since #944 a tab the user closes asks its page first (`Page.close`, `PageCloseAsk`), as Arc 1.174 does |

Chromium's own suites (`browser_tests`, `interactive_ui_tests`) and other browsers' tests (CEF's `ceftests`,
Electron's specs, Brave's filtered upstream suites, Web Platform Tests) were looked at on 19 Nov 2026. None would
have caught these: they run Chrome's own visible window, or stub the native dialog, or skip the UI
(WebDriver sets a file input's files without a picker).

## The map

`Tests/web-features.tsv` lists every way a page reaches its browser:

- each method of `content::WebContentsDelegate` (`delegate` rows), Chrome's interface for what a page asks of
  the window that holds it;
- the features Chrome serves outside it (`feature` rows): permission prompts, choosers, passkeys, payments,
  sharing, sign-in, translate.

Each row is tested by `scenarios a,b`, by a `checklist` line in docs/release-checklist.md (`web feature: <name>`:
macOS's own prompts or a real site), or says why a page can't reach it on a Mac (`n/a: <why>`: Android only,
installed web apps only, no UI).

`scripts/web-features.py` checks it:

- `scripts/test.sh`: every scenario named exists, every checklist row has its line (and Tests/test_web_features.py
  tests the checker).
- `scripts/build-chromium.sh` and `scripts/publish-engine.sh`, with `--chromium <src>`: every
  `WebContentsDelegate` method of that Chrome is in the map, and none Chrome dropped is. A new Chrome's new page
  hook stops the engine until someone finds what a page does to reach it and adds its row with a test.

## The gates

- **Every release** (`scripts/release.sh`): `scripts/scenario.sh web-features` runs every scenario the map names,
  and those in `Tests/release-gate.tsv` (what a release once shipped broken outside the map: DevTools after
  0.1.44, a profile switch on 0.1.45, a page's new tab, Extensions' Remove…; a row per issue, added once its fix is
  locked), on a copy of the release's own build (this Mac's CPU), in the background while Apple notarizes. One failure
  stops the release. The result goes into the release as `web-features-arm64.txt`.
  `WEFT_SKIP_WEB_FEATURES="<why>"` releases without it; the notes say why.
- **Stable and Nightly** both require `result: passed` in `web-features-arm64.txt` before publication.
  `WEFT_PROMOTE_UNTESTED="<why>"` for a release from before the check.
- [CE - Browser Regression](../.github/workflows/ce-browser-regression.yml) runs every scenario
  daily, including the ones that need the screen.

`scripts/scenario.sh web-features` runs independent scenarios three at a time (`WEFT_LANES`). It runs the
first-frame and new-tab drawing, find focus, shortcut priority, middle click, DevTools hover, download
controls and extension popup checks individually after those workers finish. This gives each check
the display to itself, with the same timing limits and assertions as a standalone run.
Screen scenarios need `WEFT_SCENARIO_SCREEN=1`. A report with skipped scenarios cannot be published.
`build/scenarios/web-features.txt` says how it went.

## Adding a feature or changing the seam

- A change to how Weft hosts pages (the host strip, `bridge.mm`'s page views, focus, the active tab) runs
  `scripts/scenario.sh web-features` before it ships. #346 changed the strip and broke uploads and print.
- A new web feature Weft handles itself, or a new Chrome feature with UI: a row in the map, a scenario (the
  `weft://debug` readouts below), and the fixture in `Tests/Fixtures/Pages/features.html`.
- A page hook that only needs the right window to read (the bug class above): fix it in the engine for Weft's
  pages only (`weft::kWeftPageHostWindow`, `weft::g_page_window_active`), not by changing what Chrome's whole
  `Browser` reports. Many callers depend on that.

## Readouts

- `weft://debug?pageDialogs=<label>[&press=<button>][&fill=a,b]`: every window Chrome shows for a page
  (dialogs, bubbles, popups, the colour panel, the share popover), where it sits against the page (WeftCore
  `PageDialogPlacement`: `page`, `window`, `sliver`, `off`), its text and buttons; presses and fills.
- `weft://debug?permissionCard=<button>`: Weft's permission card and its answer.
- `weft://debug?windowState=<label>` reports sheets (`sheet=1` for the file pickers) and full screen.
  For a main window, `appKitVisible` and `miniaturized` are the native flags. Stage Manager can keep
  a minimized window visible as a thumbnail. In that case `visible` becomes 0 only after a minimize
  request on that window and a WindowServer frame below its minimum size in both dimensions.
- `weft://debug?chromeWindows=<label>`: Chrome's own windows, the host strip among them.
- `weft://debug?appWindows=<label>`: every window of Weft's on screen, for a feature no other readout knows.

## Known, not fixed here

Other Chrome code asks whether the `Browser` window is active and always hears no. `GlobalBrowserCollection::
GetActiveBrowser()` is always empty: autofill's Google Pay card bubbles (virtual card enrollment, offers, a filled
card's details) never show, and tab discarding has no "focused tab". Making the hidden window report Weft's
window's state everywhere would also wake Chrome's own toolbar bubbles (downloads, translate) anchored to that
never-seen strip, so only the callers that matter get Weft's answer (`weft::g_page_window_active`): payments,
`chrome.action.openPopup()`. The share picker opens at the pointer, as in Chrome, which can be beside the page.

## Notices (Arc 1.173.1, measured 19 Nov 2026)

Chrome decides the notice for a page's locks and hands it over (`weft-exclusive-access-notice.patch`); a page's
full screen is Weft's own (`weft-fullscreen-status.patch`), so Weft says that one itself as it takes the window full
screen. Either way it is Arc's toast (WeftCore `ExclusiveAccessNotice`): "To exit full screen, press ⎋." in a browser window (none in a Little Window, as in
Little Arc), "Your cursor is hidden. Press 'esc' to show cursor." for a pointer lock. Under a page's keyboard lock
Arc shows the same full-screen toast; a press of Esc is the page's and Arc offers the next ("[⎋] again to exit
fullscreen"), which leaves full screen (`KeyboardLockEscape`). Arc's toast has "Edit the shortcut" there; Weft's Esc
isn't a shortcut you can change, so it has no button.
