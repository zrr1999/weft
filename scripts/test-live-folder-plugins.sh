#!/bin/bash
# Live folder plugins: the real WeftPluginHost (JavaScriptCore, sandboxed) and the bundled GitHub,
# GitLab, Jira and Azure DevOps providers, driven through LiveFolderPluginProcess with made-up session responses.
set -euo pipefail
cd "$(dirname "$0")/.."
node Tests/github-checks.test.cjs
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/weft-live-folder-plugins.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
xcrun swiftc -swift-version 5 Sources/WeftPluginHost/main.swift -framework JavaScriptCore -o "$TEST_DIR/WeftPluginHost"
xcrun swiftc -swift-version 5 -parse-as-library ${WEFT_TEST_SWIFTC_FLAGS:-} \
  Packages/WeftCore/Sources/WeftCore/LiveFolderPlugin.swift \
  Packages/WeftCore/Sources/WeftCore/LiveFolderPluginPackage.swift \
  Packages/WeftCore/Sources/WeftCore/PullRequestRefresh.swift \
  Packages/WeftCore/Sources/WeftCore/PullRequestStatus.swift Packages/WeftCore/Sources/WeftCore/LiveFolderPluginOutput.swift \
  Packages/WeftCore/Sources/WeftCore/LiveFolderPluginProcess.swift \
  Packages/WeftCore/Sources/WeftCore/LiveFolderPluginConfiguration.swift \
  Packages/WeftCore/Sources/WeftCore/LiveFolderModel.swift Packages/WeftCore/Sources/WeftCore/GitLabLiveClient.swift \
  Tests/LiveFolderPluginProcessTests.swift Tests/LiveFolderProviderTests.swift -o "$TEST_DIR/plugin-tests"
scripts/compile-localizations.sh "$TEST_DIR" resources/LiveFolderPlugins.xcstrings
"$TEST_DIR/plugin-tests" "$TEST_DIR/WeftPluginHost" "$TEST_DIR/zh-Hans.lproj/LiveFolderPlugins.strings"
[ -z "${WEFT_TEST_KEEP:-}" ] || cp "$TEST_DIR/plugin-tests" "$WEFT_TEST_KEEP/"
