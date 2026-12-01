#!/bin/bash
# The Mac bundle and standalone harnesses use the same compiler as the iOS Xcode targets.
set -euo pipefail
output="$1"
shift
if [ "$#" -eq 0 ]; then set -- resources/*.xcstrings; fi
mkdir -p "$output"
for catalog in "$@"; do
  xcrun xcstringstool compile "$catalog" --output-directory "$output" --serialization-format binary
done
