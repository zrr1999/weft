#!/bin/bash
# The command bar's address comes up selected from its start, not the end the field was scrolled to: a real NSTextField off screen, no CEF.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-field-editor-selection.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/UI/InlineTextField.swift Sources/Weft/UI/CommandBar/FieldEditorSelection.swift Tests/FieldEditorSelectionTests.swift \
  -o "$TEST_DIR/field-editor-selection-tests"
"$TEST_DIR/field-editor-selection-tests"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/field-editor-selection-tests" "$WEFT_TEST_KEEP/"
