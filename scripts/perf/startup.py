"""The disposable browser profile and shutdown protocol used outside the timed interval."""
import json
from pathlib import Path
import time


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
        url = f"http://127.0.0.1:{port}/bench.html?paint&n={tab['id']}"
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
        "toolbarDefaultMigrated": True, "showToolbar": False,
        "disabledDefaultDeveloperHosts": ["127.0.0.1"],
    }))
    return selected


def request_quit(profile, pid, deadline):
    # AppDelegate starts reading at EOF. A quit written before the watcher is installed is lost.
    log = profile / "weft.log"
    marker = f"pid {pid} reads commands from WEFT_COMMAND_FILE"
    while not log.exists() or marker not in log.read_text(errors="replace"):
        if time.monotonic() >= deadline:
            raise TimeoutError(f"Browser {pid} did not start its command reader after first paint")
        time.sleep(0.02)
    with (profile / "commands").open("a") as stream:
        stream.write("weft://debug?quit=1\n")
