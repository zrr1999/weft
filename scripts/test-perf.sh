#!/bin/bash
# The performance recorder (#91) on a real main run loop: stalls, hang files with a stack, the
# session marker, ownership and the recording switch. Its files go to a temporary folder.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" == --observer-budget && -n "${WEFT_TEST_SWIFTC_FLAGS:-}" ]]; then
  echo "The observer budget must run without instrumentation." >&2
  exit 2
fi
TEST_DIR="$(mktemp -d /tmp/weft-perf-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/Perf/*.swift Packages/WeftCore/Sources/WeftCore/DateComparison.swift Sources/Weft/Perf/Perf.swift Sources/Weft/Perf/MainLoopObserver.swift \
  Sources/Weft/Perf/PerfSamplers.swift Sources/Weft/Perf/PerfFiles.swift Sources/Weft/Perf/PerfRecorder.swift \
  Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Persistence.swift Packages/WeftCore/Sources/WeftCore/DataFolderPath.swift \
  Tests/PerfTests.swift -o "$TEST_DIR/perf-tests"
"$TEST_DIR/perf-tests" "$@"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/perf-tests" "$WEFT_TEST_KEEP/"
