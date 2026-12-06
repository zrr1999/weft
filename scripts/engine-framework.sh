# Source this to locate Chrome's framework inside an engine download or an app.
# The pinned upstream build keeps its original install name and helper paths.
engine_framework() {
  local name
  for name in "Weft Framework" "Cra Framework"; do
    if [ -d "$1/$name.framework" ]; then
      echo "$name"
      return 0
    fi
  done
  return 1
}

# The app and the incremental development build must link and embed the same framework.
select_build_engine() {
  if [ -n "${WEFT_ENGINE_OUT:-}" ]; then
    WEFT_ENGINE_FRAMEWORKS="$WEFT_ENGINE_OUT/Weft.app/Contents/Frameworks"
  else
    ENGINE_DIR=vendor/engine scripts/fetch-engine.sh || return 1
    WEFT_ENGINE_FRAMEWORKS="$PWD/vendor/engine"
  fi
  export WEFT_ENGINE_FRAMEWORKS
  FW_NAME=$(engine_framework "$WEFT_ENGINE_FRAMEWORKS") || {
    echo "No engine in $WEFT_ENGINE_FRAMEWORKS" >&2
    return 1
  }
}

embed_engine_framework() {
  local source="$1" contents="$2" framework="$2/Frameworks/${1##*/}" helper helper_name
  # Software WebGL needs SwiftShader and its ICD. --disable-features=AperitifHelpers
  # still selects the original helpers, even though Weft enables Aperitif by default.
  ditto "$source" "$framework"
  cp resources/brand/weft-product-32.png "$framework/Resources/product_logo_32.png"
  # The prebuilt engine carries its own app.icns. Alerts and permission prompts use the helper's icon.
  for helper in "$framework"/Helpers/*.app; do
    helper_name="$(basename "$helper" .app)"
    helper_name="${helper_name/#Cra Helper/Weft Helper}"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $helper_name" -c "Set :CFBundleDisplayName $helper_name" "$helper/Contents/Info.plist"
    rm -f "$helper/Contents/Resources/Assets.car"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$helper/Contents/Info.plist" 2>/dev/null || true
    case "$helper" in
      *"Alerts).app")
        ln -f "$contents/Resources/AppIcon.icns" "$helper/Contents/Resources/app.icns"
        /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName weft" "$helper/Contents/Info.plist"
        ;;
    esac
  done
}

sync_app_bundle() {
  # Keep the app and both Alerts helpers on one copy of the icon.
  rsync -aH --delete "$1/" "$2/"
}
