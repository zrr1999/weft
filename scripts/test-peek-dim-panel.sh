#!/bin/bash
# The click catcher behind a Peek (PeekDimPanel) and the focus rule for page windows hung on Weft windows (ChromiumChildFocus).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-peek-panel.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/PeekLayout.swift Sources/Weft/UI/Windows/PeekDimPanel.swift \
  Sources/Weft/UI/Windows/ChromiumChildFocus.swift Tests/PeekDimPanelTests.swift \
  -o "$TEST_DIR/peek-panel-tests"
"$TEST_DIR/peek-panel-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/peek-panel-tests" "$WEFT_TEST_KEEP/"
