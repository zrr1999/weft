#!/bin/bash
# Downloads the pinned engine (Chrome's framework with Weft's layer and patches, built by
# scripts/build-chromium.sh and published by scripts/publish-engine.sh) into vendor/engine
# (ENGINE_DIR overrides). Safe to re-run;
# skips what is already there. docs/chromium-engine.md says what the engine is.
set -euo pipefail
cd "$(dirname "$0")/.."

ENGINE_VERSION="${ENGINE_VERSION:-159.0.8154.45}"
# Bump the suffix when the build changes but the Chrome version does not.
ENGINE_RELEASE="${ENGINE_RELEASE:-engine-${ENGINE_VERSION}-26}"
scripts/require-arm64.sh
ENGINE_REPO="${ENGINE_REPO:-VictorKildahl/cra}"
DIR="${ENGINE_DIR:-vendor/engine}"
asset=weft_framework_arm64.tar.xz
[ "$ENGINE_REPO" != VictorKildahl/cra ] || asset=cra_framework_arm64.tar.xz
URL="${ENGINE_URL:-https://github.com/${ENGINE_REPO}/releases/download/${ENGINE_RELEASE}/$asset}"
source scripts/engine-framework.sh

if engine_framework "$DIR" >/dev/null && [ "$(cat "$DIR/.weft-source" 2>/dev/null || cat "$DIR/.cra-source" 2>/dev/null)" = "$URL" ]; then
  exit 0
fi
echo "Downloading the engine ${ENGINE_RELEASE} (arm64)..."
rm -rf "$DIR-download"
mkdir -p "$DIR-download"
python3 scripts/download-engine.py "$URL" "$DIR-download/engine.tar.xz"
tar -xJf "$DIR-download/engine.tar.xz" -C "$DIR-download"
name=$(engine_framework "$DIR-download") || { echo "No engine framework in $URL" >&2; exit 1; }
rm -rf "$DIR"
mkdir -p "$DIR"
mv "$DIR-download/$name.framework" "$DIR/"
rm -rf "$DIR-download"
echo "$URL" > "$DIR/.weft-source"
