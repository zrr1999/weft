# Sourced by a harness that compiles app files on top of WeftCore (not a harness itself: no `test-`).
#
# Builds WeftCore once as a library, libWeftCore.dylib and its module, with the harness's
# WEFT_TEST_SWIFTC_FLAGS (coverage, a sanitizer), and keeps it under build/harness-weftcore/, keyed
# on WeftCore's sources, those flags and the compiler. The next harness, and the next run, link it
# instead of compiling WeftCore's 370 files again: that was most of every such harness's time.
#
# After sourcing, "${WEFTCORE[@]}" goes on the harness's swiftc line in place of WeftCore's sources.
# It links the library, adds Sources/Weft/App/WeftCoreExports.swift (so app files see WeftCore as they
# do in the app) and passes -j, so swiftc compiles on every core. With WEFT_TEST_KEEP set, the
# library is kept next to the test binaries, for coverage.py's llvm-cov.

weftcore_build() {
  local root jobs flags tag key cache dir tmp
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  jobs="${WEFT_SWIFTC_JOBS:-$(sysctl -n hw.ncpu)}"
  flags="${WEFT_TEST_SWIFTC_FLAGS:-}"
  local sources=("$root"/Packages/WeftCore/Sources/WeftCore/*.swift "$root"/Packages/WeftCore/Sources/WeftCore/Perf/*.swift)
  tag="$(printf '%s\n' "$flags" "$(xcrun swiftc --version 2>&1)" | shasum | cut -c1-12)"
  key="$({ printf '%s\n' "${sources[@]#"$root"/}"; cat "${sources[@]}"; } | shasum | cut -c1-12)"
  cache="$root/build/harness-weftcore"
  dir="$cache/$tag-$key"
  if [ ! -f "$dir/libWeftCore.dylib" ]; then
    mkdir -p "$cache"
    tmp="$(mktemp -d "$cache/.building.XXXXXX")"
    echo "Building WeftCore for the harnesses (again only when it changes)" >&2
    # $flags unquoted on purpose: it is a list of swiftc flags, as on every harness's line.
    # shellcheck disable=SC2086
    if ! xcrun swiftc -swift-version 5 -parse-as-library $flags -j "$jobs" \
        -emit-library -emit-module -module-name WeftCore -emit-module-path "$tmp/WeftCore.swiftmodule" \
        -Xlinker -install_name -Xlinker @rpath/libWeftCore.dylib \
        "${sources[@]}" -o "$tmp/libWeftCore.dylib"; then
      rm -rf "$tmp"
      return 1
    fi
    # The older WeftCore built with these flags; never this one, which a harness started alongside
    # may have put in place and be linking or running against right now.
    for old in "$cache/$tag"-*; do [ "$old" = "$dir" ] || rm -rf "$old"; done
    # Another harness got there first: keep its copy (mv onto a folder would move this one inside it).
    if [ -d "$dir" ]; then rm -rf "$tmp"; else mv "$tmp" "$dir" 2>/dev/null || rm -rf "$tmp"; fi
  fi
  WEFTCORE=(-j "$jobs" -I "$dir" -L "$dir" -lWeftCore
           -Xlinker -rpath -Xlinker "$dir" "$root/Sources/Weft/App/WeftCoreExports.swift")
  # Saved binaries load the adjacent library. Clang already adds this path for sanitizer runtimes.
  if [[ ! $flags =~ (^|[[:space:]])-sanitize= ]]; then
    WEFTCORE+=(-Xlinker -rpath -Xlinker @executable_path)
  fi
  [ -z "${WEFT_TEST_KEEP:-}" ] || cp "$dir/libWeftCore.dylib" "$WEFT_TEST_KEEP/"
}

weftcore_build
