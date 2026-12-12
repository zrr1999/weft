#!/bin/bash
# The production store, AppComposition and importers on a manual clock; no CEF or AppKit windows.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-store-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
source scripts/harness-store.sh
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" "${STORE_SOURCES[@]}" Tests/StoreTests.swift Tests/BrowserStorePropertyTests.swift -o "$TEST_DIR/store-tests"
"$TEST_DIR/store-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/store-tests" "$WEFT_TEST_KEEP/"
