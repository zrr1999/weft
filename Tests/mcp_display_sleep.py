"""Exercise the scenario's MCP socket while observing only its browser's power assertions."""
from contextlib import contextmanager
from itertools import count
import json
import socket
import subprocess
import sys
import time

path, pid = sys.argv[1:]


@contextmanager
def client():
    with socket.socket(socket.AF_UNIX) as connection:
        connection.settimeout(15)
        connection.connect(path)
        with connection.makefile("rb") as replies:
            ids = count(1)

            def call(method, params):
                request = {"jsonrpc": "2.0", "id": next(ids), "method": method, "params": params}
                connection.sendall(json.dumps(request).encode() + b"\n")
                reply = json.loads(replies.readline())
                assert reply["id"] == request["id"] and "result" in reply, reply
                return reply["result"]

            def tool(name, *, expect_timeout=False, **arguments):
                result = call("tools/call", {"name": name, "arguments": arguments})
                if expect_timeout:
                    assert result.get("isError") and "Wait timed out" in result["content"][0]["text"], result
                    return
                assert not result.get("isError"), result
                return json.loads(result["content"][0]["text"])

            call("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                "clientInfo": {"name": "sleep-test", "version": "1"}})
            connection.sendall(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
            yield tool


def expect_released(step):
    # Both screenshot completion and the power service's updates are asynchronous.
    deadline = time.monotonic() + 10
    while True:
        assertions = subprocess.check_output(["pmset", "-g", "assertions"], text=True)
        assert "Listed by owning process:" in assertions
        captures = [row for row in assertions.splitlines() if f"pid {pid}(" in row and '"Capturing"' in row]
        if not captures:
            return
        if time.monotonic() >= deadline:
            raise AssertionError(f"{step} still prevents display sleep: {captures}")
        time.sleep(.1)


with client() as first, client() as second:
    target = next(t for t in first("tabs_list") if t["url"].endswith("?n=mcp-sleep"))
    assert not target.get("selected")
    tab = target["id"]
    expect_released("thumbnail")
    assert "Fixture page" in first("page_read", tabId=tab)["text"]
    snapshot = first("page_snapshot", tabId=tab)
    field = next(e["ref"] for e in snapshot["elements"] if e["role"] == "textbox")
    expect_released("background read")

    # An idle page must resume. Releasing focus between the steps of an edit
    # would hide the page and dismiss menus before the next input arrived.
    first("page_evaluate", tabId=tab, expression="""
        window.wasHidden = false;
        document.addEventListener('visibilitychange', () => { if (document.hidden) wasHidden = true });
        true
    """)
    second("page_fill", tabId=tab, ref=field, text="hello")
    first("page_type", tabId=tab, text="!")
    # A tool that takes longer than the idle interval must keep the tab focused.
    first("page_wait", tabId=tab, selector="#absent", timeoutMs=3000, expect_timeout=True)
    result = second("page_evaluate", tabId=tab, expression="""
        document.hasFocus() && !document.hidden && !wasHidden && document.activeElement.value === 'hello!'
    """)
    assert result["result"]["value"] is True, result
    expect_released("input from two clients")

    first("page_wait", tabId=tab, selector="#absent", timeoutMs=100, expect_timeout=True)
    expect_released("failed wait")

    windowless = first("tab_open", url=target["url"], windowless=True)["tabId"]
    first("page_wait", tabId=windowless, selector="input")
    expect_released("open windowless page")
    first("tab_close", tabId=windowless)
