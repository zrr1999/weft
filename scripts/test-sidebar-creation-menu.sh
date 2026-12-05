#!/bin/bash
# The sidebar + menu (Arc's ArcMenu from the + button): rows, keys, clicks, the open/close animation
# and the + turning into an ×.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-creation-menu-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/UI/Sidebar/SidebarCreationMenu.swift \
  Sources/Weft/UI/Sidebar/List/ChevronTurnView.swift \
  Tests/SidebarCreationMenuTests.swift \
  -o "$TEST_DIR/creation-menu-tests"
"$TEST_DIR/creation-menu-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/creation-menu-tests" "$WEFT_TEST_KEEP/"
