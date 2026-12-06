#!/bin/bash
# Shipped-bug properties (Packages/WeftCore/*BugPropertyTests).
# scripts/test.sh already runs one round: 64 draws from a fixed seed.
# Overnight, same seed, more draws (docs/testing.md):
#   WEFT_PROPERTY_ROUNDS=2000000 scripts/property.sh
# A failure names its seed and draw. Repeat that draw:
#   WEFT_PROPERTY_SEED=<seed> WEFT_PROPERTY_ROUND=<n> scripts/property.sh
# scripts/fuzz.sh is the other long run. It only checks that a mutated import does not crash.
set -euo pipefail
cd "$(dirname "$0")/.."
exec swift test --package-path Packages/WeftCore --filter BugProperty
