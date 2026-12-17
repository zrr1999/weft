import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("publish_release", ROOT / "scripts/publish-release.py")
release = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release)


class ReleaseSourceTests(unittest.TestCase):
    def test_display_checks_wait_for_the_parallel_workers(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scripts = root / "scripts"
            scripts.mkdir()
            for name in ("scenario.sh", "engine-framework.sh", "scenario-line.sh"):
                (scripts / name).symlink_to(ROOT / "scripts" / name)
            (root / "Tests").symlink_to(ROOT / "Tests")
            display = ["find-bar-focus", "middle-click-page", "background-tab-autoplay",
                       "back-forward-menu", "debugger-infobar", "page-pre-frame-canvas",
                       "shortcut-priority", "control-shortcut-routing", "native-window-shortcuts",
                       "toolbar-back-sidebar-hidden", "little-window-back-inactive",
                       "theme-inactive-ground", "theme-gradient-see-through",
                       "pip-document-window", "library-swipe-out-still-pointer"]
            # One worker makes the order observable without sleeps. Run the real scheduler
            # and record each child launch in place of starting Chromium.
            names = display + ["upload-picker"]
            (scripts / "web-features.py").write_text(f"print(*{names!r})\n")
            worker = scripts / "worker"
            worker.write_text('#!/bin/bash\nif [ "$1" = web-features ]; then source scripts/scenario.sh; '
                              'else echo "$1" >> build/started; fi\n')
            worker.chmod(0o755)
            subprocess.run(["scripts/worker", "web-features"], cwd=root, check=True,
                           env={"PATH": os.environ["PATH"], "WEFT_LANES": "1", "WEFT_RELEASE": "1"},
                           capture_output=True, text=True)
            self.assertEqual((root / "build/started").read_text().splitlines(), ["upload-picker"] + display)

    def test_release_runner_rejects_skipped_web_features(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            scripts = root / "scripts"
            scripts.mkdir()
            for name in ("scenario.sh", "engine-framework.sh", "scenario-line.sh"):
                (scripts / name).symlink_to(ROOT / "scripts" / name)
            (scripts / "web-features.py").write_text('print("unavailable")\n')
            (root / "Tests/Scenarios").mkdir(parents=True)
            (root / "Tests/Fixtures").symlink_to(ROOT / "Tests/Fixtures")
            (root / "Tests/Scenarios/unavailable.scenario").write_text("requires walltime\n")
            result = subprocess.run(["scripts/scenario.sh", "web-features"], cwd=root,
                                    env={"PATH": os.environ["PATH"], "WEFT_RELEASE": "1"},
                                    capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("skipped: unavailable", result.stdout)
            self.assertIn("result: failed", result.stdout)

    def test_only_the_pushed_tag_on_main_can_publish(self):
        with tempfile.TemporaryDirectory() as repo:
            def git(*args):
                return subprocess.check_output(["git", "-c", "user.name=Test", "-c", "user.email=test@example.com",
                                                "-c", "commit.gpgSign=false", "-c", "tag.gpgSign=false", *args],
                                               cwd=repo, text=True).strip()

            def resolve(version, sha=""):
                return subprocess.run(["bash", ROOT / "scripts/release-ref.sh", version, sha],
                                      cwd=repo, text=True, capture_output=True)

            git("init", "-q", "-b", "main")
            git("commit", "-q", "--allow-empty", "-m", "release source")
            initial = git("rev-parse", "HEAD")
            git("tag", "v1.0.0")
            git("tag", "-a", "v1.0.1", "-m", "annotated")
            annotated = git("rev-parse", "refs/tags/v1.0.1")
            git("switch", "-qc", "side")
            git("commit", "-q", "--allow-empty", "-m", "outside main")
            side = git("rev-parse", "HEAD")
            git("tag", "v9.0.0")
            git("switch", "-q", "main")
            git("commit", "-q", "--allow-empty", "-m", "new main")
            head = git("rev-parse", "HEAD")
            for version, event_sha, expected_object in (
                ("1.0.0", initial, initial), ("1.0.1", annotated, annotated), ("v1.0.1", initial, annotated)
            ):
                result = resolve(version, event_sha)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f"commit={initial}\ntag_object={expected_object}\n", result.stdout)
            self.assertEqual(resolve("1.0.0").stdout, f"version=1.0.0\ncommit={head}\ntag_object=\n")
            self.assertEqual(resolve("1.0.1-rc.2+mac.01").returncode, 0)
            for version, sha in (("9.0.0", side), ("1.0.0", side), ("2.0.0", head), ("vv1.0.0", initial),
                                 ("01.0.0", ""), ("1.0.0-01", ""), ("1.0.0+..", ""), ("invalid", "")):
                with self.subTest(version=version, sha=sha):
                    self.assertNotEqual(resolve(version, sha).returncode, 0)


class ReleasePublishTests(unittest.TestCase):
    tag = "v0.1.0"
    repo = "zrr1999/weft"
    commit = "a" * 40

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dist = Path(temp.name)
        for name in release.FILES:
            (self.dist / name).write_text(name)
        feed = (f'<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>'
                f'<sparkle:version>123</sparkle:version><sparkle:shortVersionString>0.1.0</sparkle:shortVersionString>'
                f'<enclosure sparkle:edSignature="signature" url="https://github.com/{self.repo}/releases/download/{self.tag}/weft.zip"/>'
                '</item></channel></rss>')
        (self.dist / "appcast.xml").write_text(feed)
        (self.dist / "appcast-stable.xml").write_text(feed)
        (self.dist / "web-features-arm64.txt").write_text("passed 91, skipped 0, failed 0\nresult: passed\n")
        (self.dist / "snapshots-arm64.txt").write_text("passed 19, failed 0\nresult: passed\n")
        (self.dist / "SHA256SUMS.txt").write_text("".join(
            f"{hashlib.sha256((self.dist / n).read_bytes()).hexdigest()}  {n}\n" for n in ("weft.dmg", "weft.zip")))
        self.state = ""
        self.uploads = {}
        self.events = []
        self.broken_upload = False
        self.moved_after_upload = False
        mock = patch.object(release, "output", side_effect=self.command)
        self.addCleanup(mock.stop)
        self.commands = mock.start()

    def command(self, exe, *args):
        if exe == "git" and args[0] == "ls-remote":
            sha = "b" * 40 if self.moved_after_upload and self.uploads else self.commit
            return f"{sha}\trefs/tags/{self.tag}"
        if exe == "gh" and args[:2] == ("api", "--paginate"):
            return self.state
        if exe == "gh" and args[:2] == ("api", "--method"):
            return "Generated release notes"
        if exe == "gh" and args[0] == "release":
            action = args[1]
            self.events.append(action)
            if action == "create":
                self.assertIn("--draft", args)
                self.state = "true"
            elif action == "upload":
                self.assertEqual(self.state, "true")
                for file in args[4:]:
                    path = Path(file)
                    self.uploads[path.name] = "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()
                if self.broken_upload:
                    self.uploads.pop("weft.zip")
            elif action == "view":
                return json.dumps({"isDraft": self.state == "true",
                                   "assets": [{"name": n, "digest": d} for n, d in self.uploads.items()]})
            elif action == "edit":
                self.assertIn("--draft=false", args)
                self.assertIn("--verify-tag", args)
                self.state = "false"
            else:
                self.fail(args)
            return ""
        self.fail((exe, args))

    def publish(self, obj=None):
        release.publish(self.tag, self.dist, self.repo, self.commit, self.commit if obj is None else obj)

    def test_new_release_and_idempotent_public_retry(self):
        self.publish()
        self.assertEqual(self.events, ["create", "view", "upload", "view", "edit"])
        self.events.clear()
        self.publish()
        self.assertEqual(self.events, ["view"])
        self.uploads["weft.dmg"] = "sha256:other"
        with self.assertRaises(ValueError):
            self.publish()
        self.assertEqual(self.events, ["view", "view"])

    def test_existing_draft_recovers_after_an_incomplete_upload(self):
        self.state = "true"
        self.broken_upload = True
        with self.assertRaisesRegex(ValueError, "weft.zip"):
            self.publish()
        self.assertEqual(self.state, "true")
        self.broken_upload = False
        self.publish()
        uploads = [c.args for c in self.commands.call_args_list if c.args[:3] == ("gh", "release", "upload")]
        self.assertEqual(uploads[-1][5:], (str(self.dist / "weft.zip"),))
        self.assertEqual(self.events, ["view", "upload", "view", "view", "upload", "view", "edit"])

    def test_moved_tag_stays_draft(self):
        self.moved_after_upload = True
        with self.assertRaisesRegex(ValueError, "changed"):
            self.publish()
        self.assertEqual(self.state, "true")

    def test_nightly_requires_its_channel_and_publishes_as_prerelease(self):
        self.tag = "v0.1.1-nightly.20261212.123"
        path = self.dist / "appcast.xml"
        path.write_text(path.read_text().replace("0.1.0", self.tag[1:]))
        (self.dist / "appcast-stable.xml").unlink()
        with self.assertRaisesRegex(ValueError, "channel"):
            self.publish()
        self.commands.assert_not_called()
        path.write_text(path.read_text().replace("<item>", "<item><sparkle:channel>nightly</sparkle:channel>"))
        self.publish()
        self.assertNotIn("appcast-stable.xml", self.uploads)
        self.assertIn("--prerelease=true", self.commands.call_args.args)

    def test_skipped_or_empty_gates_cannot_publish_even_with_a_passing_footer(self):
        for name, summary in [
            ("web-features", "passed 76, skipped 15, failed 0"),
            ("web-features", "passed 0, skipped 0, failed 0"),
            ("snapshots", "passed 0, failed 0"),
            ("snapshots", "passed 18, failed 1"),
            ("snapshots", ""),
        ]:
            with self.subTest(name=name, summary=summary):
                path = self.dist / f"{name}-arm64.txt"
                original = path.read_text()
                path.write_text(f"{summary}\nresult: passed\n")
                with self.assertRaises(ValueError):
                    self.publish()
                path.write_text(original)
        self.commands.assert_not_called()

    def test_manual_rehearsal_and_failures_never_touch_github(self):
        self.publish(obj="")
        for name in ("web-features-arm64.txt", "snapshots-arm64.txt", "weft.dmg", "SHA256SUMS.txt", "appcast.xml"):
            with self.subTest(asset=name):
                p = self.dist / name
                original = p.read_text()
                if name == "appcast.xml":
                    p.write_text(original.replace("0.1.0", "0.1.9"))
                else:
                    p.write_text("result: failed\n")
                with self.assertRaises(ValueError):
                    self.publish()
                p.write_text(original)
        self.commands.assert_not_called()


if __name__ == "__main__":
    unittest.main()
