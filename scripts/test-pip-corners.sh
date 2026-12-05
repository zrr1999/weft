#!/bin/bash
# Picture in Picture hover controls stay inside the window's rounded corners: the real controls in an off-screen window, no CEF (#463).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-pip-corners.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/UI/PictureInPicture/PictureInPictureControls.swift \
  Packages/WeftCore/Sources/WeftCore/PictureInPictureLayout.swift Packages/WeftCore/Sources/WeftCore/PictureInPictureScrubber.swift Packages/WeftCore/Sources/WeftCore/PictureInPictureThrow.swift \
  Packages/WeftCore/Sources/WeftCore/PictureInPictureGesture.swift \
  Tests/PictureInPictureCornersTests.swift \
  -o "$TEST_DIR/pip-corners-tests"
"$TEST_DIR/pip-corners-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/pip-corners-tests" "$WEFT_TEST_KEEP/"
