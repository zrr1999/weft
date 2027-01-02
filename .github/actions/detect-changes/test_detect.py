"""Exercise scope selection on actual Git trees, including merge group bases."""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

DETECT = Path(__file__).with_name("detect.py").resolve()


DOCS = {"docs_only": "true"}
FULL = {"docs_only": "false"}


class ScopeTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        # Commit hooks can supply an index that belongs to the calling repo.
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.git("init", "-q")
        self.base = self.commit("docs/guide.md")

    def git(self, *args):
        return subprocess.check_output(
            ["git", *args], cwd=self.root, env=self.env, text=True
        ).strip()

    def commit(self, *paths):
        for name in paths:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("a") as file:
                file.write("change\n")
        self.git("add", "-A")
        self.git(
            "-c", "user.name=CI", "-c", "user.email=ci@example.org",
            "commit", "-qm", "fixture", "--allow-empty", "--no-gpg-sign",
        )
        return self.git("rev-parse", "HEAD")

    def scope(self, base, head, event="pull_request"):
        raw = subprocess.check_output(
            [sys.executable, "-I", str(DETECT), base, head, event],
            cwd=self.root, env=self.env, text=True,
        )
        return dict(line.split("=") for line in raw.splitlines())

    def test_verified_range(self):
        head = self.commit("docs/guide.md", "docs/参考.md")
        for event in ("pull_request", "merge_group"):
            self.assertEqual(self.scope(self.base, head, event), DOCS)
            self.assertEqual(self.scope(head, head, event), FULL)
            self.assertEqual(self.scope(self.base, self.base, event), FULL)
        self.assertEqual(self.scope(head, self.commit()), FULL)

    def test_deletion_rename_and_symlink(self):
        guide = self.root / "docs/guide.md"
        guide.rename(self.root / "docs/new.md")
        head = self.commit()
        self.assertEqual(self.scope(self.base, head), FULL)
        guide.symlink_to("new.md")
        self.assertEqual(self.scope(head, self.commit()), FULL)

    def test_non_doc_beyond_first_page(self):
        head = self.commit(*(f"docs/{i}.md" for i in range(301)), "src/code")
        self.assertEqual(self.scope(self.base, head, "merge_group"), FULL)

    def test_contract_files_and_unrelated_markdown(self):
        base = self.base
        for path in ("docs/release-checklist.md", "docs/releases/1.md", "Tests/input.md", "LICENSE"):
            head = self.commit("README.md", path)
            self.assertEqual(self.scope(base, head), FULL)
            base = head

    def test_push_uses_the_entire_ancestor_range(self):
        source = self.commit("Sources/App.swift")
        guide = self.commit("README.md")
        head = self.commit("docs/guide.md")
        self.assertEqual(self.scope(source, head, "push"), DOCS)
        self.assertEqual(self.scope(self.base, head, "push"), FULL)
        self.assertEqual(self.scope(guide, head, "push"), DOCS)
        self.assertEqual(self.scope("0" * 40, head, "push"), FULL)

if __name__ == "__main__":
    unittest.main()
