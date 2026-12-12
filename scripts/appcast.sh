#!/bin/bash
# Sign the final ZIP and write its release item. The publisher merges it into the live feed.
#   scripts/appcast.sh [weft.zip] [weft.app] [release-notes.html]
set -euo pipefail
cd "$(dirname "$0")/.."
ZIP="${1:-build/dist/weft.zip}"
APP="${2:-build/weft.app}"
NOTES="${3:-}"
scripts/check-app-arch.sh "$APP"
OUT_DIR="$(dirname "$ZIP")"
OUT="$(mktemp -d /tmp/weft-appcast.XXXXXX)/appcast.xml"
trap 'rm -rf "$(dirname "$OUT")"' EXIT

plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
VERSION="$(plist CFBundleShortVersionString)"
BUILD="$(plist CFBundleVersion)"
MIN_OS="$(plist LSMinimumSystemVersion)"
URL="${WEFT_UPDATE_URL:-https://github.com/zrr1999/weft/releases/download/v$VERSION/$(basename "$ZIP")}"

SIGN=vendor/sparkle/bin/sign_update
if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
  SIGNATURE="$(printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SIGN" -p --ed-key-file - "$ZIP")"
else
  SIGNATURE="$("$SIGN" -p --account weft "$ZIP")"
fi
xcrun swift scripts/sparkle-key.swift "$APP/Contents/Info.plist" "$ZIP" "$SIGNATURE"
LENGTH="$(stat -f %z "$ZIP")"

CHANNEL=""
if [[ "${VERSION%%+*}" == *-* ]]; then
  CHANNEL="<sparkle:channel>nightly</sparkle:channel>"
fi
DESCRIPTION=""
if [ -n "$NOTES" ] && [ -f "$NOTES" ]; then
  DESCRIPTION="
      <description><![CDATA[$(cat "$NOTES")]]></description>"
fi

cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>weft</title>
    <link>https://github.com/zrr1999/weft/releases</link>
    <item>
      <title>weft $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>$CHANNEL
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/zrr1999/weft/releases</sparkle:fullReleaseNotesLink>$DESCRIPTION
      <enclosure url="$URL" type="application/octet-stream" sparkle:edSignature="$SIGNATURE" length="$LENGTH"/>
    </item>
  </channel>
</rss>
XML
mv "$OUT" "$OUT_DIR/appcast.xml"
# Weft 0.1.0 reads one of two filenames from the latest public release.
if [[ -z "$CHANNEL" ]]; then cp "$OUT_DIR/appcast.xml" "$OUT_DIR/appcast-stable.xml"; fi
