#!/bin/bash
# Builds weft.app into build/weft.app.
#   scripts/build.sh            release build, ad-hoc signed
#   scripts/build.sh debug      debug build
#   WEFT_SIGN_IDENTITY="Developer ID Application: …" scripts/build.sh
#                               distributable build (see docs/release.md)
#   WEFT_PROVISIONING_PROFILE=<path> (with WEFT_SIGN_IDENTITY)
#                               adds the passkey entitlements the profile grants
#   WEFT_INSTALL_DIR=<dir> scripts/build.sh
#                               also copies the app to <dir>/weft.app
# Weft runs on Chrome's own framework with Weft's layer (docs/chromium-engine.md), the engine
# scripts/fetch-engine.sh downloads into vendor/engine.
#   WEFT_ENGINE_OUT=~/chromium.noindex/src/out/Weft_arm64 scripts/build.sh
#                               takes the engine from a local scripts/build-chromium.sh build instead
#   WEFT_ENGINE=cef scripts/build.sh
#                               builds on CEF (vendor/cef, scripts/fetch-cef.sh), as before the switch
#   WEFT_ENGINE_TEST=1           a test app of its own (com.zrr1999.weft.engine, executable WeftEngine,
#                               build/engine/weft.app) that never meets an installed Weft
# Dev builds are version 0.0.0-dev and stay unregistered with LaunchServices, so
# opening Weft (or a weft:// link) always picks the installed release.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
CONFIG="${1:-release}"
VERSION="${WEFT_VERSION:-0.0.0-dev}"
BUILD_NUMBER="${WEFT_BUILD:-$(date +%Y%m%d%H%M)}"

scripts/require-arm64.sh
CEF_DIR=vendor/cef
FINAL_APP="$ROOT/build/weft.app"
SWIFT_ARGS=(-c "$CONFIG" --arch arm64)
ENGINE="${WEFT_ENGINE:-chromium}"
EXE=Weft
if [ "$ENGINE" = chromium ]; then
  if [ -n "${WEFT_ENGINE_OUT:-}" ]; then
    FRAMEWORKS="$WEFT_ENGINE_OUT/Weft.app/Contents/Frameworks"
  else
    ENGINE_DIR=vendor/engine scripts/fetch-engine.sh
    FRAMEWORKS="$ROOT/vendor/engine"
  fi
  export WEFT_ENGINE=chromium WEFT_ENGINE_FRAMEWORKS="$FRAMEWORKS"  # read by Package.swift
  source scripts/engine-framework.sh
  FW_NAME=$(engine_framework "$FRAMEWORKS") || { echo "No engine in $FRAMEWORKS" >&2; exit 1; }
  # Its own SwiftPM folder: Package.swift differs between the engines.
  SWIFT_ARGS=(-c "$CONFIG" --arch arm64 --scratch-path "$ROOT/build/swiftpm-engine-arm64")
  if [ "${WEFT_ENGINE_TEST:-}" = 1 ]; then
    FINAL_APP="$ROOT/build/engine/weft.app"
    EXE=WeftEngine
  fi
else
  CEF_DIR="$CEF_DIR" scripts/fetch-cef.sh
fi
scripts/fetch-sparkle.sh

# The link step gets the SDK as -isysroot, or Weft records SDK 14.0 and gets macOS 14's windows (#876).
# check-sdk-version.sh below fails the build if any of Weft's own binaries still says otherwise.
source scripts/swift-sdk-args.sh
SWIFT_ARGS+=("${SWIFT_SDK_ARGS[@]}")

if [ -n "${WEFT_LOCALIZATION_DIR:-}" ]; then
  mkdir -p "$WEFT_LOCALIZATION_DIR"
  SWIFT_ARGS+=(-Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$WEFT_LOCALIZATION_DIR")
fi
swift build "${SWIFT_ARGS[@]}"
BIN="$(swift build "${SWIFT_ARGS[@]}" --show-bin-path)"

# Stage the bundle, then sync it into place so the existing weft.app directory
# keeps its identity (LaunchServices otherwise launches duplicate instances).
STAGE="$(mktemp -d /tmp/weft-stage.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/weft.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cp "$BIN/Weft" "$APP/Contents/MacOS/$EXE"
# An existing MCP client can connect before the user next updates its settings.
if [ "$EXE" = Weft ]; then ln -s Weft "$APP/Contents/MacOS/Cra"; fi
cp "$BIN/WeftPluginHost" "$APP/Contents/MacOS/WeftPluginHost"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" resources/Info.plist > "$APP/Contents/Info.plist"
# WEFT_BUNDLE_ID builds under another identifier: a test build signed with one's own team and
# a provisioning profile for it (docs/release.md, "iCloud sync"). The data folder stays Weft's,
# so run such a build with WEFT_DATA_DIR.
[ -n "${WEFT_BUNDLE_ID:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $WEFT_BUNDLE_ID" "$APP/Contents/Info.plist"
# Only release builds (scripts/release.sh) check the update feed; a dev build would
# otherwise replace itself with the latest release.
if [[ "${WEFT_RELEASE:-}" == 1 ]]; then
  if [[ -z "${SPARKLE_PUBLIC_KEY:-}" ]]; then
    SPARKLE_PUBLIC_KEY="$(vendor/sparkle/bin/generate_keys --account weft -p)" ||
      { echo "Set SPARKLE_PUBLIC_KEY or configure the weft Sparkle keychain account." >&2; exit 1; }
  fi
  SPARKLE_PUBLIC_KEY="$SPARKLE_PUBLIC_KEY" xcrun swift scripts/sparkle-key.swift "$APP/Contents/Info.plist"
else
  /usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$APP/Contents/Info.plist"
fi
# Google API key for Safe Browsing (docs/release.md); WeftCEF hands it to Chromium.
[ -n "${WEFT_GOOGLE_API_KEY:-}" ] && /usr/libexec/PlistBuddy -c "Add :WeftGoogleAPIKey string $WEFT_GOOGLE_API_KEY" "$APP/Contents/Info.plist"
if [ "$EXE" = WeftEngine ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.zrr1999.weft.engine" -c "Set :CFBundleExecutable $EXE" "$APP/Contents/Info.plist"
fi
echo -n "APPL????" > "$APP/Contents/PkgInfo"
# The catalog gives macOS its adaptive icon appearances (#739). The .icns also serves older systems and the installer.
ICON_OUT="build/app-icon"
rm -rf "$ICON_OUT"
scripts/compile-app-icon.sh "$ICON_OUT" > /dev/null
cp "$ICON_OUT/Assets.car" "$ICON_OUT/AppIcon.icns" "$APP/Contents/Resources/"
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$APP/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
scripts/compile-localizations.sh "$APP/Contents/Resources"
# The AppleScript dictionary (Arc's, same terms and codes: Info.plist OSAScriptingDefinition).
cp resources/Weft.sdef "$APP/Contents/Resources/Weft.sdef"
[ -d resources/web ] && cp -R resources/web "$APP/Contents/Resources/web"
[ -d resources/brand ] && cp -R resources/brand "$APP/Contents/Resources/brand"
[ -d resources/blocklist ] && cp -R resources/blocklist "$APP/Contents/Resources/blocklist"
[ -d resources/browsers ] && cp -R resources/browsers "$APP/Contents/Resources/browsers"
[ -d resources/app-icons ] && cp -R resources/app-icons "$APP/Contents/Resources/app-icons"
# Settings ▸ Icon's Segments tile on macOS 26 is the icon this build carries (#865), rendered with it above.
cp "$ICON_OUT/segments-glass.png" "$APP/Contents/Resources/app-icons/segments-glass.png"
[ -d resources/licenses ] && cp -R resources/licenses "$APP/Contents/Resources/licenses"
[ -d resources/fonts ] && cp -R resources/fonts "$APP/Contents/Resources/fonts"
cp -R resources/live-folder-plugins "$APP/Contents/Resources/live-folder-plugins"

if [ "$ENGINE" = chromium ]; then
  if [ "$FW_NAME" = "Cra Framework" ]; then
    # These names are looked up inside the signed upstream binary.
    /usr/libexec/PlistBuddy -c 'Set :NSPrincipalClass CraApplication' "$APP/Contents/Info.plist"
    if [ -n "${WEFT_GOOGLE_API_KEY:-}" ]; then
      /usr/libexec/PlistBuddy -c "Copy :WeftGoogleAPIKey :CraGoogleAPIKey" "$APP/Contents/Info.plist"
    fi
  fi
  ditto "$WEFT_ENGINE_FRAMEWORKS/$FW_NAME.framework" "$APP/Contents/Frameworks/$FW_NAME.framework"
  FRAMEWORK="$APP/Contents/Frameworks/$FW_NAME.framework"
  cp resources/brand/weft-product-32.png "$FRAMEWORK/Resources/product_logo_32.png"
  # The prebuilt engine carries its own app.icns. Alerts and permission prompts use the helper's icon.
  for helper in "$FRAMEWORK"/Helpers/*.app; do
    helper_name="$(basename "$helper" .app)"
    helper_name="${helper_name/#Cra Helper/Weft Helper}"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $helper_name" -c "Set :CFBundleDisplayName $helper_name" "$helper/Contents/Info.plist"
    rm -f "$helper/Contents/Resources/Assets.car"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$helper/Contents/Info.plist" 2>/dev/null || true
    case "$helper" in
      *"Alerts).app")
        cp "$ICON_OUT/AppIcon.icns" "$helper/Contents/Resources/app.icns"
        /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName weft" "$helper/Contents/Info.plist"
        ;;
    esac
  done
else
  FW_NAME="Chromium Embedded Framework"
  cp -R "$ROOT/$CEF_DIR/Release/$FW_NAME.framework" "$APP/Contents/Frameworks/"
fi
# Sparkle's XPC services are only for sandboxed apps; Weft uses Autoupdate and Updater.app.
# APFS clones keep both slices, so copy the files when thinning the framework.
ditto --noclone --arch arm64 "$ROOT/vendor/sparkle/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"

# CEF needs one helper app per process type (see cef_variables.cmake,
# CEF_HELPER_APP_SUFFIXES). Format: "<name suffix>|<plist suffix>".
# Chrome's framework has its own helpers inside it (Versions/<version>/Helpers).
[ "$ENGINE" = chromium ] || for entry in "|" " (Alerts)|.alerts" " (GPU)|.gpu" " (Plugin)|.plugin" " (Renderer)|.renderer"; do
  NAME_SUFFIX="${entry%%|*}"
  PLIST_SUFFIX="${entry#*|}"
  HELPER="$APP/Contents/Frameworks/Weft Helper${NAME_SUFFIX}.app"
  mkdir -p "$HELPER/Contents/MacOS"
  cp "$BIN/WeftHelper" "$HELPER/Contents/MacOS/Weft Helper${NAME_SUFFIX}"
  sed -e "s/__NAME_SUFFIX__/${NAME_SUFFIX}/g" -e "s/__PLIST_SUFFIX__/${PLIST_SUFFIX}/g" \
      -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" \
      resources/Helper-Info.plist > "$HELPER/Contents/Info.plist"
  echo -n "APPL????" > "$HELPER/Contents/PkgInfo"
  # Chromium posts page notifications from the Alerts helper too, so macOS asks for it and lists
  # it under System Settings ▸ Notifications: Weft's name and icon there, like Arc's helper.
  if [ "$NAME_SUFFIX" = " (Alerts)" ]; then
    mkdir -p "$HELPER/Contents/Resources"
    cp "$ICON_OUT/AppIcon.icns" "$HELPER/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName weft" -c "Add :CFBundleIconFile string AppIcon" \
      -c "Add :NSUserNotificationAlertStyle string alert" "$HELPER/Contents/Info.plist"
  fi
done

# The Dock tile plug-in (Info.plist NSDockTilePlugIn), a SwiftPM dynamic library in a bundle.
DOCK_TILE="$APP/Contents/PlugIns/WeftDockTile.docktileplugin"
mkdir -p "$DOCK_TILE/Contents/MacOS"
cp "$BIN/libWeftDockTile.dylib" "$DOCK_TILE/Contents/MacOS/WeftDockTile"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" resources/DockTile-Info.plist > "$DOCK_TILE/Contents/Info.plist"

scripts/check-app-arch.sh "$APP"
# Weft's own binaries carry the SDK they were built with, so AppKit gives them this macOS's windows (#876).
scripts/check-sdk-version.sh "$APP/Contents/MacOS/$EXE" "$APP/Contents/MacOS/WeftPluginHost" \
  "$DOCK_TILE/Contents/MacOS/WeftDockTile"
# No call to a symbol a beta of the newest macOS can lack: 0.1.59's Date <= crashed on a macOS 27.2 beta.
scripts/check-weak-imports.sh "$APP/Contents/MacOS/$EXE" "$APP/Contents/MacOS/WeftPluginHost" \
  "$DOCK_TILE/Contents/MacOS/WeftDockTile"

# SwiftPM links Weft's own binaries with an rpath into the toolchain that built them
# (/Applications/Xcode….app/…/usr/lib/swift-6.2/macosx, for back-deployed Swift libraries Weft doesn't load).
# Sparkle loads through @rpath, so that path comes first: syspolicy_check calls it a fatal "Bad Load Command" and
# macOS's malware check could fail on a Mac without that Xcode (GitHub #720, 0.1.54 for Intel). It goes before
# signing; nothing in the bundle may point outside it and the system after that.
scripts/check-load-paths.sh --strip "$APP/Contents/MacOS/$EXE" "$APP/Contents/MacOS/WeftPluginHost" \
  "$APP"/Contents/Frameworks/*.app/Contents/MacOS/* "$DOCK_TILE/Contents/MacOS/WeftDockTile"
scripts/check-load-paths.sh "$APP"

# Helpers link the framework at launch (Sources/WeftHelper/main.cc says why: ~12 MB less in each
# page, GPU and utility process). The path has to resolve inside the bundle or no page starts.
if [ "$ENGINE" = cef ]; then
HELPER_EXE="$APP/Contents/Frameworks/Weft Helper.app/Contents/MacOS/Weft Helper"
FW_LINK="$(otool -L "$HELPER_EXE" | grep -o '@executable_path/.*Chromium Embedded Framework' || true)"
[ -n "$FW_LINK" ] && [ -f "$(dirname "$HELPER_EXE")/${FW_LINK#@executable_path/}" ] ||
  { echo "Weft Helper doesn't link the framework at launch (${FW_LINK:-no load command})" >&2; exit 1; }
fi

# Every app in the bundle shows Weft's icon. macOS takes a bundle's icon from its asset catalog (CFBundleIconName)
# before its .icns, and Chrome's alerts helpers carry Chromium's: the "Weft" notification prompt and every page's
# notification showed Chromium's icon (0.1.44, a user's screenshot). weft.app's own catalog is Weft's icon (#739).
[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconName" "$APP/Contents/Info.plist" 2>/dev/null)" = AppIcon ] &&
  [ -s "$APP/Contents/Resources/Assets.car" ] || { echo "weft.app lacks its AppIcon catalog (scripts/compile-app-icon.sh)" >&2; exit 1; }
for plist in $(find "$APP" -path '*.app/Contents/Info.plist' | tr ' ' '\001'); do
  plist="$(tr '\001' ' ' <<<"$plist")"
  [ "$plist" = "$APP/Contents/Info.plist" ] && continue
  if /usr/libexec/PlistBuddy -c "Print :CFBundleIconName" "$plist" >/dev/null 2>&1 ||
     [ -e "$(dirname "$plist")/Resources/Assets.car" ]; then
    echo "An app in the bundle takes its icon from an asset catalog, not Weft's .icns: ${plist#"$APP"/}" >&2
    exit 1
  fi
done

# Code signing, innermost first. Ad-hoc by default; set WEFT_SIGN_IDENTITY to a
# "Developer ID Application: …" identity for a distributable build with the
# hardened runtime, timestamps and the CEF entitlements. scripts/release.sh
# then notarizes the result.
IDENTITY="${WEFT_SIGN_IDENTITY:--}"
sign() {  # sign <path> [entitlements]
  local target="$1" ent="${2:-}"
  if [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$target"
  else
    local args=(--force --sign "$IDENTITY" --options runtime --timestamp)
    [ -n "$ent" ] && args+=(--entitlements "$ent")
    codesign "${args[@]}" "$target"
  fi
}
FW="$APP/Contents/Frameworks/$FW_NAME.framework"
# The slash: Chrome's framework is versioned, Libraries is a symlink to Versions/<version>/Libraries, and find
# doesn't descend a symlinked start point (CEF's flat framework had a real folder).
find "$FW/Libraries/" -name '*.dylib' -print0 2>/dev/null | while IFS= read -r -d '' lib; do sign "$lib"; done
if [ "$ENGINE" = chromium ]; then
  # Chrome's helpers and tools inside the framework, before the framework itself.
  for h in "$FW"/Versions/Current/Helpers/*; do
    case "$h" in
      *.app) sign "$h" "$ROOT/resources/WeftHelper.entitlements" ;;  # pages, GPU, utilities: JIT and devices
      *) sign "$h" ;;                                               # crashpad handler, app-mode loader
    esac
  done
fi
sign "$FW"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign "$APP/Contents/MacOS/WeftPluginHost"
for h in "$APP"/Contents/Frameworks/*.app; do if [ -e "$h" ]; then sign "$h" "$ROOT/resources/WeftHelper.entitlements"; fi; done
sign "$DOCK_TILE"
# Passkeys need entitlements only a provisioning profile can grant: the Touch ID
# keychain group ("<app id>.webauthn", scripts/cef-patches) and, once Apple approves
# it, iCloud Keychain (web-browser.public-key-credential). With
# WEFT_PROVISIONING_PROFILE=<Developer ID profile> the app embeds it and claims what
# it allows; macOS refuses to launch an app that claims more. See docs/release.md.
APP_ENTITLEMENTS="$ROOT/resources/Weft.entitlements"
if [ -n "${WEFT_PROVISIONING_PROFILE:-}" ] && [ "$IDENTITY" != "-" ]; then
  PB=/usr/libexec/PlistBuddy
  PROFILE="$STAGE/profile.plist"
  security cms -D -i "$WEFT_PROVISIONING_PROFILE" -o "$PROFILE"
  APP_ID="$($PB -c "Print :Entitlements:com.apple.application-identifier" "$PROFILE")"
  BUNDLE_ID="$($PB -c "Print :CFBundleIdentifier" "$APP/Contents/Info.plist")"
  [ "${APP_ID#*.}" = "$BUNDLE_ID" ] || { echo "Provisioning profile is for $APP_ID, not $BUNDLE_ID" >&2; exit 1; }
  cp "$WEFT_PROVISIONING_PROFILE" "$APP/Contents/embedded.provisionprofile"
  APP_ENTITLEMENTS="$STAGE/Weft.entitlements"
  cp "$ROOT/resources/Weft.entitlements" "$APP_ENTITLEMENTS"
  $PB -c "Add :com.apple.application-identifier string $APP_ID" \
      -c "Add :com.apple.developer.team-identifier string ${APP_ID%%.*}" "$APP_ENTITLEMENTS"
  if $PB -c "Print :Entitlements:keychain-access-groups" "$PROFILE" >/dev/null 2>&1; then
    $PB -c "Add :keychain-access-groups array" -c "Add :keychain-access-groups:0 string $APP_ID.webauthn" "$APP_ENTITLEMENTS"
  fi
  if [ "$($PB -c "Print :Entitlements:com.apple.developer.web-browser.public-key-credential" "$PROFILE" 2>/dev/null)" = true ]; then
    $PB -c "Add :com.apple.developer.web-browser.public-key-credential bool true" "$APP_ENTITLEMENTS"
  else
    echo "Note: the provisioning profile has no web-browser.public-key-credential; iCloud Keychain passkeys stay off" >&2
  fi
  # iCloud sync (Settings ▸ General ▸ Sync) needs the container entitlements the profile grants
  # once iCloud Documents is on for the App ID. The first container is also named in Info.plist,
  # so the folder shows in iCloud Drive as "Weft".
  if CONTAINER="$($PB -c "Print :Entitlements:com.apple.developer.ubiquity-container-identifiers:0" "$PROFILE" 2>/dev/null)"; then
    for key in com.apple.developer.ubiquity-container-identifiers com.apple.developer.icloud-container-identifiers; do
      $PB -c "Add :$key array" "$APP_ENTITLEMENTS"
      i=0
      while id="$($PB -c "Print :Entitlements:com.apple.developer.ubiquity-container-identifiers:$i" "$PROFILE" 2>/dev/null)"; do
        $PB -c "Add :$key:$i string $id" "$APP_ENTITLEMENTS"
        i=$((i + 1))
      done
    done
    $PB -c "Add :com.apple.developer.icloud-services array" -c "Add :com.apple.developer.icloud-services:0 string CloudDocuments" "$APP_ENTITLEMENTS"
    # A Developer ID profile grants Development and Production; a distributed build uses
    # Production, as Xcode's Developer ID export claims it.
    if $PB -c "Print :Entitlements:com.apple.developer.icloud-container-environment" "$PROFILE" >/dev/null 2>&1; then
      $PB -c "Add :com.apple.developer.icloud-container-environment string Production" "$APP_ENTITLEMENTS"
    fi
    $PB -c "Add :NSUbiquitousContainers dict" -c "Add :NSUbiquitousContainers:$CONTAINER dict" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerIsDocumentScopePublic bool true" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerName string weft" \
        -c "Add :NSUbiquitousContainers:$CONTAINER:NSUbiquitousContainerSupportedFolderLevels string Any" "$APP/Contents/Info.plist"
  else
    echo "Note: the provisioning profile grants no iCloud container; iCloud sync stays off" >&2
  fi
fi
sign "$APP" "$APP_ENTITLEMENTS"
if [ "$IDENTITY" != "-" ]; then
  codesign --verify --deep --strict --verbose=2 "$APP"
  # What notarization checks in every Mach-O: the identity's team and a secure timestamp. --deep passes a
  # binary that still carries its build's own signature (the engine's Libraries, 0.1.44's first Release run:
  # "not signed with a valid Developer ID certificate").
  TEAM="$(codesign -dv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
  unsigned=0
  while IFS= read -r -d '' bin; do
    file -b "$bin" | grep -q '^Mach-O' || continue
    info="$(codesign -dv --verbose=2 "$bin" 2>&1)"
    if ! grep -q "^TeamIdentifier=$TEAM$" <<<"$info" || ! grep -q '^Timestamp=' <<<"$info"; then
      echo "Not signed for notarization (team $TEAM and a secure timestamp): ${bin#"$APP"/}" >&2
      unsigned=1
    fi
  done < <(find "$APP" -type f -print0)
  [ "$unsigned" = 0 ] || exit 1
fi

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
mkdir -p "$FINAL_APP"
rsync -a --delete "$APP/" "$FINAL_APP/"
"$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true
"$LSREGISTER" -u "$FINAL_APP" >/dev/null 2>&1 || true
echo "Built $FINAL_APP"

# Optional copy outside ~/Documents (an app that runs from Documents makes macOS ask
# for folder access and blocks the main thread until answered).
if [ -n "${WEFT_INSTALL_DIR:-}" ]; then
  INSTALL_APP="$WEFT_INSTALL_DIR/weft.app"
  mkdir -p "$WEFT_INSTALL_DIR"
  rsync -a --delete "$FINAL_APP/" "$INSTALL_APP/"
  "$LSREGISTER" -u "$INSTALL_APP" >/dev/null 2>&1 || true
  echo "Installed $INSTALL_APP"
fi
