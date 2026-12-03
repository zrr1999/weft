import io
import runpy
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from socketserver import BaseServer
from unittest.mock import patch


class PopupServerTests(unittest.TestCase):
    @patch.object(BaseServer, "serve_forever", lambda server: server.server_close())
    def test_both_fixture_urls_are_announced_without_reverse_dns(self):
        script = Path(__file__).with_name("popup_server.py")
        with tempfile.TemporaryDirectory() as directory:
            key, cert = (Path(directory) / name for name in ("key.pem", "cert.pem"))
            subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                            "-subj", "/CN=localhost", "-keyout", key, "-out", cert],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            args = [str(script), "--port", "0", "--tls-port", "0", "--tls-key", str(key), "--tls-cert", str(cert)]
            output = io.StringIO()
            with patch.object(sys, "argv", args), redirect_stdout(output), \
                    patch("socket.getfqdn", side_effect=AssertionError("loopback startup queried DNS")):
                runpy.run_path(str(script), run_name="__main__")
        tls, http = output.getvalue().splitlines()
        self.assertRegex(tls, r"^Untrusted fixtures: https://127\.0\.0\.1:[1-9]\d*/untrusted$")
        self.assertRegex(http, r"^Popup fixtures: http://127\.0\.0\.1:[1-9]\d*/source$")


if __name__ == "__main__":
    unittest.main()
