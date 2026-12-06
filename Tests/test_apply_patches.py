#!/usr/bin/env python3
"""engine/chromium/apply-patches.py, on a made-up Chromium checkout: apply.sh must run again on an engine tree it
already patched. It used to ask each patch whether it was in (`git apply --reverse --check`), and a patch whose
lines a later patch edits next to answered no, so apply.sh stopped on the tree it had made (30 Nov 2026,
extension-profiles.patch). Run by scripts/test.sh."""
import os
import pathlib
import re
import runpy
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "engine" / "chromium" / "apply-patches.py"

SERVICE = "".join(f"line {i}\n" for i in range(1, 21))


def diff(path: str, old: str, new: str) -> str:
    """A -p1 patch of one file, made by diff -u (new file when old is empty)."""
    with tempfile.TemporaryDirectory() as d:
        a, b = pathlib.Path(d, "a"), pathlib.Path(d, "b")
        a.write_text(old)
        b.write_text(new)
        out = subprocess.run(["diff", "-u", str(a), str(b)], capture_output=True, text=True).stdout
    body = out.split("\n", 2)[2]
    if not old:
        body = body.replace("@@ -1,0 ", "@@ -0,0 ", 1)
        return f"diff --git a/{path} b/{path}\nnew file mode 100644\n--- /dev/null\n+++ b/{path}\n{body}"
    return f"diff --git a/{path} b/{path}\n--- a/{path}\n+++ b/{path}\n{body}"


class PatchInventory(unittest.TestCase):
    def test_every_patch_has_one_source_purpose_and_removal_condition(self):
        root = SCRIPT.parent / "patches"
        patches = runpy.run_path(str(SCRIPT))["series"](root)
        self.assertCountEqual(patches, root.rglob("*.patch"))
        documented = []
        for line in (root / "README.md").read_text().splitlines():
            if not line.startswith("| `"):
                continue
            with self.subTest(row=line):
                name, source, purpose, remove_when = (cell.strip() for cell in line.strip("|").split("|"))
                self.assertTrue(name.endswith(".patch`"))
                for field in (source, purpose, remove_when):
                    self.assertNotIn(field.lower(), ("", "-", "?", "todo", "tbd"))
                documented.append(root / name.strip("`"))
        for patch in patches:
            # Chromium backports travel with the upstream bug, commit and expiry in the patch header.
            header = re.split(r"^(?:diff --git |--- |\+\+\+ |@@ )", patch.read_text(), maxsplit=1, flags=re.M)[0]
            if re.search(r"^Bug: \d+", header, re.M):
                with self.subTest(patch=patch.name):
                    self.assertRegex(header, r"\bCVE-\d{4}-\d+\b")
                    self.assertRegex(header, r"\b[0-9a-f]{12,40}\b")
                    self.assertRegex(" ".join(header.split()), r"\bDrop it when .{12,}")
                    documented.append(patch)
        self.assertCountEqual(documented, patches)


class ApplyPatches(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.dir.name)
        self.src, self.patches = root / "src", root / "patches"
        self.src.mkdir()
        self.patches.mkdir()
        self.write("chrome/service.cc", SERVICE)
        git = ["git", "-C", str(self.src)]
        subprocess.run(git + ["init", "-q"], check=True)
        subprocess.run(git + ["add", "-A"], check=True)
        subprocess.run(git + ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "--no-gpg-sign", "-qm", "chrome"], check=True)

    def tearDown(self):
        self.dir.cleanup()

    def write(self, path, text):
        p = self.src / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)

    def series(self, patches):
        for name, text in patches.items():
            (self.patches / name).parent.mkdir(parents=True, exist_ok=True)
            (self.patches / name).write_text(text)
        (self.patches / "series").write_text("# made up\n" + "\n".join(patches) + "\n")

    def apply(self, *extra):
        return subprocess.run([sys.executable, "-I", str(SCRIPT), str(self.src), "--patches", str(self.patches),
                               "--no-hooks", *extra], capture_output=True, text=True)

    def neighbours(self):
        """Two patches of one file, the second editing the line next to the first's."""
        first = SERVICE.replace("line 10\n", "line 10 profiles\n")
        second = first.replace("line 11\n", "line 11 filter\n")
        self.series({"profiles.patch": diff("chrome/service.cc", SERVICE, first),
                     "filter.patch": diff("chrome/service.cc", first, second),
                     "ungoogled/new.patch": diff("chrome/new.cc", "", "made by a patch\n")})
        return second

    def test_runs_again_on_a_tree_it_patched(self):
        want = self.neighbours()
        r = self.apply()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual((self.src / "chrome/service.cc").read_text(), want)
        self.assertEqual((self.src / "chrome/new.cc").read_text(), "made by a patch\n")
        # What apply.sh asked before: the first patch says it isn't in, though it is.
        check = subprocess.run(["git", "-C", str(self.src), "apply", "--reverse", "--check",
                                str(self.patches / "profiles.patch")], capture_output=True)
        self.assertNotEqual(check.returncode, 0)
        mtimes = {p: (self.src / p).stat().st_mtime_ns for p in ("chrome/service.cc", "chrome/new.cc")}
        again = self.apply()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(again.stdout, "")
        self.assertEqual({p: (self.src / p).stat().st_mtime_ns for p in mtimes}, mtimes)

    def check_upstream(self, **extra):
        root = pathlib.Path(self.dir.name)
        curl = root / "curl"
        curl.write_text("""#!/bin/sh
echo "$@" >> "$REQUESTS"
while [ "$1" != "--output" ]; do shift; done
case "$*" in
    *new.cc) printf 404 ;;
    *) cp "$ORIGINAL" "$2"; printf '%s' "$STATUS" ;;
esac
""")
        curl.chmod(0o755)
        env = dict(os.environ, PATH=self.dir.name + os.pathsep + os.environ["PATH"],
                   REQUESTS=str(root / "requests"), ORIGINAL=str(self.src / "chrome/service.cc"),
                   ENGINE_VERSION="120.0.6099.10", STATUS="200")
        env.update(extra)
        return subprocess.run([sys.executable, "-I", str(SCRIPT), "--check-upstream",
                               "--patches", str(self.patches), "--no-hooks"], env=env, text=True, capture_output=True)

    def test_upstream_check_replays_the_series_without_a_checkout(self):
        self.neighbours()
        result = self.check_upstream()
        self.assertEqual(result.returncode, 0, result.stderr)
        requests = pathlib.Path(self.dir.name, "requests").read_text()
        self.assertEqual(requests.count("/120.0.6099.10/chrome/service.cc"), 1)
        self.assertEqual((self.src / "chrome/service.cc").read_text(), SERVICE)

    def test_upstream_rejects_context_drift_and_download_failures(self):
        self.neighbours()
        self.write("chrome/service.cc", SERVICE.replace("line 7", "changed context"))
        # A runner can put its scratch folder inside a checkout. Git must still apply every hunk.
        result = self.check_upstream(TMPDIR=str(self.src))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("profiles.patch", result.stderr)
        result = self.check_upstream(STATUS="503")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("HTTP 503", result.stderr)

    def test_upstream_rejects_invalid_tags_before_downloading(self):
        self.neighbours()
        result = self.check_upstream(ENGINE_VERSION="main")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("four-part Chromium tag", result.stderr)
        self.assertFalse(pathlib.Path(self.dir.name, "requests").exists())

    def test_a_file_changed_by_hand_is_set_back(self):
        want = self.neighbours()
        self.apply()
        self.write("chrome/service.cc", want.replace("line 3\n", "line 3 by hand\n"))
        r = self.apply("--dry-run")
        self.assertIn("would patch chrome/service.cc", r.stdout)
        self.assertIn("line 3 by hand", (self.src / "chrome/service.cc").read_text())
        r = self.apply()
        self.assertIn("patched chrome/service.cc", r.stdout)
        self.assertEqual((self.src / "chrome/service.cc").read_text(), want)

    def test_a_patch_that_does_not_apply_stops_it_and_writes_nothing(self):
        self.series({"good.patch": diff("chrome/service.cc", SERVICE, SERVICE.replace("line 2\n", "line 2 ok\n")),
                     "stale.patch": diff("chrome/service.cc", SERVICE.replace("line 15\n", "line 15 old\n"),
                                         SERVICE.replace("line 15\n", "line 15 new\n"))})
        r = self.apply()
        self.assertEqual(r.returncode, 1)
        self.assertIn("stale.patch doesn't apply", r.stderr)
        self.assertEqual((self.src / "chrome/service.cc").read_text(), SERVICE)


if __name__ == "__main__":
    unittest.main(verbosity=1)
