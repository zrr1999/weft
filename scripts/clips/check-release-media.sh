#!/usr/bin/env bash
# Check the newest website release entry against the browser's release tags.
set -euo pipefail
if [[ $# != 1 ]]; then
  echo "Usage: scripts/clips/check-release-media.sh WEBSITE_CHECKOUT" >&2
  exit 64
fi
repo="$(cd "$(dirname "$0")/../.." && pwd)"
releases="$1/src/content/releases.ts"
[[ -f "$releases" ]] || { echo "No release notes at $releases" >&2; exit 1; }
version=$(sed -nE '/^[[:space:]]*version: "[0-9]+\.[0-9]+\.[0-9]+"/{s/.*version: "([^"]+)".*/v\1/;p;q;}' "$releases")
[[ -n "$version" ]] || { echo "No release version in $releases" >&2; exit 1; }

# The tag right below this version, and the tag itself if it exists yet (else HEAD).
previous="$(git -C "$repo" tag -l 'v*' | { cat; echo "$version"; } | sort -uV | grep -B1 -x "$version" | head -1)"
[[ -n "$previous" && "$previous" != "$version" ]] || exit 0
target="$version"; git -C "$repo" rev-parse -q --verify "refs/tags/$version" >/dev/null || target=HEAD
ui_changes="$(git -C "$repo" diff --name-only "$previous" "$target" -- Sources/Weft/UI)"
[[ -n "$ui_changes" ]] || exit 0

entry="$(awk -v v="${version#v}" '
  /^[[:space:]]*version: "/ { inside = index($0, "\"" v "\"") > 0 }
  inside' "$releases")"

if [[ -z "$entry" ]]; then
  echo "Release $version has no entry in $releases yet. Add its release notes first (see docs/release.md)." >&2
  exit 2
fi
# Odd-shaped clips, for releases from 0.1.38 on (older ones shipped before the 11:7 stage).
if [[ "$(printf '%s\n' 0.1.38 "${version#v}" | sort -V | head -1)" == 0.1.38 ]]; then
  odd="$(awk '
    /media: \{/ { inside = 1; w = h = 0; d = 2; src = "" }
    inside && /src: "/ { src = $0; sub(/.*src: "/, "", src); sub(/".*/, "", src) }
    inside && /width: [0-9]/ { w = $0; gsub(/[^0-9]/, "", w) }
    inside && /height: [0-9]/ { h = $0; gsub(/[^0-9]/, "", h) }
    inside && /density: [0-9]/ { d = $0; sub(/.*density: /, "", d); sub(/,.*/, "", d) }
    inside && /^ *\},/ {
      inside = 0
      if (h > 0 && (w / h < 1.5 || w / h > 1.65 || w < 1400 || d + 0 != 2))
        printf "  %s is %d x %d, density %s\n", src, w, h, d
    }' <<<"$entry")"
  if [[ -n "$odd" ]]; then
    cat >&2 <<EOF
Release $version has clips in an odd shape for the release page's 11:7 stage:
$odd
Record the whole clip window (1100 x 700 pt) and encode it with the website's
scripts/release-clip.sh, which refuses other shapes: landscape 1.5-1.65:1, at least
1400 px wide, density 2.
EOF
    exit 2
  fi
fi

if grep -qE 'media: \{|// no clip:' <<<"$entry"; then
  exit 0
fi

cat >&2 <<EOF
Release $version changes the UI since $previous but its release notes have no clip:
$(sed 's/^/  /' <<<"$ui_changes" | head -15)

Record the visible change and attach it as \`media\` on the highlight in
$releases
(skill: release-clips; tools in scripts/clips/, encoder in the website checkout).
If there is nothing to film, add \`// no clip: <reason>\` inside the $version entry.
EOF
exit 2
