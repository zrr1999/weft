#!/usr/bin/env python3
"""Check harness registration, sanitizer coverage and GitHub workflow names."""
import importlib.util
import io
from pathlib import Path
import re
import shlex
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = ROOT / ".github/workflows"
spec = importlib.util.spec_from_file_location("coverage", ROOT / "scripts/coverage.py")
coverage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coverage)


def looped():
    """What coverage.py and the sanitizer job run as harnesses, relative to the repo."""
    found = {str(p.relative_to(ROOT)) for d in ("scripts", "Tests") for p in (ROOT / d).glob("test-*.sh")}
    return sorted(found - coverage.NOT_HARNESSES)


def suites():
    """Every argument of every `suite "name" cmd ...` line in scripts/test.sh."""
    args = set()
    for line in (ROOT / "scripts/test.sh").read_text().splitlines():
        if re.match(r'\s*suite\s+"', line):
            args.update(shlex.split(line)[2:])
    return args


class HarnessTests(unittest.TestCase):
    def test_scenario_only_change_names_the_journey_without_claiming_line_coverage(self):
        view = str(ROOT / "Sources/Weft/UI/Windows/LittleFindBar.swift")
        with patch.object(coverage, "all_coverage", return_value=({}, {})), \
                patch.object(coverage, "changed_lines", return_value={view: {1}}), \
                patch.dict(coverage.os.environ, GITHUB_STEP_SUMMARY=""), \
                patch("sys.stdout", new_callable=io.StringIO) as output:
            self.assertEqual(coverage.main(), 0, output.getvalue())
            self.assertIn("LittleFindBar.swift: little-window-find", output.getvalue())
            self.assertNotIn("100.0 %", output.getvalue())

    def test_full_measured_coverage_does_not_hide_an_untested_app_file(self):
        policy = str(ROOT / "Packages/WeftCore/Sources/WeftCore/ShortcutPriority.swift")
        view = str(ROOT / "Sources/Weft/App/UncoveredView.swift")
        lines = {policy: {1: 1}}
        with patch.object(coverage, "all_coverage", return_value=({view: {}}, lines)), \
                patch.object(coverage, "changed_lines", return_value={policy: {1}, view: {1}}), \
                patch.dict(coverage.os.environ, GITHUB_STEP_SUMMARY=""), \
                patch("sys.stdout", new_callable=io.StringIO) as output:
            self.assertEqual(coverage.main(), 1, output.getvalue())
            self.assertIn("UncoveredView.swift", output.getvalue())
            self.assertIn("1 of 1 ran", output.getvalue())

    def test_update_harnesses_start_with_the_shared_sparkle_framework_installed(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            scripts = root / "scripts"
            scripts.mkdir()
            (scripts / "harness-weftcore.sh").touch()
            (scripts / "fetch-sparkle.sh").write_text("mkdir -p vendor/sparkle && touch vendor/sparkle/VERSION\n")
            for harness in ("test-update-channels.sh", "test-update-signature.sh"):
                (scripts / harness).write_text("test -f vendor/sparkle/VERSION\n")
            failures = []
            with patch.object(coverage, "ROOT", temp), patch.object(coverage, "JOBS", 2):
                coverage.all_coverage(root / "work", failures)
            self.assertEqual(failures, [])

    def test_every_looped_script_is_a_suite_in_test_sh(self):
        missing = [s for s in looped() if s not in suites()]
        self.assertEqual(missing, [], "\n".join(
            f"{s}: coverage.py and the sanitizer job run it as a harness, but scripts/test.sh doesn't. "
            "Wire it into scripts/test.sh with a `suite` line, or rename it if it isn't a test." for s in missing))

    def test_coverage_pys_ordering_lists_name_only_harnesses(self):
        stale = [s for s in coverage.SERIAL + coverage.FIRST if s.endswith(".sh") and s not in looped()]
        self.assertEqual(stale, [], "scripts/coverage.py's SERIAL or FIRST names scripts it doesn't run as harnesses")


class WorkflowTests(unittest.TestCase):
    def test_filenames_match_the_names_in_actions(self):
        for path in sorted(WORKFLOWS.iterdir()):
            if path.suffix not in {".yml", ".yaml"}:
                continue
            with self.subTest(workflow=path.name):
                name = re.search(r"^name:[ \t]+([^#\n]+)", path.read_text(), re.MULTILINE)
                self.assertIsNotNone(name, "missing top-level workflow name")
                expected = "-".join(re.findall(r"[a-z0-9]+", name[1].lower()))
                self.assertEqual(path.stem, expected)

    def test_sanitizers_skip_the_same_scripts_as_coverage(self):
        workflow = WORKFLOWS / "ce-browser-regression.yml"
        skip = re.search(r'case "\$t" in (\S+)\) continue', workflow.read_text())
        self.assertIsNotNone(skip, f"{workflow.name}: missing sanitizer harness skip list")
        self.assertEqual(set(skip.group(1).split("|")), coverage.NOT_HARNESSES,
                         f"{workflow.name} and scripts/coverage.py skip different harnesses")


if __name__ == "__main__":
    unittest.main()
