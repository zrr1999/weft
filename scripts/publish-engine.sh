#!/bin/bash
# Publishes the engine built by scripts/build-chromium.sh (Weft Framework.framework, with its helpers) as a GitHub
# release asset, where scripts/fetch-engine.sh (and CI) download it from. A pre-release, so releases/latest keeps
# pointing at the newest Weft.
#   scripts/publish-engine.sh
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/require-arm64.sh
export GH_REPO="${GH_REPO:-zrr1999/weft}"
source scripts/engine-version.sh
: "${ENGINE_VERSION:?Set ENGINE_VERSION to publish a custom engine}"
ROOT="${CHROMIUM_ROOT:-$HOME/chromium.noindex}"
FW="$ROOT/src/out/Weft_arm64/Weft.app/Contents/Frameworks/Weft Framework.framework"
[ -d "$FW" ] || { echo "No engine at $FW; run scripts/build-chromium.sh" >&2; exit 1; }
python3 -I engine/chromium/bridge-source.py --verify "$FW/Weft Framework"
built="$(cat "$ROOT/.weft-tag" 2>/dev/null || true)"
[ -z "$built" ] || [ "$built" = "$ENGINE_VERSION" ] || { echo "The tree is Chrome $built, expected $ENGINE_VERSION" >&2; exit 1; }
# No engine goes out with a page hook nothing tests (docs/web-features.md).
python3 -I scripts/web-features.py --chromium "$ROOT/src" ||
  { echo "Not published: map the new page hooks in Tests/web-features.tsv first" >&2; exit 1; }

WORK="$(mktemp -d)"
ASSET="$WORK/weft_framework_arm64.tar.xz"
# Symlinks kept (the framework's Versions/Current), extended attributes left out.
COPYFILE_DISABLE=1 tar -C "$(dirname "$FW")" -cJf "$ASSET" "Weft Framework.framework"
NOTES="Weft's engine for macOS, Apple silicon: Chrome ${ENGINE_VERSION}'s framework with Weft's layer, Weft's patches and ungoogled-chromium's (engine/chromium), built by scripts/build-chromium.sh. Downloaded by scripts/fetch-engine.sh; not a Weft release."
if gh release view "$ENGINE_RELEASE" >/dev/null 2>&1; then
  gh release upload "$ENGINE_RELEASE" "$ASSET" --clobber
else
  gh release create "$ENGINE_RELEASE" "$ASSET" --prerelease --latest=false --title "Engine ${ENGINE_VERSION}" --notes "$NOTES"
fi
rm -rf "$WORK"
echo "Published $ENGINE_RELEASE (arm64)"
