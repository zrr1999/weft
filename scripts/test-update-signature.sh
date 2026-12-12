#!/bin/bash
# Sign a disposable arm64 update and verify it with the key embedded in its host app.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/fetch-sparkle.sh
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/weft.app"
mkdir -p "$app/Contents/MacOS"
sed -e 's/__VERSION__/1.0.0/' -e 's/__BUILD__/200/' resources/Info.plist > "$app/Contents/Info.plist"
echo 'int main(void) { return 0; }' | xcrun clang -arch arm64 -x c - -o "$app/Contents/MacOS/Weft"
xcrun swift - "$work" <<'SWIFT'
import CryptoKit
import Foundation
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for name in ["release", "other"] {
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.base64EncodedData().write(to: dir.appendingPathComponent(name + ".key"))
    try key.publicKey.rawRepresentation.base64EncodedData().write(to: dir.appendingPathComponent(name + ".pub"))
}
SWIFT
if /usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' resources/Info.plist >/dev/null 2>&1; then
  echo "The source Info.plist supplies a signing key to every fork." >&2
  exit 1
fi
SPARKLE_PUBLIC_KEY="$(cat "$work/release.pub")" xcrun swift scripts/sparkle-key.swift "$app/Contents/Info.plist"
cp "$app/Contents/Info.plist" "$work/installed.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 100' "$work/installed.plist"
ditto -c -k --keepParent "$app" "$work/weft.zip"
if SPARKLE_PRIVATE_KEY="$(cat "$work/other.key")" scripts/appcast.sh "$work/weft.zip" "$app" >/dev/null 2>&1; then
  echo "An update signed by a different key reached the feed." >&2
  exit 1
fi
[[ ! -e "$work/appcast.xml" ]]
SPARKLE_PRIVATE_KEY="$(cat "$work/release.key")" scripts/appcast.sh "$work/weft.zip" "$app" >/dev/null
[[ -s "$work/appcast.xml" && -s "$work/appcast-stable.xml" ]]
signature=$(xmllint --xpath 'string(//*[local-name()="enclosure"]/@*[local-name()="edSignature"])' "$work/appcast.xml")
xcrun swift scripts/sparkle-key.swift "$work/installed.plist" "$work/weft.zip" "$signature"
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.0.1-nightly.20261212.1' "$app/Contents/Info.plist"
rm "$work/appcast-stable.xml"
ditto -c -k --keepParent "$app" "$work/weft.zip"
SPARKLE_PRIVATE_KEY="$(cat "$work/release.key")" scripts/appcast.sh "$work/weft.zip" "$app" >/dev/null
[[ ! -e "$work/appcast-stable.xml" ]]
[[ $(xmllint --xpath 'string(//*[local-name()="item"]/*[local-name()="channel"])' "$work/appcast.xml") == nightly ]]
echo "Update signature matches the key embedded in the app."
