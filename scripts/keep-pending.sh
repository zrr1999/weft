#!/bin/bash
# Keep the signed Apple silicon app, DMG and notary submission for a CD rerun.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?usage: keep-pending.sh DIRECTORY}/arm64"
app=build/weft.app
dmg=build/dist/weft.dmg
[[ -d "$app" && -f "$dmg" && -s "$dmg.submission" ]] || exit 0
scripts/check-app-arch.sh "$app"
mkdir -p "$out"
ditto -c -k --keepParent "$app" "$out/weft.app.zip"
cp "$dmg" "$dmg.submission" "$out/"
echo "Kept $(basename "$dmg"), submission $(cat "$dmg.submission")"
