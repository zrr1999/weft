#!/bin/bash
# A clone upgraded to Git's config-based hooks can still have prek's original shims.
set -euo pipefail
cd "$(dirname "$0")/.."
postinstall="$(mise config get --file mise.toml hooks.postinstall)"
fixture="$(mktemp -d)"
trap 'rm -r "$fixture"' EXIT
unset GIT_DIR GIT_COMMON_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
git init --quiet --template= "$fixture/main"
cd "$fixture/main"
git worktree add --quiet --orphan -b linked ../linked
cat > prek.toml <<'TOML'
default_install_hook_types = ["pre-commit", "commit-msg"]
[[repos]]
repo = "builtin"
hooks = [{ id = "check-json" }]
TOML
cp prek.toml ../linked/
CI=true sh -ec "$postinstall"
if git hook run pre-commit 2>/dev/null; then
  echo "The CI installation should leave Git hooks alone" >&2
  exit 1
fi
prek install --git-dir .git
cd ../linked
CI=false sh -ec "$postinstall"
for tree in ../main ../linked; do
  echo '{}' > "$tree/fixture.json"
  git -C "$tree" add fixture.json
  git -C "$tree" hook run pre-commit
  git -C "$tree" hook run commit-msg -- fixture.json
done
