#!/bin/bash
# WebKitStores in a fresh process, as at launch, before anything has touched WebKit.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-webkit-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/WebKit/WebKitStores.swift Sources/Weft/Services/Persistence.swift Sources/Weft/Services/WeftLog.swift \
  Tests/WebKitStoresTests.swift -o "$TEST_DIR/webkit-tests"
"$TEST_DIR/webkit-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/webkit-tests" "$WEFT_TEST_KEEP/"
