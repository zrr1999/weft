#!/bin/bash
# Verify the Chromium framework and optionally package it without release credentials.
# Publication goes through scripts/engine-cd.sh publish, with the full CD receipt.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ ( $# == 1 && $1 == --check ) || ( $# == 2 && $1 == --package ) ]] ||
  { echo "usage: $0 --check | --package DIR (publish with scripts/engine-cd.sh)" >&2; exit 2; }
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
ASSET="$WORK/weft_framework_arm64.tar.xz"
# Symlinks kept (the framework's Versions/Current), extended attributes left out.
COPYFILE_DISABLE=1 tar -C "$(dirname "$FW")" -cJf "$ASSET" "Weft Framework.framework"
mkdir -p "$2"
cp "$ASSET" "$WORK/BACKPORTS.json" "$2/"
