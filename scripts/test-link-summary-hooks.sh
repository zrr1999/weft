#!/bin/bash
# Actual SidebarStore/model refresh and production bootstrap binding; no Chromium/model inference.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-link-summary-hooks.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
xcrun swiftc -swift-version 5 -emit-module -emit-object -parse-as-library -module-name WeftCEF \
  Tests/LinkSummarySupport/WeftCEF.swift -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule" -o "$TEST_DIR/WeftCEF.o"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" "$TEST_DIR/WeftCEF.o" \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/Import/*.swift Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift \
  Sources/Weft/Services/Persistence.swift Sources/Weft/Services/SettingsSyncService.swift Sources/Weft/Services/BundleDirectory.swift \
  Tests/Support/LegacyLiveFolderResults.swift Sources/Weft/Services/FaviconCache.swift Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift \
  Sources/Weft/Services/ModelGeneration.swift \
  Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift Sources/Weft/Services/TidyTabsService.swift Sources/Weft/Services/TidyTabsModel.swift \
  Sources/Weft/Services/LinkSummaryFetch.swift Sources/Weft/Services/LinkSummaryImageFetch.swift Sources/Weft/Services/LinkSummaryService.swift \
  Sources/Weft/UI/LinkSummaryPreview.swift Sources/Weft/UI/LinkSummaryShareImage.swift Sources/Weft/UI/LinkSummaryEligibility.swift \
  Tests/Support/ManualScheduler.swift Tests/LinkSummaryHooksTests.swift -o "$TEST_DIR/link-summary-hooks-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/link-summary-hooks-tests" "$WEFT_TEST_KEEP/"
"$TEST_DIR/link-summary-hooks-tests" "$@"
