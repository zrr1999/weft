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
