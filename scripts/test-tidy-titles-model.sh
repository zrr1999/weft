#!/bin/bash
# Tidy Tab Titles' model adapter and Arc's answer schema, without CEF or an app window.
# --real also asks the Mac's own model (needs Apple Intelligence) and prints the names it picks.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-tidy-titles-model.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/Services/ModelGeneration.swift \
  Packages/WeftCore/Sources/WeftCore/TidyTitles.swift Sources/Weft/Services/TidyTitlesModel.swift \
  Sources/Weft/UI/Sidebar/List/TidyTitleLayout.swift \
  Tests/TidyTitlesModelTests.swift -o "$TEST_DIR/tidy-titles-model-tests"
"$TEST_DIR/tidy-titles-model-tests" "$@"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/tidy-titles-model-tests" "$WEFT_TEST_KEEP/"
