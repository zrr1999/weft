"""Drive the PR checks against a real diff, with a stand-in for the macOS app."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNNER = ROOT / "scripts/pr-scenarios.py"


class PRScenarios(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.scenarios = self.root / "Tests/Scenarios"
        self.scenarios.mkdir(parents=True)
        self.source = "Sources/Weft/App/AppDelegate.swift"
        (self.root / self.source).parent.mkdir(parents=True)
        (self.root / self.source).write_text("func key() {}\n")
        for name in ("shortcut-priority", "retired", "unrelated", "old-name"):
            self.scenario(name)
        (self.root / "scripts").mkdir()
        for name, body in (("virtual-display", """
            mkdir -p build
            sleep 20 >/dev/null 2>&1 &
            echo $! > build/vdisplay.pid
        """), ("scenario", """
            test "$WEFT_SCENARIO_SCREEN/$WEFT_SNAPSHOTS/$WEFT_SNAPSHOT_RECORD" = 1/strict/0
            echo "$1" >> started
            case "$1" in
                skip) echo "skip: skipped (requires walltime)" ;;
                broken) echo "broken: FAILED"; exit 1 ;;
                empty) exit 0 ;;
                partial) echo "partial-light: passed" ;;
                cases) echo "cases-light: passed"; echo "cases-dark: passed" ;;
                *) echo "$1: passed" ;;
            esac
        """)):
            path = self.root / "scripts" / (name + ".sh")
            path.write_text("#!/bin/bash\nset -eu\n" + body)
            path.chmod(0o755)
        self.git("init", "-q")
        self.commit()
        self.base = self.git("rev-parse", "HEAD").strip()

    def scenario(self, name, prefix=""):
        (self.scenarios / (name + ".scenario")).write_text(prefix + "expect-log loaded\n")

    def git(self, *args):
        return subprocess.check_output(["git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                                        "-c", "commit.gpgSign=false", *args], cwd=self.root, text=True)

    def commit(self):
        self.git("add", ".")
        self.git("commit", "-qm", "fixture")

    def check(self, *args):
        return subprocess.run([sys.executable, "-I", RUNNER, *args], cwd=self.root, text=True,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def test_changed_new_and_renamed_scenarios_run_once_across_commits(self):
        self.scenario("shortcut-priority", "# covers: " + self.source + "\n")
        (self.scenarios / "retired.scenario").unlink()
        (self.scenarios / "old-name.scenario").rename(self.scenarios / "renamed.scenario")
        self.commit()
        self.scenario("cases", "cases light dark\n")
        (self.root / self.source).write_text("func sendKey() {}\n")
        self.commit()
        result = self.check("--base", self.base)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertCountEqual((self.root / "started").read_text().splitlines(),
                              ["shortcut-priority", "renamed", "cases"])

    def test_unmeasured_source_needs_a_specific_assertion_and_runs_it_on_later_edits(self):
        self.assertNotEqual(self.check("--require", self.source).returncode, 0)
        mapping = "# covers: " + self.source + "\n"
        (self.scenarios / "keys.scenario").write_text(mapping + "wait 1\n")
        self.assertNotEqual(self.check("--require", self.source).returncode, 0)
        self.scenario("keys", mapping)
        self.assertEqual(self.check("--require", self.source).returncode, 0)
        self.commit()
        (self.root / self.source).write_text("func resend() {}\n")
        result = self.check("--base", "HEAD")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual((self.root / "started").read_text(), "keys\n")

    def test_failure_skip_and_missing_result_all_block_and_other_scenarios_still_run(self):
        for name in ("broken", "empty", "skip", "works"):
            self.scenario(name)
        self.scenario("partial", "cases light dark\n")
        self.commit()
        result = self.check("--base", self.base)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("broken, empty, partial, skip", result.stdout)
        self.assertIn("works: passed", result.stdout)

    def test_no_changes_do_not_need_a_display_and_an_unknown_base_fails(self):
        (self.root / "scripts/virtual-display.sh").unlink()
        self.assertEqual(self.check("--base", self.base).returncode, 0)
        self.assertNotEqual(self.check("--base", "not-a-ref").returncode, 0)

    def test_a_file_cannot_select_a_scenario_group(self):
        self.scenario("all")
        self.commit()
        result = self.check("--base", self.base)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("reserved scenario group", result.stdout)
        self.assertFalse((self.root / "started").exists())


if __name__ == "__main__":
    unittest.main()
