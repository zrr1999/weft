#!/bin/bash
# Scenario comments and the query strings written to the command file.
set -u
cd "$(dirname "$0")/.."
source scripts/scenario-line.sh
fails=0 checks=0
keeps() {
  checks=$((checks + 1))
  if ! scenario_line "$1"; then echo "✗ [$1] read as a comment, expected [$2]"; fails=$((fails + 1)); return; fi
  [ "$REPLY" = "$2" ] || { echo "✗ [$1] → [$REPLY], expected [$2]"; fails=$((fails + 1)); }
}
comment() {
  checks=$((checks + 1))
  scenario_line "$1" && { echo "✗ [$1] should be a comment"; fails=$((fails + 1)); }
}
comment "# promise: #457"
comment "   # indented"
keeps "budget rss=600 stalls50=10   # each new tab stalls ~100 ms" "budget rss=600 stalls50=10"
keeps "weft://action/renameTab   # from a pane, the split's name" "weft://action/renameTab"
keeps "wait 1 #" "wait 1"
keeps "wait 2   " "wait 2"
# A colour, a regex after #, a fragment: the whole check stays (they were cut at the #).
keeps "expect-log command bar scope enter: YouTube, fill #(4B2323|F6DFDF)" "expect-log command bar scope enter: YouTube, fill #(4B2323|F6DFDF)"
keeps "expect-log boost pick copied #second\$" "expect-log boost pick copied #second\$"
keeps "expect-log panel #1A1A1A at 0\\.85" "expect-log panel #1A1A1A at 0\\.85"
keeps "weft://open?url=\${PAGE}#section" "weft://open?url=\${PAGE}#section"
keeps "expect-log strip #FFFFFF   # white on a light Mac" "expect-log strip #FFFFFF"
# URLComponents would split && into new fields and treat a # as a URL fragment.
sent() {
  checks=$((checks + 1))
  local got
  got="$(scenario_command "$1")" && [ "$got" = "$2" ] || { echo "✗ [$1] sent as [$got], expected [$2]"; fails=$((fails + 1)); }
}
cdp='weft://debug?cdp=Runtime.evaluate&params='
sent "$cdp"'{"expression":"a&&b"}' "$cdp%7B%22expression%22%3A%22a%26%26b%22%7D"
sent "$cdp"'{"expression":"a#b"}&target=little' "$cdp%7B%22expression%22%3A%22a%23b%22%7D&target=little"
sent "$cdp%7B%22a%22%3A%22%26%22%7D" "$cdp%7B%22a%22%3A%22%26%22%7D"
sent 'weft://open?url=https://site.example/#a&little=1' 'weft://open?url=https://site.example/#a&little=1'
# Points are requested more than once. A stale point must never receive a click.
point_reply() {
  local status="$1" expected="$2" reply
  shift 2
  checks=$((checks + 1))
  reply=$(printf '%s\n' "old: sidebar empty point: 1 2" "$@" | scenario_click_point "sidebar empty point:" 1)
  [ "$?" -eq "$status" ] && [ "$reply" = "$expected" ] ||
    { echo "✗ click reply [$reply], expected [$expected] with status $status"; fails=$((fails + 1)); }
}
point_reply 1 "" "other: page top point: 3 4"
point_reply 0 "5 6" "now: sidebar empty point: 5 6"
point_reply 0 "none" "now: sidebar empty point: 5 6" "now: sidebar empty point: none"
work=$(mktemp -d /tmp/weft-scenario-lines.XXXXXX) || exit 1
trap 'rm -rf "$work"' EXIT
# A click helper reads the next point from a pipe. Publish a reply on the first poll
# interval without making this check depend on how long a real process takes to start.
point_after_request() {
  local answer="$1" reply
  checks=$((checks + 1))
  echo 'old: sidebar empty point: 1 2' > "$work/click.log"
  reply=$(
    sleep() { echo "new: sidebar empty point: $answer" >> "$work/click.log"; }
    scenario_wait_for_point "sidebar empty point:" 1 "$work/click.log"
  ) && [ "$reply" = "$answer" ] ||
    { echo "✗ expected the next point [$answer], got [$reply]"; fails=$((fails + 1)); }
}
point_after_request "11 12"
point_after_request "none"
# Two tabs at the same host (#617). Neither the first load nor its other copies count twice.
check_scenario_log() {
  local result=1
  checks=$((checks + 1))
  scenario_log_matches "$2" "$work" "$work" "$3" && result=0
  [ "$result" = "$1" ] || { echo "✗ log [$2] after [$3], expected status $1"; fails=$((fails + 1)); }
}
echo 'tab first 已就绪 • loaded localhost (HTTP 200)' > "$work/weft.log"
cp "$work/weft.log" "$work/stdout.log"
cp "$work/weft.log" "$work/weft.previous.log"
mark=$(wc -c < "$work/weft.log")
check_scenario_log 1 'loaded localhost' "$mark"
check_scenario_log 0 'tab first' "$mark"
check_scenario_log 0 'loaded localhost' ""  # No open in this session yet.
echo 'tab second loaded localhost (HTTP 404)' >> "$work/weft.log"
check_scenario_log 1 'loaded localhost \(HTTP 200\)' "$mark"
echo 'tab third loaded localhost (HTTP 200)' >> "$work/weft.log"
check_scenario_log 0 'loaded localhost \(HTTP 200\)' "$mark"

echo 'fixture response' > "$work/server.log"
check_scenario_log 0 'fixture response' "$mark"

[ "$fails" -eq 0 ] && echo "Scenario lines: $checks checks passed" || { echo "Scenario lines: $fails of $checks failed"; exit 1; }

# Read an actual command file without launching the browser.
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Sources/Weft/Services/ScenarioCommands.swift Tests/ScenarioCommandTests.swift -o "$work/scenario-commands" || exit 1
"$work/scenario-commands" "$work/commands" || exit 1
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$work/scenario-commands" "$WEFT_TEST_KEEP/"
