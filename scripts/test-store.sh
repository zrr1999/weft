#!/bin/bash
# The production store, AppComposition and importers on a manual clock; no CEF or AppKit windows.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-store-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/Import/*.swift \
  Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift Sources/Weft/Services/Persistence.swift \
  Sources/Weft/Services/SettingsSyncService.swift Sources/Weft/Services/BundleDirectory.swift \
  Tests/Support/LegacyLiveFolderResults.swift Sources/Weft/Services/FaviconCache.swift Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift \
  Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift \
  Sources/Weft/App/AppComposition.swift Sources/Weft/App/FeatureFlags.swift \
  Tests/Support/ManualScheduler.swift Tests/StoreTests.swift Tests/BrowserStorePropertyTests.swift -o "$TEST_DIR/store-tests"
"$TEST_DIR/store-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/store-tests" "$WEFT_TEST_KEEP/"
