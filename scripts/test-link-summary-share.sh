#!/bin/bash
# 5-Second Previews' Copy as Image (LinkSummaryShareImage) against Arc's own copy.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-link-summary-share.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/LinkSummaryCard.swift Packages/WeftCore/Sources/WeftCore/LinkSummaryShareBitmap.swift Sources/Weft/UI/LinkSummaryShareImage.swift \
  Tests/LinkSummaryShareImageTests.swift -o "$TEST_DIR/link-summary-share-tests"
"$TEST_DIR/link-summary-share-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/link-summary-share-tests" "$WEFT_TEST_KEEP/"
