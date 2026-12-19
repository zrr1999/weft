#!/bin/bash
# The production grouping adapter and SDK schema, without CEF or an app window.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-tidy-tabs-model.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/Services/ModelGeneration.swift \
  Packages/WeftCore/Sources/WeftCore/TidyTabs.swift Sources/Weft/Services/TidyTabsModel.swift \
  Tests/TidyTabsModelTests.swift -o "$TEST_DIR/tidy-tabs-model-tests"
"$TEST_DIR/tidy-tabs-model-tests" "$@"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/tidy-tabs-model-tests" "$WEFT_TEST_KEEP/"
