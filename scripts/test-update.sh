#!/bin/bash
# Try the updater end to end without touching the installed Weft: builds an "old" and
# a "new" Weft, serves the new one from a local appcast on 127.0.0.1:8889 and opens the
# old one as "WeftTest" (own bundle id, own data dir, so it runs next to your Weft).
#   scripts/test-update.sh            automatic updates on: downloads, shows the banner
#   scripts/test-update.sh manual     automatic updates off: "New Weft Version Available"
#   scripts/test-update.sh idle       also restarts into the update by itself after 20 s
#                                     without mouse or keyboard input
#   scripts/test-update.sh again      reopen the old version without rebuilding
#   scripts/test-update.sh stop       quit WeftTest and stop the feed server
# Signing the update uses the "weft" key in the login keychain (see docs/release.md).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
DIR="$ROOT/build/update-test"
DOMAIN=com.zrr1999.weft.updatetest
PORT=8889
MODE="${1:-auto}"

stop() {
  pkill -f "$DIR/run/WeftTest.app/Contents/MacOS/WeftTest" 2>/dev/null || true
  [ -f "$DIR/server.pid" ] && kill "$(cat "$DIR/server.pid")" 2>/dev/null || true
  rm -f "$DIR/server.pid"
}

# A renamed copy: executable and helpers become WeftTest*, so it is its own app.
make_copy() {  # make_copy <weft.app> <out dir> [idle seconds]
  local src="$1" out="$2" idle="${3:-}" app pb=/usr/libexec/PlistBuddy
  rm -rf "$out/WeftTest.app" && mkdir -p "$out"
  ditto "$src" "$out/WeftTest.app"
  app="$out/WeftTest.app"
  mv "$app/Contents/MacOS/Weft" "$app/Contents/MacOS/WeftTest"
  $pb -c "Set :CFBundleExecutable WeftTest" -c "Set :CFBundleIdentifier $DOMAIN" -c "Set :CFBundleName WeftTest" \
      -c "Add :LSEnvironment dict" -c "Add :LSEnvironment:WEFT_DATA_DIR string $DIR/data" \
      -c "Add :LSEnvironment:WEFT_UPDATE_FEED string http://127.0.0.1:$PORT/appcast.xml" "$app/Contents/Info.plist"
  [ -n "$idle" ] && $pb -c "Add :LSEnvironment:WEFT_UPDATE_IDLE_SECONDS string $idle" "$app/Contents/Info.plist"
  for h in "$app"/Contents/Frameworks/Weft\ Helper*.app; do
    local name new
    name="$(basename "$h" .app)"
    new="WeftTest${name#Weft}"
    mv "$h/Contents/MacOS/$name" "$h/Contents/MacOS/$new"
    $pb -c "Set :CFBundleExecutable $new" -c "Set :CFBundleName $new" "$h/Contents/Info.plist"
    mv "$h" "$app/Contents/Frameworks/$new.app"
    codesign --force --sign - --entitlements resources/WeftHelper.entitlements "$app/Contents/Frameworks/$new.app" 2>/dev/null
  done
  codesign --force --sign - --entitlements resources/Weft.entitlements "$app" 2>/dev/null
}

case "$MODE" in
  stop) stop; echo "Stopped."; exit 0 ;;
  auto|manual|idle|again) ;;
  *) echo "Usage: scripts/test-update.sh [auto|manual|idle|again|stop]" >&2; exit 1 ;;
esac

stop
sleep 1
IDLE=""
[ "$MODE" = idle ] && IDLE=20

if [ "$MODE" != again ] || [ ! -d "$DIR/old.app" ]; then
  echo "Building Weft 0.0.1 (old) and 0.0.2 (new)…"
  mkdir -p "$DIR"
  WEFT_RELEASE=1 WEFT_VERSION=0.0.1 WEFT_BUILD=1000 scripts/build.sh debug > "$DIR/build.log" 2>&1
  rm -rf "$DIR/old.app" && ditto build/weft.app "$DIR/old.app"
  WEFT_RELEASE=1 WEFT_VERSION=0.0.2 WEFT_BUILD=1001 scripts/build.sh debug >> "$DIR/build.log" 2>&1
  make_copy build/weft.app "$DIR/new"
  rm -rf "$DIR/feed" && mkdir -p "$DIR/feed"
  ditto -c -k --keepParent "$DIR/new/WeftTest.app" "$DIR/feed/Weft.zip"
  printf '<h3>Weft 0.0.2</h3><ul><li>A test update served from your Mac.</li><li>Nothing here is real.</li></ul>' > "$DIR/notes.html"
  WEFT_UPDATE_URL="http://127.0.0.1:$PORT/Weft.zip" scripts/appcast.sh "$DIR/feed/Weft.zip" "$DIR/new/WeftTest.app" "$DIR/notes.html"
fi

# Fresh state each run: the old version, onboarding done, no record of past checks.
make_copy "$DIR/old.app" "$DIR/run" "$IDLE"
rm -rf "$DIR/data" && mkdir -p "$DIR/data"
echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true}' > "$DIR/data/settings.json"
defaults delete "$DOMAIN" >/dev/null 2>&1 || true
defaults write "$DOMAIN" SULastCheckTime -date "2000-01-01 00:00:00 +0000"
defaults write "$DOMAIN" SUAutomaticallyUpdate -bool "$([ "$MODE" = manual ] && echo NO || echo YES)"

python3 -I -m http.server "$PORT" --bind 127.0.0.1 --directory "$DIR/feed" > "$DIR/server.log" 2>&1 &
echo $! > "$DIR/server.pid"
sleep 1
open "$DIR/run/WeftTest.app"

cat <<EOF

WeftTest 0.0.1 is open (a separate test copy; your own Weft is untouched).
Within a few seconds it finds 0.0.2 on the local feed.
EOF
case "$MODE" in
  manual) echo "  - The sidebar shows \"New Weft Version Available\". Click it, or Weft ▸ Check for Updates…, then Download." ;;
  idle)   echo "  - The sidebar shows \"An update is ready!\". Leave the mouse and keyboard alone for 20 s: WeftTest restarts into 0.0.2 by itself." ;;
  *)      echo "  - The sidebar shows \"An update is ready!\". Click it to restart into 0.0.2, or quit WeftTest to install on quit." ;;
esac
cat <<EOF
  - After the update the sidebar says "Weft Updated!"; Weft ▸ Check for Updates… then says you're up to date.
Run again with "again" to start over from 0.0.1, and "stop" when you're done.
EOF
