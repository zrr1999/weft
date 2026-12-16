"""Run changed macOS scenarios and the journeys covering changed production files."""
import argparse
from contextlib import suppress
import os
from pathlib import Path
import re
import signal
import subprocess
import sys

SCENARIOS = Path("Tests/Scenarios")


def by_source():
    """Keep each association next to the behaviour it checks, including on later PRs."""
    tests = {}
    for path in SCENARIOS.glob("*.scenario"):
        text = path.read_text()
        for source in re.findall(r"^# covers: (.+)$", text, re.M):
            source = source.strip()
            if not Path(source).is_file():
                sys.exit(f"{path}: unknown source file {source}")
            if not re.search(r"^(expect-log|reject-log|expect-download-size|snapshot) ", text, re.M):
                sys.exit(f"{path}: # covers: needs a behaviour assertion")
            tests.setdefault(source, set()).add(path)
    return tests


def changed(base, tests):
    # Use the checked-out merge result. A rename needs to run under its new name.
    start = subprocess.check_output(["git", "merge-base", base, "HEAD"], text=True).strip()
    diff = subprocess.check_output(["git", "diff", "--no-renames", "--name-only", "-z",
                                    "--diff-filter=ACMRT", start, "--"], text=True)
    selected = set()
    for name in diff.split("\0"):
        path = Path(name)
        if SCENARIOS in path.parents and path.suffix == ".scenario":
            selected.add(path)
        selected.update(tests.get(name, ()))
    return sorted(selected)


def run(paths):
    if not paths:
        print("No changed or associated scenarios")
        return
    for path in paths:
        if path.parent != SCENARIOS or not re.fullmatch(r"\w[\w.-]*", path.stem) or path.is_symlink():
            sys.exit(f"{path}: expected a standalone scenario in {SCENARIOS}")
        if path.stem in ("all", "web-features", "snapshots"):
            sys.exit(f"{path}: reserved scenario group name")
    if subprocess.run(["scripts/virtual-display.sh"]).returncode:
        sys.exit("Could not start the test display")
    display = int(Path("build/vdisplay.pid").read_text())
    try:
        run_on_display(paths)
    finally:
        with suppress(ProcessLookupError):
            os.kill(display, signal.SIGTERM)


def run_on_display(paths):
    env = dict(os.environ, WEFT_TEST_SCREEN="Weft Test Display", WEFT_SCENARIO_SCREEN="1",
               WEFT_BUDGETS="report", WEFT_SNAPSHOTS="strict", WEFT_SNAPSHOT_RECORD="0")
    failed = []
    for path in paths:
        name = path.stem
        print(f"Running {name}", flush=True)
        result = subprocess.run(["scripts/scenario.sh", name], env=env, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True)
        print(result.stdout, end="", flush=True)
        # A skipped scenario exits zero. Cases report one result per value.
        cases = re.search(r"^cases (.+)$", path.read_text(), re.M)
        names = [f"{name}-{case}" for case in cases[1].split()] if cases else [name]
        expected = {f"{case}: passed" for case in names}
        if result.returncode or not expected or not expected.issubset(result.stdout.splitlines()):
            failed.append(name)
    if failed:
        sys.exit("Scenarios failed or did not run: " + ", ".join(failed))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--base", help="run scenarios for changes since this revision")
    mode.add_argument("--require", nargs="+", help="check scenario coverage of these unmeasured paths")
    args = parser.parse_args()
    tests = by_source()
    if args.require:
        for source in args.require:
            if source not in tests:
                print(f"{source}: no scenario. Add a harness or '# covers: {source}' to a scenario that tests it.")
            else:
                print(f"{source}: " + ", ".join(sorted(path.stem for path in tests[source])))
        sys.exit(bool(set(args.require) - tests.keys()))
    run(changed(args.base, tests))
