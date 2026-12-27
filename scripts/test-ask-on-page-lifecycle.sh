#!/bin/bash
# Actual store/settings/model notification boundaries, real per-window service and controlled browser/provider.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-ask-lifecycle.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-weftcore.sh
python3 - "$TEST_DIR/ProductionMaxSwitch.swift" <<'PYMAX'
from pathlib import Path
import sys
source = Path("Sources/Weft/UI/Settings/MaxPane.swift").read_text()
assignments = [line.strip() for line in source.splitlines() if line.strip().startswith("store.settings.") and line.strip().endswith(" = on")]
assert len(assignments) == 7  # the six on-device features and ChatGPT in the Command Bar (#828)
Path(sys.argv[1]).write_text("@MainActor func applyProductionMaxSwitch(_ store: SidebarStore, _ on: Bool) {\n" + "\n".join(assignments) + "\n}\n")
PYMAX
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/Import/*.swift Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift \
  Sources/Weft/Services/Persistence.swift Tests/Support/LegacyLiveFolderResults.swift Sources/Weft/Services/FaviconCache.swift \
  Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift \
  Sources/Weft/Services/ModelGeneration.swift \
  Sources/Weft/Services/TidyTabsService.swift Sources/Weft/Services/TidyTabsModel.swift Sources/Weft/Services/AskOnPageService.swift \
  Tests/Support/ManualScheduler.swift Tests/AskOnPageSupport/BrowserServices.swift \
  Tests/AskOnPageSupport/RealStoreServices.swift "$TEST_DIR/ProductionMaxSwitch.swift" Tests/AskOnPageLifecycleTests.swift -o "$TEST_DIR/ask-lifecycle-tests"
"$TEST_DIR/ask-lifecycle-tests" "$@"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/ask-lifecycle-tests" "$WEFT_TEST_KEEP/"
