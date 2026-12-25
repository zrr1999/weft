#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-capture-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name WeftCEF \
  Tests/BrowserManagerSupport/WeftCEF.swift -o "$TEST_DIR/libWeftCEF.dylib" \
  -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" -L "$TEST_DIR" -lWeftCEF \
  -Xlinker -rpath -Xlinker "$TEST_DIR" \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/App/KeyBindings.swift Sources/Weft/Services/KeyboardLayoutCharacters.swift \
  Sources/Weft/Services/Persistence.swift Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/PageScript.swift \
  Sources/Weft/Services/RillPagePicker.swift \
  Sources/Weft/UI/Windows/CaptureOverlay.swift Sources/Weft/UI/Windows/CaptureEditing.swift Sources/Weft/UI/Windows/MainWindowController+Capture.swift \
  Sources/Weft/UI/Windows/LittleWindowController+Capture.swift \
  Tests/CaptureOverlaySupport/AppServices.swift Tests/CaptureOverlayTests.swift -o "$TEST_DIR/capture-tests"
WEFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/capture-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/capture-tests" "$WEFT_TEST_KEEP/"
