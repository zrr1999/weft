#!/bin/bash
# Decisions pulled out of the window controllers (extension clicks, DevTools toggle, feature flags).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d /tmp/weft-policy-tests.XXXXXX)"
trap 'rm -rf "$TEST_DIR"' EXIT
extra_flags=${WEFT_TEST_SWIFTC_FLAGS:-}
read -r -a swift_flags <<< "-swift-version 5 -parse-as-library ${extra_flags//$'\n'/ }"
xcrun swiftc "${swift_flags[@]}" \
  Sources/Weft/UI/Windows/ExtensionLaunch.swift Sources/Weft/Services/DevToolsToggle.swift Sources/Weft/App/FeatureFlags.swift \
  Sources/Weft/App/AppDelegate+Handoff.swift Sources/Weft/Services/Scheduler.swift \
  Sources/Weft/Services/MediaFolderScan.swift Packages/WeftCore/Sources/WeftCore/MediaLibrary.swift \
  Packages/WeftCore/Sources/WeftCore/SidebarSlidePage.swift \
  Packages/WeftCore/Sources/WeftCore/WheelSpaceSwitch.swift Sources/Weft/UI/Windows/SidebarWheel.swift \
  Tests/PolicyTests.swift -o "$TEST_DIR/policy-tests"
"$TEST_DIR/policy-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/policy-tests" "$WEFT_TEST_KEEP/"
