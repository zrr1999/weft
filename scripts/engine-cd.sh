#!/bin/bash
# Plan engine builds and publish a verified NEXT candidate from main.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=zrr1999/weft
archive=weft_framework_arm64.tar.xz
candidate_receipt=engine-candidate.json
receipt=engine-build.json
fail() { echo "$*" >&2; exit 1; }

pin_tag() {
  local pin
  pin=$(git show "$1:engine/chromium/$2") || return 1
  [[ $pin =~ ^zrr1999/weft@(engine-[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+-[0-9]+)$ ]] || return 1
  printf '%s' "${BASH_REMATCH[1]}"
}

identity() {
  git rev-parse --verify "$1^{commit}" >/dev/null || return 1
  local candidate
  if [[ -z $(git ls-tree "$1" -- engine/chromium/NEXT) ]]; then return 0; fi
  candidate=$(pin_tag "$1" NEXT) || fail "NEXT must name a Weft engine release"
  printf '%s ' "$candidate"
  inputs "$1"
}

engine_tree() {
  local ref=$1
  shift
  git -c core.quotePath=true ls-tree -r "$ref" -- engine/chromium "$@" resources/AppIcon.icns \
    scripts/{build-chromium,engine-version,require-arm64}.sh |
    sed -E '/[[:space:]]engine\/chromium\/(RELEASE|NEXT|BACKPORTS\.json)$/d'
}

inputs() {
  # Keep the original receipt format, including the complete app-side bridge.
  engine_tree "$1" Sources/WeftCEF | shasum -a 256 | cut -d' ' -f1
}

source_key() {
  local selected=engine/chromium/NEXT
  git rev-parse --verify "$1^{commit}" >/dev/null || return 1
  if [[ -z $(git ls-tree "$1" -- "$selected") ]]; then selected=engine/chromium/RELEASE; fi
  # Promotion keeps the same pin. Only the two headers copied by apply.sh enter Chromium.
  git show "$1:$selected" || return 1
  engine_tree "$1" Sources/WeftCEF/{include/WeftCEF.h,WeftContentBlocker.h} | sed '/\.md$/d'
}

same_source() {
  local before after
  before=$(source_key "$1") || fail "Cannot read Chromium inputs at $1"
  after=$(source_key HEAD) || fail "Cannot read Chromium inputs at HEAD"
  [[ $before == "$after" ]]
}

release_row() {
  gh api --paginate "repos/$repo/releases?per_page=100" \
    --jq ".[] | select(.tag_name == \"$tag\")" | jq -sc '
      if length > 1 then error("duplicate engine release") else .[0] // empty end'
}

matches_release() {
  local row=$1 dir target recorded_input
  jq -e '.prerelease and (.draft | not)' <<< "$row" >/dev/null || return 1
  target=$(remote_tag_commit) || return 1
  [[ -n $target ]] || return 1
  same_source "$target" || return 1
  # The receipt describes the tagged commit, including its documentation and module map.
  recorded_input=$(inputs "$target") || return 1
  dir=$(mktemp -d)
  if gh release download "$tag" --repo "$repo" --pattern "$receipt" --dir "$dir" &&
    jq -e --arg tag "$tag" --arg input "$recorded_input" --arg target "$target" --arg archive "$archive" --argjson row "$row" '
      .tag == $tag and .input == $input and .commit == $target and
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
  local engine_out=${1:-"${CHROMIUM_ROOT:-$HOME/chromium.noindex}/src/out/Weft_arm64"}
  WEFT_ENGINE_OUT="$engine_out" WEFT_ENGINE_TEST=1 WEFT_RELEASE=0 WEFT_SIGN_IDENTITY=- scripts/build.sh
  export WEFT_APP="$PWD/build/engine/weft.app" WEFT_RELEASE=1 WEFT_SCENARIO_SCREEN=1 WEFT_BUDGETS=report
  export WEFT_SNAPSHOT_RECORD=0
  unset WEFT_FLAGS WEFT_SCENARIO_SHARD
  scripts/scenario.sh web-features
  scripts/scenario.sh snapshots
  scripts/scenario.sh cef-profile-cookies
}

write_manifest() {
  local dir=$1 file=$2 built_from=$3 archive_digest backports_digest
  archive_digest=$(digest "$dir/$archive")
  backports_digest=$(digest "$dir/BACKPORTS.json")
  jq -n --arg tag "$tag" --arg input "$input" --arg commit "$(git rev-parse HEAD)" \
    --arg built_from "$built_from" --arg archive "$archive_digest" --arg backports "$backports_digest" \
    '{tag: $tag, input: $input, commit: $commit, built_from: $built_from,
      archive: $archive, backports: $backports}' > "$dir/$file"
}

validate_bundle_manifest() {
  local dir=$1 file=$2 commit built_from archive_digest backports_digest
  commit=$(git rev-parse HEAD)
  built_from=$(jq -er '.built_from | strings | select(test("^[0-9a-f]{40}$"))' "$dir/$file") ||
    fail "Engine bundle is missing its original build commit"
  [[ $(git rev-parse --verify "$built_from^{commit}") == "$built_from" && $(inputs "$built_from") == "$input" ]] ||
    fail "Engine bundle was built from different inputs"
  archive_digest=$(digest "$dir/$archive")
  backports_digest=$(digest "$dir/BACKPORTS.json")
  jq -e --arg tag "$tag" --arg input "$input" --arg commit "$commit" \
    --arg built_from "$built_from" --arg archive "$archive_digest" --arg backports "$backports_digest" \
    '. == {tag: $tag, input: $input, commit: $commit, built_from: $built_from,
           archive: $archive, backports: $backports}' "$dir/$file" >/dev/null ||
    fail "Engine bundle does not match this build"
  printf '%s\n' "$built_from"
}

package_engine() {
  local dir=$1 built_from=$2 file=${3:-$receipt}
  scripts/publish-engine.sh --package "$dir"
  write_manifest "$dir" "$file" "$built_from"
}

command=${1:-}
if [[ $command == identity ]]; then identity "${2:-HEAD}"; exit; fi
selection=$(identity HEAD)
read -r tag input <<< "$selection"
case "$command" in
  plan)
    # Actions passes the merge parent for a PR and the pre-push commit for main.
    # A local plan without a base only inspects the current candidate.
    if [[ $# == 2 ]]; then
      if same_source "$2"; then
        echo "Chromium version, revision and build inputs are unchanged."
        exit 0
      fi
      if [[ -z $selection ]]; then
        if git diff --quiet "$2" HEAD -- engine/chromium/RELEASE; then
          fail "Engine inputs changed. Stage a new version or revision in engine/chromium/NEXT."
        fi
        tag=$(pin_tag HEAD RELEASE) || fail "RELEASE must name a Weft engine release for direct promotion."
        row=$(release_row)
        [[ -n $row ]] && matches_release "$row" ||
          fail "$tag has no matching verified assets for these inputs; stage a verified candidate first."
        echo "$tag already has verified assets for this source."
        exit 0
      fi
    elif [[ $# != 1 || -n ${GITHUB_ACTIONS:-} ]]; then
      fail "usage: $0 plan <base commit>"
    elif [[ -z $selection ]]; then
      echo "No staged Chromium engine (NEXT)."
      exit 0
    fi

    if [[ ${GITHUB_EVENT_NAME:-} == pull_request ]]; then
      [[ -n ${WEFT_ENGINE_PR_RUNNER_LABEL:-} ]] || fail "Set WEFT_ENGINE_PR_RUNNER_LABEL to build this change on an isolated Mac."
      shopt -s nocasematch  # Actions treats runner labels as case-insensitive.
      [[ $WEFT_ENGINE_PR_RUNNER_LABEL != "${WEFT_ENGINE_RUNNER_LABEL:-}" ]] || fail "Do not route pull requests to the main engine runner."
    else
      row=$(release_row)
      if [[ -n $row ]]; then
        matches_release "$row" ||
          fail "$tag exists without matching verified assets; use a new NEXT revision or resolve the incomplete release."
        echo "$tag already has verified assets for this source."
        exit 0
      fi
      echo "$tag needs an engine build ($input)."
      [[ -n ${WEFT_ENGINE_RUNNER_LABEL:-} ]] || fail "Set WEFT_ENGINE_RUNNER_LABEL to build this candidate on the main Mac."
    fi
    echo "build=true" >> "${GITHUB_OUTPUT:?}"
    ;;
  compile)
    [[ -n $selection && $# == 2 ]] || fail "usage: $0 compile <candidate directory> (requires NEXT)"
    scripts/build-chromium.sh all
    package_engine "$2" "$(git rev-parse HEAD)" "$candidate_receipt"
    ;;
  verify)
    [[ -n $selection && $# == 3 ]] || fail "usage: $0 verify <candidate directory> <output directory> (requires NEXT)"
    built_from=$(validate_bundle_manifest "$2" "$candidate_receipt")
    source scripts/engine-version.sh --source
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    mkdir -p "$work/Weft.app/Contents/Frameworks"
    tar -xJf "$2/$archive" -C "$work/Weft.app/Contents/Frameworks"
    fw="$work/Weft.app/Contents/Frameworks/Weft Framework.framework"
    [[ -d $fw ]] || fail "Candidate archive does not contain Weft Framework.framework"
    python3 -I engine/chromium/bridge-source.py --verify "$fw/Weft Framework" --engine-version "$ENGINE_VERSION"
    verify_engine "$work"
    mkdir -p "$3"
    cp "$2/$archive" "$2/BACKPORTS.json" "$3/"
    write_manifest "$3" "$receipt" "$built_from"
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
    validate_bundle_manifest "$2" "$receipt" >/dev/null
    git fetch --no-tags --depth=1 origin refs/heads/main
    if ! git cat-file -e FETCH_HEAD:engine/chromium/NEXT 2>/dev/null || ! same_source FETCH_HEAD; then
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
  *) fail "usage: $0 {identity [ref]|plan [base]|compile <dir>|verify <candidate> <dir>|build <dir>|adopt <original build commit> <dir>|publish <dir>}" ;;
esac
