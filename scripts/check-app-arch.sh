#!/bin/bash
# A release archive and its update feed must contain the native Apple silicon app.
set -euo pipefail
app="${1:?usage: check-app-arch.sh path/to/weft.app}"
exe=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")
main="$app/Contents/MacOS/$exe"

check() {
  local archs
  archs=$(lipo -archs "$1")
  [[ "$archs" == arm64 ]] || { echo "$1 contains $archs; weft requires arm64." >&2; return 1; }
}

check "$main"
while IFS= read -r -d '' binary; do
  [[ "$binary" != "$main" && "$(file -b "$binary")" == *Mach-O* ]] || continue
  check "$binary"
done < <(find "$app/Contents" -type f \( -perm -u+x -o -name '*.dylib' \) -print0)
