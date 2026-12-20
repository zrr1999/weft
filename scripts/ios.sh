#!/bin/bash
# The iPhone app (iOS/Weft.xcodeproj) in the iOS Simulator, without opening Xcode or the
# Simulator window: the device boots headless and is looked at through screenshots.
#
#   scripts/ios.sh build              # build into build/ios
#   scripts/ios.sh run [args…]        # build, install, launch; args go to the app
#                                     # (-WeftDataDir fresh, -WeftOpenURL https://example.com)
#   scripts/ios.sh shot <file.png>    # screenshot of the simulator
#   scripts/ios.sh test [--no-fixtures] [only…]  # UI tests as WeftUITests/Class/test. Omit the loopback
#                                     # server for offline tests. Screenshots land in build/ios/test-screens.
#   scripts/ios.sh open               # show the Simulator window
#
# WEFT_IOS_SIM names the simulator (default "Weft iPhone 17"); it is created on the newest
# compatible iOS runtime when missing. Xcode needs the iOS platform that matches its SDK:
# `xcodebuild -downloadPlatform iOS` fetches it.
set -euo pipefail
cd "$(dirname "$0")/.."

SIM_NAME="${WEFT_IOS_SIM:-Weft iPhone 17}"
DERIVED="build/ios"
APP="$DERIVED/Build/Products/Debug-iphonesimulator/weft.app"

device() {
  local result action type runtime build udid download="${WEFT_IOS_DOWNLOAD_RUNTIME:-0}"
  while true; do
    # A newer iOS runtime can be specific to another iPhone model (e.g. Duo).
    result="$(xcrun simctl list --json | jq -r --arg name "$SIM_NAME" '
      (if $name | contains("iPad") then
         first(.devicetypes[] | select(.name | startswith("iPad Pro 11-inch")) | .identifier)
         // error("No iPad Pro 11-inch simulator device type found")
       else "com.apple.CoreSimulator.SimDeviceType.iPhone-17" end) as $type
      | [.runtimes[] | select(.platform == "iOS" and .isAvailable)] as $runtimes
      | (
          first($runtimes[] as $runtime | .devices[$runtime.identifier][]?
            | select(.isAvailable and .name == $name)
            | select($name != "Weft iPhone 17" or .deviceTypeIdentifier == $type)
            | ["Using", .deviceTypeIdentifier, $runtime.identifier, $runtime.buildversion, .udid])
          // ($runtimes
            | map(select(any(.supportedDeviceTypes[]?; .identifier == $type)))
            | max_by(.version | split(".") | map(tonumber))
            | select(. != null)
            | ["Created", $type, .identifier, .buildversion])
          // ["Missing", $type, ($runtimes | map(.identifier) | join(", ") | if . == "" then "none" else . end)]
        ) | @tsv
    ')" || return
    IFS=$'\t' read -r action type runtime build udid <<< "$result"
    if [ "$action" = Missing ]; then
      if [ "$download" != "1" ]; then
        printf 'No available iOS runtime supports %s. Available runtimes: %s\n' "$type" "$runtime" >&2
        return 1
      fi
      xcodebuild -downloadPlatform iOS -architectureVariant arm64 >&2 || return
      download=0
      continue
    fi
    if [ "$action" = Created ]; then
      udid="$(xcrun simctl create "$SIM_NAME" "$type" "$runtime")" || return
    fi
    if [ -z "$udid" ]; then
      echo "No simulator selection returned a device ID" >&2
      return 1
    fi
    printf '%s %s on %s (%s): %s\n' "$action" "$type" "$runtime" "$build" "$udid" >&2
    printf '%s\n' "$udid"
    return
  done
}

boot() {
  xcrun simctl boot "$1" 2>/dev/null || true
  xcrun simctl bootstatus "$1" -b >/dev/null
}

build() {
  local udid="$1"
  xcodebuild -project iOS/Weft.xcodeproj -scheme Weft -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$DERIVED" build 2>&1 |
    sed -nE '/error|warning:|BUILD (SUCCEEDED|FAILED)/p'
  [ -d "$APP" ] || { echo "build failed" >&2; exit 1; }
}

command="${1:-run}"
shift || true
UDID="$(device)"

case "$command" in
  build)
    build "$UDID"
    ;;
  run)
    build "$UDID"
    boot "$UDID"
    BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
    xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl install "$UDID" "$APP"
    xcrun simctl launch "$UDID" "$BUNDLE_ID" "$@"
    ;;
  shot)
    boot "$UDID"
    xcrun simctl io "$UDID" screenshot "${1:?usage: scripts/ios.sh shot <file.png>}" >/dev/null 2>&1
    echo "$1"
    ;;
  test)
    if [[ "${1:-}" == --no-fixtures ]]; then
      shift
    else
      # PopupTests posts forms to a local fixture server (a data: page can't take a POST). It
      # takes a free port, so parallel runs don't collide; the simulator shares the Mac's loopback.
      # CertificateTests reach it over HTTPS with a certificate made for this run, which nothing trusts.
      tls_dir="$(mktemp -d "${TMPDIR:-/tmp}/weft-untrusted-tls.XXXXXX")"
      server_log="$tls_dir/server.log"
      trap 'rm -rf "$tls_dir"' EXIT
      openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=weft.localhost" \
        -addext "subjectAltName=DNS:weft.localhost,IP:127.0.0.1" -keyout "$tls_dir/key.pem" -out "$tls_dir/cert.pem" >/dev/null 2>&1
      python3 -I iOS/Tests/popup_server.py --port 0 --tls-port 0 \
        --tls-cert "$tls_dir/cert.pem" --tls-key "$tls_dir/key.pem" > "$server_log" 2>&1 &
      server=$!
      trap 'kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; rm -rf "$tls_dir"' EXIT
      base=""
      deadline=$((SECONDS + 60))
      while (( SECONDS < deadline )); do
        base="$(sed -n 's#^Popup fixtures: \(http://[^/]*\)/source$#\1#p' "$server_log")"
        [ -z "$base" ] || break
        kill -0 "$server" 2>/dev/null || break
        sleep 0.1
      done
      [ -n "$base" ] || { cat "$server_log" >&2; echo "popup fixture server didn't start" >&2; exit 1; }
      # xcodebuild hands TEST_RUNNER_-prefixed variables to the UI test runner, without the prefix.
      export TEST_RUNNER_WEFT_POPUP_TEST_BASE_URL="$base"
      TEST_RUNNER_WEFT_UNTRUSTED_TEST_URL="$(sed -n 's#^Untrusted fixtures: \(https://.*\)$#\1#p' "$server_log")"
      export TEST_RUNNER_WEFT_UNTRUSTED_TEST_URL
    fi
    boot "$UDID"
    only=()
    for name in "$@"; do only+=("-only-testing:$name"); done
    rm -rf "$DERIVED/test.xcresult" "$DERIVED/test-screens"
    # One simulator: parallel testing clones it per worker, which loads the Mac and has left a
    # run waiting for a runner that never launched.
    test_status=0
    xcodebuild -project iOS/Weft.xcodeproj -scheme Weft -configuration Debug SWIFT_EMIT_LOC_STRINGS=YES \
      -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DERIVED" \
      -resultBundlePath "$DERIVED/test.xcresult" -parallel-testing-enabled NO \
      ${only[@]+"${only[@]}"} test 2>&1 |
      sed -nE '/error|warning:|Test Case .*(passed|failed)|Executed|TEST (SUCCEEDED|FAILED)|BUILD FAILED/p' || test_status=$?
    # The screenshots the tests attached, as build/ios/test-screens/<name>.png.
    if [ -d "$DERIVED/test.xcresult" ]; then
      xcrun xcresulttool export attachments --path "$DERIVED/test.xcresult" --output-path "$DERIVED/test-screens" >/dev/null 2>&1 || true
      python3 -I - "$DERIVED/test-screens" <<'PY' || true
import json, os, sys
folder = sys.argv[1]
manifest = os.path.join(folder, "manifest.json")
if os.path.exists(manifest):
    for test in json.load(open(manifest)):
        for item in test.get("attachments", []):
            name = item.get("suggestedHumanReadableName", "")
            source = os.path.join(folder, item.get("exportedFileName", ""))
            # "name_0_<uuid>.png" as attached by XCTest: the screenshots keep the name the test
            # gave them; XCTest's own attachments (recordings, hierarchy dumps) keep theirs.
            if name.endswith(".png") and "_0_" in name and os.path.exists(source):
                os.replace(source, os.path.join(folder, name.split("_0_")[0] + ".png"))
PY
    fi
    exit "$test_status"
    ;;
  open)
    boot "$UDID"
    open -a Simulator --args -CurrentDeviceUDID "$UDID"
    ;;
  *)
    sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
