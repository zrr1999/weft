#!/bin/bash
# Check the build host and reject stale cross-build settings before writing build products.
set -eu
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
  echo "Build weft in a native Apple silicon macOS shell." >&2
  exit 1
fi
for target in "${WEFT_ARCH:-arm64}" "${WEFT_ARCHS:-arm64}" "${ENGINE_CPU:-arm64}"; do
  [[ "$target" == arm64 ]] || { echo "Unsupported build target '$target'. weft builds for arm64." >&2; exit 1; }
done
if [[ "${WEFT_ENGINE:-chromium}" != chromium ]]; then
  echo "Unsupported WEFT_ENGINE. Weft builds with Chromium." >&2
  exit 1
fi
