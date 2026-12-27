#!/bin/bash
# Production preview lifecycle against controlled fetch/model boundaries, no CEF/model inference.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-link-summary-service.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
C=Packages/WeftCore/Sources/WeftCore
{ echo "import Foundation"; sed -n '/^public enum SiteKey {/,/^}/p' "$C/LinkRouting.swift"; } > "$TEST_DIR/SiteKey.swift"
xcrun swiftc -swift-version 5 -emit-module -emit-object -parse-as-library -module-name WeftCEF \
  Tests/LinkSummarySupport/WeftCEF.swift -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule" -o "$TEST_DIR/WeftCEF.o"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" \
  "$C/LinkSummary.swift" "$C/LinkSummaryCard.swift" "$C/LinkSummaryShareBitmap.swift" "$C/ThemeTones.swift" "$C/SpaceTheme.swift" "$C/SpaceThemeVariants.swift" \
  "$TEST_DIR/SiteKey.swift" "$TEST_DIR/WeftCEF.o" Sources/Weft/Services/Scheduler.swift Tests/Support/ManualScheduler.swift Tests/Support/ModelErrors.swift \
  Sources/Weft/Services/ModelGeneration.swift \
  Sources/Weft/Services/LinkSummaryFetch.swift Sources/Weft/Services/LinkSummaryImageFetch.swift Sources/Weft/Services/LinkSummaryService.swift Sources/Weft/UI/LinkSummaryPreview.swift Sources/Weft/UI/LinkSummaryShareImage.swift \
  Tests/LinkSummarySupport/ModelAvailability.swift Tests/LinkSummaryFetchTests.swift Tests/LinkSummaryServiceTests.swift -o "$TEST_DIR/link-summary-service-tests"
"$TEST_DIR/link-summary-service-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/link-summary-service-tests" "$WEFT_TEST_KEEP/"
