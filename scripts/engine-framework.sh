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
