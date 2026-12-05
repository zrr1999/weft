#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-extension-state.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} Sources/Weft/Services/Import/ExtensionImporter.swift \
  Packages/WeftCore/Sources/WeftCore/ExtensionIcons.swift \
  Tests/ExtensionStateTests.swift -o "$TEST_DIR/extension-state-tests"
"$TEST_DIR/extension-state-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/extension-state-tests" "$WEFT_TEST_KEEP/"
