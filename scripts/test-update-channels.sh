#!/bin/bash
# Exercise WeftCore's opt-in with the real Sparkle selector on an isolated host and loopback feed.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
DIR="$(mktemp -d /tmp/weft-channels.XXXXXX)"
DOMAIN=com.zrr1999.weft.feedcheck
PORT=$((20000 + RANDOM % 20000))
SERVER=""
cleanup() {
  if [ -n "$SERVER" ]; then kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null || true; fi
  defaults delete "$DOMAIN" >/dev/null 2>&1 || true
  rm -rf "$DIR"
}
trap cleanup EXIT

# CI checks out no vendor/: the pinned Sparkle comes down here (a few MB, checked against its hash).
scripts/fetch-sparkle.sh >/dev/null
cp Tests/UpdateFeedCheck.swift "$DIR/main.swift"
xcrun swiftc -swift-version 5 "$DIR/main.swift" Packages/WeftCore/Sources/WeftCore/UpdateChannel.swift \
  -F vendor/sparkle -framework Sparkle -Xlinker -rpath -Xlinker "$ROOT/vendor/sparkle" -o "$DIR/feedcheck"
mkdir -p "$DIR/feed"
cp Tests/Fixtures/Pages/updates/appcast.xml "$DIR/feed/"
(cd "$DIR/feed" && exec python3 -I -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1) &
SERVER=$!
for _ in $(seq 50); do curl -fs "http://127.0.0.1:$PORT/appcast.xml" >/dev/null 2>&1 && break; sleep 0.1; done

FAILED=0
# expect <version> <build> <channel> <expected> <why>
expect() {
  local app="$DIR/stub-$1-$3.app"
  mkdir -p "$app/Contents"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$DOMAIN</string>
<key>CFBundleName</key><string>Weft</string>
<key>CFBundleShortVersionString</key><string>$1</string>
<key>CFBundleVersion</key><string>$2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>SUFeedURL</key><string>http://127.0.0.1:$PORT/appcast.xml</string>
<key>SUPublicEDKey</key><string>11qYAYdk9J5UhIhLjXMmdSja3Q7uFyPapiMlrwIaa24=</string>
<key>SUEnableAutomaticChecks</key><false/>
</dict></plist>
PLIST
  defaults delete "$DOMAIN" >/dev/null 2>&1 || true
  local got
  got="$("$DIR/feedcheck" "$app" "$3")"
  if [ "$got" = "$4" ]; then
    echo "ok: $5"
  else
    echo "FAILED: $5: expected '$4', got '$got'"
    FAILED=1
  fi
}

expect 0.1.42 202611121000 stable "FOUND 0.1.43 202611131845" "Stable ignores the newer Nightly"
expect 0.1.42 202611121000 new "FOUND 0.1.43 202611131845" "New users stay on Stable"
expect 0.1.43 202611131845 nightly "FOUND 0.1.46 202611180000" "Nightly sees the opt-in build"
expect 0.1.46 202611180000 stable "NONE" "switching back cannot downgrade"
sed -i '' 's/202611131845/202611191845/g' "$DIR/feed/appcast.xml"
expect 0.1.46 202611180000 nightly "FOUND 0.1.43 202611191845" "Nightly also receives a newer stable build"
exit $FAILED
