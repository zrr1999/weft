"""Exercise the release pin through the downloader, Chromium sync and the release security gate."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class EngineReleaseTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        scripts = self.root / "scripts"
        scripts.mkdir()
        for name in ("build-chromium.sh", "fetch-engine.sh", "engine-framework.sh", "engine-version.sh",
                     "check-engine-update.sh", "engine-security.py", "publish-engine.sh", "engine-cd.sh"):
            shutil.copy(ROOT / "scripts" / name, scripts)
        # Stand in for the Apple silicon host and depot_tools. No download or source checkout is needed.
        for name in ("require-arm64.sh", "gclient"):
            (scripts / name).symlink_to(shutil.which("true"))
        self.pin = self.root / "engine/chromium/RELEASE"
        self.pin.parent.mkdir(parents=True)
        self.engine = self.root / "vendor/engine"
        (self.engine / "Weft Framework.framework").mkdir(parents=True)
        self.env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root),
            "CHROMIUM_ROOT": str(self.root / "chromium"), "DEPOT_TOOLS": str(scripts),
            "WEFT_ENGINE_SECURITY_DATA": str(ROOT / "Tests/Fixtures/EngineSecurity"),
        }

    def run_script(self, name, *args, **overrides):
        return subprocess.run([self.root / "scripts" / name, *args], env=self.env | overrides,
                              cwd=self.root, capture_output=True, text=True)

    def check_download(self, tag, **overrides):
        url = f"https://github.com/zrr1999/weft/releases/download/{tag}/weft_framework_arm64.tar.xz"
        (self.engine / ".weft-source").write_text(url + "\n")
        result = self.run_script("fetch-engine.sh", **overrides)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def check_sync(self, expected, **overrides):
        result = self.run_script("build-chromium.sh", "sync", **overrides)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.root / "chromium/.weft-tag").read_text().strip(), expected)

    def test_chromium_and_weft_build_change_together(self):
        for chromium, revision, gate in (("159.0.8154.13", 9, 1), ("159.0.8154.13", 11, 1), ("159.0.8154.45", 1, 0)):
            with self.subTest(chromium=chromium, revision=revision):
                tag = f"engine-{chromium}-{revision}"
                self.pin.write_text(tag + "\n")
                self.check_download(tag)
                self.check_sync(chromium)
                result = self.run_script("check-engine-update.sh", "--check")
                self.assertEqual(result.returncode, gate, result.stdout + result.stderr)
                self.assertIn(f"Engine: {chromium}\n", result.stdout)
                self.assertIn("CVE-2026-134401", result.stdout)

    def test_source_upgrade_does_not_change_the_download_or_credit_a_future_binary(self):
        self.pin.write_text("engine-159.0.8154.13-9\n")
        candidate = self.pin.with_name("NEXT")
        candidate.write_text("zrr1999/weft@engine-159.0.8154.45-1\n")
        self.check_sync("159.0.8154.45")
        self.check_download("engine-159.0.8154.13-9")
        result = self.run_script("check-engine-update.sh", "--check")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Engine: 159.0.8154.13\n", result.stdout)

        candidate.replace(self.pin)
        expected = "https://github.com/zrr1999/weft/releases/download/engine-159.0.8154.45-1/weft_framework_arm64.tar.xz"
        (self.engine / ".weft-source").write_text(expected + "\n")
        result = self.run_script("fetch-engine.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.check_sync("159.0.8154.45")
        result = self.run_script("check-engine-update.sh", "--check")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Engine: 159.0.8154.45\n", result.stdout)

    def test_clean_sync_fetches_only_the_selected_tag(self):
        self.pin.write_text("engine-159.0.8154.45-1\n")
        gclient = self.root / "scripts/gclient"
        gclient.unlink()
        gclient.write_text('#!/bin/sh\necho "$*" >> "$HOME/sync.log"\n')
        gclient.chmod(0o755)
        self.check_sync("159.0.8154.45")
        sync, hooks = (self.root / "sync.log").read_text().splitlines()
        self.assertIn("--no-history", sync)
        self.assertIn("src@refs/tags/159.0.8154.45", sync)
        self.assertNotIn("--with_tags", sync)
        self.assertEqual(hooks, "runhooks")

    def test_clean_sync_initializes_the_python_used_by_gn_once(self):
        self.pin.write_text("engine-159.0.8154.45-1\n")
        tools = self.root / "scripts"
        (tools / "python-bin").mkdir()
        for name, command in (
            ("python-bin/python3", 'test -s "$HOME/bootstrap.log"'),
            ("ensure_bootstrap", 'echo "$DEPOT_TOOLS_UPDATE" >> "$HOME/bootstrap.log"'),
            ("gn", '"$DEPOT_TOOLS/python-bin/python3" -V'),
        ):
            tool = tools / name
            tool.write_text(f"#!/bin/sh\n{command}\n")
            tool.chmod(0o755)
        self.check_sync("159.0.8154.45")
        result = self.run_script("build-chromium.sh", "gen")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.check_sync("159.0.8154.45")
        self.assertEqual((self.root / "bootstrap.log").read_text(), "0\n")

    def test_invalid_source_pin_fails_before_sync(self):
        self.pin.write_text("engine-159.0.8154.13-9\n")
        self.pin.with_name("NEXT").write_text("zrr1999/weft@main\n")
        result = self.run_script("build-chromium.sh", "sync")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("engine/chromium/NEXT", result.stderr)
        self.assertFalse((self.root / "chromium/.weft-tag").exists())

    def git(self, *args):
        return subprocess.check_output(["git", "-c", "user.name=Test", "-c", "user.email=test@example.org", *args],
                                       cwd=self.root, env=self.env, text=True).strip()

    def prepare_publisher(self):
        self.pin.write_text("engine-159.0.8154.13-9\n")
        self.pin.with_name("NEXT").write_text("zrr1999/weft@engine-159.0.8154.45-1\n")
        framework = self.root / "chromium/src/out/Weft_arm64/Weft.app/Contents/Frameworks/Weft Framework.framework"
        framework.mkdir(parents=True)
        (framework / "Weft Framework").write_text("fixture")
        (self.pin.parent / "patches").mkdir()
        (self.pin.parent / "patches/series").write_text("backport.patch\n")
        (self.pin.parent / "patches/backport.patch").write_text("Bug: 1212\n")
        (self.pin.parent / "bridge-source.py").write_text(
            "import sys\nassert sys.argv[-2:] == ['--engine-version', '159.0.8154.45']\n")
        (self.root / "scripts/web-features.py").write_text("")
        gh = self.root / "scripts/gh"
        gh.write_text('#!/bin/bash\necho "$GH_REPO $*" >> "$HOME/calls"\n'
                      'case "$1 $2" in\n'
                      '  "api "*) cat "$HOME/release.json" ;;\n'
                      '  "release download") cp "$HOME/bundle/engine-build.json" "${!#}/" ;;\n'
                      'esac\n')
        gh.chmod(0o755)
        self.env["PATH"] = str(gh.parent) + os.pathsep + self.env["PATH"]
        self.git("init", "-q", "-b", "main")
        self.git("add", "engine", "scripts")
        self.git("commit", "-qm", "base")
        self.git("remote", "add", "origin", str(self.root))
        return self.root / "chromium/.weft-tag"

    def test_engine_packager_checks_version_and_security_and_cannot_publish(self):
        stamp = self.prepare_publisher()
        log = self.root / "calls"
        for version in (None, "159.0.8154.13"):
            if version:
                stamp.write_text(version)
            result = self.run_script("publish-engine.sh", "--check")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("159.0.8154.45", result.stderr)
            self.assertFalse(log.exists())
        stamp.write_text("159.0.8154.45")
        result = self.run_script("publish-engine.sh", "--check")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Engine: 159.0.8154.45", result.stdout)
        self.assertFalse(log.exists())
        # A matching build and pin cannot override missing Chrome security fixes.
        result = self.run_script("publish-engine.sh", "--check",
                                 WEFT_ENGINE_SECURITY_DATA=str(self.root / "absent"))
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(log.exists())
        # The old archive-only publication path would occupy the immutable tag.
        result = self.run_script("publish-engine.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("engine-cd.sh", result.stderr)
        self.assertFalse(log.exists())
        bundle = self.root / "package"
        result = self.run_script("publish-engine.sh", "--package", bundle)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertTrue((bundle / "weft_framework_arm64.tar.xz").is_file())
        self.assertEqual(json.loads((bundle / "BACKPORTS.json").read_text()), {
            "source": "zrr1999/weft@engine-159.0.8154.45-1", "backports": {"1212": "backport.patch"}})

    def test_app_edits_and_promotion_skip_chromium_on_pr_and_push(self):
        self.prepare_publisher()
        output = self.root / "outputs"
        self.env.update(GITHUB_OUTPUT=str(output))
        (self.root / "scripts/scenario.sh").write_text("# app verification")
        module = self.root / "Sources/WeftCEF/include/module.modulemap"
        module.parent.mkdir(parents=True)
        module.write_text("module WeftCEF {}")
        (self.pin.parent / "patches/README.md").write_text("Patch notes")
        self.git("add", "scripts", "Sources", "engine")
        self.git("commit", "-qm", "app and documentation only")
        self.pin.with_name("NEXT").replace(self.pin)
        self.git("commit", "-qam", "promote the tested candidate")
        for event in ("pull_request", "push"):
            for base in ("HEAD^1", "HEAD~2"):
                with self.subTest(event=event, base=base):
                    result = self.run_script("engine-cd.sh", "plan", base, GITHUB_EVENT_NAME=event)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertFalse(output.exists())
                    self.assertFalse((self.root / "calls").exists())

        (self.pin.parent / "patches/backport.patch").write_text("unversioned change")
        self.git("commit", "-qam", "forgot to stage a new revision")
        for event in ("pull_request", "push"):
            result = self.run_script("engine-cd.sh", "plan", "HEAD^1", GITHUB_EVENT_NAME=event)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("NEXT", result.stderr)

    def test_direct_promotion_reuses_only_a_verified_published_engine(self):
        for name in ("build-chromium.sh", "build.sh", "scenario.sh"):
            tool = self.root / "scripts" / name
            tool.unlink(missing_ok=True)
            tool.symlink_to(shutil.which("true"))
        self.prepare_publisher().write_text("159.0.8154.45")
        bundle = self.root / "bundle"
        result = self.run_script("engine-cd.sh", "build", bundle)
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads((bundle / "engine-build.json").read_text())
        self.git("tag", receipt["tag"])
        candidate = self.pin.with_name("NEXT")
        pin = candidate.read_text()
        candidate.unlink()
        self.git("commit", "-qam", "main without a staged engine")
        base = self.git("rev-parse", "HEAD")
        self.pin.write_text(pin)
        self.git("commit", "-qam", "promote the published engine directly")
        output = self.root / "outputs"
        self.env.update(GITHUB_OUTPUT=str(output))
        release = self.root / "release.json"
        row = {"prerelease": True, "draft": False, "assets": [
            {"name": "weft_framework_arm64.tar.xz", "state": "uploaded", "digest": receipt["archive"]},
            {"name": "BACKPORTS.json", "state": "uploaded", "digest": receipt["backports"]},
        ]}
        for event in ("pull_request", "push"):
            with self.subTest(event=event):
                release.write_text(json.dumps(row))
                result = self.run_script("engine-cd.sh", "plan", base, GITHUB_EVENT_NAME=event)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("already has verified assets", result.stdout)
                self.assertFalse(output.exists())
                release.write_text(json.dumps(row | {"assets": row["assets"][:1]}))
                result = self.run_script("engine-cd.sh", "plan", base, GITHUB_EVENT_NAME=event)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("matching verified assets", result.stderr)
                self.assertFalse(output.exists())

        release.write_text(json.dumps(row))
        (self.pin.parent / "patches/backport.patch").write_text("different source")
        self.git("commit", "-qam", "change actual engine inputs")
        result = self.run_script("engine-cd.sh", "plan", base, GITHUB_EVENT_NAME="push")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("matching verified assets", result.stderr)
        self.assertFalse(output.exists())
        self.assertNotIn("release create", (self.root / "calls").read_text())

    def test_engine_changes_need_a_real_build_on_the_right_runner(self):
        self.prepare_publisher()
        output = self.root / "outputs"
        self.env.update(GITHUB_OUTPUT=str(output), WEFT_ENGINE_RUNNER_LABEL="main-mac",
                        WEFT_ENGINE_PR_RUNNER_LABEL="pr-mac")
        (self.root / "release.json").write_text("")

        def plan(event, **env):
            return self.run_script("engine-cd.sh", "plan", "HEAD^1", GITHUB_EVENT_NAME=event, **env)

        (self.pin.parent / "patches/backport.patch").write_text("updated")
        self.git("commit", "-qam", "change engine inputs")
        for label in ("", "main-mac", "MAIN-MAC"):
            with self.subTest(label=label):
                result = plan("pull_request", WEFT_ENGINE_PR_RUNNER_LABEL=label)
                self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "calls").exists())
        self.assertNotEqual(plan("push", WEFT_ENGINE_RUNNER_LABEL="").returncode, 0)
        self.assertFalse(output.exists())

        def expect_build():
            for event in ("pull_request", "push"):
                with self.subTest(event=event, head=self.git("rev-parse", "HEAD")):
                    calls = self.root / "calls"
                    calls.unlink(missing_ok=True)
                    result = plan(event)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(output.read_text(), "build=true\n")
                    self.assertEqual(calls.exists(), event == "push")
                    output.unlink()

        expect_build()
        self.pin.with_name("NEXT").write_text("zrr1999/weft@engine-159.0.8154.45-2\n")
        self.git("commit", "-qam", "bump the candidate")
        expect_build()

    def test_engine_cd_reuses_only_matching_assets_and_rejects_obsolete_builds(self):
        # Use the real packager and receipt. The fixture framework needs no Mac build or UI.
        for script in ("build-chromium.sh", "build.sh", "scenario.sh"):
            tool = self.root / "scripts" / script
            tool.unlink(missing_ok=True)
            tool.symlink_to(shutil.which("true"))
        self.prepare_publisher().write_text("159.0.8154.45")
        bundle = self.root / "bundle"
        result = self.run_script("engine-cd.sh", "build", bundle)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((self.root / "calls").exists())
        receipt = json.loads((bundle / "engine-build.json").read_text())
        archive = bundle / "weft_framework_arm64.tar.xz"
        release = self.root / "release.json"
        output = self.root / "outputs"
        self.env.update(GITHUB_OUTPUT=str(output), WEFT_ENGINE_RUNNER_LABEL="main-mac")
        # Failure to read GitHub must not be treated as a missing release.
        self.assertNotEqual(self.run_script("engine-cd.sh", "plan").returncode, 0)
        release.write_text("")
        result = self.run_script("engine-cd.sh", "plan")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output.read_text(), "build=true\n")
        output.unlink()
        release.write_text(json.dumps({"prerelease": True, "draft": False, "assets": [
            {"name": archive.name, "state": "uploaded", "digest": receipt["archive"]},
            {"name": "BACKPORTS.json", "state": "uploaded", "digest": receipt["backports"]}]}))
        self.git("tag", receipt["tag"])
        result = self.run_script("engine-cd.sh", "plan")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(output.exists())
        receipt_file = bundle / "engine-build.json"
        receipt_file.write_text(json.dumps(receipt | {"commit": "0" * 40}))
        self.assertNotEqual(self.run_script("engine-cd.sh", "plan").returncode, 0)
        receipt_file.write_text(json.dumps(receipt))
        # A docs-only push schedules no replacement build. The in-flight artifact must
        # still publish, and its receipt belongs to its tagged commit.
        (self.pin.parent / "patches/README.md").write_text("New patch notes")
        self.git("add", "engine")
        self.git("commit", "-qm", "document patches during compilation")
        with self.subTest("reuse after documentation change"):
            result = self.run_script("engine-cd.sh", "plan")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(output.exists())
        self.git("checkout", "-q", "--detach", receipt["commit"])
        with self.subTest("finish after documentation change"):
            result = self.run_script("engine-cd.sh", "publish", bundle)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn("obsolete candidate", result.stdout)
        self.git("checkout", "-q", "main")
        (self.pin.parent / "patches/backport.patch").write_text("updated")
        self.git("commit", "-qam", "change engine inputs without a new tag")
        self.assertNotEqual(self.run_script("engine-cd.sh", "plan").returncode, 0)
        self.git("checkout", "-q", "--detach", receipt["commit"])
        result = self.run_script("engine-cd.sh", "publish", bundle)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("obsolete candidate", result.stdout)
        archive.write_bytes(b"changed")
        result = self.run_script("engine-cd.sh", "publish", bundle)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not match", result.stderr)

    def test_adopt_reuses_the_existing_framework_with_the_cd_gates_and_receipt(self):
        # Chromium must not be compiled. The application and scenarios trace what would run on a Mac.
        for name, command in {
            "build-chromium.sh": "exit 99",
            "build.sh": 'echo "app:$WEFT_ENGINE_OUT" >> "$HOME/scenarios"',
            "scenario.sh": 'echo "${WEFT_FLAGS:-default}:$WEFT_SNAPSHOT_RECORD:$1" >> "$HOME/scenarios"',
        }.items():
            tool = self.root / "scripts" / name
            tool.write_text("#!/bin/bash\n" + command + "\n")
            tool.chmod(0o755)
        self.prepare_publisher().write_text("159.0.8154.45")
        original = self.git("rev-parse", "HEAD")
        self.git("commit", "--allow-empty", "-qm", "later app revision")
        current = self.git("rev-parse", "HEAD")
        self.git("tag", "engine-159.0.8154.45-1")
        bundle = self.root / "bundle"
        result = self.run_script("engine-cd.sh", "adopt", original, bundle,
                                 WEFT_SNAPSHOT_RECORD="1", WEFT_FLAGS="unexpected")
        self.assertEqual(result.returncode, 0, result.stderr)
        receipt = json.loads((bundle / "engine-build.json").read_text())
        self.assertEqual((receipt["built_from"], receipt["commit"]), (original, current))
        self.assertEqual((self.root / "scenarios").read_text().splitlines(), [
            f"app:{self.root}/chromium/src/out/Weft_arm64",
            "default:0:web-features", "default:0:snapshots", "default:0:cef-profile-cookies",
        ])
        self.assertFalse((self.root / "calls").exists())
        release = self.root / "release.json"
        assets = [{"name": "weft_framework_arm64.tar.xz", "state": "uploaded", "digest": receipt["archive"]}]
        release.write_text(json.dumps({"prerelease": True, "draft": False, "assets": assets}))
        self.assertNotEqual(self.run_script("engine-cd.sh", "plan").returncode, 0)
        assets.append({"name": "BACKPORTS.json", "state": "uploaded", "digest": receipt["backports"]})
        release.write_text(json.dumps({"prerelease": True, "draft": False, "assets": assets}))
        result = self.run_script("engine-cd.sh", "plan")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("already has verified assets", result.stdout)
        (self.pin.parent / "patches/backport.patch").write_text("new engine bytes")
        self.git("commit", "-qam", "change engine sources")
        result = self.run_script("engine-cd.sh", "adopt", original, bundle)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Existing build inputs differ", result.stderr)

    def test_split_compile_and_verify_gates_publication_on_screen_checks(self):
        # Compile must not run UI scenarios, and verify must test the unpacked archive without rebuilding Chromium.
        for name, command in {
            "build-chromium.sh": 'echo "chromium:$1" >> "$HOME/trace"',
            "build.sh": 'test -d "$WEFT_ENGINE_OUT/Weft.app/Contents/Frameworks/Weft Framework.framework"\n'
                        'echo "app:$WEFT_ENGINE_TEST:$WEFT_RELEASE" >> "$HOME/trace"',
            "scenario.sh": 'echo "${WEFT_FLAGS:-default}:$WEFT_SCENARIO_SCREEN:$WEFT_SNAPSHOT_RECORD:$1" >> "$HOME/trace"',
        }.items():
            tool = self.root / "scripts" / name
            tool.write_text("#!/bin/bash\nset -euo pipefail\n" + command + "\n")
            tool.chmod(0o755)
        self.prepare_publisher().write_text("159.0.8154.45")
        candidate = self.root / "candidate"
        result = self.run_script("engine-cd.sh", "compile", candidate)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((candidate / "engine-candidate.json").is_file())
        self.assertFalse((candidate / "engine-build.json").exists())
        self.assertEqual((self.root / "trace").read_text().splitlines(), ["chromium:all"])

        # An unverified candidate bundle must be rejected by publish.
        result = self.run_script("engine-cd.sh", "publish", candidate)
        self.assertNotEqual(result.returncode, 0)

        # Tampering with the candidate archive fails verify before launching any scenarios.
        archive = candidate / "weft_framework_arm64.tar.xz"
        original_bytes = archive.read_bytes()
        archive.write_bytes(b"tampered")
        bundle = self.root / "bundle"
        result = self.run_script("engine-cd.sh", "verify", candidate, bundle)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not match", result.stderr)
        self.assertFalse((bundle / "engine-build.json").exists())
        archive.write_bytes(original_bytes)

        # Remove the local Chromium checkout to prove verify works solely from the unpacked candidate archive.
        shutil.rmtree(self.root / "chromium")
        result = self.run_script("engine-cd.sh", "verify", candidate, bundle,
                                 WEFT_SNAPSHOT_RECORD="1", WEFT_FLAGS="unexpected")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "trace").read_text().splitlines(), [
            "chromium:all",
            "app:1:0",
            "default:1:0:web-features",
            "default:1:0:snapshots",
            "default:1:0:cef-profile-cookies",
        ])
        receipt = json.loads((bundle / "engine-build.json").read_text())
        self.assertEqual(receipt, json.loads((candidate / "engine-candidate.json").read_text()))

        # Publish succeeds once verify emits engine-build.json and the tag matches.
        self.git("tag", receipt["tag"])
        (self.root / "release.json").write_text(json.dumps({"prerelease": True, "draft": False, "assets": [
            {"name": archive.name, "state": "uploaded", "digest": receipt["archive"]},
            {"name": "BACKPORTS.json", "state": "uploaded", "digest": receipt["backports"]},
        ]}))
        result = self.run_script("engine-cd.sh", "publish", bundle)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_local_overrides(self):
        self.pin.write_text("engine-159.0.8154.13-11\n")
        self.check_download("engine-159.0.8154.45-11", ENGINE_VERSION="159.0.8154.45")
        self.check_download("local-build", ENGINE_RELEASE="local-build")
        self.check_sync("160.0.1.2", CHROMIUM_TAG="160.0.1.2")

    def test_release_override_selects_the_same_chromium_for_download_sync_and_security(self):
        self.pin.write_text("engine-159.0.8154.45-1\n")
        tag = "engine-159.0.8154.13-2"
        self.check_download(tag, ENGINE_RELEASE=tag)
        result = self.run_script("check-engine-update.sh", "--check", ENGINE_RELEASE=tag)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("Engine: 159.0.8154.13\n", result.stdout)
        self.assertIn("CVE-2026-134401", result.stdout)
        self.check_sync("159.0.8154.13", ENGINE_RELEASE=tag)

    def test_mismatched_release_and_version_are_rejected(self):
        self.pin.write_text("engine-159.0.8154.45-1\n")
        for script in ("fetch-engine.sh", "check-engine-update.sh"):
            with self.subTest(script=script):
                result = self.run_script(script, ENGINE_RELEASE="engine-159.0.8154.13-2", ENGINE_VERSION="159.0.8154.45")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("ENGINE_VERSION", result.stderr)
                self.assertIn("ENGINE_RELEASE", result.stderr)

    def test_custom_binary_requires_its_own_version_for_security_checks(self):
        self.pin.write_text("engine-159.0.8154.45-1\n")
        for key in ("ENGINE_URL", "WEFT_ENGINE_OUT", "ENGINE_RELEASE"):
            with self.subTest(override=key):
                result = self.run_script("check-engine-update.sh", "--check", **{key: "custom"})
                self.assertEqual(result.returncode, 1)
                self.assertIn("ENGINE_VERSION", result.stderr)
                result = self.run_script("check-engine-update.sh", "--check", ENGINE_VERSION="159.0.8154.13",
                                         **{key: "custom"})
                self.assertEqual(result.returncode, 1)
                self.assertIn("Engine: 159.0.8154.13\n", result.stdout)

    def test_invalid_pin_is_rejected_before_sync_or_download(self):
        self.pin.write_text("engine-159.0.8154.45\n")
        for script, args in (("fetch-engine.sh", []), ("build-chromium.sh", ["sync"])):
            with self.subTest(script=script):
                result = self.run_script(script, *args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("engine/chromium/RELEASE", result.stderr)
        self.assertFalse((self.root / "chromium/.weft-tag").exists())

    def test_security_gate_rejects_an_incomplete_release_tag(self):
        self.pin.write_text("engine-159.0.8154.45\n")
        result = self.run_script("check-engine-update.sh", "--check")
        self.assertEqual(result.returncode, 1)
        self.assertIn("engine/chromium/RELEASE", result.stderr)


if __name__ == "__main__":
    unittest.main()
