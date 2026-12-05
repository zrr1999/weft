#!/bin/bash
# Native pinned-title font and current drawable-width contract, without CEF or visible windows.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-tidy-title-layout.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/TidyTitles.swift Sources/Weft/UI/Sidebar/List/TidyTitleLayout.swift \
  Sources/Weft/UI/Sidebar/List/TidyTitleSweep.swift \
  Tests/TidyTitleLayoutTests.swift -o "$TEST_DIR/tidy-title-layout-tests"
"$TEST_DIR/tidy-title-layout-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/tidy-title-layout-tests" "$WEFT_TEST_KEEP/"
