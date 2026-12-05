#!/bin/bash
# Right-click or hold Back or Forward (#416): the history menu's view and window off screen, and
# the button's hold. WEFT_BACK_FORWARD_MENU_SNAPSHOT=<png> also draws the menu there.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-back-forward-menu-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/BackForwardMenu.swift \
  Sources/Weft/UI/Sidebar/SidebarCreationMenu.swift \
  Sources/Weft/UI/BackForwardMenuView.swift \
  Sources/Weft/UI/ButtonHold.swift \
  Tests/BackForwardMenuViewTests.swift \
  -o "$TEST_DIR/back-forward-menu-tests"
"$TEST_DIR/back-forward-menu-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/back-forward-menu-tests" "$WEFT_TEST_KEEP/"
