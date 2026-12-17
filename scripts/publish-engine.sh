#!/bin/bash
# Publishes the engine built by scripts/build-chromium.sh (Weft Framework.framework, with its helpers) as a GitHub
# release asset, where scripts/fetch-engine.sh (and CI) download it from. A pre-release, so releases/latest keeps
# pointing at the newest Weft.
#   scripts/publish-engine.sh --check    verify locally without publishing
#   scripts/publish-engine.sh --package DIR  verify and package without publishing
#   scripts/publish-engine.sh            create a new engine pre-release
set -euo pipefail
cd "$(dirname "$0")/.."

[[ $# == 0 || ( $# == 1 && $1 == --check ) || ( $# == 2 && $1 == --package ) ]] ||
  { echo "usage: $0 [--check | --package DIR]" >&2; exit 2; }
scripts/require-arm64.sh
source scripts/engine-version.sh --source
export GH_REPO="${GH_REPO:-zrr1999/weft}"
if [[ $ENGINE_REPO != "$GH_REPO" || $engine_source == custom || $ENGINE_RELEASE != "$pin" ]]; then
  echo "Select $GH_REPO@engine-<version>-<revision> in engine/chromium/NEXT before publishing." >&2
  exit 1
fi
ROOT="${CHROMIUM_ROOT:-$HOME/chromium.noindex}"
FW="$ROOT/src/out/Weft_arm64/Weft.app/Contents/Frameworks/Weft Framework.framework"
[ -d "$FW" ] || { echo "No engine at $FW; run scripts/build-chromium.sh" >&2; exit 1; }
built="$(cat "$ROOT/.weft-tag" 2>/dev/null || true)"
[ "$built" = "$ENGINE_VERSION" ] || { echo "The tree is Chrome ${built:-unknown}, expected $ENGINE_VERSION" >&2; exit 1; }
python3 -I engine/chromium/bridge-source.py --verify "$FW/Weft Framework" --engine-version "$ENGINE_VERSION"
# No engine goes out with a page hook nothing tests (docs/web-features.md).
python3 -I scripts/web-features.py --chromium "$ROOT/src" ||
  { echo "Not published: map the new page hooks in Tests/web-features.tsv first" >&2; exit 1; }
# Only this verified local build may claim the source tree's backports.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ENGINE_REPO="$ENGINE_REPO" ENGINE_RELEASE="$ENGINE_RELEASE" WEFT_ENGINE_PATCHES="$PWD/engine/chromium/patches" \
  scripts/check-engine-update.sh --check --record-backports "$WORK/BACKPORTS.json"
[[ ${1:-} != --check ]] || exit 0

if [[ -n $(git status --porcelain -- engine/chromium Sources/WeftCEF scripts) ]]; then
  echo "Commit the engine inputs before publishing the build." >&2
  exit 1
fi
if [[ ${1:-} != --package ]] && gh release view "$ENGINE_RELEASE" >/dev/null 2>&1; then
  echo "$ENGINE_RELEASE is already published. Increment the revision in engine/chromium/NEXT." >&2
  exit 1
fi

ASSET="$WORK/weft_framework_arm64.tar.xz"
# Symlinks kept (the framework's Versions/Current), extended attributes left out.
COPYFILE_DISABLE=1 tar -C "$(dirname "$FW")" -cJf "$ASSET" "Weft Framework.framework"
if [[ ${1:-} == --package ]]; then
  mkdir -p "$2"
  cp "$ASSET" "$WORK/BACKPORTS.json" "$2/"
  exit 0
fi

NOTES="Weft's engine for macOS, Apple silicon: Chrome ${ENGINE_VERSION}'s framework with Weft's layer, Weft's patches and ungoogled-chromium's (engine/chromium), built by scripts/build-chromium.sh. Downloaded by scripts/fetch-engine.sh; not a Weft release."
gh release create "$ENGINE_RELEASE" "$ASSET" --prerelease --latest=false --target "$(git rev-parse HEAD)" \
  --title "Engine ${ENGINE_VERSION}" --notes "$NOTES"
mkdir -p build/engine
cp "$WORK/BACKPORTS.json" build/engine/
echo "Published $ENGINE_RELEASE (arm64)"
