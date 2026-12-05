#!/bin/bash
# The engine's ad and tracker matching (Sources/WeftCEF/WeftContentBlocker.h, built into Chrome's framework
# by engine/chromium/weft) on Weft's own list, called from Swift through a C shim.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-content-blocker.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun clang++ -std=c++17 -O1 -I Sources/WeftCEF -I Tests/ContentBlockerSupport \
  -c Tests/ContentBlockerSupport/ContentBlockerShim.cpp -o "$TEST_DIR/shim.o"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  -import-objc-header Tests/ContentBlockerSupport/ContentBlockerShim.h \
  Tests/ContentBlockerTests.swift "$TEST_DIR/shim.o" -lc++ -o "$TEST_DIR/content-blocker-tests"
"$TEST_DIR/content-blocker-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/content-blocker-tests" "$WEFT_TEST_KEEP/"
