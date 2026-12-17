#!/bin/bash
# Reconcile a staged engine (NEXT) with its immutable GitHub pre-release.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=zrr1999/weft
archive=weft_framework_arm64.tar.xz
receipt=engine-build.json
fail() { echo "$*" >&2; exit 1; }

identity() {
  git rev-parse --verify "$1^{commit}" >/dev/null || return 1
  local pin
  if [[ -z $(git ls-tree "$1" -- engine/chromium/NEXT) ]]; then return 0; fi
  pin=$(git show "$1:engine/chromium/NEXT")
  [[ $pin =~ ^zrr1999/weft@(engine-[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+-[0-9]+)$ ]] ||
    fail "NEXT must name a Weft engine release"
  printf '%s ' "${BASH_REMATCH[1]}"
  inputs "$1"
}

inputs() {
  # Hash committed bytes, modes and paths rather than the app commit or checkout path.
  # The staged tag is the release identity, not a source input.
  git -c core.quotePath=true ls-tree -r "$1" -- engine/chromium Sources/WeftCEF resources/AppIcon.icns \
    scripts/{build-chromium,engine-version,require-arm64}.sh |
    sed -E '/[[:space:]]engine\/chromium\/(RELEASE|NEXT|BACKPORTS\.json)$/d' |
    shasum -a 256 | cut -d' ' -f1
}

verification_inputs() {
  git rev-parse --verify "$1^{commit}" >/dev/null || return 1
  local selected=engine/chromium/NEXT
  if [[ -z $(git ls-tree "$1" -- "$selected") ]]; then selected=engine/chromium/RELEASE; fi
  # Promoting an unchanged NEXT to RELEASE does not require a second source build.
  git show "$1:$selected"
  inputs "$1"
  # Test changes to verification and publication wiring too, even on the same tag.
  git -c core.quotePath=true ls-tree -r "$1" -- .github/workflows/cd-engine.yml \
    scripts/{engine-cd,publish-engine,scenario}.sh Tests/web-features.tsv
}

release_row() {
  gh api --paginate "repos/$repo/releases?per_page=100" \
    --jq ".[] | select(.tag_name == \"$tag\")" | jq -sc '
      if length > 1 then error("duplicate engine release") else .[0] // empty end'
}

matches_release() {
  local row=$1 dir
  jq -e '.prerelease and (.draft | not)' <<< "$row" >/dev/null || return 1
  dir=$(mktemp -d)
  if gh release download "$tag" --repo "$repo" --pattern "$receipt" --dir "$dir" &&
    jq -e --arg tag "$tag" --arg input "$input" --arg archive "$archive" --argjson row "$row" '
      .tag == $tag and .input == $input and
      (.archive | strings | test("^sha256:[0-9a-f]{64}$")) and
      (.backports | strings | test("^sha256:[0-9a-f]{64}$")) and
      (.archive as $digest | any($row.assets[]; .name == $archive and .state == "uploaded" and .digest == $digest)) and
      (.backports as $digest | any($row.assets[]; .name == "BACKPORTS.json" and .state == "uploaded" and .digest == $digest))
    ' "$dir/$receipt" >/dev/null; then
    rm -r "$dir"
    return 0
  fi
  rm -r "$dir"
  return 1
}

digest() {
  local hash
  hash=$(shasum -a 256 "$1") || return 1
  printf 'sha256:%s\n' "${hash%% *}"
}

remote_tag_commit() {
  git ls-remote origin "refs/tags/$tag" "refs/tags/$tag^{}" | awk 'END { print $1 }'
}

verify_engine() {
  local root
  root="${CHROMIUM_ROOT:-$HOME/chromium.noindex}"
  WEFT_ENGINE_OUT="$root/src/out/Weft_arm64" WEFT_ENGINE_TEST=1 WEFT_RELEASE=0 WEFT_SIGN_IDENTITY=- scripts/build.sh
  export WEFT_APP="$PWD/build/engine/weft.app" WEFT_RELEASE=1 WEFT_SCENARIO_SCREEN=1 WEFT_BUDGETS=report
  unset WEFT_SCENARIO_SHARD
  for backdrop in layer material; do
    WEFT_FLAGS="backdrop=$backdrop" scripts/scenario.sh web-features
    WEFT_FLAGS="backdrop=$backdrop" scripts/scenario.sh snapshots
  done
  scripts/scenario.sh cef-profile-cookies
}

package_engine() {
  local dir=$1 built_from=$2 archive_digest backports_digest
  scripts/publish-engine.sh --package "$dir"
  archive_digest=$(digest "$dir/$archive")
  backports_digest=$(digest "$dir/BACKPORTS.json")
  jq -n --arg tag "$tag" --arg input "$input" --arg commit "$(git rev-parse HEAD)" \
    --arg built_from "$built_from" --arg archive "$archive_digest" --arg backports "$backports_digest" \
    '{tag: $tag, input: $input, commit: $commit, built_from: $built_from,
      archive: $archive, backports: $backports}' > "$dir/$receipt"
}

command=${1:-}
if [[ $command == identity ]]; then identity "${2:-HEAD}"; exit; fi
selection=$(identity HEAD)
read -r tag input <<< "$selection"
case "$command" in
  plan)
    if [[ -z $selection ]]; then
      echo "No staged Chromium engine (NEXT)."
      exit 0
    fi
    row=$(release_row)
    if [[ -n $row ]]; then
      matches_release "$row" ||
        fail "$tag exists without matching verified assets; use a new NEXT revision or resolve the incomplete release."
      echo "$tag already has verified assets for $input."
      exit 0
    fi
    echo "$tag needs an engine build ($input)."
    if [[ -z ${WEFT_ENGINE_RUNNER_LABEL:-} ]]; then
      echo "::warning::Set WEFT_ENGINE_RUNNER_LABEL to enable the dedicated Apple Silicon runner."
    else
      echo "build=true" >> "${GITHUB_OUTPUT:?}"
    fi
    ;;
  plan-pr)
    [[ $# == 2 ]] || fail "usage: $0 plan-pr <base commit>"
    before=$(verification_inputs "$2")
    after=$(verification_inputs HEAD)
    if [[ $before == "$after" ]]; then
      echo "PR does not change the engine inputs or selected source."
    elif [[ -z ${WEFT_ENGINE_PR_RUNNER_LABEL:-} ]]; then
      echo "::warning::Engine build required, but the isolated PR runner is not configured."
    elif [[ $WEFT_ENGINE_PR_RUNNER_LABEL == "${WEFT_ENGINE_RUNNER_LABEL:-}" ]]; then
      fail "Do not route pull requests to the main engine runner."
    else
      echo "build=true" >> "${GITHUB_OUTPUT:?}"
    fi
    ;;
  verify)
    scripts/build-chromium.sh all
    verify_engine
    source scripts/engine-version.sh --source
    if [[ $ENGINE_REPO == "$repo" ]]; then scripts/publish-engine.sh --check; fi
    ;;
  build)
    [[ -n $selection && $# == 2 ]] || fail "usage: $0 build <output directory> (requires NEXT)"
    scripts/build-chromium.sh all
    verify_engine
    package_engine "$2" "$(git rev-parse HEAD)"
    ;;
  adopt)
    [[ -n $selection && $# == 3 ]] || fail "usage: $0 adopt <original build commit> <output directory> (requires NEXT)"
    built_from=$(git rev-parse --verify "$2^{commit}") || fail "The original build commit is not present"
    [[ $(inputs "$built_from") == "$input" ]] || fail "Existing build inputs differ from the staged engine"
    scripts/publish-engine.sh --check
    verify_engine
    package_engine "$3" "$built_from"
    ;;
  publish)
    [[ -n $selection && $# == 2 ]] || fail "usage: $0 publish <artifact directory> (requires NEXT)"
    commit=$(git rev-parse HEAD)
    built_from=$(jq -er '.built_from | strings | select(test("^[0-9a-f]{40}$"))' "$2/$receipt") ||
      fail "Engine bundle is missing its original build commit"
    [[ $(git rev-parse --verify "$built_from^{commit}") == "$built_from" && $(inputs "$built_from") == "$input" ]] ||
      fail "Engine bundle was built from different inputs"
    archive_digest=$(digest "$2/$archive")
    backports_digest=$(digest "$2/BACKPORTS.json")
    jq -e --arg tag "$tag" --arg input "$input" --arg commit "$commit" \
      --arg built_from "$built_from" --arg archive "$archive_digest" --arg backports "$backports_digest" \
      '. == {tag: $tag, input: $input, commit: $commit, built_from: $built_from,
             archive: $archive, backports: $backports}' "$2/$receipt" >/dev/null ||
      fail "Engine bundle does not match this build"
    git fetch --no-tags --depth=1 origin refs/heads/main
    if [[ $(identity FETCH_HEAD) != "$selection" ]]; then
      echo "The staged engine changed on main; not publishing an obsolete candidate."
      exit 0
    fi
    row=$(release_row)
    if [[ -n $row ]]; then
      matches_release "$row" || fail "Refusing to replace assets on $tag"
      exit 0
    fi
    remote_commit=$(remote_tag_commit)
    [[ -z $remote_commit || $remote_commit == "$commit" ]] || fail "$tag points to another commit"
    gh release create "$tag" "$2/$archive" "$2/BACKPORTS.json" "$2/$receipt" --repo "$repo" \
      --target "$commit" --prerelease --latest=false --title "Chromium engine $tag" \
      --notes "Verified Weft Chromium framework for Apple silicon. Promote through a separate PR."
    for delay in 1 2 4 8; do
      row=$(release_row)
      if [[ -n $row && $(remote_tag_commit) == "$commit" ]] && matches_release "$row"; then exit 0; fi
      sleep "$delay"
    done
    fail "Could not verify the published engine assets"
    ;;
  *) fail "usage: $0 {identity [ref]|plan|plan-pr <base>|verify|build <dir>|adopt <original build commit> <dir>|publish <dir>}" ;;
esac
