"""Check startup benchmark setup and teardown without running the browser."""
import json
from pathlib import Path
import runpy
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
