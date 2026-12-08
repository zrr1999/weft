"""Exercise the release pin through the downloader, Chromium sync and the release security gate."""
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
                     "check-engine-update.sh", "engine-security.py"):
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
