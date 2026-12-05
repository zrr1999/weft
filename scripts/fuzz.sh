#!/bin/bash
# Mutated copies of the importer fixtures through their parsers, under AddressSanitizer
# (Tests/FuzzTests.swift). WEFT_FUZZ_ITERATIONS (default 20000) and WEFT_FUZZ_SEED; a crash
# leaves its input in build/fuzz/crash-input.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-fuzz.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p build/fuzz
xcrun swiftc -swift-version 5 -parse-as-library -sanitize=address -g \
  Packages/WeftCore/Sources/WeftCore/*.swift Packages/WeftCore/Sources/WeftCore/Perf/*.swift Sources/Weft/Perf/Perf.swift \
  Sources/Weft/Services/Import/*.swift \
  Sources/Weft/Services/SidebarStore.swift Sources/Weft/Services/SpaceHistory.swift Sources/Weft/Services/SidebarIntegrity.swift Sources/Weft/Services/Persistence.swift \
  Sources/Weft/Services/FaviconCache.swift \
  Sources/Weft/Services/SafeStorage.swift Sources/Weft/App/EngineFramework.swift Sources/Weft/Services/WeftLog.swift Sources/Weft/Services/Scheduler.swift \
  Tests/FuzzTests.swift -o "$TEST_DIR/fuzz"
WEFT_FUZZ_OUT="$PWD/build/fuzz" "$TEST_DIR/fuzz"
