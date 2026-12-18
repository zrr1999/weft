"""Check the code linked into a framework, including stale builds with a new release pin."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

CHECK = Path(__file__).resolve().parents[1] / "engine/chromium/bridge-source.py"


@unittest.skipUnless(sys.platform == "darwin", "the engine is an Apple silicon framework")
class BridgeSourceTests(unittest.TestCase):
    def test_relink_required_for_a_changed_bridge_or_shared_header(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bridge = root / "engine/chromium/weft/bridge.mm"
            header = root / "Sources/WeftCEF/include/WeftCEF.h"
            for path in (bridge, header, root / "Sources/WeftCEF/WeftContentBlocker.h",
                         root / "engine/chromium/hooks/weft_engine_hooks.h",
                         root / "engine/chromium/hooks/weft_permission_hook.h"):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("// original\n")
            source = root / "built/bridge.mm"
            source.parent.mkdir()
            binary = root / "Cra Framework"

            def run(*args):
                subprocess.run(args, cwd=root, check=True, capture_output=True)

            def check(*args):
                result = subprocess.run([sys.executable, "-I", CHECK, "--verify", binary, *args],
                                        cwd=root, text=True, capture_output=True)
                return result.returncode

            def link(path):
                run("xcrun", "clang++", "-arch", "arm64", "-dynamiclib", "-flto=thin",
                    "-Wl,-dead_strip", path, "-o", binary)

            run("git", "init", "-q")
            run("git", "add", ".")
            run("git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                "-c", "commit.gpgSign=false", "commit", "-qm", "base")
            link(bridge)
            self.assertNotEqual(check("--base", "HEAD"), 0)
            binary = binary.rename(root / "Weft Framework")
            self.assertNotEqual(check("--base", "HEAD"), 0)
            self.assertNotEqual(check(), 0)
            bridge.write_text("int sendKey() { return 1; }\n")
            run(sys.executable, "-I", CHECK, "--write", source)
            link(source)
            self.assertEqual(check("--base", "HEAD"), 0)
            self.assertEqual(check(), 0)
            header.write_text("int sendKey();\n")
            (root / "engine/chromium/RELEASE").write_text("engine-159.0.8154.74-2\n")
            run(sys.executable, "-I", CHECK, "--write", source)
            self.assertNotEqual(check("--base", "HEAD"), 0)
            link(source)
            self.assertEqual(check(), 0)

            # A sync can leave an older framework in out/. The publisher must
            # verify the version and patch set linked into that binary too.
            patches = root / "engine/chromium/patches"
            patches.mkdir()
            (patches / "series").write_text("# patches\nbackport.patch\n")
            backport = patches / "backport.patch"
            backport.write_text("first\n")
            version = ("--engine-version", "159.0.8154.108")
            self.assertNotEqual(check(*version), 0)
            run(sys.executable, "-I", CHECK, "--write", source, *version)
            stamped = source.read_text()

            # A matching source stamp alone cannot prove Chromium linked the
            # new Keychain object. A stale object would open Cra's credentials.
            def with_service(name):
                source.write_text(stamped + f'__attribute__((used)) static const char service[] = "{name}";\n')
                link(source)

            with_service("Cra Safe Storage")
            self.assertNotEqual(check(*version), 0)
            with_service("Chromium Safe Storage")
            self.assertNotEqual(check(*version), 0)
            with_service("Weft Safe Storage")
            self.assertEqual(check(*version), 0)
            self.assertNotEqual(check("--engine-version", "159.0.8154.74"), 0)
            backport.write_text("updated\n")
            self.assertNotEqual(check(*version), 0)
            self.assertEqual(check(), 0)  # The bridge itself has not changed.
            backport.write_text("first\n")
            (patches / "series").write_text("")
            self.assertNotEqual(check(*version), 0)


if __name__ == "__main__":
    unittest.main()
