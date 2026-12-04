#!/bin/bash
# Rebuild the arm64 CEF distribution from the checkout left by build-cef.sh.
# A patch round reuses that checkout without re-running CEF's patcher.
set -euo pipefail
cd "$(dirname "$0")/.."

CEF_BUILD_DIR="${CEF_BUILD_DIR:-$HOME/cef-build.noindex}"
SRC="$CEF_BUILD_DIR/chromium/src"
PATCHES="$PWD/scripts/cef-patches"
scripts/require-arm64.sh
[[ $# == 0 || ( $# == 1 && "$1" == arm64 ) ]] || { echo "usage: scripts/rebuild-cef.sh [arm64]" >&2; exit 1; }

eval "$(grep -E '^CEF_VERSION=' scripts/fetch-cef.sh)"
eval "$(grep -E '^export GN_DEFINES=' scripts/build-cef.sh)"
CEF_COMMIT="$(sed -E 's/.*\+g([0-9a-f]+)\+.*/\1/' <<<"$CEF_VERSION")"
CHROMIUM="${CEF_VERSION##*chromium-}"

# The checkout must be the pinned version, built once by build-cef.sh.
[[ -d "$SRC/cef" ]] || { echo "No CEF checkout in $CEF_BUILD_DIR; run scripts/build-cef.sh" >&2; exit 1; }
HAVE_CHROMIUM="$(. "$SRC/chrome/VERSION" && echo "$MAJOR.$MINOR.$BUILD.$PATCH")"
HAVE_CEF="$(git -C "$SRC/cef" rev-parse HEAD)"
if [[ "$HAVE_CHROMIUM" != "$CHROMIUM" ]] || [[ "$HAVE_CEF" != "$CEF_COMMIT"* ]]; then
  echo "The checkout is Chromium $HAVE_CHROMIUM, CEF ${HAVE_CEF:0:7}; fetch-cef.sh pins $CEF_VERSION." >&2
  echo "Move it with scripts/update-cef.sh." >&2
  exit 1
fi
# One build at a time in the shared engine checkout.
if pgrep -fq 'siso ninja|autoninja'; then
  echo "Another Chromium build is running; wait for it." >&2
  exit 1
fi

export PATH="$CEF_BUILD_DIR/depot_tools:$PATH"  # make_distrib needs its clang-format
export DEPOT_TOOLS_UPDATE=0
export CEF_ARCHIVE_FORMAT=tar.bz2

# Weft's patches: new ones go on, applied ones stay. A changed patch applies neither way:
# reverse its old version by hand (git -C chromium/src apply -R) and run again.
for p in "$PATCHES"/*.patch; do
  if git -C "$SRC" apply --check --reverse "$p" 2>/dev/null; then
    continue
  elif git -C "$SRC" apply --check "$p" 2>/dev/null; then
    git -C "$SRC" apply "$p" && echo "Applied $(basename "$p")"
  else
    echo "$(basename "$p") does not apply; reverse its old version first" >&2
    exit 1
  fi
done

OUT="out/Release_GN_arm64"
if [ ! -f "$SRC/$OUT/build.ninja" ]; then
  FREE_GB=$(( $(df -k "$CEF_BUILD_DIR" | awk 'NR==2 {print $4}') / 1024 / 1024 ))
  [[ "$FREE_GB" -ge 25 ]] || { echo "A first arm64 build needs ~15 GB plus packaging; $FREE_GB GB free" >&2; exit 1; }
  # Generate the arm64 configuration without re-running the patcher.
  echo "Configuring $OUT"
  mkdir -p "$SRC/$OUT"
  (cd "$SRC/cef/tools" && CEF_ENABLE_ARM64=1 python3 -c "
import sys, gn_args
print(gn_args.GetConfigFileContents(gn_args.GetAllPlatformConfigs({}, quiet=True)[sys.argv[1]]), end='')
" "Release_GN_arm64") > "$SRC/$OUT/args.gn"
  (cd "$SRC" && gn gen "$OUT")
fi

echo "Building CEF $CEF_VERSION for arm64"
START=$SECONDS
# make_distrib copies the framework out of cefclient.app.
(cd "$SRC" && autoninja -C "$OUT" cefsimple cefclient)

NAME="cef_binary_${CEF_VERSION}_macosarm64_minimal"
rm -rf "$SRC/cef/binary_distrib/$NAME" "$SRC/cef/binary_distrib/$NAME".*
# automate-git does not pass --no-symbols on for branches after 7151, and without
# dSYMs (enable_dsyms=false) make_distrib then fails.
(cd "$SRC/cef/tools" && python3 make_distrib.py --output-dir=../binary_distrib --allow-partial \
  --ninja-build "--arm64-build" --minimal --no-docs --no-symbols)

ARCHIVE="$SRC/cef/binary_distrib/$NAME.tar.bz2"
FRAMEWORK="$SRC/cef/binary_distrib/$NAME/Release/Chromium Embedded Framework.framework/Chromium Embedded Framework"
[[ -f "$ARCHIVE" ]] || { echo "make_distrib wrote no $ARCHIVE" >&2; exit 1; }
[[ "$(lipo -archs "$FRAMEWORK")" = "arm64" ]] || { echo "Framework is $(lipo -archs "$FRAMEWORK"), not arm64" >&2; exit 1; }
LC_ALL=C grep -qa "Cra Safe Storage" "$FRAMEWORK" || { echo "Framework names no Cra Safe Storage" >&2; exit 1; }
LC_ALL=C grep -qa "GCM.RegistrationCacheStatus" "$FRAMEWORK" || { echo "GCM is compiled out (Web Push)" >&2; exit 1; }
echo "CEF for arm64 in $(( (SECONDS - START) / 60 )) min: $ARCHIVE"
