#!/bin/bash
# The theme's grain over the main window: tiled by Core Animation, no window-sized backing store, same pixels.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-theme-noise.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/UI/ThemeNoise.swift Tests/ThemeNoiseTests.swift \
  -o "$TEST_DIR/theme-noise-tests"
"$TEST_DIR/theme-noise-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/theme-noise-tests" "$WEFT_TEST_KEEP/"
