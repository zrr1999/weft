#!/bin/bash
# build-chromium.sh [sync|apply|gen|build|all]: Weft's engine, Chrome's own framework with Weft's layer
# (docs/chromium-engine.md), from a Chrome stable tag.
#
#   sync   the tag at depth 1 with its Mac deps and Chrome's PGO profiles, then hooks (~40 min, ~30 GB)
#   apply  Weft's layer and hooks (engine/chromium/apply.sh)
#   gen    out/Weft_arm64/args.gn: official build, ThinLTO + PGO, H.264/AAC (proprietary_codecs)
#   build  the app (Weft.app, Weft's branding: the framework and its helpers)
#
# CHROMIUM_TAG (default from engine/chromium/NEXT or RELEASE), CHROMIUM_ROOT (default
# ~/chromium.noindex: .noindex keeps Spotlight out). Needs ~45 GB. Never edit this file
# while it runs (bash reads it as it goes).
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO/scripts/engine-version.sh" --source
CHROMIUM_TAG="${CHROMIUM_TAG:-${ENGINE_VERSION:?Set ENGINE_VERSION or CHROMIUM_TAG for a custom engine}}"
ROOT="${CHROMIUM_ROOT:-$HOME/chromium.noindex}"
"$REPO/scripts/require-arm64.sh"
DEPOT="${DEPOT_TOOLS:-$ROOT/depot_tools}"
# Reuse an existing depot_tools checkout from the old build layout.
if [ -z "${DEPOT_TOOLS:-}" ] && [ ! -d "$DEPOT" ] && [ -d "$HOME/cef-build.noindex/depot_tools" ]; then
  DEPOT="$HOME/cef-build.noindex/depot_tools"
fi
export PATH="$DEPOT:$PATH" DEPOT_TOOLS_UPDATE=0
OUT="out/Weft_arm64"

sync() {
  mkdir -p "$ROOT"
  if ! command -v gclient >/dev/null; then
    git clone --depth=1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "$DEPOT"
  fi
  # With automatic updates disabled, gclient skips the Python setup needed by gn and autoninja.
  local tools
  tools="$(dirname "$(command -v gclient)")"
  if [ -x "$tools/ensure_bootstrap" ] && ! "$tools/python-bin/python3" -V >/dev/null 2>&1; then
    "$tools/ensure_bootstrap"
    "$tools/python-bin/python3" -V
  fi
  cat > "$ROOT/.gclient" <<EOF
solutions = [{
  "name": "src",
  "url": "https://chromium.googlesource.com/chromium/src.git@refs/tags/$CHROMIUM_TAG",
  "managed": False,
  "custom_deps": {},
  "custom_vars": {"checkout_pgo_profiles": True},
}]
target_os = ["mac"]
EOF
  # Fetch one tag, even on a cold start. --with_tags pulls every Chromium tag.
  if [ -d "$ROOT/src/.git" ]; then
    (cd "$ROOT/src" && git fetch --depth=1 --no-tags origin "+refs/tags/$CHROMIUM_TAG:refs/tags/$CHROMIUM_TAG" \
      && git -c advice.detachedHead=false checkout -q "$CHROMIUM_TAG")
    local rev
    rev="$(cd "$ROOT/src" && git rev-parse HEAD)"
    (cd "$ROOT" && gclient sync --no-history --nohooks -D -r "src@$rev")
  else
    (cd "$ROOT" && gclient sync --no-history --nohooks -r "src@refs/tags/$CHROMIUM_TAG")
  fi
  (cd "$ROOT" && gclient runhooks)
  echo "$CHROMIUM_TAG" > "$ROOT/.weft-tag"
}

apply() {
  "$REPO/engine/chromium/apply.sh" "$ROOT/src"
  # Every way a page reaches its browser in this Chrome has a test, or a reason it needs none (docs/web-features.md):
  # a new Chrome's new page hook stops here until someone decides.
  python3 -I "$REPO/scripts/web-features.py" --chromium "$ROOT/src"
}

gen() {
  mkdir -p "$ROOT/src/$OUT"
  cat > "$ROOT/src/$OUT/args.gn" <<EOF
# Written by Weft's scripts/build-chromium.sh.
target_cpu = "arm64"
is_official_build = true
is_debug = false
is_component_build = false
symbol_level = 0
blink_symbol_level = 0
v8_symbol_level = 0
enable_dsyms = false
proprietary_codecs = true
ffmpeg_branding = "Chrome"
enable_widevine = true
disable_fieldtrial_testing_config = true
# enable_background_mode stays on: 157 no longer builds without it (//chrome/browser/background asserts);
# Weft turns background mode off at run time.
clang_use_chrome_plugins = false
EOF
  (cd "$ROOT/src" && gn gen "$OUT")
}

build() {
  (cd "$ROOT/src" && nice -n 15 autoninja -C "$OUT" chrome)
}

case "${1:-all}" in
  sync) sync ;;
  apply) apply ;;
  gen) gen ;;
  build) build ;;
  all) sync; apply; gen; build ;;
  *) echo "usage: $0 [sync|apply|gen|build|all]" >&2; exit 2 ;;
esac
