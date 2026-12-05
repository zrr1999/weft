#!/bin/bash
# Production sidebar lifecycle and shared hit geometry; no CEF/profile/input events.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-sidebar-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} Packages/WeftCore/Sources/WeftCore/FloatingSidebarGeometry.swift Packages/WeftCore/Sources/WeftCore/PageMargin.swift \
  Sources/Weft/UI/Windows/FloatingSidebar.swift Packages/WeftCore/Sources/WeftCore/SidebarBackdrop.swift \
  Packages/WeftCore/Sources/WeftCore/SidebarGlass.swift Packages/WeftCore/Sources/WeftCore/SpaceTheme.swift \
  Packages/WeftCore/Sources/WeftCore/TrafficLightLayout.swift \
  Packages/WeftCore/Sources/WeftCore/SidebarSide.swift \
  Packages/WeftCore/Sources/WeftCore/SidebarPresentation.swift \
  Tests/FloatingSidebarTests.swift \
  -o "$TEST_DIR/sidebar-tests"
"$TEST_DIR/sidebar-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/sidebar-tests" "$WEFT_TEST_KEEP/"
