"""Identify the bridge at compile time, so a cached framework cannot stand in for a rebuild."""
import argparse
import hashlib
import mmap
from pathlib import Path
import subprocess
import sys

LAYER = Path("engine/chromium/weft")
HEADERS = (Path("Sources/WeftCEF/include/WeftCEF.h"), Path("Sources/WeftCEF/WeftContentBlocker.h"),
           Path("engine/chromium/hooks/weft_engine_hooks.h"), Path("engine/chromium/hooks/weft_permission_hook.h"))


def fingerprint():
    digest = hashlib.sha256()
    layer = [p for p in LAYER.rglob("*") if p.is_file() and not p.name.startswith(".")]
    for path in sorted([*layer, *HEADERS]):
        digest.update(path.as_posix().encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return "weft-bridge-sha256:" + digest.hexdigest()


def engine_fingerprint(version):
    patches = LAYER.parent / "patches"
    digest = hashlib.sha256(version.encode() + b"\0")
    for line in (patches / "series").read_text().splitlines():
        name = line.strip()
        if name and not name.startswith("#"):
            digest.update(name.encode() + b"\0")
            digest.update(hashlib.sha256((patches / name).read_bytes()).digest())
    return "weft-engine-sha256:" + digest.hexdigest()


def write_bridge(output, version):
    # Compile the identifier in the same translation unit as the event dispatcher.
    # Clang's used attribute keeps it through ThinLTO and dead stripping on Mach-O.
    source = LAYER / "bridge.mm"
    if output.resolve() == source.resolve():
        sys.exit("Write the Chromium checkout's copy, not the original bridge.mm")
    contents = source.read_bytes() + (
        f'\n__attribute__((used)) static const char kWeftBridgeSource[] = "{fingerprint()}";\n'
    ).encode()
    if version:
        contents += (
            f'__attribute__((used)) static const char kWeftEngineSource[] = "{engine_fingerprint(version)}";\n'
        ).encode()
    if not output.exists() or output.read_bytes() != contents:
        output.write_bytes(contents)


def verify(binary, base, version):
    if base and not version and binary.name == "Cra Framework":
        # Existing upstream Cra binaries predate the marker. Only unchanged inputs can use them.
        start = subprocess.check_output(["git", "merge-base", base, "HEAD"], text=True).strip()
        if not subprocess.check_output(["git", "diff", "--name-only", start, "--", LAYER, *HEADERS]):
            print("Bridge inputs unchanged")
            return
    expected = fingerprint()
    with binary.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as image:
        if image.find(expected.encode() + b"\0") < 0:
            sys.exit(f"{binary} does not contain {expected}. Reapply the bridge, rebuild Chromium and "
                     "pin the resulting framework. Changing the release tag alone cannot update the bridge.")
        if version and image.find(engine_fingerprint(version).encode() + b"\0") < 0:
            sys.exit(f"{binary} does not match Chromium {version} and the current patch series. Rebuild Chromium.")
    print(f"{binary}: {expected}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--write", type=Path, help="write the bridge.mm compiled by Chromium")
    mode.add_argument("--verify", type=Path, help="inspect the framework executable")
    parser.add_argument("--base", help="allow a prebuilt framework if bridge inputs are unchanged")
    parser.add_argument("--engine-version", help="also bind the binary to this Chromium version and patch series")
    args = parser.parse_args()
    if args.write:
        write_bridge(args.write, args.engine_version)
    else:
        verify(args.verify, args.base, args.engine_version)
