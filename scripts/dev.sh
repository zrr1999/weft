#!/bin/bash
# Dev loop: debug build into build/WeftDev.app, launch it, and rebuild + relaunch on
# every save under Sources/ or resources/.
#   scripts/dev.sh           watch and relaunch (Ctrl-C quits the app too)
#   scripts/dev.sh --once    build and launch once, logs in this terminal
#   WEFT_DATA_DIR=<dir> scripts/dev.sh    use another profile (default build/dev-data)
# WeftDev is its own app (executable name, bundle id, profile), so it runs next to the
# installed Weft, `killall Weft` elsewhere leaves it alone, and it never claims weft:// or
# http links. Chromium is copied and signed when its pinned source changes; ordinary rebuilds swap the Weft binaries,
# in a separate SwiftPM scratch dir so parallel `scripts/build.sh` runs don't collide.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
NAME=WeftDev
APP="$ROOT/build/$NAME.app"
SCRATCH="$ROOT/.build/dev"
STAMP="$SCRATCH/.dev-stamp"
export WEFT_DATA_DIR="${WEFT_DATA_DIR:-$ROOT/build/dev-data}"
source scripts/engine-framework.sh
PB=/usr/libexec/PlistBuddy
PID=""

bootstrap() {
  local source_stamp="$1"
  echo "Creating $APP with Chromium and Sparkle..."
  rm -rf "$APP" || return 1
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks" || return 1
  sed -e "s/__VERSION__/0.0.0-dev/" -e "s/__BUILD__/0/" resources/Info.plist > "$APP/Contents/Info.plist"
  $PB -c "Set :CFBundleExecutable $NAME" -c "Set :CFBundleIdentifier com.zrr1999.weft.dev" \
      -c "Set :CFBundleName weft Dev" -c "Set :CFBundleDisplayName weft Dev" \
      -c "Delete :CFBundleURLTypes" -c "Delete :CFBundleDocumentTypes" \
      -c "Delete :UTExportedTypeDeclarations" "$APP/Contents/Info.plist"
  $PB -c "Delete :SUFeedURL" "$APP/Contents/Info.plist"
  echo -n "APPL????" > "$APP/Contents/PkgInfo"
  [ -f resources/AppIcon.icns ] && cp resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
  if [ "$FW_NAME" = "Cra Framework" ]; then
    $PB -c "Set :NSPrincipalClass CraApplication" "$APP/Contents/Info.plist" || return 1
  fi
  local fw="$APP/Contents/Frameworks/$FW_NAME.framework"
  ditto "$WEFT_ENGINE_FRAMEWORKS/$FW_NAME.framework" "$fw" || return 1
  codesign --force --sign - "$fw" || return 1
  ditto "$ROOT/vendor/sparkle/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework" || return 1
  local sparkle="$APP/Contents/Frameworks/Sparkle.framework"
  rm -rf "$sparkle/Versions/B/XPCServices" "$sparkle/XPCServices"
  codesign --force --sign - "$sparkle/Versions/B/Autoupdate" || return 1
  codesign --force --sign - "$sparkle/Versions/B/Updater.app" || return 1
  codesign --force --sign - "$sparkle" || return 1
  if [ -z "${WEFT_ENGINE_OUT:-}" ]; then
    cp "$source_stamp" "$APP/Contents/Resources/engine-source" || return 1
  fi
  cp "$ROOT/vendor/sparkle/VERSION" "$APP/Contents/Resources/sparkle-version" || return 1
}

# A separately launched WeftDev (or a second watch process) must be quit before its
# bundle is changed. Match helper names too: they may briefly outlive the main app.
dev_app_running() {
  ps -axo comm= | awk -v app="$APP/Contents/" 'index($0, app) == 1 { found = 1 } END { exit !found }'
}

# Compile while the current app is usable, then stop it before changing its bundle.
build() {
  mkdir -p "$SCRATCH"
  touch "$STAMP"
  scripts/require-arm64.sh || return 1
  select_build_engine || return 1
  scripts/fetch-sparkle.sh >/dev/null || return 1
  # Linked like build.sh, so WeftDev records this Mac's SDK and gets its windows (#876).
  source scripts/swift-sdk-args.sh
  swift build -c debug --scratch-path "$SCRATCH" "${SWIFT_SDK_ARGS[@]}" || return 1
  local bin
  bin="$(swift build -c debug --scratch-path "$SCRATCH" "${SWIFT_SDK_ARGS[@]}" --show-bin-path)" || return 1
  stop
  for _ in $(seq 20); do dev_app_running || break; sleep 0.1; done
  if dev_app_running; then
    echo "Quit the separately running WeftDev before rebuilding its app bundle." >&2
    return 1
  fi
  local source_stamp="$WEFT_ENGINE_FRAMEWORKS/.weft-source"
  if [ ! -f "$source_stamp" ]; then source_stamp="$WEFT_ENGINE_FRAMEWORKS/.cra-source"; fi
  if [ -n "${WEFT_ENGINE_OUT:-}" ] || \
     [ ! -f "$APP/Contents/Frameworks/$FW_NAME.framework/$FW_NAME" ] || \
     [ ! -d "$APP/Contents/Frameworks/Sparkle.framework" ] || \
     ! cmp -s "$source_stamp" "$APP/Contents/Resources/engine-source" || \
     ! cmp -s "$ROOT/vendor/sparkle/VERSION" "$APP/Contents/Resources/sparkle-version"; then
    bootstrap "$source_stamp" || return 1
  fi
  cp "$bin/Weft" "$APP/Contents/MacOS/$NAME" || return 1
  cp "$bin/WeftPluginHost" "$APP/Contents/MacOS/WeftPluginHost" || return 1
  codesign --force --sign - "$APP/Contents/MacOS/WeftPluginHost" || return 1
  scripts/compile-localizations.sh "$APP/Contents/Resources" || return 1
  for d in web brand blocklist browsers app-icons licenses fonts live-folder-plugins; do
    if [ -d "resources/$d" ]; then
      rsync -a --delete "resources/$d/" "$APP/Contents/Resources/$d/" || return 1
    fi
  done
  codesign --force --sign - --entitlements resources/Weft.entitlements "$APP"
}

stop() {
  [ -n "$PID" ] || return 0
  if kill -0 "$PID" 2>/dev/null; then
    kill -TERM "$PID" 2>/dev/null || true
    for _ in $(seq 50); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
    kill -KILL "$PID" 2>/dev/null || true
  fi
  wait "$PID" 2>/dev/null || true
  PID=""
}

launch() {
  "$APP/Contents/MacOS/$NAME" &
  PID=$!
  echo "▶ $NAME running (pid $PID, profile $WEFT_DATA_DIR)"
}

changed() {
  [ scripts/fetch-engine.sh -nt "$STAMP" ] || [ engine/chromium/RELEASE -nt "$STAMP" ] || [ scripts/fetch-sparkle.sh -nt "$STAMP" ] || \
  [ -n "$(find Sources resources Package.swift -newer "$STAMP" -type f \
          \( -name '*.swift' -o -name '*.m' -o -name '*.mm' -o -name '*.h' -o -path 'resources/*' \) \
          -print -quit 2>/dev/null)" ]
}

trap 'stop; exit 0' INT TERM
trap stop EXIT

if dev_app_running; then
  echo "Quit the separately running WeftDev before rebuilding its app bundle." >&2
  exit 1
fi
if build; then
  launch
else
  [ "${1:-}" = "--once" ] && exit 1
  echo "✗ Build failed; fix it and save to retry."
fi
if [ "${1:-}" = "--once" ]; then wait "$PID"; exit 0; fi

echo "Watching Sources/ and resources/ (Ctrl-C to quit)"
while true; do
  sleep 0.4
  changed || continue
  sleep 0.2  # let editors finish multi-file saves
  echo "↻ Change detected, rebuilding..."
  start=$(date +%s)
  if build; then
    launch
    echo "✓ Relaunched in $(( $(date +%s) - start ))s"
  else
    echo "✗ Rebuild failed; fix the error and save to retry."
  fi
done
