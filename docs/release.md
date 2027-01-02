# Releasing weft

Download the weft disk image on Apple silicon, drag weft to
Applications, open it. No right-click, no warnings. That needs three things on top of
the plain build: a Developer ID signature with the hardened runtime, Apple's
notarization ticket stapled to the app and the DMG, and a packaged download.
Pushing a version tag starts CD. GitHub signs the app, notarizes the app and its disk image,
tests the signed build and publishes the verified downloads.

## One-time setup

1. **Apple Developer Program** membership for the account that will sign.
1. **Xcode 27**, on the Mac that builds a release and on the runners (`runs-on: xcode-27`). Weft's icon
   (`resources/AppIcon.icon`, the layered weft mark) uses macOS 27 features only Xcode 27's actool and
   ictool read; `scripts/compile-app-icon.sh` stops a release (`WEFT_RELEASE=1`) on an older Xcode. Day-to-day
   builds on Xcode 26 still work, with the icon flattened and a warning.
2. **Developer ID Application certificate.** In Xcode → Settings → Accounts → Manage
   Certificates, add "Developer ID Application". Export it from Keychain Access as a
   `.p12` with a password. Note the identity string, for example
   `Developer ID Application: Example Name (ABCDE12345)`:
   `security find-identity -v -p codesigning`.
3. **Notarization credentials.** Weft uses an App Store Connect team API key, its key ID
   and issuer ID. The Apple ID and app-specific password flow is also supported.
4. **GitHub environment.** In Settings → Environments, create `release`. Under Deployment
   branches and tags, select the `main` **branch** as the only allowed ref. Store these
   secrets in the environment.

   | Secret | Value |
   |---|---|
   | `MACOS_CERTIFICATE_P12` | the Base64-encoded Developer ID `.p12` |
   | `MACOS_CERTIFICATE_PASSWORD` | the `.p12` password |
   | `MACOS_SIGN_IDENTITY` | the identity string from step 2 |
   | `APPLE_API_KEY_P8` | the contents of the App Store Connect key |
   | `APPLE_API_KEY_ID`, `APPLE_API_ISSUER` | that key's ID and issuer |
   | `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD` | alternative notarization credentials when using an Apple ID |
   | `MACOS_PROVISIONING_PROFILE` | Base64 Developer ID profile for production [iCloud Drive](#icloud-sync) |
   | `SPARKLE_PRIVATE_KEY` | Weft's Sparkle Ed25519 update signing key |
   | `WEFT_GOOGLE_API_KEY` | optional, for Safe Browsing (see [Safe Browsing](#safe-browsing)) |

Set the two environment variables `SPARKLE_PUBLIC_KEY` (the matching Base64 public key)
and `WEFT_BUNDLE_ID` (`com.zrr1999.weft`). The signed app must grant production CloudDocuments
access to `iCloud.com.zrr1999.weft`. The local development build can use ad-hoc signing.

## Installing

On Apple silicon with macOS 14 or later, open `weft.dmg` from the fork's GitHub release
and drag weft to Applications. The standalone installer downloads `weft.zip` from the
same release and checks the architecture before replacing an installation.

## What runs when

Workflow filenames use the Actions name in lowercase, with words joined by hyphens.

| Workflow | Trigger | Result |
| --- | --- | --- |
| [CI - Static Checks](../.github/workflows/ci-static-checks.yml) | PR, merge queue, push to main | `mise run check` (`prek`), workflows, patches, source rules and release tests (`All Required Checks Passed (Static Checks)`) |
| [CI - Tests](../.github/workflows/ci-tests.yml) | PR, merge queue, push to main | WeftCore, harness coverage and iPhone simulator tests. The required summary always runs. |
| [CE - Engine Security](../.github/workflows/ce-engine-security.yml) | Hourly or manual | Compare the shipped pin with Chrome stable and report missing fixes |
| [CE - Browser Regression](../.github/workflows/ce-browser-regression.yml) | Daily, weekly or manual | Scenarios, sanitizers, fuzzing and mutation testing |
| [CD - Chromium Engine](../.github/workflows/cd-chromium-engine.yml) | PR with changed Chromium inputs | Compile on an isolated Mac |
| CD - Chromium Engine | Push to main with changed inputs and a new candidate | Build, verify and publish the framework |
| [CD - Release](../.github/workflows/cd-release.yml) | PR or merge queue | Build the macOS app in Release configuration and test the bundle when the change can affect it |
| CD - Release | Daily schedule or version tag | Sign, notarize, verify, publish and update Sparkle |

The [change detector](../.github/actions/detect-changes/detect.py) skips the Apple
test and build jobs for additions and edits confined to the root README, CONTRIBUTING
and ordinary guides directly under `docs/`. The release checklist feeds the web
feature tests and release notes feed publication. Both keep the full checks.
If the checked-out tree cannot be matched to the event base, all checks run.

Both app builds use `scripts/build.sh release`. The PR uses an ad-hoc signature and has
read access only. Signing credentials stay in the `release` environment on main. A manual
dispatch with a version alone rehearses the signed build. It leaves GitHub Releases and
the update feed unchanged. Policy workflows maintain PRs and issues separately.

## Cutting a release

Run the manual checks in [release-checklist.md](release-checklist.md) for every area the
release touched first.

Use a fresh `vMAJOR.MINOR.PATCH` tag for Stable. See [update channels](#stable-and-nightly)
for the scheduled prerelease and compatibility with existing installations.

Put any hand-written highlights or clips in `docs/releases/<version>.md` before tagging.
CD appends GitHub's generated change list. To ship the reviewed commit on `main`, for example:

```sh
git fetch origin main
git tag -a v0.1.0 origin/main -m 'Weft 0.1.0'
git push origin refs/tags/v0.1.0
```

The tag push starts **CD - Release** on `main`. It resolves the pushed tag, checks that its
commit belongs to `main` and builds that exact commit on the Apple silicon runner. CD checks
production iCloud entitlements in the app from both the DMG and the Sparkle ZIP. After
Apple notarization, both scenario reports must pass. The publisher verifies the checksums,
updates or creates the draft, checks the GitHub asset digests and rechecks the tag
before making the release public. A failed check leaves the release unpublished. Failed
scenario reports are available in the Actions run. Rerunning a publisher with the same
artifacts is safe. An already published release rejects replacement binaries.

To rehearse the full build from `main` and download the verified Actions artifact:

```sh
gh workflow run cd-release.yml --ref main -f version=0.1.0
```

While Apple notarizes, `release.sh` runs the web features (`scripts/scenario.sh web-features`: file pickers,
print, dialogs, prompts, choosers) on the release's own build, and stops the release when one fails
([web-features.md](web-features.md)). The result goes into the release as `web-features-arm64.txt`. Both channels require a passing report.

For release website media, see “Clips in the release notes”.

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
`WEFT_RESUME=<dir> scripts/release.sh`.

Credentials, the first that is set: `NOTARY_KEYCHAIN_PROFILE`; an App Store Connect API key
(`NOTARY_API_KEY_PATH`, `NOTARY_API_KEY_ID`, `NOTARY_API_ISSUER`; in CI the secrets
`APPLE_API_KEY_P8`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER`); or the Apple ID with an
app-specific password. Prefer the API key, with the Developer role only: an app-specific
password can be revoked and an Apple ID locked, which stopped 0.1.47's rerun with HTTP 401.

### Clips in the release notes

When a release changes something you can see (UI, animations, dragging), give its
highlight a short clip. `scripts/clips/` records one from a test copy of Weft (WeftClip, own
data folder, the website's demo profile) at 120 fps with a pointer that glides like a hand;
the `release-clips` skill in `.agents/skills/` has the steps. Then encode it from the
website repo:

```sh
FPS=120 scripts/release-clip.sh 0.1.14 reorder-spaces ../weft/build/clips/rec/dock.mov 0.9 5.9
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
`src/content/releases.ts` against the browser tags. A visible change in `Sources/Weft/UI`
needs a highlight with `media` or a `// no clip: <reason>` comment.

The macOS release contains `weft.dmg`, `weft.zip` and the signed update item in
`appcast.xml`. Stable also carries a copy named `appcast-stable.xml` for older clients. `SHA256SUMS.txt` covers the disk image and zip.
The job that publishes a tag verifies those checksums.

## Locally

```sh
WEFT_VERSION=0.1.0 \
WEFT_SIGN_IDENTITY="Developer ID Application: Example Name (ABCDE12345)" \
NOTARY_KEYCHAIN_PROFILE=weft \
scripts/release.sh
```

The build signs the app from the innermost helper out. Packaging produces the zip and
disk image. With Apple signing credentials, notarization first covers the app, then the
disk image containing the stapled app. The release checks both tickets and writes the
Sparkle feeds. The local build product is `build/weft.app`.

## The DMG window

Opening `weft.dmg` shows a drag-to-install window modelled on Dia's installer (decoded from
its `.DS_Store`): 800×400 pt, no toolbar or sidebar, 212 pt icons with Weft at (190, 180)
and Applications at (610, 180), and a background with the install line and a chevron
between them. `scripts/package.sh` builds it with [dmgbuild](https://github.com/dmgbuild/dmgbuild),
which writes the Finder layout directly, so it needs no Finder scripting and runs on CI.
It installs a pinned dmgbuild into `build/dmgbuild-venv` on first use.

- `resources/dmg/settings.py`: window, icon size and positions, volume icon.
- Packaging renders the 1600×800 px Finder background from `resources/brand/weft-weave.jpg` and the Simplified Chinese and English instructions in `resources/dmg/Installer.xcstrings`. Run `swift scripts/make-dmg-background.swift` to preview it in `build/dmg/background.png`.

## What the signing covers

Order matters because each signature seals what is inside it:

1. the engine's helpers inside `Weft Framework.framework/Versions/Current/Helpers`: each helper
   app (pages, GPU, utilities, alerts, and the Aperitif ones that link the framework at launch)
   with `resources/WeftHelper.entitlements`, then `chrome_crashpad_handler`, `app_mode_loader`
   and `web_app_shortcut_copier`
2. the framework itself
3. Sparkle's `Autoupdate` and `Updater.app`, then `Sparkle.framework` (its XPC services are
   removed: they are only for sandboxed apps)
4. `Weft.app` with `resources/Weft.entitlements`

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
| `keychain-access-groups` = `<team>.com.zrr1999.weft.webauthn` | Chromium's Touch ID passkeys, stored in Weft's keychain group. `engine/chromium/patches/webauthn-keychain-access-group.patch` derives the group from the app's `application-identifier` (Chromium's branding has no team ID). |
| `com.apple.developer.web-browser.public-key-credential` | iCloud Keychain passkeys (Passwords app), through Chromium's own iCloud Keychain code. Managed: Apple must approve it. |

One-time setup, as the Account Holder:

1. Request the entitlement for `com.zrr1999.weft` at
   https://developer.apple.com/contact/request/macos-browsers-passkeys/ (Account Holder
   only). Apple reviews it and adds it as a managed capability, which then shows under
   the App ID's Additional Capabilities. The Touch ID group needs no approval.
2. Create a **Developer ID** provisioning profile for the explicit App ID
   `com.zrr1999.weft` and download it. Once the entitlement is approved, regenerate it and
   check that it is included: `security cms -D -i Weft.provisionprofile | grep -A1 public-key`.
3. Locally: `WEFT_PROVISIONING_PROFILE=Weft.provisionprofile` next to `WEFT_SIGN_IDENTITY`.
   CD reads `MACOS_PROVISIONING_PROFILE` from the `release` environment.

`build.sh` embeds the profile as `Contents/embedded.provisionprofile` and adds to
`Weft.entitlements` only what the profile grants (application and team identifier,
the keychain group, iCloud Keychain once approved), because macOS refuses to launch an
app that claims an entitlement its profile lacks. Ad-hoc builds never get them.

## iCloud sync

Settings ▸ General ▸ Sync keeps the sidebar, the settings and the shortcuts the same on the
user's Macs through Weft's iCloud Documents container (no server of Weft's own; a folder in
Dropbox or a similar service is the other option and needs nothing here). Apple grants iCloud
Documents to Developer ID apps through the provisioning profile (Supported capabilities,
macOS). One-time setup, as the Account Holder:

1. Identifiers → `com.zrr1999.weft` → Capabilities → tick **iCloud**, keep **Include CloudKit
   support** (the portal's default; Weft still claims only CloudDocuments), Configure → tick
   container `iCloud.com.zrr1999.weft` (register it under Identifiers → iCloud Containers first if
   the list is empty). Save.
2. Profiles → the Developer ID profile for `com.zrr1999.weft` → Edit → Save, so it carries the
   iCloud entitlements, then download it. Check:
   `security cms -D -i Weft.provisionprofile | grep -A3 ubiquity`.
3. Update the environment secret with `base64 -i Weft.provisionprofile | gh secret set MACOS_PROVISIONING_PROFILE --env release --repo zrr1999/weft`.

`build.sh` copies the container identifiers the profile grants into `Weft.entitlements`
(`ubiquity-container-identifiers`, `icloud-container-identifiers`, `icloud-services` =
CloudDocuments, `icloud-container-environment` = Production as Xcode's Developer ID export
claims it) and names the first in Info.plist (`NSUbiquitousContainers`), so the bundle
shows in iCloud Drive as a "Weft" folder. Without them the switch in Settings is off with a note.

To try it before the release profile has the entitlement, with an Apple Developer account of
your own: register an App ID in your namespace (say `io.example.weft.sync`) with iCloud
Documents and a container, make a Development profile for your Mac, and build with
`WEFT_BUNDLE_ID=io.example.weft.sync WEFT_SIGN_IDENTITY="Apple Development: …"
WEFT_PROVISIONING_PROFILE=<path> scripts/build.sh`. Run it with `WEFT_DATA_DIR`, since another
bundle identifier still uses Weft's data folder. Two such instances on one Mac share the
account's iCloud and sync within seconds; two Macs on one Apple ID is the full test.
`WEFT_SYNC_ICLOUD_DIR=<folder>` makes any build treat a folder as the container, for the
store test and a check without an entitlement.

## Safe Browsing

Chromium's phishing and malware lists come from Google's Safe Browsing API, which
needs an API key. Without one the lists never download and dangerous pages load
without a warning.

1. In the Google Cloud console, create a project, enable the **Safe Browsing API** and
   create an API key. Restrict it to that API: it ships inside the app, so anyone can
   read it.
2. Locally: `WEFT_GOOGLE_API_KEY=<key>` next to `WEFT_SIGN_IDENTITY`. In CI: the
   `WEFT_GOOGLE_API_KEY` secret. Never commit it.

`build.sh` writes it to Info.plist as `WeftGoogleAPIKey`, and the engine's bridge sets
`GOOGLE_API_KEY` from it before Chrome starts.

The key lives in the Google Cloud project `weft-browser`, restricted to the Safe Browsing
API. Every install shares its quota: 10,000 list updates and 10,000 lookups a day. A
running Weft fetches list updates 1–5 minutes after launch and then once a day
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

Weft updates itself the way Arc does, with [Sparkle 2](https://sparkle-project.org)
(`scripts/fetch-sparkle.sh` puts a pinned, checksummed release in `vendor/sparkle`). Every
8 hours it reads [the shared appcast](https://raw.githubusercontent.com/zrr1999/weft/updates/appcast.xml), downloads a newer `weft.zip` in
the background, installs it when Weft quits, or restarts into it by itself once the user
is away. Weft menu ▸ Check for Updates… and Settings ▸ General ▸ "Automatically update weft"
are the controls. Details and Arc's original are in `docs/arc-reverse-engineering.md`
("Software updates").

- **Signing key.** Updates are accepted only when `weft.zip` carries an EdDSA signature
  matching the public key embedded in the signed app. The release stops before writing its feeds if the keys differ. Generate the pair in the signing
  Mac's login keychain with `vendor/sparkle/bin/generate_keys --account weft` and
  set the `SPARKLE_PUBLIC_KEY` variable and the `SPARKLE_PRIVATE_KEY` secret in the `release` environment. Back it up
  (`generate_keys --account weft -x <file>`): without it, installed copies can never be
  updated again.
- **Appcast.** `scripts/release.sh` ends with `scripts/appcast.sh`, which signs the final
  `weft.zip` and writes `build/dist/appcast.xml`; the workflow uploads it with the other
  assets. The arm64 update archive is `weft.zip`. `WEFT_RELEASE_NOTES=<file.html>` adds release notes to the update window.
- **Version numbers.** Sparkle compares `CFBundleVersion`, the build number `build.sh`
  takes from the clock, so every release is newer than the last.
- **Dev builds** have no feed (`build.sh` drops `SUFeedURL` unless `WEFT_RELEASE=1`), so they
  never replace themselves with a release. To test, run a copy with
  `WEFT_UPDATE_FEED=http://127.0.0.1:8889/appcast.xml` (and `WEFT_UPDATE_IDLE_SECONDS=0` for
  the automatic restart) against a local appcast made with `WEFT_UPDATE_URL=… scripts/appcast.sh`.

### Stable and Nightly

Settings ▸ Advanced ▸ Update channel stores the choice on this Mac. Stable is the default,
including for a previous `new` selection. Only Nightly adds `nightly` to Sparkle's allowed
channels. It receives the higher build across both channels. Returning to Stable waits
for a higher stable build. A download already staged for installation can still install
on quit. Settings links to the stable DMG if an earlier version is needed.

**CD - Release** checks `main` daily at 18:17 UTC. It skips a commit already represented in
the live feed. Otherwise it increments the patch of the highest merged stable tag and
builds `vX.Y.Z-nightly.YYYYMMDD.RUN_ID`. Scheduled builds use the same signing, notarization,
iCloud and browser checks as Stable. Only after those checks does CD push a lightweight
tag at the scheduled commit and publish a GitHub prerelease. A manually pushed SemVer
prerelease also goes to Nightly. A manual rehearsal without a tag SHA publishes nothing.
**CE - Browser Regression** runs the longer tests separately.

Each release carries its own update item. After publication, `scripts/sparkle_feed.py`
keeps the latest item from each channel in a single `appcast.xml` on the orphan `updates`
branch. The publisher needs permission to create and fast-forward this branch and create
Nightly tags. A conflicting push or an older build fails without overwriting the feed.
Rerun the failed publication job with its original artifacts to retry. Weft 0.1.0 keeps
reading either legacy filename on GitHub's latest stable release until it upgrades.

`scripts/test-update-channels.sh` exercises Sparkle against a loopback feed. The
`update-channel-stable` scenario covers Settings, and `Tests/test_sparkle_feed.py` exercises
scheduling and publication against a local Git remote.

## The Chromium engine

Weft runs on Chrome's own framework with Weft's layer, patches and branding built in: the engine
([chromium-engine.md](chromium-engine.md)). `scripts/build-chromium.sh` builds it from a Chrome stable tag
(`CHROMIUM_TAG`, Apple silicon; ~45 GB for the checkout, 2–4 h on the M2 Max, official build with
ThinLTO and PGO, H.264/AAC), after `engine/chromium/apply.sh` puts the layer, the hooks, Weft's patches,
ungoogled-chromium's and the branding in the tree.

### Build and release responsibilities

1. **Build on Apple silicon.** Keep the Chromium checkout, toolchain and incremental output on a
   dedicated Mac. The [hosted macOS runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
   has less disk space than the source tree alone needs. If Actions schedules this work on a
   self-hosted Mac, run only trusted revisions there and keep the app signing credentials in CD.
2. **Verify and publish the engine.** Test the framework selected by `NEXT` in an isolated app.
   Publish the verified framework and its helpers as a versioned engine pre-release. Upload the archive,
   backport record and receipt. Keep the Chromium build directory on the Mac.
3. **Promote in a PR.** Review the published pin and backport record together. The existing
   [app release workflow](../.github/workflows/cd-release.yml) downloads that framework, runs
   the release checks, signs and notarizes the app. A source upgrade alone leaves CD on the
   previous engine, which must still pass the security check.

`engine/chromium/RELEASE` selects the published framework that the app, CI and release security check use.
Use `zrr1999/weft@engine-<version>-<n>` for the arm64 build. An unqualified tag also selects Weft by default.
During an upgrade, put the intended Weft pin in `engine/chromium/NEXT`. The Chromium builder, patch checks
and engine publisher use it while the app can still download the last published framework. Increment
the revision for every rebuild of the same Chrome version. The publisher refuses to replace an asset.

An `ENGINE_RELEASE` override in the same format selects its own Chromium version. For an arbitrary tag,
`ENGINE_URL` or a local `WEFT_ENGINE_OUT`, supply the actual four-part `ENGINE_VERSION` for the security check.

The release build runs `scripts/check-engine-update.sh --check` and fetches the pinned
arm64 engine before packaging. The hourly [engine check](../.github/workflows/ce-engine-security.yml)
also compares the pin with Chrome stable and records the result in Actions. If this
repository enables Issues, it opens or updates a tracking issue here. Set
`WEFT_ALLOW_OLD_ENGINE=1` for an urgent release with an older engine and record the reason
in the release notes.

### Engine CD

[CD - Chromium Engine](../.github/workflows/cd-chromium-engine.yml) compares the effective
source pin (`NEXT` if present, otherwise `RELEASE`) and the committed build inputs
on a PR and a push to main. A PR compares its merge tree with its first parent.
A push compares the entire push with the previous main commit. An app change, a
workflow edit or the promotion of the same candidate skips Chromium on both events.
Stage a new `NEXT` for a source change, including a patch to the same version of Chrome.
Without a candidate, a changed build input fails planning before it can consume a Mac.
A direct change to `RELEASE` can instead reuse an existing Weft engine: planning verifies
the published tag's build inputs, receipt and asset digests on both events, without
requesting a build or publishing anything.
The hourly security check runs independently.

On a PR, `manifold-macos-arm64-engine-pr` selects an isolated, disposable Apple
silicon Mac VM with Xcode and space to build Chromium. The workflow sends that label
together with `manifold-run-<run_id>-<run_attempt>` so Manifold routes a single-use
JIT runner to the exact run attempt. It compiles the sources without publishing or
exporting an artifact. Manifold keeps the trusted main engine label inaccessible to
PRs.

On main, a staged candidate with a matching tag commit, build receipt and asset digests
is already complete. A conflicting tag requires a new revision or recovery of the
interrupted release. For a new candidate, `manifold-macos-arm64-engine` selects a
dedicated headless Apple silicon Mac VM with Xcode, `jq` and a pre-seeded Chromium
tree (default `~/chromium.noindex`, overridable with `CHROMIUM_ROOT`). `build` runs `scripts/engine-cd.sh compile` to
rebuild from trusted sources and package the unverified candidate archive,
`BACKPORTS.json` and `engine-candidate.json`. A separate `verify` job on `xcode-27`
starts the virtual Retina display, runs `scripts/engine-cd.sh verify` to unpack the
candidate archive, verify the compiled bridge and engine fingerprints, run the web
feature, strict snapshot and CEF cookie migration checks with the default app settings
and snapshot recording disabled, and promote the verified bundle with
`engine-build.json`. Finally, a GitHub-hosted `ubuntu-latest` job has permission to
publish the verified archive, `BACKPORTS.json` and `engine-build.json`. It checks that
main still stages the same candidate and build inputs. Documentation and module map
edits leave an in-flight build valid. Verify the receipt against the tagged commit that
produced it.

Publication leaves `RELEASE`, `NEXT` and both app channels unchanged.
Download the backport record from the published engine
when preparing the promotion PR below. For an already-built candidate,
use the local adoption procedure below instead of recompiling it merely to enable CD.

### Build and test a candidate

On an Apple silicon Mac with Xcode, choose a dedicated checkout on a volume with room for the
sources, tools and build output. Set `CHROMIUM_ROOT` to an absolute path without spaces to place it
outside the default `~/chromium.noindex`. Sync installs depot_tools there if `gclient` is unavailable.
With `NEXT` set, use the same validation as CD. These scenarios need an unlocked
desktop; release mode fails if any is skipped.

    scripts/engine-cd.sh build "$PWD/build/engine-release"

For an existing framework, use the actual commit that produced it. The local
Git checkout must contain that commit; set `ORIGINAL_BUILD_COMMIT` to its SHA. Adoption checks that its engine inputs
match the current candidate and checks the framework's compiled markers and
version. It rebuilds the isolated Weft test app and runs the same scenarios,
but does not recompile Chromium.

    scripts/engine-cd.sh adopt "$ORIGINAL_BUILD_COMMIT" "$PWD/build/engine-release"

Both commands produce the archive, the backport record and the receipt.

If compilation was interrupted after generation, keep the same checkout and run
`scripts/build-chromium.sh build` to reuse the completed work. After a bridge or patch change,
run `apply` and `gen` again before `build`.

Resolve patch conflicts against the selected Chrome sources before continuing. `build-chromium.sh apply`
and `publish-engine.sh` stop when the new Chrome has a page hook
(`WebContentsDelegate` method) that `Tests/web-features.tsv` doesn't map ([web-features.md](web-features.md)).
The local publication check verifies both compiled fingerprints and checks this build's security fixes.

### Publish and promote

From the checkout that prepared the bundle, after pushing the tested candidate
to main, publish the same three assets as CD (requires GitHub release access):

    scripts/engine-cd.sh publish "$PWD/build/engine-release"

Run `scripts/engine-cd.sh plan` from the candidate checkout afterwards. It should
report that verified assets already exist for the candidate.
Review the published framework and promote its pin and backport record together in the PR.

    mv engine/chromium/NEXT engine/chromium/RELEASE
    cp build/engine-release/BACKPORTS.json engine/chromium/
    scripts/fetch-engine.sh
    scripts/check-engine-update.sh --check

The backport record applies only to the exact published repository and tag. Later patch edits cannot
change that record. Run the app checks on the download and rehearse CD on main before tagging the app.

## Homebrew

The existing `victorkildahl/tap/cra` cask distributes upstream Cra. Use the GitHub release
of weft to install this fork.
