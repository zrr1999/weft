#!/bin/bash
# Run on the workflow's main checkout. An empty tag SHA is a build-only rehearsal.
set -euo pipefail
version="${1#v}"
tag_sha="${2:-}"
number='(0|[1-9][0-9]*)'
pre="($number|[0-9A-Za-z-]*[A-Za-z-][0-9A-Za-z-]*)"
meta='[0-9A-Za-z-]+'
semver="^$number\.$number\.$number(-$pre(\.$pre)*)?(\+$meta(\.$meta)*)?$"
[[ "$version" =~ $semver ]] || { echo "Invalid release version" >&2; exit 1; }
commit=$(git rev-parse HEAD)
object=""
if [[ -n "$tag_sha" ]]; then
  ref="refs/tags/v$version"
  object=$(git rev-parse --verify "$ref")
  tagged=$(git rev-parse --verify "$ref^{commit}")
  [[ "$tag_sha" == "$object" || "$tag_sha" == "$tagged" ]] || { echo "The pushed tag moved." >&2; exit 1; }
  git merge-base --is-ancestor "$tagged" "$commit" || { echo "The release tag must point to a commit on main." >&2; exit 1; }
  commit="$tagged"
fi
printf 'version=%s\ncommit=%s\ntag_object=%s\n' "$version" "$commit" "$object"
