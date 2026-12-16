#!/usr/bin/env python3
"""Publish the checked macOS artifacts for an existing tag, including on a draft retry."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


FILES = ("weft.dmg", "weft.zip", "appcast.xml", "appcast-stable.xml", "SHA256SUMS.txt",
         "web-features-arm64.txt", "snapshots-arm64.txt")


def asset_digests(dist, tag, repo):
    for name, counts in (
        ("web-features-arm64.txt", r"passed [1-9]\d*, skipped 0, failed 0"),
        ("snapshots-arm64.txt", r"passed [1-9]\d*, failed 0"),
    ):
        report = (dist / name).read_text().rstrip().splitlines()
        if report[-1:] != ["result: passed"] or not any(re.fullmatch(counts, line) for line in report):
            raise ValueError(f"{name} did not pass")
    item = ET.parse(dist / "appcast.xml").find("./channel/item")
    ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
    prerelease = "-" in tag.split("+", 1)[0]
    if item is None or item.findtext(ns + "shortVersionString") != tag[1:]:
        raise ValueError(f"Update feed does not contain {tag}")
    if item.findtext(ns + "channel") != ("nightly" if prerelease else None):
        raise ValueError("Update channel does not match the release tag")
    if not prerelease and (dist / "appcast-stable.xml").read_bytes() != (dist / "appcast.xml").read_bytes():
        raise ValueError("Legacy Stable download differs from the release")
    url = f"https://github.com/{repo}/releases/download/{tag}/weft.zip"
    enclosure = item.find("enclosure")
    if enclosure is None or enclosure.get("url") != url:
        raise ValueError("Update feed points to a different archive")
    if not enclosure.get(ns + "edSignature") or not (item.findtext(ns + "version") or "").isdigit():
        raise ValueError("Missing update signature or build number")
    result = {}
    for name in FILES:
        if prerelease and name == "appcast-stable.xml":
            continue
        path = dist / name
        if not path.stat().st_size:
            raise ValueError(f"Empty release asset {name}")
        h = hashlib.sha256()
        with path.open("rb") as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b""):
                h.update(chunk)
        result[name] = "sha256:" + h.hexdigest()
    expected = sorted(f"{result[n][7:]}  {n}" for n in ("weft.dmg", "weft.zip"))
    if sorted((dist / "SHA256SUMS.txt").read_text().splitlines()) != expected:
        raise ValueError("SHA256SUMS.txt does not match the DMG and ZIP")
    return result


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def check_tag(tag, expected):
    ref = "refs/tags/" + tag
    if output("git", "ls-remote", "--refs", "origin", ref).split() != [expected, ref]:
        raise ValueError(f"{tag} changed after the build started")


def github_assets(tag, expected):
    release = json.loads(output("gh", "release", "view", tag, "--json", "isDraft,assets"))
    remote = {a["name"]: a["digest"] for a in release["assets"]}
    changed = [name for name, digest in expected.items() if digest != remote.get(name)]
    if changed and not release["isDraft"]:
        raise ValueError(f"Published {tag} differs from the verified build: {', '.join(changed)}")
    return release["isDraft"], changed


def publish(tag, dist, repo, commit, tag_object):
    digests = asset_digests(dist, tag, repo)
    if not tag_object:
        print(f"Verified all {len(digests)} release artifacts for the {tag} rehearsal")
        return
    check_tag(tag, tag_object)
    # A draft can have a tag name before GitHub's releases/tags endpoint can find it.
    state = output("gh", "api", "--paginate", f"repos/{repo}/releases?per_page=100",
                   "--jq", f".[] | select(.tag_name == {json.dumps(tag)}) | .draft")
    if state == "false":
        github_assets(tag, digests)
        print(f"{tag} is already published with these artifacts")
        return
    if state not in ("", "true"):
        raise ValueError(f"Ambiguous release state for {tag}")
    with tempfile.TemporaryDirectory() as tmp:
        notes = Path(tmp) / "notes.md"
        source = f"{commit}:docs/releases/{tag[1:]}.md"
        has_notes = subprocess.run(["git", "cat-file", "-e", source], stderr=subprocess.DEVNULL).returncode == 0
        intro = (output("git", "show", source) if has_notes else
                 "Download weft.dmg for Apple silicon and drag weft to Applications.")
        changes = output("gh", "api", "--method", "POST", f"repos/{repo}/releases/generate-notes",
                         "-f", f"tag_name={tag}", "-f", f"target_commitish={commit}", "--jq", ".body")
        notes.write_text(intro + "\n\n" + changes + "\n")
        meta = ("--verify-tag", "--target", commit, "--title", f"Weft {tag}", "--notes-file", str(notes))
        if not state:
            output("gh", "release", "create", tag, "--draft", *meta)
        draft, changed = github_assets(tag, digests)
        if changed:
            output("gh", "release", "upload", tag, "--clobber", *(str(dist / n) for n in changed))
            draft, changed = github_assets(tag, digests)
            if changed:
                raise ValueError(f"GitHub did not receive the verified assets: {', '.join(changed)}")
        if not draft:
            return
        check_tag(tag, tag_object)
        prerelease = "-" in tag.split("+", 1)[0]
        print(output("gh", "release", "edit", tag, "--draft=false",
                     "--prerelease=" + str(prerelease).lower(), *meta))


if __name__ == "__main__":
    try:
        publish(sys.argv[1], Path(sys.argv[2]), os.environ["GH_REPO"],
                os.environ["RELEASE_COMMIT"], os.environ["TAG_OBJECT"])
    except (ValueError, OSError, ET.ParseError) as error:
        sys.exit(str(error))
