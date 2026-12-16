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
                     "check-engine-update.sh", "engine-security.py", "publish-engine.sh"):
            shutil.copy(ROOT / "scripts" / name, scripts)
        # Stand in for the Apple silicon host and depot_tools. No download or source checkout is needed.
        for name in ("require-arm64.sh", "gclient"):
            (scripts / name).symlink_to(shutil.which("true"))
        self.pin = self.root / "engine/chromium/RELEASE"
        self.pin.parent.mkdir(parents=True)
        self.engine = self.root / "vendor/engine"
        (self.engine / "Cra Framework.framework").mkdir(parents=True)
        self.env = {
            "PATH": os.environ["PATH"], "HOME": str(self.root),
            "CHROMIUM_ROOT": str(self.root / "chromium"), "DEPOT_TOOLS": str(scripts),
            "WEFT_ENGINE_SECURITY_DATA": str(ROOT / "Tests/Fixtures/EngineSecurity"),
        }

    def run_script(self, name, *args, **overrides):
        return subprocess.run([self.root / "scripts" / name, *args], env=self.env | overrides,
                              cwd=self.root, capture_output=True, text=True)

    def check_download(self, tag, **overrides):
        url = f"https://github.com/VictorKildahl/cra/releases/download/{tag}/cra_framework_arm64.tar.xz"
        (self.engine / ".weft-source").write_text(url + "\n")
        result = self.run_script("fetch-engine.sh", **overrides)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def check_sync(self, expected, **overrides):
        result = self.run_script("build-chromium.sh", "sync", **overrides)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual((self.root / "chromium/.weft-tag").read_text().strip(), expected)

    def test_chromium_and_cra_build_change_together(self):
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
        (self.engine / "Cra Framework.framework").rename(self.engine / "Weft Framework.framework")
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

    def test_publish_checks_the_built_version_and_never_replaces_an_existing_release(self):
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
        gh.write_text('#!/bin/sh\necho "$GH_REPO $*" >> "$HOME/calls"\n'
                      'if [ "$2" = view ]; then test "$EXISTS" = 1; fi\n')
        gh.chmod(0o755)
        self.env["PATH"] = str(gh.parent) + os.pathsep + self.env["PATH"]
        log = self.root / "calls"
        for args in (["init", "-q"], ["add", "engine", "scripts"],
                     ["-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "--no-gpg-sign", "-qm", "base"]):
            subprocess.run(["git", *args], cwd=self.root, check=True)
        stamp = self.root / "chromium/.weft-tag"
        for version in (None, "159.0.8154.13"):
            if version:
                stamp.write_text(version)
            result = self.run_script("publish-engine.sh")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("159.0.8154.45", result.stderr)
            self.assertFalse(log.exists())
        stamp.write_text("159.0.8154.45")
        result = self.run_script("publish-engine.sh", "--check")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Engine: 159.0.8154.45", result.stdout)
        self.assertFalse(log.exists())
        # A matching build and pin cannot override missing Chrome security fixes.
        result = self.run_script("publish-engine.sh", WEFT_ENGINE_SECURITY_DATA=str(self.root / "absent"))
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(log.exists())
        result = self.run_script("publish-engine.sh", EXISTS="1")
        self.assertNotEqual(result.returncode, 0)
        record = self.root / "build/engine/BACKPORTS.json"
        self.assertFalse(record.exists())
        self.assertEqual(log.read_text().splitlines(), ["zrr1999/weft release view engine-159.0.8154.45-1"])
        result = self.run_script("publish-engine.sh", EXISTS="0")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        created = log.read_text().splitlines()[-1]
        self.assertIn("zrr1999/weft release create engine-159.0.8154.45-1", created)
        self.assertIn("--prerelease --latest=false", created)
        self.assertIn("--target " + subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=self.root,
                                                          text=True).strip(), created)
        self.assertEqual(json.loads(record.read_text()), {"source": "zrr1999/weft@engine-159.0.8154.45-1",
                                                         "backports": {"1212": "backport.patch"}})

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
