# Releasing weft

Download the weft disk image on Apple silicon, drag weft to
Applications, open it. No right-click, no warnings. That needs three things on top of
the plain build: a Developer ID signature with the hardened runtime, Apple's
notarization ticket stapled to the app and the DMG, and a packaged download.
Everything is scripted; the only manual part is obtaining the certificate once.

## One-time setup

1. **Apple Developer Program** membership for the account that will sign.
1. **Xcode 27**, on the Mac that builds a release and on the runners (`runs-on: xcode-27`). Cra's icon
   (`resources/AppIcon.icon`, the layered weft mark) uses macOS 27 features only Xcode 27's actool and
   ictool read; `scripts/compile-app-icon.sh` stops a release (`CRA_RELEASE=1`) on an older Xcode. Day-to-day
   builds on Xcode 26 still work, with the icon flattened and a warning.
2. **Developer ID Application certificate.** In Xcode → Settings → Accounts → Manage
   Certificates, add "Developer ID Application". Export it from Keychain Access as a
   `.p12` with a password. Note the identity string, for example
   `Developer ID Application: Example Name (ABCDE12345)`:
   `security find-identity -v -p codesigning`.
3. **Notarization credentials.** Create an app-specific password at appleid.apple.com.
   Locally you can store it once: `xcrun notarytool store-credentials cra --apple-id
   you@example.com --team-id ABCDE12345` and then set `NOTARY_KEYCHAIN_PROFILE=cra`.
4. **GitHub secrets** on `zrr1999/weft` (Settings → Secrets and variables → Actions):

   | Secret | Value |
   |---|---|
   | `MACOS_CERTIFICATE_P12` | `base64 -i DeveloperID.p12 \| pbcopy` |
   | `MACOS_CERTIFICATE_PASSWORD` | the `.p12` password |
   | `MACOS_SIGN_IDENTITY` | the identity string from step 2 |
   | `APPLE_ID` | the Apple ID email |
   | `APPLE_TEAM_ID` | the 10-character team id |
   | `APPLE_APP_PASSWORD` | the app-specific password |
   | `MACOS_PROVISIONING_PROFILE` | optional, for passkeys (see [Passkeys](#passkeys)) |
   | `CRA_GOOGLE_API_KEY` | optional, for Safe Browsing (see [Safe Browsing](#safe-browsing)) |

Before the fork's first release, set the repository variable `SPARKLE_PUBLIC_KEY` to the
fork's Base64 Sparkle public key and configure the matching `SPARKLE_PRIVATE_KEY` secret.
Set the repository variable `CRA_BUNDLE_ID` to the fork’s registered Mac App ID. Public
GitHub releases require a Developer ID Application certificate and stapled notarization
tickets. Local development and packaging rehearsals can still use ad-hoc signing.

## Installing

On Apple silicon with macOS 14 or later, open `weft.dmg` from the fork's GitHub release
and drag weft to Applications. The standalone installer downloads `weft.zip` from the
same release and checks the architecture before replacing an installation.

## Cutting a release

Run the manual checks in [release-checklist.md](release-checklist.md) for every area the
release touched first.

Pick an unused version tag for the fork. The first published weft app supplies
both update channels. Until `scripts/promote.sh` pins a version in `scripts/stable-version`,
release builds use the GitHub CLI to find that first published app and carry its signed Stable item forward.

```sh
# 1. Tag and push first. The Release workflow builds, signs, notarizes, packages and publishes.
git tag "v${CRA_VERSION:?set CRA_VERSION to the new version}"
git push origin "v$CRA_VERSION"
# 2. While it runs, prepare release notes and any UI clips for weft.
# 3. Verify the published assets and checksums on the fork's Releases page.
```

While Apple notarizes, `release.sh` runs the web features (`scripts/scenario.sh web-features`: file pickers,
print, dialogs, prompts, choosers) on the release's own build, and stops the release when one fails
([web-features.md](web-features.md)). The result goes into the release as `web-features-arm64.txt`;
`scripts/promote.sh` makes only a release whose file says `result: passed` Stable.

Record release clips from the tagged build while notarization runs. Check the notes in
the website checkout before publishing them (see “Clips in the release notes”).

### Notarization

The Apple silicon distribution is notarized twice (`scripts/notarize-dist.sh`): `release.sh` packages the signed app into its DMG,
`scripts/notarize.sh` submits that DMG, whose ticket covers the app inside, and staples the app; then `package.sh`
packs the DMG again with the stapled app, and that DMG is submitted and stapled in turn. So the app inside the
DMG carries its own ticket and opens offline on its first launch (GitHub #720: until 0.1.54 only the DMG and the
update zip had one). `release.sh` stops unless the DMG and the app in it are both stapled, then zips the stapled
app. Apple usually answers in minutes; on 17 Nov 2026 it took 52, so each wait is up to 2 hours.

A run that stops while Apple is still checking keeps its work. `notarize.sh` writes the
submission id next to the DMG (`weft.dmg.submission`) as soon as Apple has it (a stapled app in the kept files means
it is the second DMG's); when a build job
fails or is cancelled, the workflow uploads the signed app, the DMG and the id
(`scripts/keep-pending.sh`, artifact `pending-<version>-<arch>`). Rerun the failed job
(`gh run rerun <id> --failed`): it downloads them and only waits for that submission, then
staples and publishes. Locally the same: `scripts/keep-pending.sh <dir>`, then
`CRA_RESUME=<dir> scripts/release.sh`.

Credentials, the first that is set: `NOTARY_KEYCHAIN_PROFILE`; an App Store Connect API key
(`NOTARY_API_KEY_PATH`, `NOTARY_API_KEY_ID`, `NOTARY_API_ISSUER`; in CI the secrets
`APPLE_API_KEY_P8`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER`); or the Apple ID with an
app-specific password. Prefer the API key, with the Developer role only: an app-specific
password can be revoked and an Apple ID locked, which stopped 0.1.47's rerun with HTTP 401.

### Upstream Cra website notes

For an upstream Cra website release, `scripts/sponsors.py` reads its GitHub Sponsors tiers and
lists who the tiers promise a name in these notes (one-time sponsors since the last tag,
monthly sponsors as often as their tier says: $3 once when they join, $5 once a year, $15 twice a year, $30 every
quarter, $60 every release, and again after a sponsor raises their monthly amount), and
which companies need their logo on /support. Private sponsors are counted, never named. It
needs the VictorKildahl `gh` login with the `user` scope.

Sponsors are thanked first, at the top of the notes, on their own: list the public sponsors
in the release's `sponsors` field (`login` and `name`), which opens the release's page with
"Thank you, A and B, for sponsoring Cra." and their avatars, and is what next year's run
reads to see a monthly sponsor was thanked. In the GitHub release the same line, with each
`@login`, goes right after the opening paragraph. The thank-you at the bottom is for work
only (pull requests, reports): a sponsor who also did work is thanked there again, for the
work, without "also for sponsoring".

A run of fixes or small changes goes in a highlight's `items`, one fix per item with its
issue and who reported it, never as a paragraph of sentences. A contributor thanked for the
first time also goes in the website's `src/content/people.ts` (credited name → GitHub login),
so the release page shows their avatar next to the thank-you.

### Clips in the release notes

When a release changes something you can see (UI, animations, dragging), give its
highlight a short clip. `scripts/clips/` records one from a test copy of Cra (CraClip, own
data folder, the website's demo profile) at 120 fps with a pointer that glides like a hand;
the `release-clips` skill in `.agents/skills/` has the steps. Then encode it from the
website repo:

```sh
FPS=120 scripts/release-clip.sh 0.1.14 reorder-spaces ../cra/build/clips/rec/dock.mov 0.9 5.9
```

It writes `public/releases/<version>/<name>.mp4` (H.264, silent, ≤1520 px) and a poster
`.jpg`, and prints a `media: {…}` entry to paste into that highlight in `releases.ts` (fill
in `alt`). A `.png` works too, for still changes. The release notes page loops clips muted
while they're on screen. Keep them under ~8 s and ~2 MB.

Every clip is the whole clip window (1100 x 700 pt, encoded 1520 x 967): the release page
shows clips on an 11:7 stage of that shape, and a sidebar crop or a strip shrinks to a sliver
on it. The encoder refuses other shapes (landscape 1.5-1.65:1, at least 1400 px wide,
density 2). If you prepare a release website, run
`scripts/clips/check-release-media.sh /path/to/website` to check the newest entry in
`src/content/releases.ts` against the browser tags. A visible change in `Sources/Cra/UI`
needs a highlight with `media` or a `// no clip: <reason>` comment.

The macOS release contains `weft.dmg`, `weft.zip`, `appcast.xml` and
`appcast-stable.xml` for Apple silicon. `SHA256SUMS.txt` covers the disk image and zip.
The job that publishes a tag verifies those checksums.

## Locally

```sh
CRA_VERSION=0.1.0 \
CRA_SIGN_IDENTITY="Developer ID Application: Example Name (ABCDE12345)" \
NOTARY_KEYCHAIN_PROFILE=cra \
scripts/release.sh
```

The build signs the app from the innermost helper out. Packaging produces the zip and
disk image. With Apple signing credentials, notarization first covers the app, then the
disk image containing the stapled app. The release checks both tickets and writes the
Sparkle feeds. The local build product is `build/weft.app`.

## The DMG window

Opening `weft.dmg` shows a drag-to-install window modelled on Dia's installer (decoded from
its `.DS_Store`): 800×400 pt, no toolbar or sidebar, 212 pt icons with Cra at (190, 180)
and Applications at (610, 180), and a background with the install line and a chevron
between them. `scripts/package.sh` builds it with [dmgbuild](https://github.com/dmgbuild/dmgbuild),
which writes the Finder layout directly, so it needs no Finder scripting and runs on CI.
It installs a pinned dmgbuild into `build/dmgbuild-venv` on first use.

- `resources/dmg/settings.py`: window, icon size and positions, volume icon.
- Packaging renders the 1600×800 px Finder background from `resources/brand/weft-weave.jpg` and the Simplified Chinese and English instructions in `resources/dmg/Installer.xcstrings`. Run `swift scripts/make-dmg-background.swift` to preview it in `build/dmg/background.png`.

## What the signing covers

Order matters because each signature seals what is inside it:

1. the engine's helpers inside `Cra Framework.framework/Versions/Current/Helpers`: each helper
   app (pages, GPU, utilities, alerts, and the Aperitif ones that link the framework at launch)
   with `resources/CraHelper.entitlements`, then `chrome_crashpad_handler`, `app_mode_loader`
   and `web_app_shortcut_copier`
2. the framework itself
3. Sparkle's `Autoupdate` and `Updater.app`, then `Sparkle.framework` (its XPC services are
   removed: they are only for sandboxed apps)
4. `Cra.app` with `resources/Cra.entitlements`

The entitlements are the hardened-runtime exceptions Chromium needs (JIT, unsigned
executable memory, library validation off, dyld environment variables), plus camera,
microphone and location so sites can ask for them.

The helpers are Chrome's own and run in Chrome's macOS sandbox (seatbelt), as in Chrome:
renderer, GPU, network, storage and audio processes are sandboxed, video capture is not.

## Passkeys

Security keys and phones (the QR code in Chrome's "Passkeys & Security Keys" dialog)
work in every build. Passkeys kept on the Mac need entitlements macOS only honours
with a provisioning profile, the way Chrome, Arc and Dia ship:

| Entitlement | Turns on |
|---|---|
| `keychain-access-groups` = `<team>.dk.kildahl.cra.webauthn` | Chromium's Touch ID passkeys, stored in Cra's keychain group. `engine/chromium/patches/webauthn-keychain-access-group.patch` derives the group from the app's `application-identifier` (Chromium's branding has no team ID). |
| `com.apple.developer.web-browser.public-key-credential` | iCloud Keychain passkeys (Passwords app), through Chromium's own iCloud Keychain code. Managed: Apple must approve it. |

One-time setup, as the Account Holder:

1. Request the entitlement for `dk.kildahl.cra` at
   https://developer.apple.com/contact/request/macos-browsers-passkeys/ (Account Holder
   only). Apple reviews it and adds it as a managed capability, which then shows under
   the App ID's Additional Capabilities. The Touch ID group needs no approval.
2. Create a **Developer ID** provisioning profile for the explicit App ID
   `dk.kildahl.cra` and download it. Once the entitlement is approved, regenerate it and
   check that it is included: `security cms -D -i Cra.provisionprofile | grep -A1 public-key`.
3. Locally: `CRA_PROVISIONING_PROFILE=Cra.provisionprofile` next to `CRA_SIGN_IDENTITY`.
   In CI: the `MACOS_PROVISIONING_PROFILE` secret, `base64 -i Cra.provisionprofile | pbcopy`.

`build.sh` embeds the profile as `Contents/embedded.provisionprofile` and adds to
`Cra.entitlements` only what the profile grants (application and team identifier,
the keychain group, iCloud Keychain once approved), because macOS refuses to launch an
app that claims an entitlement its profile lacks. Ad-hoc builds never get them.

## iCloud sync

Settings ▸ General ▸ Sync keeps the sidebar, the settings and the shortcuts the same on the
user's Macs through Cra's iCloud Documents container (no server of Cra's own; a folder in
Dropbox or a similar service is the other option and needs nothing here). Apple grants iCloud
Documents to Developer ID apps through the provisioning profile (Supported capabilities,
macOS). One-time setup, as the Account Holder:

1. Identifiers → `dk.kildahl.cra` → Capabilities → tick **iCloud**, keep **Include CloudKit
   support** (the portal's default; Cra still claims only CloudDocuments), Configure → tick
   container `iCloud.dk.kildahl.cra` (register it under Identifiers → iCloud Containers first if
   the list is empty). Save. Done 9 Nov 2026.
2. Profiles → the Developer ID profile for `dk.kildahl.cra` → Edit → Save, so it carries the
   iCloud entitlements, then download it. Check:
   `security cms -D -i Cra.provisionprofile | grep -A3 ubiquity`.
3. Replace the `MACOS_PROVISIONING_PROFILE` secret (`base64 -i Cra.provisionprofile | pbcopy`).

`build.sh` copies the container identifiers the profile grants into `Cra.entitlements`
(`ubiquity-container-identifiers`, `icloud-container-identifiers`, `icloud-services` =
CloudDocuments, `icloud-container-environment` = Production as Xcode's Developer ID export
claims it) and names the first in Info.plist (`NSUbiquitousContainers`), so the bundle
shows in iCloud Drive as a "Cra" folder. Without them the switch in Settings is off with a note.

To try it before the release profile has the entitlement, with an Apple Developer account of
your own: register an App ID in your namespace (say `io.example.cra.sync`) with iCloud
Documents and a container, make a Development profile for your Mac, and build with
`CRA_BUNDLE_ID=io.example.cra.sync CRA_SIGN_IDENTITY="Apple Development: …"
CRA_PROVISIONING_PROFILE=<path> scripts/build.sh`. Run it with `CRA_DATA_DIR`, since another
bundle identifier still uses Cra's data folder. Two such instances on one Mac share the
account's iCloud and sync within seconds; two Macs on one Apple ID is the full test.
`CRA_SYNC_ICLOUD_DIR=<folder>` makes any build treat a folder as the container, for the
store test and a check without an entitlement.

## Safe Browsing

Chromium's phishing and malware lists come from Google's Safe Browsing API, which
needs an API key. Without one the lists never download and dangerous pages load
without a warning.

1. In the Google Cloud console, create a project, enable the **Safe Browsing API** and
   create an API key. Restrict it to that API: it ships inside the app, so anyone can
   read it.
2. Locally: `CRA_GOOGLE_API_KEY=<key>` next to `CRA_SIGN_IDENTITY`. In CI: the
   `CRA_GOOGLE_API_KEY` secret. Never commit it.

`build.sh` writes it to Info.plist as `CraGoogleAPIKey`, and the engine's bridge sets
`GOOGLE_API_KEY` from it before Chrome starts.

The key lives in the Google Cloud project `cra-browser`, restricted to the Safe Browsing
API. Every install shares its quota: 10,000 list updates and 10,000 lookups a day. A
running Cra fetches list updates 1–5 minutes after launch and then once a day
(`engine/chromium/patches/safe-browsing-update-interval.patch`; Chrome uses Google's ~30
minutes), plus a full-hash lookup when a URL matches a list: about 1–3 updates per
install per day. An alert policy in the project emails at 7,000 a day; ask for more on
the API's Quotas page in the Cloud console (the Cloud Quotas API can't). Once the quota
allows it, shorten the interval in the patch. A client over quota backs off (up to 24
hours) and its lists go stale until an update succeeds.

The Safe Browsing API is for non-commercial use. Google's commercial service, Web Risk,
is not a drop-in: it has its own endpoints and request format, so Chromium would need
a patch to its update and full-hash protocol.

## Updates

Cra updates itself the way Arc does, with [Sparkle 2](https://sparkle-project.org)
(`scripts/fetch-sparkle.sh` puts a pinned, checksummed release in `vendor/sparkle`). Every
8 hours it reads `releases/latest/download/appcast.xml`, downloads a newer `weft.zip` in
the background, installs it when Cra quits, or restarts into it by itself once the user
is away. Cra menu ▸ Check for Updates… and Settings ▸ Advanced ▸ "Automatically update Cra"
are the controls. Details and Arc's original are in `docs/arc-reverse-engineering.md`
("Software updates").

- **Signing key.** Updates are accepted only when `weft.zip` carries an EdDSA signature
  matching the public key embedded in the signed app. The release stops before writing its feeds if the keys differ. Generate the pair in the signing
  Mac's login keychain with `vendor/sparkle/bin/generate_keys --account weft` and
  set the public key in the `SPARKLE_PUBLIC_KEY` repository variable and the private key in the `SPARKLE_PRIVATE_KEY` secret. Back it up
  (`generate_keys --account weft -x <file>`): without it, installed copies can never be
  updated again.
- **Appcast.** `scripts/release.sh` ends with `scripts/appcast.sh`, which signs the final
  `weft.zip` and writes `build/dist/appcast.xml`; the workflow uploads it with the other
  assets. The arm64 update archive is `weft.zip`. `CRA_RELEASE_NOTES=<file.html>` adds release notes to the update window.
- **Version numbers.** Sparkle compares `CFBundleVersion`, the build number `build.sh`
  takes from the clock, so every release is newer than the last.
- **Dev builds** have no feed (`build.sh` drops `SUFeedURL` unless `CRA_RELEASE=1`), so they
  never replace themselves with a release. To test, run a copy with
  `CRA_UPDATE_FEED=http://127.0.0.1:8889/appcast.xml` (and `CRA_UPDATE_IDLE_SECONDS=0` for
  the automatic restart) against a local appcast made with `CRA_UPDATE_URL=… scripts/appcast.sh`.
- Copies from before the updater (0.1.0, 0.1.1) update once by hand: rerun the install line.

### Channels: New and Stable

The New channel follows each published release. Stable holds the first weft release until
a maintainer selects another with `scripts/promote.sh`. Settings ▸ Advanced ▸ "Update channel"
stores the choice per Mac (`updateChannel`, CraCore `UpdateChannel`), initially New.

- **Feeds.** Every release carries `appcast.xml` (what every Cra reads, and New: the newest release, then
  the Stable one) and `appcast-stable.xml` (Stable alone). `scripts/appcast-feeds.py` writes
  both; `scripts/release.sh` fetches the Stable release's own appcast so its signed item is copied unchanged.
- **CEF and the engine.** The newest release in `appcast.xml` carries
  `<sparkle:minimumUpdateVersion>202611161309</…>` (Cra 0.1.44, the first on Chrome's engine). Every Cra since 0.1.2
  ships Sparkle 2.10, which skips such an item below that build, so a Cra on CEF updates only to Stable, and 0.1.44
  and 0.1.45, which have no channel switch, still update to the newest.
- **Promote** with `scripts/promote.sh <version>` (`--dry-run` first): it rewrites both feeds on the latest release
  from the two releases' own appcasts, sets `scripts/stable-version` and commits it with `scripts/feed-counts.tsv`
  (those two files only); push main before the next release, which reads it. The site's download links
  and the Homebrew tap still follow the latest release.
- **Feed counts.** Each download of a feed is one update check, which is how daily users are estimated. Uploading over
  a feed starts its GitHub download count over, so `scripts/promote.sh` first appends the latest release's feed counts
  to `scripts/feed-counts.tsv` (`scripts/feed-counts.sh <tag>`), committed with `stable-version`. The promotions of
  17 Nov (onto 0.1.45) and 18 Nov (onto 0.1.49) ran before this and lost theirs.
- **Going back.** Sparkle never installs an older version: a Mac switched to Stable stays where it is until Stable
  passes it, and Settings offers Stable's disk image (`weft.dmg` beside its `weft.zip`) to install it now. An engine
  profile opens on Cra 0.1.43 (CEF) with its cookies and tab history (Migration scenarios run in reverse, 17 Nov).
  An update a Mac already downloaded from New still installs when it quits.
- **Tests.** `scripts/test-update-channels.sh` (in `scripts/test.sh`) serves the fixture feeds and asks the vendored
  Sparkle what each build is offered; scenario `update-channel-stable` covers Settings. `scripts/test-feed-counts.sh` runs
  `promote.sh` with a stand-in `gh` in a git copy and checks the counts are kept before the upload and
  committed with `stable-version`, and nothing else.

## The Chromium engine

Cra runs on Chrome's own framework with Cra's layer, patches and branding built in: the engine
([chromium-engine.md](chromium-engine.md)). `scripts/build-chromium.sh` builds it from a Chrome stable tag
(`CHROMIUM_TAG`, Apple silicon; ~45 GB for the checkout, 2–4 h on the M2 Max, official build with
ThinLTO and PGO, H.264/AAC), after `engine/chromium/apply.sh` puts the layer, the hooks, Cra's patches,
ungoogled-chromium's and the branding in the tree. Publish the arm64 engine into a pre-release:

    scripts/publish-engine.sh                      # Apple silicon asset (engine-<version>-<n>)

The initial engine pin comes from upstream Cra. When publishing an engine for weft, set
`ENGINE_REPO` in `scripts/fetch-engine.sh` to the fork alongside `ENGINE_VERSION` and `ENGINE_RELEASE`. Bump the `-<n>` suffix to publish a changed
build of the same Chrome version.

The release build runs `scripts/check-engine-update.sh --check` and fetches the pinned
arm64 engine before packaging. The hourly [engine check](../.github/workflows/ce-engine-updates.yml)
also compares the pin with Chrome stable and records the result in Actions. If this
repository enables Issues, it opens or updates a tracking issue here. Set
`CRA_ALLOW_OLD_ENGINE=1` for an urgent release with an older engine and record the reason
in the release notes.

To move to a new Chrome stable: `CHROMIUM_TAG=<version> scripts/build-chromium.sh sync`, then `apply`; a patch
that no longer applies is rebased in `engine/chromium/patches` (`apply.sh` names it), then `gen` and `build` for
arm64, the scenarios on the new build (`scripts/scenario.sh web-features` first), `publish-engine.sh` and the new
pin. `build-chromium.sh apply` and `publish-engine.sh` stop when the new Chrome has a page hook
(`WebContentsDelegate` method) that `Tests/web-features.tsv` doesn't map ([web-features.md](web-features.md)).

`CRA_ENGINE=cef` still builds and releases on CEF (Cra's own CEF build: `scripts/build-cef.sh`,
`scripts/cef-patches`, `scripts/publish-cef.sh`, `scripts/fetch-cef.sh`, and CEF's own release checks).

## Homebrew

The existing `victorkildahl/tap/cra` cask distributes upstream Cra. Use the GitHub release
of weft to install this fork.
