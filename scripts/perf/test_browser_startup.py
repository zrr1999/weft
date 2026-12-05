"""CodSpeed wall time from starting a release build to the restored tab's first paint."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

import pytest


PERF = Path(__file__).resolve().parent
ROOT = PERF.parents[1]


def seed_profile(folder, tab_count, port):
    sidebar = json.loads((ROOT / "Tests/Fixtures/LongSidebarProfile/sidebar.json").read_text())
    tabs = [item for item in sidebar["items"] if "tab" in item["data"]][:tab_count]
    assert len(tabs) == tab_count
    ids = {tab["id"] for tab in tabs}
    sidebar["items"] = [item for item in sidebar["items"] if "tab" not in item["data"] or item["id"] in ids]
    for item in sidebar["items"]:
        item["children"] = [child for child in item["children"] if child in ids]
    for tab in tabs:
        url = f"http://127.0.0.1:{port}/bench.html?n={tab['id']}"
        tab["data"]["tab"]["_0"].update(url=url, savedURL=url, faviconKey="127.0.0.1")
    space = sidebar["spaceOrder"][0]
    selected = tabs[0]["id"]
    window = {"id": "F0000000-0000-0000-0000-000000000001", "focusedSpaceID": space,
              "selectedTabPerSpace": [space, selected]}
    folder.mkdir()
    (folder / "sidebar.json").write_text(json.dumps(sidebar))
    (folder / "windows.json").write_text(json.dumps({"windows": [window]}))
    (folder / "settings.json").write_text(json.dumps({
        "hasSeenImportPrompt": True, "autoArchiveEnabled": False, "warnBeforeQuitting": False,
        "disabledDefaultDeveloperHosts": ["127.0.0.1"],
    }))
    return selected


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
                    while time.monotonic() < deadline and browser.poll() is None:
                        for event in map(json.loads, events):
                            if event["kind"] == "fcp" and event["n"] == selected:
                                return
                        time.sleep(0.005)
                    pytest.fail(f"No first paint from the restored tab (browser exit {browser.poll()})")

                def close():
                    with commands.open("a") as stream:
                        stream.write("weft://debug?quit=1\n")
                    assert browser.wait(timeout=15) == 0
                    shutil.rmtree(profile)

                benchmark.pedantic(launch, setup=prepare, teardown=close, rounds=5, iterations=1, warmup_rounds=1)
            finally:
                if browser is not None and browser.poll() is None:
                    browser.kill()
                    browser.wait()
                server.terminate()
