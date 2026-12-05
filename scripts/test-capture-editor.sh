#!/bin/bash
# Pixel and interaction checks for capture annotations.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-capture-editor-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/CaptureDrawing.swift Packages/WeftCore/Sources/WeftCore/DrawingResize.swift Packages/WeftCore/Sources/WeftCore/DrawingObjects.swift Packages/WeftCore/Sources/WeftCore/DrawingHistory.swift Packages/WeftCore/Sources/WeftCore/DrawingSnap.swift Packages/WeftCore/Sources/WeftCore/DrawingToolbar.swift Packages/WeftCore/Sources/WeftCore/DrawingTextBox.swift Packages/WeftCore/Sources/WeftCore/DrawingSelection.swift \
  Packages/WeftCore/Sources/WeftCore/SpaceTheme.swift Sources/Weft/UI/Windows/CaptureDrawingView.swift Sources/Weft/UI/Windows/DrawingColorPicker.swift \
  Packages/WeftCore/Sources/WeftCore/CaptureEditorLayout.swift Sources/Weft/UI/Windows/CaptureEditing.swift Sources/Weft/UI/Windows/CaptureEditor.swift \
  Tests/CaptureEditorTests.swift -o "$TEST_DIR/capture-editor-tests"
"$TEST_DIR/capture-editor-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/capture-editor-tests" "$WEFT_TEST_KEEP/"
