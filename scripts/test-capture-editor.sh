#!/bin/bash
# Pixel and interaction checks for capture annotations.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-capture-editor-tests.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} \
  Packages/CraCore/Sources/CraCore/CaptureDrawing.swift Packages/CraCore/Sources/CraCore/DrawingResize.swift Packages/CraCore/Sources/CraCore/DrawingObjects.swift Packages/CraCore/Sources/CraCore/DrawingHistory.swift Packages/CraCore/Sources/CraCore/DrawingSnap.swift Packages/CraCore/Sources/CraCore/DrawingToolbar.swift Packages/CraCore/Sources/CraCore/DrawingTextBox.swift Packages/CraCore/Sources/CraCore/DrawingSelection.swift \
  Packages/CraCore/Sources/CraCore/SpaceTheme.swift Sources/Cra/UI/Windows/CaptureDrawingView.swift Sources/Cra/UI/Windows/DrawingColorPicker.swift \
  Packages/CraCore/Sources/CraCore/CaptureEditorLayout.swift Sources/Cra/UI/Windows/CaptureEditing.swift Sources/Cra/UI/Windows/CaptureEditor.swift \
  Tests/CaptureEditorTests.swift -o "$TEST_DIR/capture-editor-tests"
"$TEST_DIR/capture-editor-tests"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/capture-editor-tests" "$CRA_TEST_KEEP/"
