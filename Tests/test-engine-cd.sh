#!/bin/bash
# Exercise the production planner against a tiny Git history and a fake GitHub CLI.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q -b main
git config user.name Test
git config user.email test@example.invalid
mkdir -p scripts engine/chromium/patches bin
cp "$repo/scripts/engine-cd.sh" scripts/
printf 'zrr1999/weft@engine-159.0.8154.108-1\n' > engine/chromium/NEXT
printf 'patch\n' > engine/chromium/patches/example.patch
commit() {
  git add --all -- scripts engine
  if [[ -f README.md ]]; then git add README.md; fi
  git commit -qm test
}
commit
base=$(git rev-parse HEAD)
initial=$(scripts/engine-cd.sh identity)
read -r tag fingerprint <<< "$initial"
echo 'docs only' > README.md
echo 'old engine' > engine/chromium/RELEASE
commit
[[ $(scripts/engine-cd.sh identity) == "$initial" ]]

cat > bin/gh <<'SH'
#!/bin/bash
set -eu
case "$1" in
  api)
    [[ ${FIXTURE:-} != api-error ]] || exit 9
    cat "$RESPONSE"
    ;;
  release)
    [[ $2 == download && $8 == --dir ]]
    cp "$RECEIPT" "$9/engine-build.json"
    ;;
  *) exit 2 ;;
esac
SH
chmod +x bin/gh
export PATH="$PWD/bin:$PATH" RESPONSE="$PWD/response.json" RECEIPT="$PWD/receipt.json"
export GITHUB_OUTPUT="$PWD/outputs" WEFT_ENGINE_RUNNER_LABEL=weft-chromium
plan() { : > "$GITHUB_OUTPUT"; scripts/engine-cd.sh plan; }
pr_plan() { : > "$GITHUB_OUTPUT"; scripts/engine-cd.sh plan-pr "$1"; }
export WEFT_ENGINE_PR_RUNNER_LABEL=isolated-chromium-pr
FIXTURE=api-error pr_plan "$base"
[[ ! -s $GITHUB_OUTPUT ]]

: > "$RESPONSE"
plan
grep -qx 'build=true' "$GITHUB_OUTPUT"
WEFT_ENGINE_RUNNER_LABEL= plan
[[ ! -s $GITHUB_OUTPUT ]]
if FIXTURE=api-error plan; then echo "An API error was treated as a missing engine" >&2; exit 1; fi

archive="sha256:$(printf '%064d' 1)"
backports="sha256:$(printf '%064d' 2)"
jq -n --arg tag "$tag" --arg archive "$archive" --arg backports "$backports" '
  {tag_name:$tag, prerelease:true, draft:false, assets:[
    {name:"weft_framework_arm64.tar.xz", state:"uploaded", digest:$archive},
    {name:"BACKPORTS.json", state:"uploaded", digest:$backports}]}' > "$RESPONSE"
jq -n --arg tag "$tag" --arg input "$fingerprint" --arg archive "$archive" --arg backports "$backports" \
  '{tag:$tag, input:$input, archive:$archive, backports:$backports}' > "$RECEIPT"
plan
[[ ! -s $GITHUB_OUTPUT ]]

bundle="$work/bundle"
mkdir "$bundle"
echo 'framework' > "$bundle/weft_framework_arm64.tar.xz"
echo '{}' > "$bundle/BACKPORTS.json"
archive_digest=$(shasum -a 256 "$bundle/weft_framework_arm64.tar.xz" | cut -d' ' -f1)
backports_digest=$(shasum -a 256 "$bundle/BACKPORTS.json" | cut -d' ' -f1)
candidate=$(git rev-parse HEAD)
jq -n --arg tag "$tag" --arg input "$fingerprint" --arg commit "$candidate" \
  --arg archive "sha256:$archive_digest" --arg backports "sha256:$backports_digest" \
  '{tag:$tag, input:$input, commit:$commit, archive:$archive, backports:$backports}' > "$bundle/engine-build.json"
# The receipt cannot be reused with mutated artifact bytes.
echo 'mutated' >> "$bundle/weft_framework_arm64.tar.xz"
if scripts/engine-cd.sh publish "$bundle"; then echo "Mutated archive passed verification" >&2; exit 1; fi
echo 'framework' > "$bundle/weft_framework_arm64.tar.xz"

# Keep the fake asset files while changing the main history.
echo 'changed patch' > engine/chromium/patches/example.patch
commit
[[ $(scripts/engine-cd.sh identity) != "$initial" ]]
FIXTURE=api-error pr_plan "$base"
grep -qx 'build=true' "$GITHUB_OUTPUT"
WEFT_ENGINE_PR_RUNNER_LABEL= FIXTURE=api-error pr_plan "$base"
[[ ! -s $GITHUB_OUTPUT ]]
if WEFT_ENGINE_PR_RUNNER_LABEL=$WEFT_ENGINE_RUNNER_LABEL pr_plan "$base"; then
  echo "PR was routed to the main engine runner" >&2; exit 1
fi
if plan; then echo "A changed engine reused an immutable tag" >&2; exit 1; fi
git remote add origin "$PWD"
git checkout -q --detach "$candidate"
FIXTURE=api-error scripts/engine-cd.sh publish "$bundle" | grep -q 'not publishing an obsolete candidate'
git checkout -q main
staged=$(git rev-parse HEAD)
mv engine/chromium/NEXT engine/chromium/RELEASE
commit
FIXTURE=api-error pr_plan "$staged"
[[ ! -s $GITHUB_OUTPUT ]]
[[ -z $(scripts/engine-cd.sh identity) ]]
FIXTURE=api-error plan
[[ ! -s $GITHUB_OUTPUT ]]
# GitHub may regenerate the merge ref after an event was queued. Reproduce a
# depth-2 checkout where the event base is absent but the actual merge base
# parent is present and already contains the engine change.
git checkout -qb topic
echo 'PR readme' > README.md
commit
git checkout -q main
stale_base=$(git rev-parse HEAD)
echo 'new base patch' > engine/chromium/patches/example.patch
commit
git merge --no-ff -qm 'PR test merge' topic
git -c protocol.file.allow=always clone -q --depth=2 "file://$work" "$work/shallow"
(
  cd "$work/shallow"
  git rev-parse --verify 'HEAD^2^{commit}' >/dev/null
  if git cat-file -e "$stale_base^{commit}" 2>/dev/null; then
    echo 'Event base unexpectedly present in the shallow fixture' >&2; exit 1
  fi
  if pr_plan "$stale_base"; then
    echo 'Stale event base did not reproduce the failure' >&2; exit 1
  fi
  pr_plan 'HEAD^1'
  [[ ! -s $GITHUB_OUTPUT ]]
)
echo "Engine CD planner checks passed"
