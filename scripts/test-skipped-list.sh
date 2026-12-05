#!/bin/bash
# The import window's skipped list (SkippedList) off screen: a long list opens without building every row.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-skipped-list.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/ImportReport.swift Packages/WeftCore/Sources/WeftCore/ImportedAddress.swift \
  Packages/WeftCore/Sources/WeftCore/AppLinks.swift \
  Sources/Weft/UI/Onboarding/ImportColors.swift Sources/Weft/UI/Onboarding/SkippedList.swift \
  Tests/SkippedListTests.swift -o "$TEST_DIR/skipped-list-tests"
"$TEST_DIR/skipped-list-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/skipped-list-tests" "$WEFT_TEST_KEEP/"
