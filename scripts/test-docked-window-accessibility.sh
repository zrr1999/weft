#!/bin/bash
# Docked child windows answer accessibility as parts of their parent window (#391); real
# offscreen windows, no CEF, no accessibility permission, no input events.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-docked-ax-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} Sources/Weft/UI/Windows/DockedWindowAccessibility.swift \
  Packages/WeftCore/Sources/WeftCore/WindowManagers.swift \
  Tests/DockedWindowAccessibilityTests.swift \
  -o "$TEST_DIR/docked-ax-tests"
"$TEST_DIR/docked-ax-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/docked-ax-tests" "$WEFT_TEST_KEEP/"
