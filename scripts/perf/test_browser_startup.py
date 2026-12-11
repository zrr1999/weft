"""Launch to first paint includes waiting for the restored tab to render."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

import pytest

from startup import PERF, ROOT, request_quit, seed_profile


@pytest.mark.skip(reason="Startup to first contentful paint requires walltime for I/O and rendering.")
@pytest.mark.parametrize("tab_count", [1, 300], ids=["one-tab", "300-tabs"])
def test_launch_to_restored_tab_first_paint(benchmark, tab_count):
    app = Path(os.environ.get("WEFT_APP", ROOT / "build/weft.app")).resolve()
    executable = app / "Contents/MacOS/Weft"
    with tempfile.TemporaryDirectory(prefix="weft-codspeed-") as scratch:
        root = Path(scratch)
        seed, profile = root / "seed", root / "profile"
        commands = profile / "commands"
        marks = root / "marks.jsonl"
        marks.touch()
        with subprocess.Popen([sys.executable, "-I", "-u", PERF / "server.py", PERF / "pages", "0", marks],
                              stdout=subprocess.PIPE, text=True) as server, marks.open() as events:
            browser = None
            try:
                port = int(server.stdout.readline())
                selected = seed_profile(seed, tab_count, port)

                def prepare():
                    shutil.copytree(seed, profile)
                    events.seek(0, os.SEEK_END)

                def launch():
                    nonlocal browser
                    browser = subprocess.Popen(
                        [executable, "-ApplePersistenceIgnoreState", "YES",
                         "--disable-backgrounding-occluded-windows"],
                        env=dict(os.environ, WEFT_DATA_DIR=str(profile), WEFT_COMMAND_FILE=str(commands),
                                 WEFT_TEST_BACKGROUND="1"),
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    )
                    deadline = time.monotonic() + 30
                    marks_seen = 0
                    while time.monotonic() < deadline and browser.poll() is None:
                        for event in map(json.loads, events):
                            marks_seen += 1
                            if event["kind"] == "fcp" and event["n"] == selected:
                                return
                        time.sleep(0.005)
                    pytest.fail(f"No first paint for the restored tab ({marks_seen} marks, "
                                f"browser {browser.pid} exit {browser.poll()}, server exit {server.poll()})")

                def close():
                    deadline = time.monotonic() + 15
                    request_quit(profile, browser.pid, deadline)
                    assert browser.wait(timeout=max(0, deadline - time.monotonic())) == 0
                    shutil.rmtree(profile)

                benchmark.pedantic(launch, setup=prepare, teardown=close, rounds=5, iterations=1, warmup_rounds=1)
            finally:
                if browser is not None and browser.poll() is None:
                    browser.kill()
                    browser.wait()
                server.terminate()
