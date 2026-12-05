#!/bin/bash
# Use the production tables and Apple's per-app language selection in a fresh process for each locale.
set -euo pipefail
cd "$(dirname "$0")/.."
stage="$(mktemp -d "${TMPDIR:-/tmp}/weft-localization.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/LocalizationTests.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
scripts/compile-localizations.sh "$app/Resources"
cp resources/Info.plist "$app/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleExecutable LocalizationTests' "$app/Info.plist"
core=Packages/WeftCore/Sources/WeftCore
source scripts/harness-weftcore.sh
xcrun swiftc -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  "${WEFTCORE[@]}" \
  "$core"/Mobile/{MobileBrowseForMe,MobileOnboarding,MobileSummary}.swift Tests/InterfaceLocalizationTests.swift \
  -o "$app/MacOS/LocalizationTests"
for language in zh-Hans en fr; do
  "$app/MacOS/LocalizationTests" -AppleLanguages "($language)" -AppleLocale de_DE "$language"
done
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$app/MacOS/LocalizationTests" "$WEFT_TEST_KEEP/"
