#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-rill-capture.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library $WEFT_TEST_SWIFTC_FLAGS \
  Packages/WeftCore/Sources/WeftCore/{MCPInputPlan,MCPProtocol,CaptureHandshake}.swift \
  Sources/Weft/Services/{MCPListener,MCPConnection,RillCaptureServer}.swift Tests/RillCaptureServerTests.swift -o "$TEST_DIR/rill-capture-tests"
"$TEST_DIR/rill-capture-tests"
[ -z "$WEFT_TEST_KEEP" ] || cp "$TEST_DIR/rill-capture-tests" "$WEFT_TEST_KEEP/"
