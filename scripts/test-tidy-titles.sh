#!/bin/bash
# The production pinned-title service and store, with a manual clock and deferred model answers.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-tidy-titles.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
# Compile the production drop value without its unrelated AppKit preview/autoscroller.
{ echo "import Foundation"; sed -n '/^struct SidebarListDrop:/,/^}/p' Sources/Weft/UI/Sidebar/SidebarListDrop.swift; } > "$TEST_DIR/SidebarListDrop.swift"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/Import/*.swift \
  Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift Sources/Weft/Services/Persistence.swift \
  Tests/Support/LegacyLiveFolderResults.swift Sources/Weft/Services/FaviconCache.swift Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift \
  Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift \
  Sources/Weft/Services/ModelGeneration.swift \
  Sources/Weft/Services/TidyTitlesService.swift Sources/Weft/Services/TidyTitlesModel.swift Sources/Weft/Services/TidyTabsService.swift Sources/Weft/Services/TidyTabsModel.swift \
  Sources/Weft/UI/Sidebar/List/TidyTitleLayout.swift \
  "$TEST_DIR/SidebarListDrop.swift" Sources/Weft/UI/Sidebar/List/SpaceListView+Drop.swift \
  Tests/Support/TidyTitlesServiceSupport.swift Tests/Support/ManualScheduler.swift Tests/Support/ModelErrors.swift \
  Tests/TidyTitlesServiceTests.swift -o "$TEST_DIR/tidy-titles-tests"
"$TEST_DIR/tidy-titles-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/tidy-titles-tests" "$WEFT_TEST_KEEP/"
