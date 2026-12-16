#!/usr/bin/env python3
"""Real-app MCP regression suite. Uses only a temporary profile and local HTTP fixture."""
import argparse
import http.server
import json
from pathlib import Path
import select
import socket
import subprocess
import sys
import threading
import time
from urllib.parse import quote

if sys.flags.isolated:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
from mcp_fixture import Browser, MCPClient, eventually, evaluate, tabs, value

parser = argparse.ArgumentParser()
parser.add_argument("--app", default="build/WeftDev.app")
parser.add_argument("--pause-before-input", action="store_true", help="Wait for a start-input file after focusing the test window.")
parser.add_argument("--hold", action="store_true", help="Keep the isolated instance for a real MCP client; Ctrl-C cleans up.")
options = parser.parse_args()
browser = Browser(options.app)
folder = browser.folder
profile = browser.profile
executable = browser.executable
socket_path = browser.socket_path
checks = []
seen_paths = set()

def check(name, condition):
    assert condition, name
    checks.append(name)
    print("PASS " + name, flush=True)

class Fixture(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        seen_paths.add(self.path)
        if self.path == "/slow-navigation": time.sleep(.5)
        page = (Path(__file__).parent / "Fixtures/MCP/index.html").read_text()
        if self.path == "/transfers":
            page = (Path(__file__).parent / "Fixtures/MCP/transfers.html").read_text()
        if self.path == "/secret":
            page = "<title>Private MCP fixture</title><h1>Private content</h1>"
        if self.path == "/download/sample.txt":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Disposition", 'attachment; filename="sample.txt"')
            self.end_headers()
            self.wfile.write(b"Weft playground: a local synthetic download.\n")
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write(page.encode())
    def log_message(self, *args):
        pass

http = browser.serve(Fixture)
url = "http://127.0.0.1:" + str(http.server_port)

try:
    browser.launch(False)
    check("disabled server has no socket", not socket_path.exists())
    unavailable = subprocess.run([str(executable), "--mcp", str(socket_path)], input=b"", capture_output=True, timeout=5)
    check("disabled bridge fails without stdout", unavailable.returncode != 0 and not unavailable.stdout)
    browser.quit()
    browser.launch()
    client = MCPClient(browser)
    check("33 tools advertised (history off)", len(client.call("tools/list")["result"]["tools"]) == 33)
    check("socket mode 0600", socket_path.stat().st_mode & 0o777 == 0o600)
    browser.command("weft://open?url=" + quote(url + "/regression", safe=""))
    tab = eventually(lambda: next((t["id"] for t in tabs(client) if t["url"] == url + "/regression"), None))
    eventually(lambda: "/regression" in seen_paths)
    def read_page():
        result = client.tool("page_read", {"tabId": tab})
        if result["result"].get("isError"):
            return ""
        return value(result)["text"]
    eventually(lambda: "MCP integration" in read_page())
    check("read existing page", True)
    piped = [
      {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"eof","version":"1"}}},
      {"jsonrpc":"2.0","method":"notifications/initialized"},
      {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"page_read","arguments":{"tabId":tab}}}
    ]
    eof = subprocess.run([str(executable), "--mcp", str(socket_path)], input=b"".join(json.dumps(r).encode()+b"\n" for r in piped), capture_output=True, timeout=20)
    eof_responses = [json.loads(line) for line in eof.stdout.splitlines()]
    check("page read drains successfully after stdin EOF", any(r.get("id") == 2 and not r.get("result", {}).get("isError", True) for r in eof_responses))
    if options.pause_before_input:
        print("INPUT_READY " + str(folder / "start-input"), flush=True)
        eventually(lambda: (folder / "start-input").exists(), timeout=180)
    def input_tool(name, selector, **args):
        return client.tool(name, dict(tabId=tab, selector=selector, **args))
    # Activate through the public MCP tool after the optional human-ready pause.
    # macOS can occlude a just-launched window while the terminal regains focus.
    value(client.tool("tab_show", {"tabId": tab}))
    eventually(lambda: value(evaluate(client, tab, "document.visibilityState === 'visible' && document.hasFocus()"))["result"]["value"])
    # Paced like a person when asked (humanize); the checks below measure that pacing.
    result = value(input_tool("page_fill", "#name", text="Mäx 🦊", humanize=True))
    check("native fill confirms trusted input", result["trustedEvents"]["input"] >= 5)
    value(input_tool("page_press", "#name", key="End", humanize=True))
    value(input_tool("page_type", "#name", text="!", humanize=True))
    value(input_tool("page_click", "#go", humanize=True))
    result = value(evaluate(client, tab, "document.querySelector('#out').textContent === 'Mäx 🦊!'"))
    check("native Unicode typing and click", result["result"]["value"] is True)
    value(input_tool("page_fill", "#name", text="abcd", humanize=True))
    value(input_tool("page_press", "#name", key="Home", humanize=True))
    value(input_tool("page_press", "#name", key="ArrowRight", humanize=True))
    value(input_tool("page_type", "#name", text="X", humanize=True))
    check("typing preserves the established caret", value(evaluate(client, tab, "document.querySelector('#name').value === 'aXbcd'"))["result"]["value"] is True)
    events = value(evaluate(client, tab, "window.inputEvents"))["result"]["value"]
    check("fixture sees trusted mouse and keyboard", all(e["trusted"] for e in events) and {"mousedown", "mouseup", "click", "keydown", "keyup", "input"}.issubset({e["type"] for e in events}))
    downs = [e["time"] for e in events if e["type"] == "keydown"]
    gaps = [b-a for a,b in zip(downs,downs[1:])]
    check("typing has paced variable intervals", len(gaps) > 3 and min(gaps) >= 5 and max(gaps)-min(gaps) > 3)
    check("pointer follows multiple intermediate points", sum(e["type"] == "mousemove" for e in events) > 10)
    value(input_tool("page_fill", "#name", text="replacement"))
    check("native fill replaces existing content", value(evaluate(client, tab, "document.querySelector('#name').value === 'replacement'"))["result"]["value"] is True)
    value(input_tool("page_fill", "#name", text=""))
    check("empty fill clears field", value(evaluate(client, tab, "document.querySelector('#name').value"))["result"]["value"] == "")
    for selector in ["#missing", "button", "#disabled", "#hidden", "#covered", "#readonly", "#inert-field", "#transparent-field"]:
        check("refuses unsafe target " + selector, input_tool("page_fill", selector, text="must not arrive")["result"]["isError"])
    check("rejects unsupported key", "error" in input_tool("page_press", "#name", key="F999"))
    check("rejects oversized text", "error" in input_tool("page_type", "#name", text="x" * 20001))
    value(input_tool("page_fill", "#multiline", text="first\nsecond"))
    check("textarea preserves newline", value(evaluate(client, tab, "document.querySelector('#multiline').value === 'first\\nsecond'"))["result"]["value"] is True)
    value(input_tool("page_fill", "#name", text="Submitted by newline\n"))
    check("a newline in a one-line field presses Enter", value(evaluate(client, tab, "document.querySelector('#out').textContent === 'Submitted by newline'"))["result"]["value"] is True)
    check("focus replacement aborts input", input_tool("page_fill", "#replace-on-focus", text="must not arrive")["result"]["isError"])
    check("replacement receives no text", value(evaluate(client, tab, "document.querySelector('#replace-on-focus').value"))["result"]["value"] == "")
    value(input_tool("page_fill", "#name", text="Enter submits"))
    value(input_tool("page_press", "#name", key="Enter"))
    check("native Enter submits form", value(evaluate(client, tab, "document.querySelector('#out').textContent === 'Enter submits'"))["result"]["value"] is True)
    snapshot = value(client.tool("page_snapshot", {"tabId": tab}))
    (folder / "snapshot.json").write_text(json.dumps(snapshot, indent=2))
    name_ref = next(e["ref"] for e in snapshot["elements"] if e["role"] == "textbox" and e["name"].casefold() == "your name")
    again = value(client.tool("page_snapshot", {"tabId": tab}))
    check("snapshot keeps stable refs", name_ref in [e.get("ref") for e in again["elements"]])
    check("snapshot omits value properties", all("value" not in e for e in snapshot["elements"]))
    value(input_tool("page_fill", "#name", text="snapshot-private-marker"))
    masked = value(client.tool("page_snapshot", {"tabId": tab}))
    check("snapshot omits textbox value descendants", "snapshot-private-marker" not in json.dumps(masked))
    masked = value(evaluate(client, tab, "document.querySelector('#name').value"))["result"]
    check("page_evaluate withholds the textbox value", masked["value"] == {"withheld": "fieldValue"})
    error = evaluate(client, tab, "throw new Error('snapshot-private-marker')")["result"]
    check("script errors are filtered too", error["isError"] and "snapshot-private-marker" not in json.dumps(error))
    created = value(evaluate(client, tab, """(() => {
        const input = document.createElement('input');
        input.type = 'password';
        input.id = 'weft-test-field';
        input.value = 'fixture-password';
        document.body.appendChild(input);
        return input.value;
    })()"""))
    check("a new field is covered by the second read", created["result"]["value"] == {"withheld": "password"})
    removed = value(evaluate(client, tab, """(() => {
        const input = document.getElementById('weft-test-field');
        input.remove();
        return input.value;
    })()"""))
    check("a removed field is covered by the first read", removed["result"]["value"] == {"withheld": "password"})
    value(client.tool("page_fill", {"tabId": tab, "ref": name_ref, "text": "a👨‍👩‍👧‍👦🇨🇭👍🏽b"}))
    check("ZWJ flags and skin tones roundtrip", value(evaluate(client, tab, "document.querySelector('#name').value === 'a👨‍👩‍👧‍👦🇨🇭👍🏽b'"))["result"]["value"] is True)
    value(input_tool("page_fill", "#name", text="abcd"))
    value(input_tool("page_click", "#go"))
    value(input_tool("page_type", "#name", text=" X"))
    check("unfocused typing appends predictably", value(evaluate(client, tab, "document.querySelector('#name').value === 'abcd X'"))["result"]["value"] is True)
    value(client.tool("page_press", {"tabId": tab, "key": "ArrowLeft", "modifiers": "Shift"}))
    value(input_tool("page_type", "#name", text="Y"))
    check("modifier key selection replaces selected text", value(evaluate(client, tab, "document.querySelector('#name').value === 'abcd Y'"))["result"]["value"] is True)
    before = value(evaluate(client, tab, "window.inputEvents.length"))["result"]["value"]
    rejected = input_tool("page_press", "h1", key="Escape")
    check("nonfocusable target refuses before any input", rejected["result"]["isError"] and value(evaluate(client, tab, "window.inputEvents.length"))["result"]["value"] == before)
    check("press on an unfocused button cannot submit", input_tool("page_press", "#go", key="Tab")["result"]["isError"])
    before_hover = value(evaluate(client, tab, "window.inputEvents.length"))["result"]["value"]
    value(input_tool("page_hover", "#go"))
    hover_events = value(evaluate(client, tab, "window.inputEvents.slice(" + str(before_hover) + ")"))["result"]["value"]
    check("hover reaches target without click", any(e["type"] == "mousemove" and e["trusted"] for e in hover_events) and not any(e["type"] in ("click", "mousedown", "mouseup") for e in hover_events))
    value(input_tool("page_click", "#check"))
    check("native checkbox toggles", value(evaluate(client, tab, "document.querySelector('#check').checked"))["result"]["value"] is True)
    value(input_tool("page_fill", "#rich", text="Plain notes 🦊"))
    check("plain contenteditable input", value(evaluate(client, tab, "document.querySelector('#rich').textContent === 'Plain notes 🦊'"))["result"]["value"] is True)
    value(input_tool("page_fill", "#rich", text="Replaced"))
    check("contenteditable replaces content", value(evaluate(client, tab, "document.querySelector('#rich').textContent === 'Replaced'"))["result"]["value"] is True)
    value(input_tool("page_fill", "#rich", text="a  b "))
    check("contenteditable preserves repeated and trailing spaces", value(evaluate(client, tab, "document.querySelector('#rich').textContent.replace(/\\u00a0/g,' ') === 'a  b '"))["result"]["value"] is True)
    value(input_tool("page_select", "#choice", value="two"))
    check("native select chooses exact value", value(evaluate(client, tab, "document.querySelector('#choice').value"))["result"]["value"] == "two")
    for option in ("three", "one", "two", "two"):
        value(input_tool("page_select", "#choice", value=option))
        check("repeated native select reaches " + option, value(evaluate(client, tab, "document.querySelector('#choice').value"))["result"]["value"] == option)
    check("unknown select value refuses", input_tool("page_select", "#choice", value="absent")["result"]["isError"])
    value(evaluate(client, tab, "document.querySelector('#choice').insertAdjacentHTML('afterend','<select id=ambiguous-select><option value=band>Bandana</option><option value=banana>Banana</option></select>')"))
    selection_events = value(evaluate(client, tab, "window.inputEvents.length"))["result"]["value"]
    shared = value(input_tool("page_select", "#ambiguous-select", value="banana"))
    check("shared-start select types the unique prefix", value(evaluate(client, tab, "document.querySelector('#ambiguous-select').value"))["result"]["value"] == "banana")
    check("select reports no options passed when typing never changed it on the way", "note" not in shared)
    value(input_tool("page_select", "#choice", label="First"))
    check("select by visible label", value(evaluate(client, tab, "document.querySelector('#choice').value"))["result"]["value"] == "one")

    value(input_tool("page_scroll", "#scroll-box", dy=600))
    check("native wheel scrolls nested region", value(evaluate(client, tab, "document.querySelector('#scroll-box').scrollTop"))["result"]["value"] > 0)
    value(input_tool("page_click", "#delay-button"))
    value(client.tool("page_wait", {"tabId": tab, "text": "Ready to continue", "selector": "#delayed-status"}))
    check("wait observes asynchronous page change", True)
    check("wait timeout is a tool error", client.tool("page_wait", {"tabId": tab, "selector": "#absent", "timeoutMs": 100})["result"]["isError"])
    value(client.tool("page_wait", {"tabId": tab, "selector": "#absent", "state": "detached"}))
    check("wait supports detached target", True)
    shot = client.tool("page_screenshot", {"tabId": tab})["result"]
    import base64
    image_data = base64.b64decode(shot["content"][0]["data"])
    (folder / "screenshot.jpg").write_bytes(image_data)
    check("screenshot is an actual MCP JPEG", not shot["isError"] and image_data[:3] == b"\xff\xd8\xff")
    image_info = subprocess.check_output(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(folder / "screenshot.jpg")], text=True)
    dimensions = [int(line.split(":")[-1]) for line in image_info.splitlines() if "pixelWidth:" in line or "pixelHeight:" in line]
    check("Retina screenshot respects pixel budget", len(dimensions) == 2 and max(dimensions) <= 1280)
    pdf = value(client.tool("page_pdf", {"tabId": tab}))
    pdf_path = Path(pdf["path"])
    check("PDF export is private and valid", pdf_path.read_bytes().startswith(b"%PDF-") and pdf_path.stat().st_mode & 0o777 == 0o600 and pdf_path.parent.samefile(profile / "mcp-exports"))
    # A form value must not change how clients decode a CDP reply.
    background = value(client.tool("tab_open", {"url": url + "/regression", "windowless": True}))["tabId"]
    value(client.tool("page_wait", {"tabId": background, "selector": "#name"}))
    for label in ("value", "result", "number"):
        value(client.tool("page_fill", {"tabId": background, "selector": "#name", "text": label, "changes": False}))
        reply = value(evaluate(client, background, "6 * 7"))["result"]
        check("windowless evaluation preserves metadata with field " + label,
              reply["type"] == "number" and reply["value"] == 42 and reply["description"] == "42")
    value(client.tool("tab_close", {"tabId": background}))
    # Set up a replacement deliberately; a previously retained ref must never follow it.
    value(evaluate(client, tab, "document.querySelector('#name').replaceWith(document.querySelector('#name').cloneNode(true)); true"))
    check("detached ref cannot retarget replacement", client.tool("page_click", {"tabId": tab, "ref": name_ref})["result"]["isError"])
    # tab_open opens like a ⌘-clicked link: in the sidebar, loading, not selected.
    agent_tab = value(client.tool("tab_open", {"url": url + "/next?agent=1"}))["tabId"]
    eventually(lambda: any(t["id"] == agent_tab and t["loaded"] for t in tabs(client)))
    value(client.tool("page_wait", {"tabId": agent_tab, "url": url + "/next?agent=1"}))
    check("agent tab opens in existing session", value(evaluate(client, agent_tab, "document.cookie.includes('mcp_fixture=session')"))["result"]["value"] is True)
    listed = next(t for t in tabs(client) if t["id"] == agent_tab)
    check("opened tab stays in the background", not listed.get("selected") and not listed.get("active") and listed["section"] == "today")
    check("the user's tab stays on screen", next(t for t in tabs(client) if t["id"] == tab).get("active") is True)
    search = value(client.tool("tabs_search", {"query": "agent 1", "space": listed["space"], "section": "today"}))
    check("tabs_search finds a tab by URL with space and section filters", search["count"] == 1 and search["tabs"][0]["id"] == agent_tab)
    # Today tabs close from any connection, like ⌘W.
    foreign = MCPClient(browser)
    value(foreign.tool("tab_close", {"tabId": agent_tab}))
    foreign.close()
    check("a today tab closes", agent_tab not in [t["id"] for t in tabs(client)])
    value(client.tool("tab_show", {"tabId": tab}))
    check("tab show restores existing tab", True)
    # Cancellation and ping share the same connection while the input operation is running.
    seen_paths.clear()
    client.next_id += 1
    fill_id = client.next_id
    client.proc.stdin.write(json.dumps({"jsonrpc":"2.0", "id":fill_id, "method":"tools/call", "params":{"name":"page_fill", "arguments":{"tabId":tab,"selector":"#name","text":"c"*90,"humanize":True}}}).encode() + b"\n")
    client.proc.stdin.flush()
    eventually(lambda: "/input-progress?length=3" in seen_paths)
    started = time.monotonic()
    check("ping is responsive during input", client.call("ping")["result"] == {} and time.monotonic() - started < 1)
    client.proc.stdin.write(json.dumps({"jsonrpc":"2.0", "method":"notifications/cancelled", "params":{"requestId":fill_id}}).encode() + b"\n")
    client.proc.stdin.flush()
    assert select.select([client.proc.stdout], [], [], 10)[0]
    cancelled = json.loads(client.proc.stdout.readline())
    check("MCP cancellation returns partial-action error", cancelled["id"] == fill_id and cancelled["result"]["isError"])
    check("connection survives cancellation", client.call("ping")["result"] == {})
    check("MCP cancellation stops remaining input", 0 < value(evaluate(client, tab, "document.querySelector('#name').value.length"))["result"]["value"] < 90)
    # A connection closing mid-gesture must stop typing and release the per-tab lease.
    owner = MCPClient(browser)
    seen_paths.clear()
    owner.next_id += 1
    owner.proc.stdin.write(json.dumps({"jsonrpc":"2.0", "id":owner.next_id, "method":"tools/call", "params":{"name":"page_fill", "arguments":{"tabId":tab, "selector":"#name", "text":"z"*90, "humanize":True}}}).encode() + b"\n")
    owner.proc.stdin.flush()
    eventually(lambda: "/input-progress?length=3" in seen_paths)
    check("input is already underway before cancellation", client.tool("page_read", {"tabId":tab})["result"].get("isError"))
    check("concurrent navigation cannot interrupt input", client.tool("page_navigate", {"tabId":tab,"url":url+"/must-not-open"})["result"]["isError"])
    owner.proc.terminate()
    owner.proc.wait(timeout=5)
    eventually(lambda: not client.tool("page_read", {"tabId":tab})["result"].get("isError"))
    check("disconnect cancels remaining typing", 0 < value(evaluate(client, tab, "document.querySelector('#name').value.length"))["result"]["value"] < 90)
    value(input_tool("page_fill", "#name", text="after disconnect"))
    check("input works after cancelled owner", True)
    value(input_tool("page_click", "#next"))
    eventually(lambda: "/next" in seen_paths)
    check("native link click navigates", True)
    result = value(evaluate(client, tab, "Promise.resolve(document.cookie.includes('mcp_fixture=session'))"))
    check("promise and existing session", result["result"]["value"] is True)
    value(client.tool("page_navigate", {"tabId": tab, "url": url + "/next"}))
    eventually(lambda: "/next" in seen_paths)
    eventually(lambda: value(evaluate(client, tab, "location.pathname"))["result"]["value"] == "/next")
    check("HTTP navigation completes", True)
    value(client.tool("page_navigate", {"tabId": tab, "url": url + "/slow-navigation"}))
    value(client.tool("page_wait", {"tabId": tab}))
    check("wait after navigation cannot match old document", value(evaluate(client, tab, "location.pathname"))["result"]["value"] == "/slow-navigation")
    value(client.tool("page_navigate", {"tabId": tab, "url": url + "/next"}))
    value(client.tool("page_wait", {"tabId": tab, "url": url + "/next"}))
    check("old document refs are rejected", client.tool("page_click", {"tabId": tab, "ref": name_ref})["result"]["isError"])
    value(client.tool("page_navigate", {"tabId": tab, "url": url + "/history-second"}))
    value(client.tool("page_wait", {"tabId": tab, "url": url + "/history-second"}))
    value(client.tool("page_history", {"tabId": tab, "action": "back"}))
    value(client.tool("page_wait", {"tabId": tab, "url": url + "/next"}))
    value(client.tool("page_history", {"tabId": tab, "action": "forward"}))
    value(client.tool("page_wait", {"tabId": tab, "url": url + "/history-second"}))
    value(client.tool("page_history", {"tabId": tab, "action": "reload"}))
    value(client.tool("page_wait", {"tabId": tab, "text": "MCP integration"}))
    check("history back forward and reload", True)
    value(client.tool("page_navigate", {"tabId": tab, "url": url + "/#same"}))
    value(client.tool("page_wait", {"tabId": tab, "url": url + "/#same"}))
    value(client.tool("page_navigate", {"tabId": tab, "url": url + "/#same"}))
    check("same-fragment no-op navigation has bounded wait", client.tool("page_wait", {"tabId": tab, "timeoutMs": 100})["result"]["isError"])
    value(client.tool("page_wait", {"tabId": tab, "url": url + "/#same"}))
    check("wait recovers after navigation never commits", True)
    value(client.tool("page_navigate", {"tabId": tab, "url": url + "/#different"}))
    value(client.tool("page_wait", {"tabId": tab, "url": url + "/#different"}))
    check("same-document fragment navigation is observed", value(client.tool("page_read", {"tabId": tab}))["url"] == url + "/#different")
    value(evaluate(client, tab, "document.body.insertAdjacentHTML('beforeend','<svg><a href=/svg-link><text>SVG link</text></a></svg>')"))
    check("page read tolerates SVG links", "MCP integration" in value(client.tool("page_read", {"tabId": tab}))["text"])

    value(evaluate(client, tab, "document.body.innerText='漢'.repeat(150000); true"))
    offset = 0
    recovered_text = ""
    while True:
        part = value(client.tool("page_read", {"tabId": tab, "offset": offset}))
        recovered_text += part["text"]
        if part["nextOffset"] is None: break
        offset = part["nextOffset"]
    check("large CJK page reads without truncation", recovered_text == "漢" * 150000)
    value(evaluate(client, tab, "document.body.innerHTML='<a href=\"/\">'+ 'x'.repeat(149)+'🦊</a>'; true"))
    cut = value(client.tool("page_read", {"tabId": tab, "offset": 150}))
    check("read never splits surrogate pairs", cut["text"] == "" and cut["links"][0]["text"] == "x" * 149)
    value(evaluate(client, tab, "JSON.stringify=()=> 'spoofed'; true"))
    check("page read ignores page-world JSON overrides", value(client.tool("page_read", {"tabId": tab}))["url"] == url + "/#different")
    value(client.tool("page_history", {"tabId": tab, "action": "reload"}))
    value(client.tool("page_wait", {"tabId": tab, "text": "MCP integration"}))
    check("large result returns an explicit error", evaluate(client, tab, "'🦊'.repeat(100000)")["result"]["isError"])
    check("JS exception is a tool error", evaluate(client, tab, "throw new Error('fixture')")["result"]["isError"])
    check("forbidden navigation", client.tool("page_navigate", {"tabId": tab, "url": "file:///etc/passwd"})["result"]["isError"])
    check("invalid tool arguments", "error" in client.tool("page_read", {"tabId": 42}))
    raw = socket.socket(socket.AF_UNIX)
    raw.settimeout(5)
    raw.connect(str(socket_path))
    raw.sendall(b"x" * (1_048_576 + 1))
    try:
        closed = raw.recv(1) == b""
    except ConnectionResetError:
        closed = True
    raw.close()
    check("oversized frame disconnects", closed)
    other = MCPClient(browser)
    check("concurrent client works", other.call("ping")["result"] == {})
    other.close()
    peers = [MCPClient(browser) for _ in range(31)]  # Together with client, the 32 admitted sessions.
    excess = subprocess.run([str(executable), "--mcp", str(socket_path)],
                            input=b'{"jsonrpc":"2.0","id":1,"method":"ping"}\n',
                            capture_output=True, timeout=5)
    check("the 33rd client is told why the server is full",
          excess.returncode == 1 and json.loads(excess.stdout)["error"]["code"] == -32001
          and b"32 agent connections" in excess.stderr)
    for peer in peers:
        peer.close()
    check("existing client survives capacity limit", client.call("ping")["result"] == {})
    for _ in range(10):
        transient = MCPClient(browser)
        transient.close()
        assert transient.proc.stdin.closed and transient.proc.stdout.closed and transient.proc.stderr.closed, "bridge left pipes open"
    check("repeated disconnects release client slots", client.call("ping")["result"] == {})
    slow = MCPClient(browser)
    started = time.monotonic()
    try:
        answer = evaluate(slow, tab, "new Promise(() => {})")
        timeout_observed = answer.get("result", {}).get("isError", False)
    except EOFError:
        timeout_observed = True
    check("unresolved page promise is bounded", timeout_observed and time.monotonic() - started < 28)
    check("other client survives page timeout", client.call("ping")["result"] == {})
    slow.close()
    client.close()
    client = MCPClient(browser)
    check("new client after timeout", client.call("ping")["result"] == {})
    browser.process.kill()
    browser.process.wait(timeout=10)
    eventually(lambda: client.proc.poll() is not None)
    check("browser crash disconnects client", True)
    browser.launch()
    client = MCPClient(browser)
    check("restart recovers stale socket", client.call("ping")["result"] == {})
    client.close()
    browser.quit()
    check("clean shutdown removes socket", not socket_path.exists())
    browser.launch(False)
    check("disabled server has no socket", not socket_path.exists())
    check("restart disabled stays unreachable", not socket_path.exists())
    browser.quit()
    (folder / "results.json").write_text(json.dumps(checks, indent=2))
    print("RESULTS " + str(folder / "results.json"), flush=True)
    if options.hold:
        browser.launch()
        client = MCPClient(browser)
        existing = next((t for t in tabs(client) if t["url"].startswith(url + "/")), None)
        if existing:
            value(client.tool("page_navigate", {"tabId": existing["id"], "url": url + "/"}))
        else:
            browser.command("weft://open?url=" + quote(url + "/", safe=""))
        eventually(lambda: any(t["url"] == url + "/" for t in tabs(client)))
        client.close()
        config = folder / "mcp.json"
        config.write_text(json.dumps({"mcpServers": {"weft": {"command": str(executable), "args": ["--mcp", str(socket_path)]}}}, indent=2))
        print("CLIENT_CONFIG " + str(config), flush=True)
        print("HOLDING for a real MCP client; Ctrl-C cleans up", flush=True)
        try:
            threading.Event().wait()
        except KeyboardInterrupt:
            print("Stopping isolated fixture", flush=True)
except Exception:
    print("DIAGNOSTICS " + str(folder), flush=True)
    try:
        diagnostic = MCPClient(browser)
        (folder / "input-events.json").write_text(json.dumps(evaluate(diagnostic, tab, "({events:window.inputEvents,visibility:document.visibilityState,focus:document.hasFocus()})"), indent=2))
        diagnostic.close()
    except Exception:
        pass
    raise
finally:
    browser.close()
