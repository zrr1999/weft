#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-extension-migration.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name WeftCEF \
  Tests/ExtensionStoreSupport/WeftCEF.swift -o "$TEST_DIR/libWeftCEF.dylib" \
  -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  -I "$TEST_DIR" -L "$TEST_DIR" -lWeftCEF -Xlinker -rpath -Xlinker "$TEST_DIR" \
  Packages/WeftCore/Sources/WeftCore/ExtensionProfiles.swift \
  Packages/WeftCore/Sources/WeftCore/WebStoreInstalls.swift \
  Packages/WeftCore/Sources/WeftCore/SharedExtensions.swift \
  Packages/WeftCore/Sources/WeftCore/UnpackedCopies.swift \
  Packages/WeftCore/Sources/WeftCore/ExtensionCopyRemovals.swift \
  Packages/WeftCore/Sources/WeftCore/PinnedExtensions.swift \
  Packages/WeftCore/Sources/WeftCore/ExtensionActionState.swift \
  Packages/WeftCore/Sources/WeftCore/ExtensionBadge.swift \
  Packages/WeftCore/Sources/WeftCore/ExtensionIcons.swift \
  Packages/WeftCore/Sources/WeftCore/ExtensionProxyControl.swift \
  Packages/WeftCore/Sources/WeftCore/ExtensionIncognito.swift \
  Packages/WeftCore/Sources/WeftCore/OtherBrowserData.swift \
  Sources/Weft/Services/Import/ExtensionImporter.swift Sources/Weft/Services/ExtensionStore.swift \
  Tests/ExtensionStoreSupport/AppServices.swift Tests/ExtensionStoreMigrationTests.swift \
  -o "$TEST_DIR/extension-migration-tests"
WEFT_DATA_DIR="$TEST_DIR/data" "$TEST_DIR/extension-migration-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/extension-migration-tests" "$WEFT_TEST_KEEP/"
