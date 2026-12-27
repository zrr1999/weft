import io
import json
import os
import runpy
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from socketserver import BaseServer
from unittest.mock import patch


class IOSScriptTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        scripts = self.root / "scripts"
        scripts.mkdir()
        (scripts / "ios.sh").symlink_to(Path(__file__).resolve().parents[2] / "scripts/ios.sh")
        runtime = {"identifier": "test", "platform": "iOS", "buildversion": "1", "isAvailable": True}
        device = {"name": "Weft iPhone 17", "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17",
                  "isAvailable": True, "udid": "test-device"}
        (self.root / "simulators.json").write_text(json.dumps({"runtimes": [runtime], "devices": {"test": [device]}}))
        for name, body in {
            "xcrun": 'case "$2" in list) cat simulators.json;; boot|bootstatus) exit 0;; *) exit 1;; esac',
            "openssl": "exit 63",
            "xcodebuild": 'printf "%s\\n" "$@" > xcodebuild.args\necho "${DIAGNOSTIC:-** TEST SUCCEEDED **}"\nexit "${BUILD_STATUS:-0}"',
        }.items():
            program = scripts / name
            program.write_text("#!/bin/sh\n" + body + "\n")
            program.chmod(0o755)
        self.env = {**os.environ, "PATH": str(scripts) + os.pathsep + os.environ["PATH"], "WEFT_IOS_SIM": "Weft iPhone 17"}

    def ios(self, *args, **env):
        return subprocess.run([self.root / "scripts/ios.sh", *args], env={**self.env, **env},
                              capture_output=True, text=True)

    def test_failed_build_cannot_reuse_an_old_app(self):
        (self.root / "build/ios/Build/Products/Debug-iphonesimulator/weft.app").mkdir(parents=True)
        run = self.ios("build", BUILD_STATUS="65", DIAGNOSTIC="warning: Missing input")
        self.assertEqual(run.returncode, 65, run)
        self.assertIn("warning: Missing input", run.stdout)

    def test_offline_selection_reaches_xctest_without_starting_fixtures(self):
        selectors = ["WeftUITests/OnboardingTests/testSimplifiedChineseOnboarding",
                     "WeftUITests/SettingsTests/testSimplifiedChineseSettingsAndWebsiteTitle"]
        run = self.ios("test", "--no-fixtures", *selectors)
        self.assertEqual(run.returncode, 0, run.stderr)
        args = (self.root / "xcodebuild.args").read_text().splitlines()
        self.assertEqual([a for a in args if a.startswith("-only-testing:")],
                         ["-only-testing:" + name for name in selectors])
        self.assertEqual(args[-1], "test")


class PopupServerTests(unittest.TestCase):
    @patch.object(BaseServer, "serve_forever", lambda server: server.server_close())
    def test_both_fixture_urls_are_announced_without_reverse_dns(self):
        script = Path(__file__).with_name("popup_server.py")
        with tempfile.TemporaryDirectory() as directory:
            key = Path(directory) / "key.pem"
            cert = Path(directory) / "cert.pem"
            subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                            "-subj", "/CN=localhost", "-keyout", key, "-out", cert],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            args = [str(script), "--port", "0", "--tls-port", "0", "--tls-key", str(key), "--tls-cert", str(cert)]
            output = io.StringIO()
            with patch.object(sys, "argv", args), redirect_stdout(output), \
                    patch("socket.getfqdn", side_effect=AssertionError("loopback startup queried DNS")):
                runpy.run_path(str(script), run_name="__main__")
        tls, http = output.getvalue().splitlines()
        self.assertRegex(tls, r"^Untrusted fixtures: https://127\.0\.0\.1:[1-9]\d*/untrusted$")
        self.assertRegex(http, r"^Popup fixtures: http://127\.0\.0\.1:[1-9]\d*/source$")


if __name__ == "__main__":
    unittest.main()
