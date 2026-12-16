"""Only the nonfatal IconServices report observed while uninstalling an extension is informational."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CLASSIFIER = Path(__file__).resolve().parents[1] / "scripts" / "iconservices-diagnostic.py"


class ScenarioDiagnostics(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "ExcUserFault_Weft-example.ips"
        self.metadata = {"is_simulated": 1, "bug_type": "309"}
        self.report = {
            "procName": "Weft", "isSimulated": 1,
            "os_fault": {"subsystem": "com.apple.iconservices"},
            "exception": {"type": "EXC_GUARD", "subtype": "GUARD_TYPE_USER"},
            "termination": {"namespace": "LIBSYSTEM", "indicator": "Application Triggered Fault"},
            "faultingThread": 0,
            "threads": [{"frames": [
                {"symbol": "-[ISMutableIcns(ImageCoding) addCGImage:scale:error:]"},
                {"symbol": "-[NSWorkspace setIcon:forFile:options:]"},
                {"symbol": "ChromeMain"},
            ]}],
        }

    def informational(self, executable="Weft", **changes):
        self.path.write_text(json.dumps(self.metadata) + "\n" + json.dumps({**self.report, **changes}))
        return subprocess.run([sys.executable, "-I", CLASSIFIER, self.path, executable]).returncode == 0

    def test_simulated_extension_icon_fault(self):
        self.assertTrue(self.informational())
        self.assertEqual(subprocess.run([sys.executable, "-I", CLASSIFIER, self.path]).returncode, 0)

    def test_engine_diagnostic_matches_only_the_isolated_build_that_ran(self):
        self.path = self.path.with_name("ExcUserFault_WeftEngine-example.ips")
        bundle = "com.zrr1999.weft.engine"
        self.metadata["bundleID"] = bundle
        self.report.update(procName="WeftEngine", bundleInfo={"CFBundleIdentifier": bundle})
        self.assertTrue(self.informational("WeftEngine"))
        self.assertFalse(self.informational("Weft"))
        self.assertFalse(self.informational("WeftEngine", isSimulated=0))
        self.assertFalse(self.informational("WeftEngine", procName="Weft"))
        self.assertFalse(self.informational("WeftEngine", bundleInfo={"CFBundleIdentifier": "other"}))
        self.metadata["bundleID"] = "other"
        self.assertFalse(self.informational("WeftEngine"))

    def test_an_unrelated_executable_cannot_opt_in(self):
        self.path = self.path.with_name("ExcUserFault_Other-example.ips")
        self.assertFalse(self.informational("Other", procName="Other"))

    def test_crashes_and_unrelated_faults_still_fail(self):
        for change in [
            {"isSimulated": 0}, {"procName": "Weft Helper"}, {"exception": {"type": "EXC_BAD_ACCESS"}},
            {"termination": {"namespace": "SIGNAL"}}, {"os_fault": {"subsystem": "com.apple.other"}},
            {"faultingThread": 1}, {"threads": [{"frames": [{"symbol": "ChromeMain"}]}]},
            {"threads": None}, {"exception": None},
        ]:
            with self.subTest(change=change):
                self.assertFalse(self.informational(**change))
        self.metadata.clear()
        self.assertFalse(self.informational())

    def test_incomplete_report_still_fails(self):
        self.path.write_text('{"is_simulated":1}\n{"isSimulated":')
        self.assertNotEqual(subprocess.run([sys.executable, "-I", CLASSIFIER, self.path]).returncode, 0)


if __name__ == "__main__":
    unittest.main()
