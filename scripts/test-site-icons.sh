#!/bin/bash
# SiteIconLoader and the favicon cache against a site on 127.0.0.1; no CEF or AppKit windows.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-site-icon-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
C=Packages/WeftCore/Sources/WeftCore
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "$C/SiteIconQueue.swift" "$C/SiteIcon.swift" "$C/FaviconKey.swift" "$C/FavoriteSelectionTint.swift" "$C/TabCustomIcon.swift" \
  Sources/Weft/Services/SiteIconLoader.swift Sources/Weft/Services/FaviconCache.swift \
  Sources/Weft/Services/Persistence.swift Packages/WeftCore/Sources/WeftCore/DataFolderPath.swift Sources/Weft/Services/WeftLog.swift Sources/Weft/Perf/Perf.swift "$C"/Perf/*.swift "$C/DateComparison.swift" \
  Tests/SiteIconLoaderTests.swift -o "$TEST_DIR/site-icon-tests"
# Each test in a data folder of its own: they all fetch from 127.0.0.1, and the cache keeps icons on disk.
for t in $("$TEST_DIR/site-icon-tests" --list); do WEFT_DATA_DIR="$TEST_DIR/$t" "$TEST_DIR/site-icon-tests" "$t"; done
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/site-icon-tests" "$WEFT_TEST_KEEP/"
