"""Check benchmark entry points and startup fixtures without running a browser."""
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

startup = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/perf/startup.py"))


class BrowserBenchmark(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.profile = Path(scratch.name) / "profile"

    def test_walltime_entries_skip_before_launch_or_overwriting_results(self):
        root = self.profile.parent
        missing_app = root / "absent.app"
        output = root / "results"
        output.mkdir()
        marker = output / "previous-run"
        marker.touch()
        env = dict(os.environ, WEFT_APP=str(missing_app), WEFT_SCENARIO_SCREEN="1",
                   MODES="idle latency launch", XBENCH_DIR=str(root), XBENCH_OUT=str(output),
                   XBENCH_WEFT_APP=str(missing_app), GITHUB_STEP_SUMMARY=str(root / "summary"))
        commands = [
            ["scripts/scenario.sh", "tab-switch-first-frame"],
            ["scripts/test-perf.sh", "--observer-budget"],
            ["scripts/perf/bench.sh", missing_app, output],
            ["scripts/perf/rounds.sh", output, "1", f"weft={missing_app}"],
            ["scripts/perf/journeys.sh", missing_app, output, self.profile],
            ["scripts/perf/xbench/rounds.sh", "weft"],
            ["scripts/perf/xbench/speedometer.sh", "weft"],
        ]
        for mode in ("session", "smoke", "speedometer", "probe", "warm"):
            commands.append([sys.executable, "scripts/perf/xbench/xbench.py", mode, "weft", output])
        for command in commands:
            with self.subTest(command=command):
                run = subprocess.run(command, cwd=startup["ROOT"], env=env, capture_output=True, text=True, timeout=10)
                self.assertEqual(run.returncode, 0, run.stderr)
                self.assertIn("skipped (requires walltime", run.stdout)
                self.assertEqual(list(output.iterdir()), [marker])

    def test_seed_pins_the_toolbar_instead_of_reading_arc_preferences(self):
        startup["seed_profile"](self.profile, 1, 8080)
        settings = json.loads((self.profile / "settings.json").read_text())
        self.assertTrue(settings["toolbarDefaultMigrated"])
        self.assertFalse(settings["showToolbar"])

    def test_first_paint_can_precede_the_command_reader(self):
        self.profile.mkdir()
        commands = self.profile / "commands"
        commands.write_text("ignored by the next watcher\n")
        log = self.profile / "weft.log"
        log.write_text("pid 123 reads commands from WEFT_COMMAND_FILE\n")

        def install_reader(_):
            self.assertNotIn("quit", commands.read_text())
            commands.write_text("")
            log.write_text("pid 456 reads commands from WEFT_COMMAND_FILE\n")

        with patch("time.sleep", install_reader):
            startup["request_quit"](self.profile, 456, deadline=time.monotonic() + 1)
        self.assertEqual(commands.read_text(), "weft://debug?quit=1\n")


if __name__ == "__main__":
    unittest.main()
