#!/usr/bin/env python3
"""Recover an unavailable Weft release download through its verified GitHub API asset."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import quote

RELEASE = re.compile(r"https://github\.com/(VictorKildahl/cra|zrr1999/weft)/releases/download/([^/?#]+)/([^/?#]+)")


def download(url, destination, accept=None):
    # A partial transfer must retry or fail before the temporary file can replace the archive.
    command = ["curl", "--fail", "--location", "--retry", "2", "--retry-all-errors", "--connect-timeout", "15",
               "--max-time", "600", "--silent", "--show-error", "--output", str(destination)]
    if accept:
        command += ["--header", "Accept: " + accept]
    subprocess.run(command + [url], check=True)


def fetch(url, destination):
    # Keep any existing archive intact until either download path has succeeded.
    with tempfile.TemporaryDirectory(prefix="engine-download-", dir=destination.parent) as folder:
        archive = Path(folder) / "archive"
        try:
            download(url, archive)
        except subprocess.CalledProcessError:
            # A custom ENGINE_URL must never silently become a different Weft build.
            release = RELEASE.fullmatch(url)
            if release is None:
                raise
            repo, tag, name = release.groups()
            api = "https://api.github.com/repos/" + repo
            print("Release download failed; trying the same asset through GitHub's API.", file=sys.stderr)
            metadata = Path(folder) / "release.json"
            download(api + "/releases/tags/" + quote(tag, safe=""), metadata, "application/vnd.github+json")
            assets = json.loads(metadata.read_text())["assets"]
            asset = next((item for item in assets if item.get("name") == name), None)
            if asset is None:
                raise ValueError("The requested engine asset is absent from the release.")
            digest = asset.get("digest", "")
            if not isinstance(digest, str) or not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
                raise ValueError("The engine asset has no verifiable SHA-256 digest.")
            identifier = asset.get("id")
            if type(identifier) is not int or identifier <= 0:
                raise ValueError("The engine asset ID is invalid.")
            download(api + "/releases/assets/" + str(identifier), archive, "application/octet-stream")
            checksum = hashlib.sha256()
            with archive.open("rb") as source:
                for chunk in iter(lambda: source.read(1024 * 1024), b""):
                    checksum.update(chunk)
            if "sha256:" + checksum.hexdigest() != digest:
                raise ValueError("The engine API download failed SHA-256 verification.")
        archive.replace(destination)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("Usage: download-engine.py URL DESTINATION")
    try:
        fetch(sys.argv[1], Path(sys.argv[2]))
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit("Engine download failed: " + str(error))
