"""Limit Apple runner jobs to changes that can affect the build or its tests."""

import re
import subprocess
import sys


def docs_only(base, head, event):
    if subprocess.check_output(["git", "rev-parse", "HEAD"]).decode().strip() != head:
        return False
    if event == "push":
        # A push may contain several commits. Never narrow a new branch or a rewritten range.
        if not re.fullmatch("[0-9a-f]{40}", base) or base == "0" * 40:
            return False
        subprocess.check_call(["git", "merge-base", "--is-ancestor", base, "HEAD"])
    elif event in ("pull_request", "merge_group"):
        if subprocess.check_output(["git", "rev-parse", "HEAD^1"]).decode().strip() != base:
            return False
    else:
        return False

    diff = subprocess.check_output([
        "git", "diff", "--raw", "-z", "--no-renames", "--ignore-submodules=none", base, "HEAD", "--",
    ])
    records = iter(diff.split(b"\0"))
    for header in records:
        if not header:
            break
        old, new, _, _, status = header.split()
        path = next(records)
        if (old, new, status) not in {
            (b":000000", b"100644", b"A"),
            (b":100644", b"100644", b"M"),
        }:
            return False
        # web-features.py reads the checklist and publish-release.py reads docs/releases/.
        if path == b"docs/release-checklist.md" or not re.fullmatch(
            rb"README\.md|CONTRIBUTING\.md|docs/[^./\r\n][^/\r\n]*\.md", path
        ):
            return False
    return bool(diff)


if __name__ == "__main__":
    try:
        only = docs_only(*sys.argv[1:])
    except (OSError, subprocess.CalledProcessError, ValueError, StopIteration):
        print("::warning::Could not verify the change range. Running full checks.", file=sys.stderr)
        only = False
    print(f"docs_only={str(only).lower()}")
