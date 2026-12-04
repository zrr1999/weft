#!/bin/bash
# Installs or updates weft from the fork's latest GitHub release.
#   curl -fsSL https://raw.githubusercontent.com/zrr1999/weft/main/scripts/install.sh | bash
# Files downloaded with curl carry no quarantine flag, so macOS opens the
# unnotarized build without the Gatekeeper prompt a browser download triggers.
# Overrides: WEFT_DOWNLOAD_URL (zip to install), WEFT_INSTALL_DIR, WEFT_NO_OPEN=1.
set -euo pipefail

say() { printf '\033[1m%s\033[0m\n' "$*"; }
fail() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

# Everything runs from main so a partially downloaded script never executes.
main() {
  [[ "$(uname -s)" = Darwin ]] || fail "weft runs on macOS only."
  # hw.optional.arm64 is 1 on Apple silicon even when this shell runs under Rosetta.
  [[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]] || fail "weft requires a Mac with Apple silicon."
  local url="${WEFT_DOWNLOAD_URL:-https://github.com/zrr1999/weft/releases/latest/download/weft.zip}"
  local dir="${WEFT_INSTALL_DIR:-}"

  [[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ]] || fail "weft needs macOS 14 Sonoma or later."

  if [[ -z "$dir" ]]; then
    if [[ -w /Applications ]]; then dir=/Applications; else dir="$HOME/Applications"; fi
  fi
  mkdir -p "$dir"

  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT

  say "Downloading weft…"
  curl -fL --progress-bar -o "$TMP/weft.zip" "$url" || fail "The download failed. Check your connection and run the command again."
  ditto -x -k "$TMP/weft.zip" "$TMP" || fail "The download was damaged. Run the command again."
  [[ -d "$TMP/weft.app" ]] || fail "The download did not contain weft.app."

  [[ "$(lipo -archs "$TMP/weft.app/Contents/MacOS/Weft")" = arm64 ]] || fail "The download is not an arm64 weft build."

  if pgrep -xq Weft; then
    say "Quitting weft to update it…"
    osascript -e 'quit app "weft"' >/dev/null 2>&1 || true
    for _ in $(seq 20); do pgrep -xq Weft || break; sleep 0.5; done
    pgrep -xq Weft && fail "weft is still running. Quit it and run the command again."
  fi

  rm -rf "$dir/weft.app"
  mv "$TMP/weft.app" "$dir/"
  xattr -dr com.apple.quarantine "$dir/weft.app" 2>/dev/null || true

  say "weft is installed in $dir. Run this command again any time to update."
  [[ -n "${WEFT_NO_OPEN:-}" ]] || open "$dir/weft.app"
}

main "$@"
