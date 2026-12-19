#!/usr/bin/env python3
"""Check the supported build target and installer before they touch a real installation."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class MacArchitectureTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.command("uname", 'case "$1" in -s) echo Darwin ;; -m) echo "$MACHINE" ;; esac')
        self.command("sysctl", 'test "$*" = "-n hw.optional.arm64" && echo "$ARM_HARDWARE"')
        self.command("sw_vers", "echo 14.0")
        self.command("curl", 'printf "%s\\n" "$@" > "$REQUEST"; exit 22')
        self.env = {
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "MACHINE": "arm64",
            "ARM_HARDWARE": "1",
            "REQUEST": str(self.root / "request"),
            "WEFT_INSTALL_DIR": str(self.root / "Applications"),
            "HOME": str(self.root),
        }

    def command(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    def script(self, name, **variables):
        return subprocess.run([str(ROOT / "scripts" / name)], env=self.env | variables,
                              capture_output=True, text=True)

    def test_browser_bundles_register_the_weft_schemes(self):
        for path, expected in (("resources/Info.plist", {"http", "https", "weft", "weft-boost"}),
                               ("iOS/Support/Info.plist", {"http", "https", "weft"})):
            with self.subTest(path=path):
                info = plistlib.loads((ROOT / path).read_bytes())
                schemes = {scheme for entry in info["CFBundleURLTypes"] for scheme in entry["CFBundleURLSchemes"]}
                self.assertEqual(schemes, expected)
        mac = plistlib.loads((ROOT / "resources/Info.plist").read_bytes())
        self.assertEqual(mac["CFBundleIdentifier"], "com.zrr1999.weft")
        self.assertEqual(mac["CFBundleExecutable"], "Weft")

    def test_build_requires_a_native_arm64_host_and_target(self):
        self.assertEqual(self.script("require-arm64.sh").returncode, 0)
        for overrides in ({"MACHINE": "x86_64"}, {"WEFT_ARCH": "x86_64"}, {"WEFT_ARCHS": "arm64 x86_64"},
                          {"ENGINE_CPU": "x64"}):
            with self.subTest(overrides=overrides):
                self.assertNotEqual(self.script("require-arm64.sh", **overrides).returncode, 0)

    def test_retired_backend_cannot_select_a_different_framework(self):
        result = self.script("require-arm64.sh", WEFT_ENGINE="cef")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("WEFT_ENGINE", result.stderr)

    @unittest.skipUnless(sys.platform == "darwin", "requires SwiftPM")
    def test_package_never_switches_to_a_leftover_cra_framework(self):
        for name in ("Cra Framework", "Weft Framework"):
            with self.subTest(name=name):
                folder = self.root / name.split()[0]
                (folder / (name + ".framework")).mkdir(parents=True)
                env = dict(os.environ, WEFT_ENGINE_FRAMEWORKS=str(folder), WEFT_ENGINE="cef")
                manifest = subprocess.check_output(["swift", "package", "dump-package"], cwd=ROOT, env=env)
                targets = {t["name"]: t for t in json.loads(manifest)["targets"]}
                self.assertNotIn("WeftHelper", targets)
                self.assertEqual(targets["WeftCEF"]["sources"], ["ChromiumEngine.m"])
                settings = json.dumps(targets["WeftCEF"]["settings"])
                self.assertIn("Weft Framework", settings)
                self.assertNotIn("Cra Framework", settings)

    @unittest.skipUnless(sys.platform == "darwin", "requires the Swift importer and AppKit")
    def test_browser_callbacks_can_update_main_actor_state_on_both_engines(self):
        source = """
        import WeftCEF

        @MainActor
        func request(_ page: WeftBrowser, update: @escaping @MainActor () -> Void) {
            page.evaluate(inIsolatedWorld: "test", params: "{}") { _, _ in update() }
            page.evaluate(inIsolatedWorld: "test", params: "{}", ifCurrent: { true }) { _, _ in update() }
            page.sendDevToolsMethod("Page.enable", params: "{}") { _, _ in update() }
            WeftCEFRuntime.fetchURL("test", headers: nil, profilePath: nil) { _, _, _, _ in update() }
            WeftCEFRuntime.fetchPluginURL("test", headers: nil, profilePath: nil) { _, _, _, _ in update() }
        }
        """
        for flags in ([], ["-Xcc", "-DWEFT_UPSTREAM_ENGINE"]):
            with self.subTest(flags=flags):
                # Swift can still emit isolation warnings for imported Objective-C blocks with -warnings-as-errors.
                command = ["xcrun", "swiftc", "-swift-version", "6", "-typecheck", "-I", "Sources/WeftCEF/include",
                           "-module-cache-path", self.root / "Modules"]
                result = subprocess.run([*command, *flags, "-"], input=source, text=True, cwd=ROOT, capture_output=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertNotIn("warning:", result.stderr)

    def test_intel_install_stops_before_a_download_or_directory_change(self):
        result = self.script("install.sh", MACHINE="x86_64", ARM_HARDWARE="0")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Apple silicon", result.stderr)
        self.assertFalse(Path(self.env["REQUEST"]).exists())
        self.assertFalse(Path(self.env["WEFT_INSTALL_DIR"]).exists())

    def test_installer_keeps_the_installed_app_when_the_archive_has_the_wrong_architecture(self):
        self.command("curl", "exit 0")
        self.command("ditto", 'mkdir -p "$4/weft.app"')
        self.command("lipo", 'echo "$BUNDLE_ARCHS"')
        installed = Path(self.env["WEFT_INSTALL_DIR"]) / "weft.app"
        installed.mkdir(parents=True)
        marker = installed / "existing-copy"
        marker.touch()
        for archs in ("x86_64", "x86_64 arm64"):
            with self.subTest(archs=archs):
                result = self.script("install.sh", BUNDLE_ARCHS=archs)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("arm64 weft build", result.stderr)
                self.assertTrue(marker.exists())

    def test_native_and_translated_shells_request_the_same_arm64_archive(self):
        for machine in ("arm64", "x86_64"):
            with self.subTest(machine=machine):
                request = Path(self.env["REQUEST"])
                request.unlink(missing_ok=True)
                result = self.script("install.sh", MACHINE=machine)
                self.assertIn("download failed", result.stderr)
                self.assertEqual(request.read_text().splitlines()[-1],
                                 "https://github.com/zrr1999/weft/releases/latest/download/weft.zip")

    @unittest.skipUnless(sys.platform == "darwin", "requires the macOS Mach-O tools")
    def test_native_app_rejects_intel_code_in_embedded_helpers(self):
        app = self.root / "weft.app"
        contents = app / "Contents"
        main = contents / "MacOS/weft"
        main.parent.mkdir(parents=True)
        (contents / "Info.plist").write_bytes(plistlib.dumps({"CFBundleExecutable": main.name}))
        helper = contents / "Frameworks/Update Helper.app/Contents/MacOS/Helper"
        helper.parent.mkdir(parents=True)
        intel = self.root / "intel"
        for arch, output in (("arm64", main), ("x86_64", intel)):
            subprocess.run(["xcrun", "clang", "-arch", arch, "-x", "c", "-", "-o", output],
                           input=b"int main(void) { return 0; }", check=True)
        checker = [ROOT / "scripts/check-app-arch.sh", app]
        shutil.copy2(main, helper)
        subprocess.run(checker, check=True)
        shutil.copy2(intel, helper)
        for kind in ("Intel", "universal"):
            with self.subTest(kind=kind):
                if kind == "universal":
                    subprocess.run(["lipo", "-create", main, intel, "-output", helper], check=True)
                result = subprocess.run(checker, capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(str(helper), result.stderr)


if __name__ == "__main__":
    unittest.main()
