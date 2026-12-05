#!/bin/bash
# Docked page/DevTools windows stay square however AppKit asks for their corners: real windows off screen, no CEF (#400).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-window-corners.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/UI/Windows/ChromiumWindowCorners.swift Tests/ChromiumWindowCornersTests.swift \
  -o "$TEST_DIR/chromium-window-corners-tests"
"$TEST_DIR/chromium-window-corners-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/chromium-window-corners-tests" "$WEFT_TEST_KEEP/"
