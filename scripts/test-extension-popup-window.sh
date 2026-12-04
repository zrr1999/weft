#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-popup-window.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name WeftCEF \
  Tests/BrowserManagerSupport/WeftCEF.swift -o "$TEST_DIR/libWeftCEF.dylib" \
  -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" -L "$TEST_DIR" -lWeftCEF \
  -Xlinker -rpath -Xlinker "$TEST_DIR" \
  Sources/Weft/UI/Windows/ExtensionPopupWindow.swift Packages/WeftCore/Sources/WeftCore/ExtensionPopupFrame.swift Packages/WeftCore/Sources/WeftCore/ExtensionPopupFocus.swift Tests/ExtensionPopupWindowTests.swift \
  -o "$TEST_DIR/popup-window-tests"
"$TEST_DIR/popup-window-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/popup-window-tests" "$WEFT_TEST_KEEP/"
