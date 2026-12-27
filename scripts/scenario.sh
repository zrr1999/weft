#!/bin/bash
# Drives the real weft.app through a user journey (Tests/Scenarios/<name>.scenario) on a
# throwaway profile, behind your other windows, then checks the same invariants for every
# scenario: still running, no new crash report, no page crash ("Aw, Snap!") in the performance
# recorder's report, no fault in weft.log, the sidebar sound,
# memory inside the scenario's budget, helper processes back to
# baseline after tabs close, and a clean quit. Never asserts on pixels.
#
#   scripts/scenario.sh fifty-tabs        one scenario
#   scripts/scenario.sh all               every scenario, one after another
#   scripts/scenario.sh web-features      the web features' scenarios (Tests/web-features.tsv), a release's gate
#   scripts/scenario.sh snapshots         every scenario that takes a snapshot, compared strictly on a 2x screen, a release's gate
#
# WEFT_APP (default build/weft.app) picks the build. WEFT_FLAGS is passed to the test app.
# "requires screen" and "# needs: foreground" require WEFT_SCENARIO_SCREEN=1.
# The latter launches Weft in front for native minimization and loss of focus.
# "# needs: transparency" starts with Reduce Transparency off in the test copy only.
# WEFT_BUDGETS=report (CE - Browser Regression) prints budgets and snapshot differences
# without failing on them: they were set on a Mac, and a runner VM's numbers differ. What the app
# does (expect-log, faults, crashes, helpers, quitting) fails everywhere. WEFT_SNAPSHOTS=strict fails
# on a snapshot that differs or couldn't be compared (a 1x display) even then: the snapshots gate.
# Logs land in build/scenarios/<name>/.
#
# A line starting with # is a comment, and so is the rest of a line after a space, # and a space
# ("budget rss=600   # why"). A # with text right after it belongs to the line (expect-log
# fill #4B2323, a URL's fragment).
#
# Scenario lines: a weft:// command (sent through WEFT_COMMAND_FILE, then `pace` seconds),
# or one of
#   wait <s>                    let the app work
#   pace <s>                    pause after each command (default 0.2)
#   repeat <n> <weft://…${i}…>   the command n times, ${i} = 1…n
#   cases <values>              run once per value with its own profile, replacing @case@ in seeds and steps
#   budget rss=<MB>             memory limit for the browser process
#   helpers baseline | helpers settle [slack]
#   renderers <max>             at most that many renderer processes (within 5 s)
#   mcp-display-sleep           check the test browser's power assertions with two live MCP clients
#   relaunch [<weft:// command>] weft://debug?relaunch=1 (or that command, which restarts Weft), then follow the new
#                               process
#   expect-log <regex>          a line Weft logged (weft.log, the engine's chromium.log or stdout), ${WS}'s "ws open" /
#                               "ws closed", or a request the fixture server answered ("GET /page.html?n=1 HTTP/1.1")
#                               "loaded …" after weft://open matches only since that open
#   reject-log <regex>          no such line logged so far
#   snapshot <View[,n]> <name>  the nth visible view of that class drawn to PNG and compared with
#                               Tests/Snapshots/<name>.png (WEFT_SNAPSHOT_RECORD=1 records it)
#   fresh                       no seeded settings: onboarding shows, as on a new Mac
#   seed <file> <json>          that data-folder file before launch (a seeded settings.json
#                               replaces the default one)
#   env <NAME=value>            passed to Weft
#   arg <--switch=value>        on Weft's command line, for Chromium (only -AppleLanguages and
#                               -AppleLocale are kept on relaunch)
#   extension <folder>          copied into the data folder's Extensions/ before launch, as an
#                               import leaves an extension
#   profile <folder>            its contents copied into the data folder before launch: files an
#                               older Weft left (Tests/Fixtures/CEFProfile, Weft on CEF's cookies)
#   recent-arc-history          date the synthetic Arc visits relative to launch for Chromium’s rolling history window
#   hold-fds                    Weft starts with descriptors 3 and 4 already open (/dev/null), as a launcher that leaks
#                               them, or macOS's own files opened before Chromium starts, leave them: where Chrome's
#                               --remote-debugging-pipe has to go (#752)
#   home                        a throwaway home folder, so downloads stay out of ~/Downloads
#                               ${DOWNLOADS}/<folder> in a seeded download location creates a folder inside it
#   expect-mcp-tab <url>        list the test profile’s tabs through MCP and check for this URL
#   expect-download-size <name> <bytes>  wait for the completed file in that throwaway Downloads folder
#   rename-download <old> <new>  rename a file in that folder outside the running browser
#   data-symlink                Weft's data folder given as a symbolic link to it (a folder moved to another disk, #906)
#   crash-report <file>         copied into the throwaway home's Library/Logs/DiagnosticReports
#                               before launch, as macOS leaves one (needs home)
#   cover                       another app's window over the browser window, right above it in the window order
#                               (scripts/cover-window/cover.m); ${COVER} is its pid, for weft://debug?yieldTo=${COVER}
#   cover at <x,y,w,h>          the same app, its window at that frame (as weft://debug?littleFrame=) instead, clear of
#                               the browser window: Slack beside it, the app the user was in over it (bystander) (#659)
#   cover link                  that app, once in front, brings Weft forward, as for a link clicked in it (#607)
#   bystander                   a second app's window over the browser window, as `cover`, that nothing brings forward:
#                               the app in use on the browser window's display while a link comes from Slack (#659)
#   click little-close          a real click (through the window server, scripts/hid-click/click.m) on the newest
#                               Little Window's close button, only if that window is in front there; needs a screen
#                               (requires screen), as Weft comes forward for it as for a mouse (#659)
#   click toolbar-empty double  a real double click the same way on the focused page's toolbar where no button is (#685)
#   click page-top double       the same 5 pt into the focused page's top (#685)
#   click sidebar-empty         a real click the same way on the docked sidebar's empty space, under its rows (#722)
#   click row <id> [move]       a real click the same way on the middle of the sidebar row for that item; with `move`
#                               the pointer only moves there, as a hand rests it on the row (#743)
#   click bar-delete <text>     a real click the same way on the ✕ of the open command bar's row whose address holds
#                               <text>, after selecting that row (#779)
#   bare-helper <suffix>        runs the engine's "Weft Helper (<suffix>)" with no arguments, as macOS launches the
#                               Alerts helper for a notification click after it quit; fails unless it exits 0 in 10 s
#   replace-app [chrome]        weft.app replaced while Weft runs, as `brew upgrade --greedy` does: a scenario with this
#                               line runs its own copy of the app (an APFS clone in its output folder), which goes,
#                               and a copy of it one version on takes its place; with `chrome`, that copy's engine
#                               is on another Chrome too (Versions/<chrome> moved), so new pages can't start (the
#                               recorder's "launch failed" then counts as no crash)
#   ends-a-page                the scenario ends a page's process itself (Task Manager's End task, #855): a renderer
#                               the recorder saw "killed" then counts as no crash
#   requires screen
#   requires walltime          skips a scenario whose result depends on elapsed time
#   port <n>                   serve ${PAGE} on a fixed port (snapshots show the address)
# The fixture server answers an address with ?delay=<s> (or &delay=<s>) that many seconds late, and /auth with an
# HTTP sign-in (401 Basic) until the browser sends a user name and password, and /redirect?to=<path> with a 302 there.
# ${FIXTURES}, ${ORIGIN} (that server's http://127.0.0.1:<port>, which also answers a POST with 204,
# logs it to server.log and keeps its body in posts/), ${PAGE} (Tests/Fixtures/Pages/page.html from a local server, so it has a host
# for developer mode and tab sleep), ${WEBKIT} (that server as http://localhost:<port>, a host the
# run treats as a DRM service, so its pages open in WebKit), ${MUSIC} (that server as
# http://nts.live:<port>, a recognized music host, for a scenario whose `arg` maps the name to
# 127.0.0.1), ${EXTENSION_ID} (Tests/Fixtures/Extension) and
# ${WS}, a WebSocket server on 127.0.0.1 that keeps every connection open (ws://127.0.0.1:<port>), and
# ${SIDE_PANEL_EXTENSION_ID} (Tests/Fixtures/SidePanelExtension) and ${SIDE_PANEL_TABS_EXTENSION_ID}
# (Tests/Fixtures/SidePanelTabsExtension) and ${DOWNLOAD_EXTENSION_ID}
# (Tests/Fixtures/DownloadExtension) and ${WEB_STORE_COPY_ID} (Tests/Fixtures/WebStoreCopy) and
# ${TABS_CREATE_EXTENSION_ID} (Tests/Fixtures/TabsCreateExtension) and ${TABS_QUERY_EXTENSION_ID}
# (Tests/Fixtures/TabsQueryExtension) and ${CAPTURE_EXTENSION_ID} (Tests/Fixtures/CaptureExtension) and
# ${POPUP_CONTEXT_EXTENSION_ID} (Tests/Fixtures/PopupContextExtension) and ${COMMANDS_EXTENSION_ID}
# (Tests/Fixtures/CommandsExtension) expand,
# and ${STALL}, an address on 127.0.0.1 that takes connections and never answers (a download
# that never ends), and ${TRICKLE}, one that answers with a 10 MB file to save, sends the first
# 64 KB and holds the rest back (a download that stays in progress).
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
source "$ROOT/scripts/engine-framework.sh"
# shellcheck source=scenario-line.sh
source "$ROOT/scripts/scenario-line.sh"
APP="${WEFT_APP:-$ROOT/build/weft.app}"
FIXTURES="$ROOT/Tests/Fixtures"
EXTENSION_ID="$(cat "$FIXTURES/Extension/ID")"
SIDE_PANEL_EXTENSION_ID="$(cat "$FIXTURES/SidePanelExtension/ID")"
SIDE_PANEL_TABS_EXTENSION_ID="$(cat "$FIXTURES/SidePanelTabsExtension/ID")"
DOWNLOAD_EXTENSION_ID="$(cat "$FIXTURES/DownloadExtension/ID")"
WEB_STORE_COPY_ID="$(cat "$FIXTURES/WebStoreCopy/ID")"
# A Chrome Web Store extension's folder copy, as Weft imports one (#660).
STORE_COPY_EXTENSION_ID="$(cat "$FIXTURES/StoreCopyExtension/ID")"
TABS_CREATE_EXTENSION_ID="$(cat "$FIXTURES/TabsCreateExtension/ID")"
TABS_QUERY_EXTENSION_ID="$(cat "$FIXTURES/TabsQueryExtension/ID")"
CAPTURE_EXTENSION_ID="$(cat "$FIXTURES/CaptureExtension/ID")"
POPUP_CONTEXT_EXTENSION_ID="$(cat "$FIXTURES/PopupContextExtension/ID")"
COMMANDS_EXTENSION_ID="$(cat "$FIXTURES/CommandsExtension/ID")"

if [ "${1:-}" = "all" ]; then
  # WEFT_SCENARIO_SHARD=k/n runs every n-th scenario from the k-th (1-based), so n jobs share the list.
  # A single job once timed out after 118 of 321 scenarios.
  shard="${WEFT_SCENARIO_SHARD:-1/1}"
  k="${shard%/*}"; n="${shard#*/}"
  [[ "$k" =~ ^[0-9]+$ && "$n" =~ ^[0-9]+$ && "$k" -ge 1 && "$k" -le "$n" ]] || { echo "WEFT_SCENARIO_SHARD is k/n, 1 <= k <= n: $shard" >&2; exit 2; }
  failed=()
  i=0
  for f in Tests/Scenarios/*.scenario; do
    i=$((i + 1))
    [ $(((i - 1) % n)) -eq $((k - 1)) ] || continue
    name="$(basename "$f" .scenario)"
    "$0" "$name" || failed+=("$name")
  done
  [ ${#failed[@]} -eq 0 ] && { echo "All eligible scenarios passed"; exit 0; }
  echo "Failed: ${failed[*]}"; exit 1
fi

# AppKit can ignore a minimize or a deactivate on an already inactive window.
needs_foreground() {
  grep -qx '# needs: foreground' "$1"
}

scenario_output() {
  echo "$ROOT/build/scenarios/$1${WEFT_FLAGS:+-${WEFT_FLAGS//[^a-z]/}}"
}

# web-features: every scenario Tests/web-features.tsv names (docs/web-features.md), what scripts/release.sh runs on
# a release's build. Run independent scenarios WEFT_LANES at a time (default 3), then the interactive and screen
# ones individually (WEFT_SCENARIO_SCREEN=1). build/scenarios/web-features.txt says how it went, with the engine.
if [ "${1:-}" = "web-features" ]; then
  names=$(python3 -I scripts/web-features.py --scenarios) || exit 2
  mkdir -p build/scenarios
  REPORT=build/scenarios/web-features.txt
  RESULTS="$(mktemp /tmp/weft-web-features.XXXXXX)"
  quiet=() exclusive=()
  for n in $names; do
    # Focus, pointer events and first-frame sampling share a WindowServer. Opening
    # other browsers can also resize the Dock and move the visible edge under a PiP.
    case "$n" in
      new-tab-link-shows|devtools-link-hover|download-actions|extension-popup-shown|\
      find-bar-focus|page-pre-frame-canvas|shortcut-priority|control-shortcut-routing|\
      pip-document-window|library-swipe-out-still-pointer)
        exclusive+=("$n"); continue ;;
    esac
    # clickAt goes through AppKit's event queue and first-click handling, even
    # for background windows. Keep other browsers off the display for the click.
    if needs_foreground "Tests/Scenarios/$n.scenario" || grep -Eq '^requires screen|^weft://debug\?([^[:space:]]*&)?clickAt=' "Tests/Scenarios/$n.scenario"; then
      exclusive+=("$n")
    else
      quiet+=("$n")
    fi
  done
  run_one() { "$1" "$2" > "build/scenarios/$2.out" 2>&1; echo "$2 $?" >> "$3"; }
  export -f run_one
  if [ ${#quiet[@]} -gt 0 ]; then
    printf '%s\n' "${quiet[@]}" | xargs -P "${WEFT_LANES:-3}" -I{} bash -c 'run_one "$0" "$1" "$2"' "$0" {} "$RESULTS"
  fi
  for n in ${exclusive[@]+"${exclusive[@]}"}; do run_one "$0" "$n" "$RESULTS"; done
  failed=() skipped=() passed=()
  while read -r n code; do
    if [ "$code" != 0 ]; then failed+=("$n")
    elif grep -q ': skipped' "build/scenarios/$n.out"; then skipped+=("$n")
    else passed+=("$n"); fi
  done < "$RESULTS"
  rm -f "$RESULTS"
  # A crashed worker may leave no result at all. Local runs can skip screen tests, a release cannot.
  expected=$((${#quiet[@]} + ${#exclusive[@]}))
  result=passed
  if [ "$expected" -eq 0 ] || [ ${#failed[@]} -gt 0 ] || [ $((${#passed[@]} + ${#skipped[@]})) -ne "$expected" ]; then result=failed; fi
  if [ "${WEFT_RELEASE:-}" = 1 ] && [ ${#skipped[@]} -gt 0 ]; then result=failed; fi
  APP_FOR_REPORT="${WEFT_APP:-$ROOT/build/weft.app}"
  {
    echo "web features on $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_FOR_REPORT/Contents/Info.plist" 2>/dev/null || echo '?')" \
         "($(plutil -extract CFBundleShortVersionString raw "$APP_FOR_REPORT/Contents/Frameworks/$(engine_framework "$APP_FOR_REPORT/Contents/Frameworks").framework/Resources/Info.plist" 2>/dev/null || echo 'engine ?'), $(uname -m))"
    echo "passed ${#passed[@]}, skipped ${#skipped[@]}, failed ${#failed[@]}"
    [ ${#failed[@]} -eq 0 ] || echo "failed: ${failed[*]}"
    [ ${#skipped[@]} -eq 0 ] || echo "skipped: ${skipped[*]}"
    for n in ${failed[@]+"${failed[@]}"}; do
      python3 -I scripts/web-features.py --failure-details "$(scenario_output "$n")"
    done
    echo "result: $result"
  } > "$REPORT"
  cat "$REPORT"
  for n in ${failed[@]+"${failed[@]}"}; do echo "--- $n"; grep -E '✗' "build/scenarios/$n.out"; done
  [ "$result" = passed ]
  exit
fi

# snapshots: every scenario with a snapshot line, one at a time (some serve their pages on a fixed port), with
# WEFT_SNAPSHOTS=strict and WEFT_BUDGETS=report: a snapshot that differs from Tests/Snapshots, or couldn't be compared,
# fails; budgets are only noted. References are 2x, so the copies open on a 2x display: WEFT_TEST_SCREEN when it
# names one, else the first one connected, else the virtual 2x "Weft Test Display" (scripts/virtual-display.sh), taken
# away afterwards. What scripts/release.sh runs after the web features: component-snapshots broke on main when
# PR #678 gave the Arc fixture its icons (22 Nov 2026), and nothing ran it. build/scenarios/snapshots.txt says how it went.
if [ "${1:-}" = "snapshots" ]; then
  mkdir -p build/scenarios
  REPORT=build/scenarios/snapshots.txt
  xcrun swiftc -O scripts/retina-screen.swift -o build/scenarios/retina-screen 2>/dev/null || { echo "snapshots: can't build scripts/retina-screen.swift"; exit 2; }
  screens="$(build/scenarios/retina-screen)"
  VDISPLAY=""
  if [ -n "${WEFT_TEST_SCREEN:-}" ] && grep -qiF -- "$WEFT_TEST_SCREEN" <<< "$screens"; then SCREEN="$WEFT_TEST_SCREEN"
  elif [ -n "$screens" ]; then SCREEN="$(head -1 <<< "$screens")"
  else
    scripts/virtual-display.sh >/dev/null || { echo "snapshots: no 2x display, and macOS wouldn't make the virtual one"; exit 2; }
    VDISPLAY="$(cat build/vdisplay.pid)"; SCREEN="Weft Test Display"
    trap 'kill "$VDISPLAY" 2>/dev/null' EXIT
  fi
  # A failure runs once more: sidebar-parity's dark tiles drew a pixel apart once in about ten runs (22 Nov 2026),
  # where a real change (a fixture's new icons) fails every time. One that passed only the second time is listed.
  failed=() passed=() flaky=()
  one() { WEFT_TEST_SCREEN="$SCREEN" WEFT_SNAPSHOTS=strict WEFT_BUDGETS=report "$0" "$1" > "build/scenarios/$1.out" 2>&1; }
  for f in $(grep -l '^snapshot ' Tests/Scenarios/*.scenario); do
    n="$(basename "$f" .scenario)"
    if one "$n"; then passed+=("$n")
    else
      cp "build/scenarios/$n.out" "build/scenarios/$n.first.out"
      if one "$n"; then passed+=("$n"); flaky+=("$n"); else failed+=("$n"); fi
    fi
  done
  APP_FOR_REPORT="${WEFT_APP:-$ROOT/build/weft.app}"
  {
    echo "snapshots on $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_FOR_REPORT/Contents/Info.plist" 2>/dev/null || echo '?')" \
         "($(uname -m), on \"$SCREEN\"$([ -n "$VDISPLAY" ] && echo ', virtual'))"
    echo "passed ${#passed[@]}, failed ${#failed[@]}"
    [ ${#failed[@]} -eq 0 ] || echo "failed: ${failed[*]}"
    [ ${#flaky[@]} -eq 0 ] || echo "passed only the second time: ${flaky[*]}"
    [ ${#failed[@]} -eq 0 ] && echo "result: passed" || echo "result: failed"
  } > "$REPORT"
  cat "$REPORT"
  for n in ${failed[@]+"${failed[@]}"}; do echo "--- $n"; grep -E '✗' "build/scenarios/$n.out"; done
  for n in ${flaky[@]+"${flaky[@]}"}; do echo "--- $n, the first time"; grep -E '✗' "build/scenarios/$n.first.out"; done
  [ ${#failed[@]} -eq 0 ]
  exit
fi

NAME="${1:?usage: scripts/scenario.sh <name>|all|web-features|snapshots}"
FILE="Tests/Scenarios/$NAME.scenario"
[ -f "$FILE" ] || { echo "No scenario $FILE"; exit 2; }
if grep -Eq '^requires walltime([[:space:]]|$)' "$FILE"; then
  echo "$NAME: skipped (requires walltime)"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    echo "| $NAME | skipped (requires walltime) | | |" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 0
fi
case_values=$(sed -n 's/^cases //p' "$FILE")
if [ -n "$case_values" ]; then
  read -ra values <<< "$case_values"
  for value in "${values[@]}"; do
    [[ "$value" =~ ^[a-zA-Z0-9_-]+$ ]] || { echo "Invalid scenario case: $value" >&2; exit 2; }
  done
  if [ "$#" -eq 1 ]; then
    status=0
    for value in "${values[@]}"; do "$0" "$NAME" "$value" || status=1; done
    exit "$status"
  fi
  [[ "$#" -eq 2 && "$2" =~ ^[a-zA-Z0-9_-]+$ && " $case_values " == *" $2 "* ]] || { echo "Unknown case for $NAME: $2" >&2; exit 2; }
  NAME="$NAME-$2"
fi
# The app's executable: Weft, or WeftEngine for an isolated test build.
EXE="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist" 2>/dev/null || echo Weft)"
[ -x "$EXE" ] || { echo "No Weft at $APP (scripts/build.sh; budgets are a release build's)"; exit 2; }
if [[ "${WEFT_SCENARIO_SCREEN:-}" != 1 ]] && { needs_foreground "$FILE" || grep -q '^requires screen' "$FILE"; }; then
  echo "$NAME: skipped (takes over the screen; WEFT_SCENARIO_SCREEN=1 runs it)"; exit 0
fi

OUT=$(scenario_output "$NAME")
rm -rf "$OUT" && mkdir -p "$OUT"
if [ -n "$case_values" ]; then
  sed -e '/^cases /d' -e "s/@case@/$2/g" "$FILE" > "$OUT/input.scenario" || exit 2
  FILE="$OUT/input.scenario"
fi
# replace-app replaces the app it runs, so that is a copy of the build.
if grep -q '^replace-app' "$FILE"; then
  mkdir -p "$OUT/app" && cp -c -R "$APP" "$OUT/app/weft.app" || { echo "No copy of $APP"; exit 2; }
  APP="$OUT/app/weft.app"; EXE="$APP/Contents/MacOS/$(basename "$EXE")"
fi
# The physical path: /tmp is a link to /private/tmp, and CEF takes a profile's folder for one
# outside root_cache_path through it (in-memory storage instead), so spaces on a profile need it.
# WEFT_SCENARIO_DATA keeps the data folder for the next scenario (scripts/engine-migration.sh).
if [ -n "${WEFT_SCENARIO_DATA:-}" ]; then
  mkdir -p "$WEFT_SCENARIO_DATA" && DATA="$(cd "$WEFT_SCENARIO_DATA" && pwd -P)"
else
  DATA="$(cd "$(mktemp -d /tmp/weft-scenario.XXXXXX)" && pwd -P)"
fi
CMD="$OUT/commands"
LOG="$DATA/weft.log"
: > "$CMD"
STARTED="$OUT/started"
touch "$STARTED"
# The scenario's own data files, environment and home folder.
# The microphone indicator normally pulses. Exercise Reduce Motion separately, independent of the host.
app_env=(env WEFT_TEST_RECORDING_REDUCE_MOTION=0)
if needs_foreground "$FILE"; then
  app_env+=(WEFT_TEST_BACKGROUND=0)
fi
while read -r _ seed json; do echo "$json" > "$DATA/$seed"; done < <(grep '^seed ' "$FILE")
while read -r _ kv; do app_env+=("$kv"); done < <(grep '^env ' "$FILE")
if grep -q '^home$' "$FILE"; then
  mkdir -p "$DATA/home/Downloads"
  app_env+=(CFFIXED_USER_HOME="$DATA/home")
fi
# data-symlink: Weft is given a symbolic link to its data folder, as when the folder was moved to another disk and a
# link left in its place (#906).
APP_DATA="$DATA"
if grep -q '^data-symlink$' "$FILE"; then
  APP_DATA="$OUT/data-link"
  rm -f "$APP_DATA" && ln -s "$DATA" "$APP_DATA"
fi
# Past onboarding, and nothing taken from this Mac's Arc (its toolbar default) unless asked.
if ! grep -q '^fresh' "$FILE" && [ ! -f "$DATA/settings.json" ]; then
  echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true, "showToolbar": false}' > "$DATA/settings.json"
fi
# ${PAGE} is on 127.0.0.1, which starts in Developer Mode as in Arc (#228). Runs start with it
# turned off, as after ⌃D, so pages show the normal bar; a seeded settings.json that names
# disabledDefaultDeveloperHosts keeps its own.
# Auto-archive starts off too: a seeded tab's date is fixed and the clock isn't, so twelve hours after a
# scenario was written the launch's archive pass took its Today tabs and their rows were gone
# (split-without-panes, sidebar-option-click-split). A settings.json that names autoArchive,
# autoArchiveEnabled or profileAutoArchive keeps its own.
if [ -f "$DATA/settings.json" ]; then
  python3 -I -c '
import json, sys
from pathlib import Path
p = sys.argv[1]; s = json.load(open(p))
s.setdefault("disabledDefaultDeveloperHosts", ["127.0.0.1"])
if not {"autoArchive", "autoArchiveEnabled", "profileAutoArchive"} & s.keys():
    s["autoArchiveEnabled"] = False
downloads = Path(p).parent / "home" / "Downloads"
locations = s.get("downloadLocations")
for location in locations.values() if isinstance(locations, dict) else ():
    folder = location.get("folder") if isinstance(location, dict) else None
    if isinstance(folder, str) and folder.startswith("${DOWNLOADS}/"):
        name = folder[len("${DOWNLOADS}/"):]
        if not downloads.is_dir() or name in ("", ".", "..") or Path(name).name != name:
            sys.exit("a seeded Downloads subfolder needs home and a single folder name")
        target = downloads / name
        target.mkdir(exist_ok=True)
        location["folder"] = str(target)
json.dump(s, open(p, "w"))' "$DATA/settings.json" || exit 2
fi

PIDS=()
PID=""
FAULTS=0
LOG_OFFSET=0
PROBLEMS=()
problem() { PROBLEMS+=("$1"); echo "  ✗ $1"; }
NOTES=()
# A budget or a snapshot: a failure, or only a note under WEFT_BUDGETS=report.
budget_problem() {
  if [ "${WEFT_BUDGETS:-}" = "report" ]; then NOTES+=("$1"); echo "  ⚠ $1"; else problem "$1"; fi
}

# The fixture pages over http on a free port: a real host, no network.
FIXED_PORT=$(sed -n 's/^port \([0-9]*\).*/\1/p' "$FILE" | head -1)
# Not `python3 -m http.server`: it looks up 127.0.0.1's name before it says its port, and on a CI
# runner that lookup outlasted the wait for every scenario after the first (3–6 Nov).
python3 -I -u -c '
import functools, http.server, os, socketserver, sys
class Server(http.server.ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "127.0.0.1", self.server_address[1]
class Handler(http.server.SimpleHTTPRequestHandler):
    # ?delay=<s> anywhere in the address: the answer (a page, or a 404) comes that many seconds late.
    def do_GET(self):
        import base64, html, re, time, urllib.parse
        # /auth: a page behind a user name and password (HTTP Basic), as a router or an intranet asks for one:
        # 401 until the browser sends credentials, then a page titled with the user it signed in as.
        if self.path.startswith("/auth"):
            sent = self.headers.get("Authorization", "")
            if not sent.startswith("Basic "):
                self.send_response(401)
                self.send_header("WWW-Authenticate", "Basic realm=\"Weft fixture\"")
                self.send_header("Content-Type", "text/html")
                self.end_headers()
                self.wfile.write(b"<title>needs sign-in</title>401")
                return
            user = base64.b64decode(sent[6:]).decode("utf-8", "replace").split(":", 1)[0]
            body = f"<title>signed in as {html.escape(user)}</title>ok".encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        # /redirect?to=<path>: a 302 to that path on this server, as a link shortener or a sign-in hop answers.
        if self.path.startswith("/redirect"):
            to = re.search(r"[?&]to=([^&]+)", self.path)
            self.send_response(302)
            self.send_header("Location", urllib.parse.unquote(to.group(1)) if to else "/page.html")
            self.end_headers()
            return
        m = re.search(r"[?&]delay=([0-9.]+)", self.path)
        if m:
            time.sleep(float(m.group(1)))
            self.path = self.path.split("?", 1)[0]
        super().do_GET()
    # Settings ▸ Privacy sharing posts here under WEFT_SHARING_ENDPOINT=${ORIGIN}.
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        kind = self.headers.get("Content-Type")
        # The install check-in is three short fields: logged whole, so a scenario can expect its id.
        shown = " " + " ".join(body.decode("utf-8", "replace").split()) if self.path.endswith("/checkin") else ""
        print(f"POST {self.path} {len(body)} bytes {kind}{shown}", flush=True)
        # /echo: a form that posts and gets a page back (an order, a search), the page a reload asks about.
        if self.path.startswith("/echo"):
            text = body.decode("utf-8", "replace")
            page = f"<title>posted {len(body)} bytes</title>{text}".encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(page)))
            self.end_headers()
            self.wfile.write(page)
            return
        os.makedirs(sys.argv[3], exist_ok=True)
        name = self.path.strip("/").replace("/", "-")
        open(os.path.join(sys.argv[3], f"{name}-{len(os.listdir(sys.argv[3])) + 1}.json"), "wb").write(body)
        self.send_response(204)
        self.end_headers()
s = Server(("127.0.0.1", int(sys.argv[2])), functools.partial(Handler, directory=sys.argv[1]))
print(f"Serving HTTP on 127.0.0.1 port {s.server_address[1]}", flush=True)
s.serve_forever()' "$FIXTURES/Pages" "${FIXED_PORT:-0}" "$OUT/posts" >"$OUT/server.log" 2>&1 &
SERVER=$!
disown "$SERVER"  # killed at the end without a "Terminated" line
for _ in $(seq 1 300); do PORT=$(sed -n 's/.*port \([0-9]*\).*/\1/p' "$OUT/server.log" | head -1); [ -n "$PORT" ] && break; sleep 0.1; done
PAGE="http://127.0.0.1:${PORT:?http server did not start}/page.html"
ORIGIN="http://127.0.0.1:$PORT"
# The same server under another host, which the run lists as a DRM service (WEFT_WEBKIT_HOSTS):
# its pages open in WebKit, the way Spotify and Netflix do (ProtectedMediaSites).
WEBKIT="http://localhost:${PORT}"
# A music host recognized by MusicNotes, mapped to this Mac by the scenario:
#   arg --host-resolver-rules=MAP nts.live 127.0.0.1
MUSIC="http://nts.live:${PORT}"
# A name on the user's own network (#625), mapped to this Mac by the scenario:
#   arg --host-resolver-rules=MAP nas.local 127.0.0.1
LOCALNET="http://nas.local:${PORT}"
# A port that accepts connections (the kernel's backlog does) and never answers one.
python3 -I -u -c '
import socket, time
s = socket.socket()
s.bind(("127.0.0.1", 0))
s.listen(64)
print(s.getsockname()[1], flush=True)
time.sleep(86400)' >"$OUT/stall.log" 2>&1 &
STALLER=$!
disown "$STALLER"
for _ in $(seq 1 50); do STALL_PORT=$(head -1 "$OUT/stall.log"); [ -n "$STALL_PORT" ] && break; sleep 0.1; done
STALL="http://127.0.0.1:${STALL_PORT:?stalling port did not open}"
python3 -I -u -c '
import socket, threading, time
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(16)
print(s.getsockname()[1], flush=True)
held = []
released = threading.Event()
def serve(c):
    try:
        request = c.recv(65536).split()
        path = request[1] if len(request) >= 2 else b""
        if path == b"/release-download":
            released.set()
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK")
            c.close()
            return
        if path in (b"/complete/131072", b"/complete/262144", b"/complete/524288"):
            size = int(path.rsplit(b"/", 1)[1])
            c.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
                      b"Content-Disposition: attachment; filename=\"complete.bin\"\r\n"
                      + ("Content-Length: %d\r\n\r\n" % size).encode() + b"A" * 65536)
            if released.wait(timeout=60):
                c.sendall(b"B" * (size - 65536))
            c.close()
            return
        c.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: 10000000\r\n"
                  b"Content-Disposition: attachment; filename=\"trickle.bin\"\r\n\r\n" + b"\0" * 65536)
        held.append(c)
    except OSError:
        c.close()
while True:
    c, _ = s.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()' >"$OUT/trickle.log" 2>&1 &
TRICKLER=$!
disown "$TRICKLER"
for _ in $(seq 1 50); do TRICKLE_PORT=$(head -1 "$OUT/trickle.log"); [ -n "$TRICKLE_PORT" ] && break; sleep 0.1; done
TRICKLE="http://127.0.0.1:${TRICKLE_PORT:?trickle port did not open}"
# A WebSocket server that answers the handshake and holds the connection, logging opens and closes.
python3 -I -u -c '
import base64, hashlib, socket, threading
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(16)
print(s.getsockname()[1], flush=True)
def serve(c):
    try:
        req = c.recv(65536).decode("latin-1")
        key = next(l.split(":", 1)[1].strip() for l in req.split("\r\n") if l.lower().startswith("sec-websocket-key:"))
        accept = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        c.sendall(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                   "Sec-WebSocket-Accept: " + accept + "\r\n\r\n").encode())
        print("ws open", flush=True)
        while c.recv(65536):
            pass
    except (OSError, StopIteration):
        pass
    print("ws closed", flush=True)
    c.close()
while True:
    c, _ = s.accept()
    threading.Thread(target=serve, args=(c,), daemon=True).start()' >"$OUT/ws.log" 2>&1 &
WS_SERVER=$!
disown "$WS_SERVER"
for _ in $(seq 1 50); do WS_PORT=$(head -1 "$OUT/ws.log"); [ -n "$WS_PORT" ] && break; sleep 0.1; done
WS="ws://127.0.0.1:${WS_PORT:?WebSocket server did not start}"
expand() { local s="$1"; s="${s//\$\{FIXTURES\}/$FIXTURES}"; s="${s//\$\{ORIGIN\}/$ORIGIN}"; s="${s//\$\{PAGE\}/$PAGE}"; s="${s//\$\{WEBKIT\}/$WEBKIT}"; s="${s//\$\{MUSIC\}/$MUSIC}"; s="${s//\$\{LOCALNET\}/$LOCALNET}"; s="${s//\$\{STALL\}/$STALL}"; s="${s//\$\{TRICKLE\}/$TRICKLE}"; s="${s//\$\{WS\}/$WS}"; s="${s//\$\{COVER\}/${COVER:-}}"; s="${s//\$\{EXTENSION_ID\}/$EXTENSION_ID}"; s="${s//\$\{SIDE_PANEL_EXTENSION_ID\}/$SIDE_PANEL_EXTENSION_ID}"; s="${s//\$\{SIDE_PANEL_TABS_EXTENSION_ID\}/$SIDE_PANEL_TABS_EXTENSION_ID}"; s="${s//\$\{DOWNLOAD_EXTENSION_ID\}/$DOWNLOAD_EXTENSION_ID}"; s="${s//\$\{WEB_STORE_COPY_ID\}/$WEB_STORE_COPY_ID}"; s="${s//\$\{STORE_COPY_EXTENSION_ID\}/$STORE_COPY_EXTENSION_ID}"; s="${s//\$\{TABS_CREATE_EXTENSION_ID\}/$TABS_CREATE_EXTENSION_ID}"; s="${s//\$\{TABS_QUERY_EXTENSION_ID\}/$TABS_QUERY_EXTENSION_ID}"; s="${s//\$\{CAPTURE_EXTENSION_ID\}/$CAPTURE_EXTENSION_ID}"; s="${s//\$\{POPUP_CONTEXT_EXTENSION_ID\}/$POPUP_CONTEXT_EXTENSION_ID}"; s="${s//\$\{COMMANDS_EXTENSION_ID\}/$COMMANDS_EXTENSION_ID}"; printf '%s' "$s"; }
# AppKit asks "reopen windows?" after a test copy was killed, and that modal blocks every command;
# Weft restores its own windows from windows.json, so AppKit's restoration is off.
app_args=(-ApplePersistenceIgnoreState YES)
# Existing scenarios assert English menu titles and snapshots on any host.
if ! grep -qx 'arg -AppleLanguages' "$FILE"; then app_args+=(-AppleLanguages '(en)'); fi
# Simulated page swipes need AppKit's two-finger navigation even on a Mac set to three
# fingers or no page swipes. Override it in the test process only, like AppleLanguages.
if ! grep -qx 'arg -AppleEnableSwipeNavigateWithScrolls' "$FILE"; then app_args+=(-AppleEnableSwipeNavigateWithScrolls YES); fi
if grep -q '^snapshot ' "$FILE"; then
  # Match the reference thumbnails even when a mouse makes macOS always show scrollbars.
  app_args+=(-AppleShowScrollBars WhenScrolling)
  snapshot_dir="$ROOT/Tests/Snapshots/macOS-$(sw_vers -productVersion | cut -d. -f1)"
fi
while read -r _ a; do app_args+=("$(expand "$a")"); done < <(grep '^arg ' "$FILE")
while read -r _ f; do mkdir -p "$DATA/Extensions" && cp -R "$(expand "$f")" "$DATA/Extensions/"; done < <(grep '^extension ' "$FILE")
while read -r _ f; do cp -R "$(expand "$f")/." "$DATA/"; done < <(grep '^profile ' "$FILE")
while read -r _ f; do mkdir -p "$DATA/home/Library/Logs/DiagnosticReports" && cp "$(expand "$f")" "$DATA/home/Library/Logs/DiagnosticReports/"; done < <(grep '^crash-report ' "$FILE")
for i in "${!app_env[@]}"; do app_env[$i]="$(expand "${app_env[$i]}")"; done

ARC_FIXTURE="$FIXTURES/Arc"
if grep -qx 'recent-arc-history' "$FILE"; then
  ARC_FIXTURE="$DATA/dated-arc"
  python3 - "$FIXTURES/Arc" "$ARC_FIXTURE" <<'PYTHON'
import pathlib, shutil, sqlite3, sys, time
shutil.copytree(sys.argv[1], sys.argv[2], dirs_exist_ok=True)
history = pathlib.Path(sys.argv[2]) / "User Data" / "Default" / "History"
with sqlite3.connect(history) as db:
    latest, = db.execute("SELECT MAX(visit_time) FROM visits").fetchone()
    shift = (int(time.time()) + 11644473600 - 60) * 1000000 - latest
    db.execute("UPDATE visits SET visit_time = visit_time + ?", (shift,))
    db.execute("UPDATE urls SET last_visit_time = last_visit_time + ?", (shift,))
PYTHON
fi
# hold-fds: this shell holds 3 and 4 open while it starts Weft, so Weft inherits them (#752).
grep -q '^hold-fds' "$FILE" && exec 3</dev/null 4</dev/null
WEFT_DATA_DIR="$APP_DATA" WEFT_COMMAND_FILE="$CMD" WEFT_TEST_BACKGROUND=1 WEFT_WEBKIT_HOSTS=localhost \
  WEFT_CRA_DIR="$DATA/no-cra" WEFT_ARC_DIR="$ARC_FIXTURE" WEFT_FLAGS="${WEFT_FLAGS:-}" \
  "${app_env[@]}" "$EXE" ${app_args[@]+"${app_args[@]}"} >"$OUT/stdout.log" 2>&1 &
PID=$!
grep -q '^hold-fds' "$FILE" && exec 3<&- 4<&-
PIDS+=("$PID")

cleanup() {
  for p in "${PIDS[@]}"; do kill -KILL "$p" 2>/dev/null; done
  [ -n "${COVER:-}" ] && kill "$COVER" 2>/dev/null
  [ -n "${BYSTANDER:-}" ] && kill "$BYSTANDER" 2>/dev/null
  kill "$SERVER" "$STALLER" "$TRICKLER" "$WS_SERVER" 2>/dev/null
  cp "$DATA"/weft*.log "$OUT/" 2>/dev/null
  [ -n "${WEFT_SCENARIO_DATA:-}" ] || rm -rf "$DATA"
}
trap cleanup EXIT

# Faults since the last count; a relaunch that rotated weft.log starts the count over.
count_faults() {
  [ -f "$LOG" ] || return
  local lines; lines=$(wc -l < "$LOG" | tr -d ' ')
  [ "$lines" -lt "$LOG_OFFSET" ] && LOG_OFFSET=0
  FAULTS=$((FAULTS + $(tail -n +$((LOG_OFFSET + 1)) "$LOG" | grep -c ' fault: ')))
  tail -n +$((LOG_OFFSET + 1)) "$LOG" | grep ' fault: ' >> "$OUT/faults.txt"
  LOG_OFFSET=$lines
}
send() { scenario_command "$1" >> "$CMD" || problem "could not write the scenario command"; }
helpers() { pgrep -P "$PID" 2>/dev/null | wc -l | tr -d ' '; }
# Weft's renderer processes, as Chrome names them on their command lines.
renderers() {
  local n=0 c
  for c in $(pgrep -P "$PID" 2>/dev/null); do ps -ww -o command= -p "$c" | grep -q -- '--type=renderer' && n=$((n + 1)); done
  echo "$n"
}
alive() { kill -0 "$PID" 2>/dev/null; }

# Ready once Weft reads the command file (it empties the file when it starts reading).
ready() {
  for _ in $(seq 1 150); do
    if grep -q "pid $1 reads commands" "$DATA"/weft*.log 2>/dev/null; then
      # Automatic views such as the tab switcher were captured in Dark. Set the app alone
      # on each launch. A scenario can still switch to Light or System before a snapshot.
      if [ -n "${snapshot_dir:-}" ]; then send "weft://debug?systemAppearance=dark"; fi
      if grep -qx '# needs: transparency' "$FILE"; then send "weft://debug?reduceTransparency=off"; fi
      return 0
    fi
    sleep 0.2
  done
  return 1
}
ready "$PID" || problem "Weft did not start reading commands in 30 s"
sleep 2

PACE=0.2
RSS_BUDGET=1500
BASELINE=""
open_offset=""

echo "$NAME (pid $PID, logs in ${OUT#$ROOT/})"
while IFS= read -r raw || [ -n "$raw" ]; do
  scenario_line "$raw" || continue
  line="$REPLY"
  if [[ "$line" == *'${'* ]]; then line="$(expand "$line")"; fi
  [ -z "$line" ] && continue
  alive || { problem "Weft exited during: $line"; break; }
  set -f; set -- $line; set +f
  case "$1" in
    weft://*)
      if [[ "$1" == weft://open\?* ]]; then
        open_offset=$(wc -c < "$LOG") || { problem "cannot mark the log before opening a page"; continue; }
      fi
      send "$line"; sleep "$PACE" ;;
    wait) sleep "$2" ;;
    pace) PACE="$2" ;;
    mcp-display-sleep)
      python3 -I Tests/mcp_display_sleep.py "$DATA/mcp.sock" "$PID" || problem "MCP display sleep" ;;
    repeat)
      n="$2"; shift 2; tmpl="$*"
      for i in $(seq 1 "$n"); do send "${tmpl//\$\{i\}/$i}"; sleep "$PACE"; done ;;
    budget)
      shift
      for kv in "$@"; do
        [[ "$kv" == rss=* ]] && RSS_BUDGET="${kv#*=}"
      done ;;
    helpers)
      if [ "$2" = "baseline" ]; then BASELINE=$(helpers); echo "  helpers: baseline $BASELINE"
      else
        slack="${3:-1}"; now=$(helpers)
        for _ in $(seq 1 25); do now=$(helpers); [ "$now" -le $((BASELINE + slack)) ] && break; sleep 0.2; done
        [ "$now" -le $((BASELINE + slack)) ] || problem "helper processes: $now, baseline $BASELINE (+$slack) after 5 s"
      fi ;;
    renderers)
      now=$(renderers)
      for _ in $(seq 1 25); do now=$(renderers); [ "$now" -le "$2" ] && break; sleep 0.2; done
      echo "  renderers: $now (at most $2)"
      [ "$now" -le "$2" ] || problem "renderer processes: $now, at most $2" ;;
    relaunch)
      open_offset=""  # The new process rotates weft.log.
      count_faults
      old="$PID"; send "${2:-weft://debug?relaunch=1}"
      PID=""
      for _ in $(seq 1 200); do
        p=$(grep -ho 'starts, pid [0-9]*' "$DATA"/weft*.log 2>/dev/null | awk '{print $3}' | grep -vx "$old" | grep -vxF "$(printf '%s\n' "${PIDS[@]}")" | tail -1)
        [ -n "$p" ] && kill -0 "$p" 2>/dev/null && { PID="$p"; break; }
        sleep 0.2
      done
      [ -n "$PID" ] || { problem "no new Weft after relaunch"; PID="$old"; break; }
      PIDS+=("$PID"); echo "  relaunched: pid $PID"
      ready "$PID" || problem "the relaunched Weft did not read commands in 30 s"
      sleep 2 ;;
    rename-download)
      if [[ "$2" == */* || "$3" == */* || ! -f "$DATA/home/Downloads/$2" || -e "$DATA/home/Downloads/$3" ]]; then
        problem "cannot rename download $2 to $3"
      else
        mv "$DATA/home/Downloads/$2" "$DATA/home/Downloads/$3" || problem "rename of $2 failed"
      fi ;;
    expect-download-size)
      file="$DATA/home/Downloads/$2"
      actual=missing
      for _ in $(seq 1 100); do
        if [ -f "$file" ]; then actual=$(stat -f %z "$file"); fi
        [ "$actual" = "$3" ] && break
        sleep 0.1
      done
      [ "$actual" = "$3" ] || problem "download $2 has $actual bytes, expected $3" ;;
    expect-mcp-tab)
      python3 -I - "$DATA/mcp.sock" "$2" <<'PYTHON' || problem "MCP did not return the expected tab"
import json, socket, sys
with socket.socket(socket.AF_UNIX) as client:
    client.settimeout(5)
    client.connect(sys.argv[1])

    def call(number, method, **params):
        request = dict(jsonrpc="2.0", method=method, params=params)
        if number is not None:
            request["id"] = number
        client.sendall(json.dumps(request).encode() + b"\n")
        if number is not None:
            reply = json.loads(replies.readline())
            if reply.get("id") != number or "result" not in reply or reply["result"].get("isError"):
                sys.exit(f"MCP {method} failed")
            return reply["result"]

    with client.makefile("rb") as replies:
        call(1, "initialize", protocolVersion="2025-11-25", capabilities={}, clientInfo={"name": "scenario", "version": "1"})
        call(None, "notifications/initialized")
        result = call(2, "tools/call", name="tabs_list", arguments={})
    tabs = json.loads(result["content"][0]["text"])
    if not any(tab["url"] == sys.argv[2] for tab in tabs):
        sys.exit("Expected page missing from tabs_list")
PYTHON
      ;;
    expect-log)
      shift; re="$*"; found=""
      for _ in $(seq 1 150); do
        scenario_log_matches "$re" "$DATA" "$OUT" "$open_offset" && { found=1; break; }
        sleep 0.2
      done
      [ -n "$found" ] || problem "no log line matching: $re" ;;
    reject-log)
      shift; re="$*"
      ! grep -Eq "$re" "$DATA"/weft*.log "$OUT/stdout.log" "$OUT/ws.log" "$OUT/server.log" 2>/dev/null || problem "a log line matching: $re" ;;
    snapshot)
      shot="$OUT/snapshots/$3.png"; ref="$ROOT/Tests/Snapshots/$3.png"
      # AppKit changed the rasterization of some SF Symbols in macOS 27. Choose one reference
      # before comparing, with the same threshold for every pixel and no fallback on a mismatch.
      if [ -f "$snapshot_dir/$3.png" ]; then ref="$snapshot_dir/$3.png"; fi
      # A name shot twice (before and after a relaunch) must not find the first file and stop waiting.
      shot1x="$OUT/snapshots/$3.1x.png"
      mkdir -p "$OUT/snapshots"; rm -f "$shot" "$shot1x"; send "weft://debug?snapshot=$2&out=$shot"
      for _ in $(seq 1 25); do [ -s "$shot" ] || [ -s "$shot1x" ] && break; sleep 0.2; done
      # References are 2x. On a 1x display (an external monitor, WEFT_TEST_SCREEN) text and images
      # are only scaled up, so every one would differ; say that instead, and never record it.
      if [ -s "$shot1x" ]; then
        if [ "${WEFT_SNAPSHOT_RECORD:-}" = "1" ]; then problem "snapshot $3: the window is on a 1x display; record on a Retina one"
        elif [ "${WEFT_SNAPSHOTS:-}" = "strict" ]; then problem "snapshot $3: not compared, the window is on a 1x display (references are 2x; use a Retina screen)"
        else budget_problem "snapshot $3: not compared, the window is on a 1x display (references are 2x; use a Retina screen)"; fi
      elif [ ! -s "$shot" ]; then problem "no snapshot of $2"
      elif [ "${WEFT_SNAPSHOT_RECORD:-}" = "1" ]; then mkdir -p "$ROOT/Tests/Snapshots"; cp "$shot" "$ref"; echo "  recorded $3"
      elif [ ! -f "$ref" ]; then problem "no reference Tests/Snapshots/$3.png (WEFT_SNAPSHOT_RECORD=1 records one)"
      else
        [ -x "$OUT/compare-png" ] || xcrun swiftc -O "$ROOT/scripts/compare-png.swift" -o "$OUT/compare-png" 2>"$OUT/compare-png.log"
        if ! verdict=$("$OUT/compare-png" "$ref" "$shot" "$OUT/snapshots/$3.diff.png" 2>&1); then
          if [ "${WEFT_SNAPSHOTS:-}" = "strict" ]; then problem "snapshot $3: $verdict"; else budget_problem "snapshot $3: $verdict"; fi
        fi
      fi ;;
    cover)
      if [ "${2:-}" = "link" ]; then
        if [ -n "${COVER:-}" ] && kill -USR1 "$COVER" 2>/dev/null; then sleep 0.3; else problem "cover link: no cover window"; fi
        continue
      fi
      [ "${2:-}" = "at" ] && [ -z "${3:-}" ] && { problem "cover at: no frame"; continue; }
      [ -x "$OUT/cover" ] || clang -fobjc-arc -framework AppKit "$ROOT/scripts/cover-window/cover.m" -o "$OUT/cover" 2>"$OUT/cover-build.log"
      if [ ! -x "$OUT/cover" ]; then problem "the cover window did not build (cover-build.log)"
      else
        if [ "${2:-}" = "at" ]; then "$OUT/cover" "$PID" "$3" >"$OUT/cover.log" 2>&1 & COVER=$!
        else "$OUT/cover" "$PID" >"$OUT/cover.log" 2>&1 & COVER=$!; fi
        for _ in $(seq 1 50); do grep -q '^covering' "$OUT/cover.log" && break; sleep 0.2; done
        grep -q '^covering' "$OUT/cover.log" && echo "  $(head -1 "$OUT/cover.log")" || problem "no cover window: $(cat "$OUT/cover.log")"
      fi ;;
    bystander)
      [ -x "$OUT/cover" ] || clang -fobjc-arc -framework AppKit "$ROOT/scripts/cover-window/cover.m" -o "$OUT/cover" 2>"$OUT/cover-build.log"
      if [ ! -x "$OUT/cover" ]; then problem "the cover window did not build (cover-build.log)"
      else
        "$OUT/cover" "$PID" >"$OUT/bystander.log" 2>&1 & BYSTANDER=$!
        for _ in $(seq 1 50); do grep -q '^covering' "$OUT/bystander.log" && break; sleep 0.2; done
        grep -q '^covering' "$OUT/bystander.log" && echo "  bystander $(head -1 "$OUT/bystander.log")" || problem "no bystander window: $(cat "$OUT/bystander.log")"
      fi ;;
    click)
      case "${2:-}" in
        little-close) ask="littleClose=point"; mark="little close point:" ;;
        toolbar-empty) ask="toolbarDoubleClick=point"; mark="toolbar empty point:" ;;
        page-top) ask="pageTop=point"; mark="page top point:" ;;
        sidebar-empty) ask="sidebarEmpty=point"; mark="sidebar empty point:" ;;
        row) ask="rowPoint=${3:-}"; mark="row point:" ;;
        bar-delete) ask="commandBarDelete=${3:-}"; mark="command bar delete point:" ;;
        *) problem "click: unknown target ${2:-}"; continue ;;
      esac
      count=1; [ "${3:-}" = "double" ] && count=2
      [ "${2:-}" = row ] && [ "${4:-}" = "move" ] && count=0
      [ -x "$OUT/click" ] || clang -fobjc-arc -framework AppKit "$ROOT/scripts/hid-click/click.m" -o "$OUT/click" 2>"$OUT/click-build.log"
      [ -x "$OUT/click" ] || { problem "the click helper did not build (click-build.log)"; continue; }
      seen=$(awk -v mark="$mark " 'index($0, mark) { n++ } END { print n+0 }' "$DATA"/weft*.log) ||
        { problem "click $2: cannot read the log"; continue; }
      send "weft://debug?$ask"
      # A fast reply must leave time for a real click inside the first 0.6 s (#807).
      # Poll every 20 ms for the first 200 ms, then keep the original ten-second budget.
      for ((attempt = 0; attempt < 59; attempt++)); do
        xy=$(scenario_click_point "$mark" "$seen" "$DATA"/weft*.log) && break
        if ((attempt < 10)); then sleep 0.02; else sleep 0.2; fi
      done
      case "$xy" in
        [0-9]*" "[0-9]*) out=$("$OUT/click" "$PID" $xy $count) || problem "click $2: $out"; echo "  $out" ;;
        *) problem "click $2: nowhere to click (${xy:-no answer})" ;;
      esac ;;
    bare-helper)
      framework=$(engine_framework "$APP/Contents/Frameworks")
      helper="${framework% Framework} Helper (${line#bare-helper })"
      exe="$APP/Contents/Frameworks/$framework.framework/Versions/Current/Helpers/$helper.app/Contents/MacOS/$helper"
      if [ ! -x "$exe" ]; then problem "no $helper in the engine"
      else
        "$exe" >"$OUT/bare-helper.log" 2>&1 & hp=$!
        for _ in $(seq 1 50); do kill -0 "$hp" 2>/dev/null || break; sleep 0.2; done
        if kill -0 "$hp" 2>/dev/null; then kill -9 "$hp" 2>/dev/null; wait "$hp" 2>/dev/null; problem "$helper launched bare still runs after 10 s"
        else
          wait "$hp"; hs=$?
          echo "  $helper launched bare: exit $hs"
          [ "$hs" -eq 0 ] || problem "$helper launched bare exited $hs$([ "$hs" -gt 128 ] && echo " (signal $((hs - 128)))")"
        fi
      fi ;;
    replace-app)
      next="$OUT/app-next/weft.app"
      rm -rf "$OUT/app-next" && mkdir -p "$OUT/app-next" && cp -c -R "$APP" "$next"
      plist="$next/Contents/Info.plist"
      version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist").1"
      /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion 999999999999" "$plist"
      # Its seal covers Info.plist; the app's own signature again (not the engine's), so it starts like the build.
      # The running copy may carry its picked icon (Icon\r and Finder info, AppIconManager), which codesign refuses.
      rm -f "$next/Icon"$'\r' && xattr -cr "$next"
      codesign --force -s - --preserve-metadata=entitlements,flags "$next" >"$OUT/replace-app.log" 2>&1 ||
        problem "replace-app: codesign failed: $(tail -1 "$OUT/replace-app.log")"
      if [ "${2:-}" = chrome ]; then
        framework=$(engine_framework "$next/Contents/Frameworks")
        versions="$next/Contents/Frameworks/$framework.framework/Versions"
        mv "$versions/$(readlink "$versions/Current")" "$versions/999.0.0.0" && ln -sfn 999.0.0.0 "$versions/Current"
      fi
      rm -rf "$APP" && mv "$next" "$APP"
      echo "  weft.app replaced by $version${2:+ on another Chrome}" ;;
    fresh|requires|port|seed|env|arg|extension|profile|home|recent-arc-history|data-symlink|crash-report|hold-fds|ends-a-page) ;;
    *) problem "unknown scenario line: $line" ;;
  esac
done < "$FILE"

# Invariants.
# A data file Weft can't read is set aside and Weft starts fresh, so a seed that doesn't decode runs the scenario on
# a setup it never meant (#621's other-profile scenarios ran on Default only until 25 Nov 2026).
if grep -q "unreadable, set aside as \.corrupt" "$DATA"/weft*.log "$OUT/stdout.log" 2>/dev/null; then
  problem "a data file didn't load: $(grep -ho '[A-Za-z.-]* unreadable, set aside' "$DATA"/weft*.log "$OUT/stdout.log" 2>/dev/null | head -1)"
fi
if alive; then
  send "weft://debug?checkStore=1"; sleep 1
  rss=$(ps -o rss= -p "$PID" | tr -d ' ')
  total=$(( rss + $(ps -o rss= -p "$(pgrep -P "$PID" | paste -sd, -)" 2>/dev/null | awk '{s+=$1} END {print s+0}') ))
  echo "  memory: Weft $((rss / 1024)) MB, with helpers $((total / 1024)) MB (budget $RSS_BUDGET MB for Weft)"
  [ $((rss / 1024)) -le "$RSS_BUDGET" ] || budget_problem "Weft uses $((rss / 1024)) MB, budget $RSS_BUDGET MB"
else
  problem "Weft is not running at the end"
fi

# A renderer crash can leave the browser alive. Read its termination reasons from the recorder.
if alive; then
  send "weft://debug?perfReport=$OUT/perf.json"
  for _ in $(seq 1 25); do [ -s "$OUT/perf.json" ] && break; sleep 0.2; done
  if [ ! -s "$OUT/perf.json" ]; then problem "no perf.json from the performance recorder"
  else
    other_chrome=$(grep -c '^replace-app chrome' "$FILE")
    ends_a_page=$(grep -c '^ends-a-page' "$FILE")
    if ! crashes=$(python3 -I - "$OUT/perf.json" "$other_chrome" "$ends_a_page" <<'PY'
import json, sys
with open(sys.argv[1]) as report:
    ended = json.load(report)["counters"].get("rendererTerminated", {})
if sys.argv[2] != "0": ended.pop("launch failed", None)  # replace-app chrome removes the old helpers
if sys.argv[3] != "0": ended.pop("killed", None)         # ends-a-page deliberately kills the renderer
print(", ".join(f"{reason} ×{count}" for reason, count in sorted(ended.items())))
PY
    ); then
      problem "invalid perf.json from the performance recorder"
    elif [ -n "$crashes" ]; then
      problem "pages crashed (“Aw, Snap!”) per the recorder: $crashes"
    fi
  fi
fi

# A clean quit within the shutdown timeout.
if alive; then
  send "weft://debug?quit=1"
  for _ in $(seq 1 100); do alive || break; sleep 0.2; done
  alive && problem "Weft did not quit within 20 s"
fi
# How the Weft this script started ended: a crash on the way out (#227) shows here at once, while
# ReportCrash can take longer than the wait below to write its report. A relaunched Weft isn't
# this shell's child; its crash shows only as a report.
if [ "$PID" = "${PIDS[0]}" ] && ! alive; then
  wait "$PID" 2>/dev/null; status=$?
  [ "$status" -gt 128 ] && problem "Weft ended on signal $((status - 128)) (a crash; while quitting unless reported above)"
fi
# Check after shutdown so a queued note has time to reach the scenario's own home.
if [ -e "$DATA/home/Library/Application Support/LocalTimeline/events.jsonl" ]; then
  problem "the isolated profile wrote to the shared timeline"
fi
count_faults
[ "$FAULTS" -eq 0 ] || problem "$FAULTS fault line(s) in weft.log (faults.txt)"

# Crash reports written for any of this run's processes (ReportCrash needs a moment).
sleep 3
for f in $(find "$HOME/Library/Logs/DiagnosticReports" -name '*.ips' -newer "$STARTED" 2>/dev/null); do
  for p in "${PIDS[@]}"; do
    if grep -Eq "\"(pid|parentPid)\" *: *$p[^0-9]" "$f"; then
      cp "$f" "$OUT/"
      if python3 -I scripts/iconservices-diagnostic.py "$f" "${EXE##*/}"; then
        echo "  simulated IconServices diagnostic: $(basename "$f")"
      else
        problem "crash report $(basename "$f")"
      fi
      break
    fi
  done
done

result="passed"; [ ${#PROBLEMS[@]} -eq 0 ] || result="FAILED"
echo "$NAME: $result"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  echo "| $NAME${WEFT_FLAGS:+ ($WEFT_FLAGS)} | $result | ${rss:+$((rss / 1024)) MB} | ${PROBLEMS[*]:-} ${NOTES[*]:+(over budget: ${NOTES[*]})} |" >> "$GITHUB_STEP_SUMMARY"
fi
[ ${#PROBLEMS[@]} -eq 0 ]
