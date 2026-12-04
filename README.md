<p align="center">
  <img src="brand/weft-icon.svg" alt="weft logo" width="128" height="128">
</p>

<h1 align="center">weft</h1>

<p align="center">
  An independently maintained native browser for macOS and iPhone.
</p>

weft began with Victor Kildahl’s Cra browser. See the
[original Cra revision](https://github.com/VictorKildahl/cra/commit/b828c7be823ee03be659dc213533d561f07f7fcb)
and the [contributors to the initial import](CONTRIBUTORS.md).

<p align="center">
  <img src="docs/screenshots/weft-welcome.jpg" alt="weft’s Mac welcome screen in Simplified Chinese, with its woven W and paper ribbons" width="760">
</p>

Arc ends on 22 December 2026. weft keeps the parts of it worth keeping: spaces, pinned tabs
that remember where they started, favorites, a command bar that searches everything,
Today tabs that archive themselves, split view, Little Windows and Arc's keyboard
shortcuts. Import your Arc sidebar in one go and carry on where you left off.

The app is Swift (AppKit and SwiftUI) and the engine is Chrome's own framework, with Cra's
layer built in, so sites and Chrome extensions work as they do in Chrome.

## Install

The Mac app requires Apple silicon and macOS 14 or later.
简体中文是 weft 优先支持的界面语言。Mac 和 iPhone 的新功能同步提供中文和英文，可在系统设置中为 weft 单独选择语言。[查看中文命令栏](docs/screenshots/weft-zh-hans-command-bar.png)

New features ship in Simplified Chinese and English on Mac and iPhone. Choose your preferred language for weft in system settings.

Build weft locally on macOS or for iPhone using the [build instructions](#build-from-source).

## Coming from Arc

| Arc feature | weft |
|---|:---:|
| Spaces | ✅ |
| Pinned tabs | ✅ |
| Today tabs and auto-archive | ✅ |
| Favorites | ✅ |
| Folders | ✅ |
| Command bar | ✅ |
| Little Arc | ✅ |
| Split View | ✅ |
| Picture in Picture | ✅ |
| Developer Mode | ✅ |
| Library | ✅ Media, Downloads, Spaces, Boosts and Archive; screenshots you take show up by themselves in the Library button's downloads list, ready to drag onto a page |
| Air Traffic Control | ✅ |
| Live folders | ✅ |
| Profiles | ✅ |
| Private windows | ✅ |
| Arc's keyboard shortcuts | ✅ |
| Import from Arc | ✅ |
| Boosts | ✅ |
| Peek | ✅ |
| Netflix, Disney+, Spotify and other DRM streaming | ✅ In Safari's engine with Apple's FairPlay; Disney+ and Prime Video [confirmed playing signed in](docs/protected-media.md#confirmed-playing). Not only a fixed list: [any site whose Widevine fails](docs/protected-media.md#widevine-that-fails) moves to Safari's engine by itself, signed in |
| Notes | Left out: Arc itself no longer makes new Notes |
| Arc Max | Ask on Page, Instant Links, Tidy Tabs, Tidy Tab Titles, Tidy Downloads and 5-Second Previews, on the Mac's Apple Intelligence; only Instant Links' search queries leave the Mac, to the search engine |

Cra publishes its [upstream roadmap](https://crabrowser.app/roadmap).

## Window sync and Space recovery on Mac

Choose **Spaces ▸ Open Space in Synced Window** to continue on the same tab or split in another window.
Both windows share the sidebar and the live page. You can then select a different tab or Space in either window.

**Spaces ▸ Save Space Version** saves the current Space to this Mac. Weft also checks for changes at launch,
every 30 minutes and on quit, and saves a version before clearing Today or deleting a Space. Each Space keeps
up to 48 distinct versions from the last seven days. Blank and incognito windows have their own sidebars and
stay outside this history.

Use **Spaces ▸ Restore Space Version…** to choose a Space. Its versions are grouped by day.
Use ↑ and ↓ to preview the tabs and folders saved at each time. The split diagram shows the pane sizes
and highlights the focused pane. **Restore as New Space** opens the selected version in a new Space.
Deleted Spaces appear in the same picker. The copy keeps its profile, folders and split layout. Live folders
restore as folders containing their saved tabs. With shared Favorites enabled, the saved favorites appear
in a pinned **Recovered Favorites** folder in the copy. Clearing browsing history removes versions saved in
the chosen time range.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/weft-space-history-zh-hans-dark.png">
  <img src="docs/screenshots/weft-space-history-zh-hans.png" width="704" alt="Space history in Simplified Chinese, showing a saved split and its focused pane">
</picture>

## Import

On first launch, or later from weft ▸ Import from Arc or Dia…, weft brings over:

- **Arc:** spaces, pinned tabs, folders, favorites, the archive, passwords and sign-ins. History
  and native Chromium bookmarks are imported into their matching profiles on relaunch.
  Choose **Bookmarks or Arc Export** to restore the sidebar from `Arc Data Export.md`.
- **Yab and Ardia:** spaces, pinned tabs, folders and favorites, plus sign-ins and
  extensions, and Ardia's passwords. A space with sign-ins of its own lands on a weft profile.
- **Phi:** spaces, pinned tabs, folders and favorites, plus passwords, sign-ins and
  extensions. A space on another Phi profile lands on a weft profile.
- **Crest:** spaces, favorites, pinned tabs, folders, open tabs and archived tabs, plus
  passwords, sign-ins and extensions. Each space after the first lands on a weft profile, as
  each Crest space has sign-ins of its own.
- **Dia, Chrome, Brave, Edge, Opera, Vivaldi, Chromium, Helium:** tabs, bookmarks, history,
  passwords, sign-ins and extensions.
- **Zen and Firefox:** open tabs, bookmarks and history, and Zen's spaces, Essentials and
  pinned tabs.
- **Safari:** whatever Safari exports itself (File ▸ Export Browsing Data): bookmarks,
  history and passwords.

Spaces with the same name merge, tabs that are already there are skipped, and every
step can be skipped.

## Keyboard

weft uses Arc's defaults, and every one can be changed in Settings ▸ Shortcuts. The ones
you'll use most:

| Shortcut | Action |
|---|---|
| <kbd>⌘</kbd> <kbd>T</kbd> | New tab (command bar) |
| <kbd>⌘</kbd> <kbd>L</kbd> | Edit the URL |
| <kbd>⌘</kbd> <kbd>W</kbd> | Close tab |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>T</kbd> | Restore closed tab |
| <kbd>⌘</kbd> <kbd>D</kbd> | Pin or unpin tab |
| <kbd>⌘</kbd> <kbd>S</kbd> | Show or hide the sidebar |
| <kbd>⌃</kbd> <kbd>1</kbd>…<kbd>9</kbd> | Go to space |
| <kbd>⌘</kbd> <kbd>1</kbd>…<kbd>9</kbd> | Go to tab |
| <kbd>⌃</kbd> <kbd>Tab</kbd> | Switch to recent tab |
| <kbd>⌃</kbd> <kbd>⇧</kbd> <kbd>=</kbd> | Split view |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>N</kbd> | New Little Window |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>N</kbd> | New incognito window |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>C</kbd> | Copy URL |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>K</kbd> | Clear Today |
| <kbd>⌘</kbd> <kbd>Y</kbd> | History and archive |
| <kbd>⌃</kbd> <kbd>D</kbd> | Developer Mode |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>I</kbd> | DevTools |

Pages get the first chance at shortcuts weft doesn't reserve, like in Chrome, so ⌘F in
Google Docs works. The [full list](https://crabrowser.app/shortcuts) is on the site.

## Privacy and security

weft has no account, and it shares nothing about how you use it unless you turn that on:
anonymous daily usage stats and crash reports, never the sites you visit
([what they hold](docs/sharing.md)). Spaces, tabs and the archive are plain JSON in
`~/Library/Application Support/Cra`. A built-in blocker stops
requests to more than 22,000 ad and tracker domains.

Pages run in Chromium's sandbox with site isolation. The browser encrypts passwords and
cookies with a key in your Keychain. Cra documents how it ships Chromium security fixes
in its [upstream security policy](https://crabrowser.app/security). Reporting instructions for
upstream vulnerabilities are in [SECURITY.md](SECURITY.md).

## Support upstream Cra

Cra is free and open source and has no investors or ads. If it earns a place on your Mac,
sponsoring it pays for the Chromium updates, the Apple signing and the time it takes to
keep a browser going. It unlocks nothing in the app, and every feature stays free for
everyone.

[Sponsor upstream Cra](https://github.com/sponsors/VictorKildahl) · [How Cra uses sponsorships](https://crabrowser.app/support)

### iPhone

The upstream Cra app for iPhone, the open-source take on Arc Search, is free on the
[App Store](https://apps.apple.com/app/id6834101298) for iPhone and iPad
([crabrowser.app/iphone](https://crabrowser.app/iphone)). New builds reach the
[TestFlight beta](https://testflight.apple.com/join/e7SdnNEr) first. It needs iOS 17; Browse for Me
and Summarize run on the iPhone's own Apple Intelligence. Its code is in [`iOS/`](iOS) and its
status in [docs/ios-parity.md](docs/ios-parity.md).

## Build from source

    scripts/build.sh          # fetches the engine on first run, builds build/weft.app
    scripts/run.sh            # build if needed, then open
    scripts/dev.sh            # dev loop: debug CraDev.app, rebuilds + relaunches on save

Needs Xcode 16+. The engine is Chrome's own framework with Cra's layer built into it
([docs/chromium-engine.md](docs/chromium-engine.md)); the build downloads a published copy, and
`scripts/build-chromium.sh` builds it from Chrome's source. The iPhone app builds with
`scripts/ios.sh build` (Xcode 26 with the iOS platform, no Chromium). [CONTRIBUTING.md](CONTRIBUTING.md)
covers sending a change, and [docs/development.md](docs/development.md) covers the code
layout, scripting hooks and test instances.

## Licence

The source is available under the [MIT License](LICENSE). Third-party notices accompany
the [app assets](resources/licenses), [original icon artwork](brand/arc-icons/LICENSE),
[Chromium patches](engine/chromium/patches/ungoogled/LICENSE) and
[blocklists](resources/blocklist/NOTICE.txt). Arc is a trademark of The Browser Company.
weft and Cra are maintained independently of The Browser Company.
