#!/bin/bash
# Writes build/dist/appcast.xml and appcast-stable.xml, the Sparkle feeds installed copies of Weft check every
# 8 hours (SUFeedURL: releases/latest/download/appcast.xml). The Apple silicon update archive is
# signed with the EdDSA key: SPARKLE_PRIVATE_KEY (CI secret), or the "weft" key in the
# login keychain (made once with vendor/sparkle/bin/generate_keys --account weft).
#   scripts/appcast.sh [weft.zip] [weft.app] [release-notes.html]
# WEFT_UPDATE_URL overrides the download URL (tests point it at a local server).
# Channels (GitHub #476, docs/release.md): appcast.xml also holds the Stable release and
# appcast-stable.xml holds it alone (scripts/appcast-feeds.py). WEFT_STABLE_FEED is an appcast holding
# Weft $WEFT_STABLE_VERSION (scripts/release.sh fetches it); without one this release is Stable as well.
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
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/zrr1999/weft/releases</sparkle:fullReleaseNotesLink>$DESCRIPTION
      <enclosure url="$URL" type="application/octet-stream" sparkle:edSignature="$SIGNATURE" length="$LENGTH"/>
    </item>
  </channel>
</rss>
XML
STABLE_FEED="${WEFT_STABLE_FEED:-$OUT}"
STABLE_VERSION="${WEFT_STABLE_VERSION:-$VERSION}"
[ -n "${WEFT_STABLE_FEED:-}" ] && [ -z "${WEFT_STABLE_VERSION:-}" ] && { echo "WEFT_STABLE_FEED needs WEFT_STABLE_VERSION" >&2; exit 1; }
python3 scripts/appcast-feeds.py "$OUT_DIR" "$OUT" "$VERSION" "$STABLE_FEED" "$STABLE_VERSION"
echo "Feeds for Weft $VERSION (build $BUILD), Stable Weft $STABLE_VERSION"
