# A scenario file's line as scripts/scenario.sh reads it. `scenario_line "<raw line>"` prints the line without its
# comment and trailing space (scenario.sh then fills in ${PAGE} and the rest), and returns 1 for a comment line.
# A line starting with # is a comment, and so is the rest of a line after a space, # and a space
# ("budget stalls50=6   # why"). A # with text right after it belongs to the line: `expect-log fill #4B2323`, a
# weft:// URL's fragment. Every line used to be cut at its first #, so such a check tested only "fill ".
scenario_line() {
  local raw="$1" line
  [[ "$raw" =~ ^[[:space:]]*# ]] && return 1
  line="${raw%%[[:space:]]#[[:space:]]*}"
  line="${line%[[:space:]]#}"
  printf '%s\n' "${line%"${line##*[![:space:]]}"}"
}

# After fixture expansion, protect raw JSON containing URL delimiters. Other commands,
# including already encoded params, go straight to the command file without a subprocess.
scenario_command() {
  case "$1" in
    weft://debug\?*'&params={'*['&#']*'}'*)
      python3 -I - "$1" <<'PY'
import json
import sys
from urllib.parse import quote

prefix, params = sys.argv[1].split("&params=", 1)
_, end = json.JSONDecoder().raw_decode(params)
print(prefix + "&params=" + quote(params[:end], safe="") + params[end:])
PY
      ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# The newest matching reply since the request. A single pass avoids racing a separate
# count and extraction, and a negative reply ("none") supersedes an older point.
scenario_click_point() {
  local mark="$1 " seen="$2"
  shift 2
  awk -v mark="$mark" -v seen="$seen" '
    index($0, mark) && ++n > seen { reply = substr($0, index($0, mark) + length(mark)) }
    END { if (reply == "") exit 1; print reply }
  ' "$@"
}
