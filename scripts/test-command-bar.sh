#!/bin/bash
# Real controller, suggestions and store with a throwaway profile and no browser process.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-command-bar-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
source scripts/harness-store.sh
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name WeftCEF \
  Tests/CommandBarSupport/WeftCEF.swift -o "$TEST_DIR/libWeftCEF.dylib" \
  -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" -L "$TEST_DIR" -lWeftCEF \
  -Xlinker -rpath -Xlinker "$TEST_DIR" "${WEFTCORE[@]}" "${STORE_SOURCES[@]}" \
  Sources/Weft/App/KeyBindings.swift Sources/Weft/Services/KeyboardLayoutCharacters.swift \
  Sources/Weft/Services/{SuggestionEngine,ChromiumHistory,SearchSuggestions,SearchEngines}.swift \
  Sources/Weft/UI/CommandBar/{CommandBarController,CommandBarDeveloperInput}.swift \
  Tests/CommandBarTests.swift -o "$TEST_DIR/command-bar-tests"
mkdir "$TEST_DIR/data"
WEFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/command-bar-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/command-bar-tests" "$WEFT_TEST_KEEP/"
