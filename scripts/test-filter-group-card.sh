#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-filter-group.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/SidebarSide.swift \
  Packages/WeftCore/Sources/WeftCore/FloatingSidebarGeometry.swift Packages/WeftCore/Sources/WeftCore/PageMargin.swift Sources/Weft/UI/Settings/SettingsKit.swift Sources/Weft/UI/Settings/FilterListGroupCard.swift \
  Tests/FilterListGroupCardTests.swift -o "$TEST_DIR/filter-group-tests"
"$TEST_DIR/filter-group-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/filter-group-tests" "$WEFT_TEST_KEEP/"
