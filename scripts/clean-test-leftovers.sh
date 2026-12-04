#!/bin/bash
# Removes what Weft test runs leave behind on this Mac, which otherwise fills the disk:
#
#   1. code sign clones: Chromium copies a running app bundle into
#      $(getconf DARWIN_USER_TEMP_DIR)/../X/<bundle id>.code_sign_clone and deletes the copy on
#      a normal quit. A killed or crashed test copy leaves it (300 MB–1 GB each). Clones of any
#      app (Chrome too) go, as long as no process has them open. macOS drops them at reboot anyway.
#   2. per-bundle data of Weft test copies (bundle ids com.zrr1999.weft.test*,
#      dev.weft.*, app.weft.*): Caches, HTTPStorages, WebKit, Saved Application
#      State, Preferences and the per-user temp/cache folders. Never the installed Weft's own ids,
#      never WeftClip (com.zrr1999.weft.clip), never an app that is running.
#   3. LaunchServices entries of browser bundles that no longer exist.
#
# Usage: scripts/clean-test-leftovers.sh [--dry-run]
#
# Anything touched in the last hour is left alone, so a test copy that is starting up keeps its
# files. Safe to run while other sessions test: running apps and open files are skipped.
set -u

usage() { echo "Usage: scripts/clean-test-leftovers.sh [--dry-run]"; }
[[ $# -le 1 ]] || { usage >&2; exit 64; }
case "${1:-}" in
  "") DRY=0 ;;
  --dry-run) DRY=1 ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 64 ;;
esac

[[ "$(uname -s)" == Darwin ]] || { echo "This cleanup requires macOS." >&2; exit 1; }
USER_TEMP="$(getconf DARWIN_USER_TEMP_DIR)" && [[ -d "$USER_TEMP" ]] || exit 1
USER_TEMP="$(cd "$USER_TEMP" && pwd -P)" || exit 1
VAR_USER="$(dirname "$USER_TEMP")"
STATE="$USER_TEMP/weft-clean-test-leftovers"

# One run at a time (a lock older than an hour is from a run that died).
LOCK="$STATE.lock"
[ -n "$(find "$LOCK" -maxdepth 0 -mmin +60 2>/dev/null)" ] && rmdir "$LOCK" 2>/dev/null
mkdir "$LOCK" 2>/dev/null || { echo "another cleanup is running"; exit 0; }
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
TEST_ID_RE='^(com\.zrr1999\.weft\.(test|updatetest|feedcheck|icon-render)|dev\.weft\.|app\.weft\.)'
WORK="$(mktemp -d "$USER_TEMP/weft-clean.XXXXXX")"
trap 'rmdir "$LOCK" 2>/dev/null; rm -rf "$WORK"' EXIT

say() { echo "$@"; }
remove() {   # remove <path>…
  for p in "$@"; do
    [ -e "$p" ] || [ -L "$p" ] || continue
    if [ "$DRY" = 1 ]; then say "would remove $p"; else rm -rf "$p" && say "removed $p"; fi
  done
}
recent() { [ -n "$(find "$1" -maxdepth 0 -mmin -60 2>/dev/null)" ]; }   # touched in the last hour
free_kb() { df -k "$HOME" | awk 'NR==2 {print $4}'; }
before="$(free_kb)"

# Everything under the cleaned folders that a process of this user has open, is in or runs.
{ lsof -nP -Fn 2>/dev/null | sed -n 's/^n//p'; ps -axww -o command=; } |
  grep -F -e "$VAR_USER" -e "$HOME/Library" | sort -u >"$WORK/in-use"
# A process running from a code sign clone shows up under the clone's path only through +D
# (a plain lsof names the original bundle, whose blocks the clone shares).
lsof -nP -Fn +D "$VAR_USER/X" 2>/dev/null | sed -n 's/^n//p' >>"$WORK/in-use"
lsappinfo list 2>/dev/null | sed -n 's/.*bundleID="\([^"]*\)".*/\1/p' | sort -u >"$WORK/running-ids"
in_use() { grep -qF -- "$1" "$WORK/in-use"; }

# Ids that must never be cleaned: the installed Weft's bundles, WeftClip, and running apps.
{
  find /Applications/weft.app -maxdepth 6 -name Info.plist 2>/dev/null |
    while read -r plist; do /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist" 2>/dev/null; done
  printf '%s\n' com.zrr1999.weft com.zrr1999.weft.docktile com.zrr1999.weft.clip
  lsappinfo list 2>/dev/null | sed -n 's/.*bundleID="\([^"]*\)".*/\1/p'
} | sort -u >"$WORK/keep-ids"
protected() {   # protected <id>: a kept id, a helper of one, or one of the installed Weft's parts
  local base="${1%%.helper*}"
  grep -qxF -- "$1" "$WORK/keep-ids" || grep -qxF -- "$base" "$WORK/keep-ids" ||
    case "$1" in com.zrr1999.weft.helper*|com.zrr1999.weft.clip.*) return 0 ;; *) return 1 ;; esac
}

# 1. Code sign clones nobody has open.
for dir in "$VAR_USER"/X/*.code_sign_clone; do
  [ -d "$dir" ] || continue
  newest=""
  if grep -qxF -- "$(basename "$dir" .code_sign_clone)" "$WORK/running-ids"; then
    newest="$(ls -td "$dir"/* 2>/dev/null | head -1)"   # a running app's own clone, in case lsof missed it
  fi
  for clone in "$dir"/*; do
    [ -e "$clone" ] || continue
    [ "$clone" = "$newest" ] && continue
    recent "$clone" && continue
    in_use "$clone" && continue
    remove "$clone"
  done
done

# 2. Per-bundle data of Weft test copies.
for loc in "$HOME/Library/Caches" "$HOME/Library/HTTPStorages" "$HOME/Library/WebKit" \
           "$HOME/Library/Saved Application State" "$HOME/Library/Preferences" \
           "$VAR_USER/C" "$VAR_USER/T"; do
  [ -d "$loc" ] || continue
  ls "$loc" | grep -iE "$TEST_ID_RE" | while read -r name; do
    item="$loc/$name"
    id="${name%.savedState}"; id="${id%.plist}"; id="${id%.binarycookies}"
    if [ "$loc" = "$VAR_USER/T" ] || [ "$loc" = "$VAR_USER/C" ]; then
      # Temp items are named <bundle id>.<random> (the installed Weft makes com.zrr1999.weft.AbC123).
      id="$(echo "$id" | sed -E 's/\.chromium_chrome_url_fetcher_\..*$//; s/\.[A-Za-z0-9]{6}$//')"
    fi
    protected "$id" && continue
    recent "$item" && continue
    in_use "$item" && continue
    if [ "$loc" = "$HOME/Library/Preferences" ] && [ "$DRY" = 0 ]; then
      defaults delete "$id" >/dev/null 2>&1   # keeps cfprefsd's cache in step with the file
    fi
    remove "$item"
  done
done

# 3. LaunchServices entries of Weft bundles that are gone (helpers are registered on their own).
"$LSREGISTER" -dump 2>/dev/null |
  sed -n 's/^path: *\(.*\.app\) (0x[0-9a-f]*)$/\1/p' | sort -u |
  grep -iF weft |
  while read -r app; do
    [ -e "$app" ] && continue
    if [ "$DRY" = 1 ]; then say "would unregister $app"; else "$LSREGISTER" -u "$app" 2>/dev/null; say "unregistered $app"; fi
  done

after="$(free_kb)"
say "free space: $((before / 1048576)) GB → $((after / 1048576)) GB"
