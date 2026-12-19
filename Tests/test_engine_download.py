#!/usr/bin/env python3
"""Engine download failures and fallback integrity, without GitHub or a browser build."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import os
from pathlib import Path
import subprocess
import tempfile
from threading import Thread
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/download-engine.py"
URL = "https://github.com/VictorKildahl/cra/releases/download/engine-159.0.8154.45-26/cra_framework_arm64.tar.xz"
PAYLOAD = b"engine archive fixture"

class DownloadTests(unittest.TestCase):
    def run_download(self, mode, url=URL):
        folder = Path(self.temp.name)
        env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ['PATH'],
                   DOWNLOAD_MODE=mode, DOWNLOAD_LOG=str(folder / 'calls'))
        result = subprocess.run(['python3', str(SCRIPT), url, str(folder / 'archive')],
                                env=env, capture_output=True, text=True)
        calls = (folder / 'calls').read_text().splitlines()
        return result, calls, (folder / 'archive').read_bytes()

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        folder = Path(self.temp.name)
        (folder / 'archive').write_bytes(b'existing archive')
        curl = folder / 'curl'
        curl.write_text('''#!/usr/bin/env python3
import hashlib,json,os,sys
from pathlib import Path
args=sys.argv[1:]; url=args[-1]; mode=os.environ['DOWNLOAD_MODE']
with open(os.environ['DOWNLOAD_LOG'],'a') as log: log.write(url+'\\n')
if 'api.github.com' not in url:
    if mode != 'direct': sys.exit(22)
    data=b'engine archive fixture'
elif '/releases/tags/' in url:
    if mode == 'metadata-error': sys.exit(22)
    name='weft_framework_arm64.tar.xz' if '/zrr1999/weft/' in url else 'cra_framework_arm64.tar.xz'
    asset={'id':123,'name':name,
           'digest':'sha256:'+hashlib.sha256(b'engine archive fixture').hexdigest()}
    if mode == 'missing-digest': asset.pop('digest')
    data=json.dumps({'assets':[] if mode == 'missing-asset' else [asset]}).encode()
else:
    data=b'corrupt archive' if mode == 'corrupt' else b'engine archive fixture'
Path(args[args.index('--output')+1]).write_bytes(data)
''')
        curl.chmod(0o755)

    def test_direct_download_does_not_call_api(self):
        result,calls,data=self.run_download('direct')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(calls,[URL]); self.assertEqual(data,PAYLOAD)

    def test_interrupted_transfer_retries_without_installing_partial_bytes(self):
        # Exercise real curl. Some versions report a partial transfer on stderr but
        # exit successfully with --retry when the error is not considered retryable.
        class Interrupted(BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(200)
                self.send_header("Content-Length", str(len(PAYLOAD)))
                self.end_headers()
                self.wfile.write(PAYLOAD[:5] if self.server.partial else PAYLOAD)
                self.server.partial = self.path == "/always-short"

            def log_message(self, *args):
                pass

        archive = Path(self.temp.name) / "archive"
        with HTTPServer(("127.0.0.1", 0), Interrupted) as server:
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                for path in ("always-short", "short-once"):
                    with self.subTest(path=path):
                        server.partial = True
                        url = f"http://127.0.0.1:{server.server_port}/{path}"
                        result = subprocess.run(["python3", str(SCRIPT), url, str(archive)],
                                                env=dict(os.environ, no_proxy="127.0.0.1"),
                                                capture_output=True, text=True, timeout=20)
                        if path == "always-short":
                            self.assertNotEqual(result.returncode, 0, result.stderr)
                            self.assertEqual(archive.read_bytes(), b"existing archive")
                        else:
                            self.assertEqual(result.returncode, 0, result.stderr)
                            self.assertEqual(archive.read_bytes(), PAYLOAD)
            finally:
                server.shutdown()
                thread.join()

    def test_release_failure_uses_verified_api_asset(self):
        result,calls,data=self.run_download('fallback')
        self.assertEqual(result.returncode,0,'A failed release download must recover through the official API: '+result.stderr)
        self.assertEqual(data,PAYLOAD)
        self.assertEqual(calls[-1],'https://api.github.com/repos/VictorKildahl/cra/releases/assets/123')

    def test_corrupt_fallback_preserves_existing_archive(self):
        result,_,data=self.run_download('corrupt')
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(data,b'existing archive')

    def test_weft_release_uses_only_its_own_verified_asset(self):
        url = 'https://github.com/zrr1999/weft/releases/download/engine-159.0.8154.108-1/weft_framework_arm64.tar.xz'
        result, calls, data = self.run_download('fallback', url)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(data, PAYLOAD)
        self.assertEqual(calls, [url, 'https://api.github.com/repos/zrr1999/weft/releases/tags/engine-159.0.8154.108-1',
                                 'https://api.github.com/repos/zrr1999/weft/releases/assets/123'])
        result, _, data = self.run_download('corrupt', url)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(data, PAYLOAD)

    def test_metadata_failures_preserve_existing_archive(self):
        for mode in ['metadata-error','missing-asset','missing-digest']:
            with self.subTest(mode=mode):
                result,_,data=self.run_download(mode)
                self.assertNotEqual(result.returncode,0)
                self.assertEqual(data,b'existing archive')

    def test_custom_url_never_falls_back_to_weft_release(self):
        url='https://example.com/custom-engine.tar.xz'
        result,calls,data=self.run_download('fallback',url)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(calls,[url]); self.assertEqual(data,b'existing archive')

if __name__ == '__main__': unittest.main()
