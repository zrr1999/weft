"""Real-browser MCP fixtures. Each suite owns its profile, bridge processes and loopback servers."""
from contextlib import ExitStack
import http.server
import json
import os
from pathlib import Path
import plistlib
import select
import socket
import subprocess
import tempfile
import threading
import time


def eventually(predicate, timeout=15):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = predicate()
        if result:
            return result
        time.sleep(.1)
    raise AssertionError("Condition timed out")


class Browser:
    def __init__(self, app, prefix="weft-mcp-integration-"):
        contents = Path(app).resolve() / "Contents"
        with (contents / "Info.plist").open("rb") as file:
            self.executable = contents / "MacOS" / plistlib.load(file)["CFBundleExecutable"]
        # Keep this short: a Unix socket path holds at most 104 bytes.
        self.folder = Path(tempfile.mkdtemp(prefix=prefix, dir="/tmp"))
        self.profile = self.folder / "data"
        self.profile.mkdir()
        (self.profile / "settings.json").write_text(json.dumps({"hasSeenImportPrompt": True, "toolbarDefaultMigrated": True}))
        self.socket_path = self.profile / "mcp.sock"
        self.commands = self.folder / "commands"
        self.commands.touch()
        self.process = None
        self.servers = []
        self.clients = set()

    def serve(self, handler):
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.servers.append(server)
        return server

    def command(self, value):
        with self.commands.open("a") as file:
            file.write(value + "\n")

    def listening(self):
        try:
            with socket.socket(socket.AF_UNIX) as probe:
                probe.connect(str(self.socket_path))
            return True
        except OSError:
            return False

    def start(self, *arguments, **settings):
        environment = dict(os.environ, WEFT_DATA_DIR=str(self.profile), WEFT_COMMAND_FILE=str(self.commands),
                           WEFT_TEST_BACKGROUND="1", **settings)
        with (self.folder / "browser.log").open("ab") as log:
            self.process = subprocess.Popen([str(self.executable), *arguments], env=environment, stdout=log, stderr=log)
        return self.process

    def launch(self, enabled=True, **settings):
        self.start("-mcpEnabled", "YES" if enabled else "NO", "-mcpApprovesAgents", "YES",
                   "-mcpAllowsScripts", "YES", **settings)
        marker = ("pid " + str(self.process.pid) + " reads commands from WEFT_COMMAND_FILE").encode()
        eventually(lambda: marker in (self.folder / "browser.log").read_bytes())
        if enabled:
            eventually(self.listening)

    def quit(self):
        if self.process is not None and self.process.poll() is None:
            self.command("weft://debug?quit=1")
            try:
                self.process.wait(timeout=20)
            except subprocess.TimeoutExpired as error:
                self.process.kill()
                self.process.wait()
                raise AssertionError("Browser did not quit cleanly") from error

    def close(self):
        # A failed client must not prevent teardown of the browser or the HTTP listeners.
        with ExitStack() as cleanup:
            for server in self.servers:
                cleanup.callback(server.server_close)
                cleanup.callback(server.shutdown)
            cleanup.callback(self.quit)
            for client in self.clients:
                cleanup.callback(client.close)


class MCPClient:
    response_timeout = 125

    def __init__(self, browser, name="weft-integration", *, stderr=subprocess.PIPE, close_timeout=5):
        self.browser = browser
        self.close_timeout = close_timeout
        self.proc = subprocess.Popen([str(browser.executable), "--mcp", str(browser.socket_path)],
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=stderr)
        browser.clients.add(self)
        self.next_id = 0
        result = self.call("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                         "clientInfo": {"name": name, "version": "1"}})
        assert "result" in result, result
        self.proc.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\n')
        self.proc.stdin.flush()

    def call(self, method, params=None):
        self.next_id += 1
        request = {"jsonrpc": "2.0", "id": self.next_id, "method": method}
        if params is not None:
            request["params"] = params
        self.proc.stdin.write(json.dumps(request).encode() + b"\n")
        self.proc.stdin.flush()
        if self.response_timeout is not None:
            assert select.select([self.proc.stdout], [], [], self.response_timeout)[0], "MCP response timeout"
        line = self.proc.stdout.readline()
        if not line:
            raise EOFError("MCP connection closed")
        response = json.loads(line)
        assert response["id"] == self.next_id
        return response

    def tool(self, name, arguments=None):
        return self.call("tools/call", {"name": name, "arguments": arguments or {}})

    def close(self):
        if self not in self.browser.clients:
            return
        self.browser.clients.remove(self)
        # Drain both pipes even when the peer has already exited (crash, cancellation, take over).
        with self.proc:
            try:
                self.proc.communicate(timeout=self.close_timeout)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                raise


def value(response):
    assert not response.get("error"), response
    result = response["result"]
    assert not result.get("isError"), result
    return json.loads(result["content"][0]["text"])


def tabs(client):
    return value(client.tool("tabs_list"))


def evaluate(client, tab, expression):
    return client.tool("page_evaluate", {"tabId": tab, "expression": expression})
