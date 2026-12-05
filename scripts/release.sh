#!/bin/bash
# Full distributable build: build, sign, notarize, package, notarize the DMG, and
# write the Sparkle feeds for weft.zip on Apple silicon.
#   WEFT_VERSION=0.1.0 WEFT_SIGN_IDENTITY="Developer ID Application: …" scripts/release.sh
# Without WEFT_SIGN_IDENTITY it still produces an ad-hoc build and packages, so
# the pipeline can be exercised before certificates exist. The appcast needs the
# update signing key (SPARKLE_PRIVATE_KEY, or the "weft" key in the login keychain).
set -euo pipefail
cd "$(dirname "$0")/.."
export WEFT_VERSION="${WEFT_VERSION:-0.1.0}"
scripts/require-arm64.sh
export WEFT_BUILD="${WEFT_BUILD:-$(date +%Y%m%d%H%M)}"
# Release builds carry the update feed (scripts/build.sh drops it otherwise).
export WEFT_RELEASE=1
IDENTITY="${WEFT_SIGN_IDENTITY:--}"

# A release ships an engine with every security fix Chrome stable has shipped: Chromium fixes security bugs only in
# its newest builds. WEFT_ALLOW_OLD_ENGINE=1 ships the pinned one anyway (an urgent fix while the new engine
# is still building); say so in the release notes. WEFT_ENGINE=cef releases on CEF, with CEF's check.
if [[ "${WEFT_ENGINE:-chromium}" = cef ]]; then
  if [[ "${WEFT_ALLOW_OLD_CEF:-}" != 1 ]]; then
    scripts/check-cef-update.sh --check ||
      { echo "Release stopped: CEF is behind (WEFT_ALLOW_OLD_CEF=1 to ship it anyway)" >&2; exit 1; }
  fi
elif [[ "${WEFT_ALLOW_OLD_ENGINE:-}" != 1 ]]; then
  scripts/check-engine-update.sh --check ||
    { echo "Release stopped: the engine lacks Chrome stable's security fixes (WEFT_ALLOW_OLD_ENGINE=1 to ship it anyway)" >&2; exit 1; }
fi

# Until a promotion pins Stable, keep the fork's first published app release.
# Engine prereleases and tags inherited from Weft have no weft app to install.
repo=zrr1999/weft
WEFT_STABLE_VERSION="${WEFT_STABLE_VERSION:-$(tr -d '[:space:]' < scripts/stable-version)}"
if [[ -z "$WEFT_STABLE_VERSION" ]]; then
  first_tag=$(gh release list --repo "$repo" --exclude-drafts --exclude-pre-releases --order asc \
    --limit 1 --json tagName --jq '.[0].tagName // ""')
  WEFT_STABLE_VERSION="${first_tag#v}"
fi
export WEFT_STABLE_VERSION="${WEFT_STABLE_VERSION:-$WEFT_VERSION}"
STABLE_DIR="$(mktemp -d /tmp/weft-stable.XXXXXX)"
trap 'rm -rf "$STABLE_DIR"' EXIT

# WEFT_RESUME=<dir> (the Release workflow's rerun, or by hand): a CPU whose signed app, DMG and
# Apple submission id are in <dir> (scripts/keep-pending.sh wrote them when a run stopped while
# Apple was still checking) is not built again: its notarization is picked up where it was.
RESUME="${WEFT_RESUME:-}"
[[ -n "$RESUME" ]] || rm -rf build/dist
mkdir -p build/dist
APP="build/weft.app"
pending="$RESUME/arm64"
if [[ -n "$RESUME" && -f "$pending/weft.app.zip" && -f "$pending/weft.dmg" && -s "$pending/weft.dmg.submission" ]]; then
  echo "Resuming from $pending (submission $(cat "$pending/weft.dmg.submission"))"
  rm -rf "$APP" && mkdir -p "$(dirname "$APP")"
  ditto -x -k "$pending/weft.app.zip" "$(dirname "$APP")"
  cp "$pending/weft.dmg" "$pending/weft.dmg.submission" build/dist/
  scripts/fetch-sparkle.sh   # build.sh fetches it; the appcast below signs with it
  scripts/check-app-arch.sh "$APP"
else
  scripts/build.sh release
  rm -f "build/dist/weft.dmg.submission"
  # The DMG holds the app as signed; its notarization covers both, and notarize-dist.sh packs it again stapled.
  scripts/package.sh "$APP"
fi

# The web features (docs/web-features.md): file pickers, print, dialogs, prompts and choosers on this build, in
# the background while Apple notarizes it. 0.1.49 shipped with every upload button dead (#571) and print preview
# 3 pt tall (#574) because nothing tried them. On a copy (stapling writes into the app), on Apple silicon. WEFT_SKIP_WEB_FEATURES="<why>" releases without it; say why in the notes.
# Then the snapshots (scripts/scenario.sh snapshots): every scenario's snapshots against Tests/Snapshots on a 2x
# screen, one at a time, on the same copy. Two broke on main unseen when a PR gave a fixture its icons (22 Nov
# 2026): nothing ran them. WEFT_SKIP_SNAPSHOTS="<why>" releases without them.
WEB_FEATURES_PID=""
if [[ -z "${WEFT_SKIP_WEB_FEATURES:-}" ]] || [[ -z "${WEFT_SKIP_SNAPSHOTS:-}" ]]; then
  rm -rf build/web-features && mkdir -p build/web-features
  ditto "$APP" build/web-features/weft.app
  (
    # Each writes 0 or 1 (set -e would end the subshell on the first failure, before the snapshots ran).
    if [[ -z "${WEFT_SKIP_WEB_FEATURES:-}" ]]; then
      if WEFT_APP="$PWD/build/web-features/weft.app" WEFT_BUDGETS=report scripts/scenario.sh web-features \
        > build/web-features/run.log 2>&1; then echo 0; else echo 1; fi > build/web-features/web-features.status
    fi
    if [[ -z "${WEFT_SKIP_SNAPSHOTS:-}" ]]; then
      if WEFT_APP="$PWD/build/web-features/weft.app" scripts/scenario.sh snapshots \
        > build/web-features/snapshots.log 2>&1; then echo 0; else echo 1; fi > build/web-features/snapshots.status
    fi
  ) &
  WEB_FEATURES_PID=$!
fi
[[ -z "${WEFT_SKIP_WEB_FEATURES:-}" ]] || echo "web features skipped: $WEFT_SKIP_WEB_FEATURES" | tee "build/dist/web-features-arm64.txt"
[[ -z "${WEFT_SKIP_SNAPSHOTS:-}" ]] || echo "snapshots skipped: $WEFT_SKIP_SNAPSHOTS" | tee "build/dist/snapshots-arm64.txt"

if [[ "$IDENTITY" != "-" ]]; then
  # Two submissions (notarize-dist.sh): the DMG as packaged, whose ticket goes on the app, then the DMG
  # packed again with that stapled app. An install from the DMG then carries its ticket offline (GitHub #720).
  scripts/notarize-dist.sh "$APP" "build/dist/weft.dmg"
  # The DMG and the app inside it both carry their tickets, or the release stops.
  MNT="$(mktemp -d)"
  hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "build/dist/weft.dmg" > /dev/null
  if xcrun stapler validate -q "$MNT/weft.app"; then IN_DMG=stapled; else IN_DMG=missing; fi
  hdiutil detach -quiet "$MNT" || true
  [[ "$IN_DMG" = stapled ]] || { echo "Release stopped: weft.app in weft.dmg has no notarization ticket" >&2; exit 1; }
  xcrun stapler validate -q "build/dist/weft.dmg" ||
    { echo "Release stopped: weft.dmg has no notarization ticket" >&2; exit 1; }
  # Zip the stapled app: Sparkle updates and scripts/install.sh carry the ticket offline.
  ditto -c -k --keepParent "$APP" "build/dist/weft.zip"
  # On its own line so set -e fails the release when Gatekeeper rejects the app.
  spctl --assess --type execute --verbose=2 "$APP"
  echo "Gatekeeper accepts $APP"
else
  echo "Ad-hoc build: not notarized. Set WEFT_SIGN_IDENTITY and notary credentials for a distributable build." >&2
fi
if [[ -n "$WEB_FEATURES_PID" ]]; then
  echo "Waiting for the web features and snapshots on arm64 (build/web-features/run.log, snapshots.log)"
  wait "$WEB_FEATURES_PID" || true
  # Never left registered next to the installed Weft.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -u build/web-features/weft.app 2>/dev/null || true
  rm -rf build/web-features/weft.app
  if [[ -z "${WEFT_SKIP_WEB_FEATURES:-}" ]]; then
    cp build/scenarios/web-features.txt "build/dist/web-features-arm64.txt"
    cat "build/dist/web-features-arm64.txt"
    if [[ "$(cat build/web-features/web-features.status 2>/dev/null)" != 0 ]]; then
      tail -40 build/web-features/run.log >&2
      echo "Release stopped: a web feature is broken on this build (docs/web-features.md)." >&2
      echo "Fix it, or WEFT_SKIP_WEB_FEATURES=\"<why>\" to release anyway and say so in the notes." >&2
      exit 1
    fi
  fi
  if [[ -z "${WEFT_SKIP_SNAPSHOTS:-}" ]]; then
    cp build/scenarios/snapshots.txt "build/dist/snapshots-arm64.txt" 2>/dev/null || true
    cat build/web-features/snapshots.log
    if [[ "$(cat build/web-features/snapshots.status 2>/dev/null)" != 0 ]]; then
      echo "Release stopped: a snapshot differs from Tests/Snapshots on this build (build/scenarios/<name>/snapshots/*.diff.png)." >&2
      echo "Fix it, re-record an intended change (WEFT_SNAPSHOT_RECORD=1 scripts/scenario.sh <name>, on a Retina screen)," >&2
      echo "or WEFT_SKIP_SNAPSHOTS=\"<why>\" to release anyway and say so in the notes." >&2
      exit 1
    fi
  fi
fi
export WEFT_STABLE_FEED="$STABLE_DIR/appcast.xml"
if [[ "$WEFT_STABLE_VERSION" != "$WEFT_VERSION" ]]; then
  curl -fsSL -o "$WEFT_STABLE_FEED" \
    "https://github.com/$repo/releases/download/v$WEFT_STABLE_VERSION/appcast.xml"
else
  unset WEFT_STABLE_FEED  # this release is Stable itself
fi
# Installed copies update from the zip; the appcast must sign the final one.
scripts/appcast.sh "build/dist/weft.zip" "$APP" "${WEFT_RELEASE_NOTES:-}"
(cd build/dist && shasum -a 256 weft.zip weft.dmg > SHA256SUMS.txt)
echo "Release artifacts in build/dist:"
ls -la build/dist
