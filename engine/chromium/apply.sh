#!/bin/bash
# apply.sh <chromium src>: puts Weft's engine layer into a Chromium checkout. Idempotent.
#   - copies engine/chromium/weft to <src>/weft (built into Chrome's framework as //weft:core)
#   - Chrome's hooks: chrome/browser/weft_engine_hooks.h, ChromeBrowserMainParts::Create adds Weft's startup
#     part, ChromeBrowserMainPartsMac leaves Weft's NSApp delegate and menu alone, the framework exports WeftEngineMain and the bridge's classes (framework.exports and .order), chrome_dll depends on //weft:core
#   - Weft's branding (branding/BRANDING, Weft's icon)
#   - Weft's changes to Chrome's own code (patches/series)
#   - a stand-in Widevine signer (Weft plays DRM through WebKit, not Widevine)
# docs/chromium-engine.md says what the layer is for.
set -euo pipefail
SRC="$(cd "$1" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -f "$SRC/chrome/app/chrome_main.cc" ] || { echo "not a Chromium src: $SRC" >&2; exit 1; }

rsync -a --delete --exclude=/bridge.mm "$HERE/weft/" "$SRC/weft/"
# The bridge implements the app's header (Sources/WeftCEF/include/WeftCEF.h).
cp "$HERE/../../Sources/WeftCEF/include/WeftCEF.h" "$SRC/weft/WeftCEF.h"
cp "$HERE/../../Sources/WeftCEF/WeftContentBlocker.h" "$SRC/weft/WeftContentBlocker.h"
cp "$HERE/hooks/weft_engine_hooks.h" "$SRC/chrome/browser/weft_engine_hooks.h"
cp "$HERE/hooks/weft_permission_hook.h" "$SRC/chrome/browser/weft_permission_hook.h"
# Weft's name, bundle id and icon for Chrome's framework and helpers ("Weft Framework", "Weft Helper (Renderer)", and
# the Alerts helper macOS lists notifications under). Written only when different, so a rerun rebuilds nothing.
cmp -s "$HERE/branding/BRANDING" "$SRC/chrome/app/theme/chromium/BRANDING" ||
  cp "$HERE/branding/BRANDING" "$SRC/chrome/app/theme/chromium/BRANDING"
cmp -s "$HERE/../../resources/AppIcon.icns" "$SRC/chrome/app/theme/chromium/mac/app.icns" ||
  cp "$HERE/../../resources/AppIcon.icns" "$SRC/chrome/app/theme/chromium/mac/app.icns"
# Google's Widevine signer isn't in public checkouts; an official build of Chrome's framework runs it.
if [ ! -f "$SRC/third_party/widevine/scripts/signature_generator.py" ]; then
  mkdir -p "$SRC/third_party/widevine/scripts"
  cp "$HERE/hooks/widevine_signature_generator.py" "$SRC/third_party/widevine/scripts/signature_generator.py"
fi

# Weft's changes to Chrome's own code (patches/series) and its startup hooks, each file rebuilt from Chrome's own copy
# and written only when it comes out different (apply-patches.py).
python3 -I "$HERE/apply-patches.py" "$SRC"

# Chrome code that CHECKs it found a UI element crashes Weft, whose pages belong to a hidden Browser
# (crash-clear-browsing-data-cancel): a new Chrome that adds one stops here until it gets a patch.
python3 "$HERE/check-element-checks.py" "$SRC" || exit 1

# Stamp only a successfully patched tree. Read the checkout's version, not the requested tag.
version="$(cut -d= -f2 "$SRC/chrome/VERSION" | paste -sd. -)"
(cd "$HERE/../.." && python3 -I engine/chromium/bridge-source.py --write "$SRC/weft/bridge.mm" --engine-version "$version")
