# One selection for the downloader, source build, publisher and security check.
pin=$(<"$(dirname "${BASH_SOURCE[0]}")/../engine/chromium/RELEASE")
version_pattern='[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+'
tag_pattern="^engine-($version_pattern)-([0-9]+)$"
if [[ ! $pin =~ $tag_pattern ]]; then
  echo "Invalid engine/chromium/RELEASE: $pin" >&2
  exit 1
fi
pinned_version=${BASH_REMATCH[1]}
revision=${BASH_REMATCH[2]}
ENGINE_REPO=${ENGINE_REPO:-VictorKildahl/cra}
ENGINE_RELEASE=${ENGINE_RELEASE:-engine-${ENGINE_VERSION:-$pinned_version}-$revision}
if [[ -n ${ENGINE_VERSION:-} && ! $ENGINE_VERSION =~ ^$version_pattern$ ]]; then
  echo "Expected a four-part Chromium tag in ENGINE_VERSION, got $ENGINE_VERSION" >&2
  exit 1
fi

# A URL, local build or opaque tag does not establish the binary's Chromium version.
if [[ -z ${ENGINE_URL:-} && -z ${WEFT_ENGINE_OUT:-} && $ENGINE_RELEASE =~ $tag_pattern ]]; then
  if [[ -n ${ENGINE_VERSION:-} && $ENGINE_VERSION != "${BASH_REMATCH[1]}" ]]; then
    echo "ENGINE_VERSION $ENGINE_VERSION disagrees with ENGINE_RELEASE $ENGINE_RELEASE" >&2
    exit 1
  fi
  ENGINE_VERSION=${BASH_REMATCH[1]}
  engine_source="$ENGINE_REPO@$ENGINE_RELEASE"
else
  engine_source=custom
fi

# Sourced by the shell scripts. Python asks for both fields before checking an engine.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  if [[ -z ${ENGINE_VERSION:-} ]]; then
    echo "Set ENGINE_VERSION to check a custom engine" >&2
    exit 1
  fi
  printf '%s\n' "$ENGINE_VERSION" "$engine_source"
fi
