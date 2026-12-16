# Set REPLY in this shell so the click after a command doesn't wait for a subshell. Remove the
# comment and trailing space. Return 1 for a comment line. The runner then fills in fixture values.
# A line starting with # is a comment, and so is the rest of a line after a space, # and a space
# ("budget stalls50=6   # why"). A # with text right after it belongs to the line: `expect-log fill #4B2323`, a
# weft:// URL's fragment. Every line used to be cut at its first #, so such a check tested only "fill ".
scenario_line() {
  local raw="$1" line
  [[ "$raw" =~ ^[[:space:]]*# ]] && return 1
  line="${raw%%[[:space:]]#[[:space:]]*}"
  line="${line%[[:space:]]#}"
  REPLY="${line%"${line##*[![:space:]]}"}"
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

# After an open, read the new part of Weft's current log for "loaded". An earlier
# tab on the same host can match the whole expression (#617), including in stdout.
scenario_log_matches() {
  local re="$1" data="$2" out="$3" open_offset="$4"
  if [[ "$re" == "loaded "* && -n "$open_offset" ]]; then
    tail -c "+$((open_offset + 1))" "$data/weft.log" | grep -E "$re" >/dev/null
  else
    grep -Eq "$re" "$data"/weft*.log "$data/chromium.log" "$out/stdout.log" "$out/ws.log" "$out/server.log" 2>/dev/null
  fi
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

# Poll at 20 ms through the 0.6 s quick-click interval (#807), then at 200 ms. Keep the
# ten seconds of waiting for a slow reply. A negative reply ("none") also ends the wait.
scenario_wait_for_point() {
  local attempt
  for ((attempt = 0; attempt < 77; attempt++)); do
    scenario_click_point "$@" && return 0
    if ((attempt < 30)); then sleep 0.02; else sleep 0.2; fi
  done
  return 1
}
