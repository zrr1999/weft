#!/bin/bash
# Picture in Picture overlay under trackpad events: the real overlay window and view over a stand-in for Chromium's window (transparent, click-through), events routed by AppKit, no CEF (#534, #573).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-pip-overlay.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name WeftCEF \
  Tests/PictureInPictureSupport/WeftCEF.swift -o "$TEST_DIR/libWeftCEF.dylib" \
  -emit-module-path "$TEST_DIR/WeftCEF.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} -I "$TEST_DIR" -L "$TEST_DIR" -lWeftCEF \
  -Xlinker -rpath -Xlinker "$TEST_DIR" \
  Sources/Weft/UI/PictureInPicture/PictureInPictureChrome.swift Sources/Weft/UI/PictureInPicture/PictureInPictureControls.swift \
  Sources/Weft/UI/PictureInPicture/ChromiumPictureInPictureSeal.swift Sources/Weft/Services/TestGesture.swift \
  Packages/WeftCore/Sources/WeftCore/PictureInPicture*.swift \
  Tests/PictureInPictureSupport/AppServices.swift Tests/PictureInPictureOverlayTests.swift \
  -o "$TEST_DIR/pip-overlay-tests"
WEFT_DATA_DIR="$TEST_DIR" "$TEST_DIR/pip-overlay-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/pip-overlay-tests" "$WEFT_TEST_KEEP/"
