#!/bin/bash
# Actual Tidy Tabs lifecycle and store with controlled inference; no CEF, model or native UI.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-tidy-tabs-service.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/Import/*.swift \
  Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift Sources/Weft/Services/Persistence.swift \
  Tests/Support/LegacyLiveFolderResults.swift Sources/Weft/Services/FaviconCache.swift Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift \
  Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift \
  Sources/Weft/Services/ModelGeneration.swift \
  Sources/Weft/Services/TidyTabsService.swift Sources/Weft/Services/TidyTabsModel.swift \
  Tests/Support/ManualScheduler.swift \
  Tests/TidyTabsServiceTests.swift -o "$TEST_DIR/tidy-tabs-service-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/tidy-tabs-service-tests" "$WEFT_TEST_KEEP/"
"$TEST_DIR/tidy-tabs-service-tests"
