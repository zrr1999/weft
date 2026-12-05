#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-mcp-transport.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library $WEFT_TEST_SWIFTC_FLAGS \
  Packages/WeftCore/Sources/WeftCore/MCPInputPlan.swift \
  Packages/WeftCore/Sources/WeftCore/MCPProtocol.swift \
  Sources/Weft/Services/MCPListener.swift Sources/Weft/Services/MCPConnection.swift Tests/MCPTransportTests.swift -o "$TEST_DIR/mcp-tests"
"$TEST_DIR/mcp-tests"
python3 Tests/mcp_bridge_test.py "$TEST_DIR/mcp-tests"
[ -z "$WEFT_TEST_KEEP" ] || cp "$TEST_DIR/mcp-tests" "$WEFT_TEST_KEEP/"
