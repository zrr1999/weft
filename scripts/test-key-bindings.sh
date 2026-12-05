#!/bin/bash
# KeyBindingRegistry's command list: built-in actions, live folder plugin commands and the user's
# shortcuts, on a keybindings.json of its own (WEFT_DATA_DIR). No window or CEF.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-key-bindings.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/App/KeyBindings.swift Sources/Weft/Services/KeyboardLayoutCharacters.swift \
  Sources/Weft/Services/Persistence.swift Sources/Weft/Services/WeftLog.swift \
  Tests/KeyBindingsTests.swift -o "$TEST_DIR/key-binding-tests"
scripts/compile-localizations.sh "$TEST_DIR" resources/Localizable.xcstrings
mkdir -p "$TEST_DIR/data"
WEFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/key-binding-tests" "$TEST_DIR"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/key-binding-tests" "$WEFT_TEST_KEEP/"
