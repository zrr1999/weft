# Source from the engine scripts so a local Chromium build and its release asset use the same pin.
engine_pin=$(<"$(dirname "${BASH_SOURCE[0]}")/../engine/chromium/RELEASE")
pinned_version=${engine_pin#engine-}
pinned_version=${pinned_version%-*}
ENGINE_VERSION=${ENGINE_VERSION:-$pinned_version}
ENGINE_RELEASE=${ENGINE_RELEASE:-engine-${ENGINE_VERSION}-${engine_pin##*-}}
