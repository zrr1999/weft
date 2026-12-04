#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-dns-menu.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/SecureDNS.swift Sources/Weft/UI/Settings/DNSProviderMenu.swift \
  Tests/DNSProviderMenuTests.swift -o "$TEST_DIR/dns-menu-tests"
"$TEST_DIR/dns-menu-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/dns-menu-tests" "$WEFT_TEST_KEEP/"
