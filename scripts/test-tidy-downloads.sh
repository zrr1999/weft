#!/bin/bash
# Production download service and store with suspended inference; no CEF or windows.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-tidy-downloads-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
xcrun swiftc -swift-version 5 -parse-as-library -emit-module -emit-object -module-name WeftCEF \
  Tests/Support/TidyDownloadsCEF.swift -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule" -o "$TEST_DIR/WeftCEF.o"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" "$TEST_DIR/WeftCEF.o" \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/Import/*.swift \
  Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift Sources/Weft/Services/Persistence.swift \
  Sources/Weft/Services/SettingsSyncService.swift Sources/Weft/Services/BundleDirectory.swift \
  Sources/Weft/Services/FaviconCache.swift Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift \
  Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift \
  Sources/Weft/Services/ModelGeneration.swift \
  Sources/Weft/Services/TidyDownloadsService.swift Sources/Weft/Services/TidyDownloadFiles.swift Sources/Weft/Services/TidyTabsService.swift Sources/Weft/Services/TidyTabsModel.swift \
  Sources/Weft/Services/DownloadHistory.swift Sources/Weft/Services/DownloadDestinations.swift \
  Tests/Support/TidyDownloadsHistory.swift Tests/Support/ManualScheduler.swift Tests/TidyDownloadsServiceTests.swift -o "$TEST_DIR/tidy-downloads-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/tidy-downloads-tests" "$WEFT_TEST_KEEP/"
"$TEST_DIR/tidy-downloads-tests"
