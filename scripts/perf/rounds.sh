#!/bin/bash
# Compare memory snapshots across builds with MODES=procs.
#   scripts/perf/rounds.sh <out dir> <rounds> <name>=<app> [<name>=<app> ...]
B="$(cd "$(dirname "$0")" && pwd)"; OUT="$1"; N="$2"; shift 2
for r in $(seq 1 "$N"); do
  set -- "${@:2}" "$1"
  for spec in "$@"; do "$B/bench.sh" "${spec#*=}" "$OUT/${spec%%=*}-$r" || exit 1; done
done
echo "rounds done: $OUT"
