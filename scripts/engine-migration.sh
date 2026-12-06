#!/bin/bash
# A Weft on CEF's data folder opens on the engine (docs/chromium-engine.md, step 4): a site's cookie and a tab's
# back and forward list carry over. Use an archived CEF release and the current Chromium app:
#   CEF_APP=<Weft on CEF>.app ENGINE_APP=<Weft on the engine>.app scripts/engine-migration.sh
set -uo pipefail
cd "$(dirname "$0")/.."
: "${CEF_APP:?CEF_APP=<a weft.app on CEF>}" "${ENGINE_APP:=$PWD/build/weft.app}"
DATA="$(mktemp -d /tmp/weft-migration.XXXXXX)"
trap 'rm -rf "$DATA"' EXIT
WEFT_APP="$CEF_APP" WEFT_SCENARIO_DATA="$DATA" scripts/scenario.sh Migration/cef-write || exit 1
WEFT_APP="$ENGINE_APP" WEFT_SCENARIO_DATA="$DATA" scripts/scenario.sh Migration/engine-read || exit 1
echo "Engine migration: passed"
