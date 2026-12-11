#!/bin/bash
# MODES=procs scripts/perf/bench.sh <weft.app> <output> records each process's memory at 20 tabs.
# BENCH_ENV and BENCH_ARGS select settings and Chromium switches for the disposable browser.
set -euo pipefail
measure_procs=false
for mode in ${MODES:-idle latency}; do
  case "$mode" in
    procs) measure_procs=true ;;
    idle|latency|launch) echo "$mode: skipped (requires walltime)" ;;
    *) echo "Unknown benchmark mode: $mode" >&2; exit 2 ;;
  esac
done
[ "$measure_procs" = true ] || exit 0

APP="${1:?expected an app bundle}"
OUT="${2:?expected an output directory}/procs"
executable=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist")
binary="$APP/Contents/MacOS/$executable"
[ -x "$binary" ] || { echo "No browser executable at $binary" >&2; exit 2; }
B="$(cd "$(dirname "$0")" && pwd)"
TOOLS="$B/../../build/perf"
mkdir -p "$TOOLS"
[ "$TOOLS/fp" -nt "$B/fp.swift" ] || xcrun swiftc -O "$B/fp.swift" -o "$TOOLS/fp"
FP="$TOOLS/fp"

rm -rf "$OUT"
mkdir -p "$OUT"
DATA="$(cd "$(mktemp -d /tmp/weft-bench.XXXXXX)" && pwd -P)"
echo '{"hasSeenImportPrompt": true, "toolbarDefaultMigrated": true, "showToolbar": false, "disabledDefaultDeveloperHosts": ["127.0.0.1"]}' > "$DATA/settings.json"
python3 -I -u "$B/server.py" "$B/pages" 0 /dev/null > "$OUT/port" 2>"$OUT/server.err" &
SRV=$!
PID=
cleanup() {
  if [ -n "$PID" ]; then kill -KILL "$PID" 2>/dev/null || true; fi
  kill "$SRV" 2>/dev/null || true
  wait "$SRV" 2>/dev/null || true
  cp "$DATA"/weft*.log "$OUT/" 2>/dev/null || true
  rm -rf "$DATA"
}
trap cleanup EXIT
PORT=""
for _ in $(seq 50); do PORT=$(head -1 "$OUT/port"); [ -n "$PORT" ] && break; sleep 0.1; done
PAGE="http://127.0.0.1:${PORT:?fixture server did not start}/bench.html" CMD="$OUT/commands"
: > "$CMD"
env WEFT_DATA_DIR="$DATA" WEFT_COMMAND_FILE="$CMD" WEFT_TEST_BACKGROUND=1 ${BENCH_ENV:-} \
  "$binary" -ApplePersistenceIgnoreState YES --disable-backgrounding-occluded-windows --mute-audio ${BENCH_ARGS:-} \
  > "$OUT/stdout.log" 2>&1 &
PID=$!
for _ in $(seq 150); do
  grep -q "pid $PID reads commands" "$DATA"/weft*.log 2>/dev/null && break
  kill -0 "$PID" 2>/dev/null || break
  sleep 0.2
done
grep -q "pid $PID reads commands" "$DATA"/weft*.log || { echo "Browser command reader unavailable" >&2; exit 1; }
send() { printf '%s\n' "$1" >> "$CMD"; }
for i in $(seq 1 20); do send "weft://open?url=$PAGE?n=$i"; sleep 1.5; done; sleep 20
"$B/procs.sh" "$FP" $PID > "$OUT/procs.txt"
R=$(awk '/--type=renderer/ {print $4; exit}' "$OUT/procs.txt"); [ -n "$R" ] && vmmap --summary "$R" > "$OUT/renderer-vmmap.txt" 2>/dev/null
send "weft://debug?freezingState=1"; sleep 60
"$B/procs.sh" "$FP" $PID > "$OUT/procs-later.txt"
send "weft://debug?quit=1"; for _ in $(seq 100); do kill -0 $PID 2>/dev/null || break; sleep 0.2; done
if kill -0 "$PID" 2>/dev/null; then echo "Browser did not quit" >&2; exit 1; fi
wait "$PID"
PID=
echo "done $OUT"
