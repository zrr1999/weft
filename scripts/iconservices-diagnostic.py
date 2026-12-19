"""Recognize the simulated macOS icon conversion fault from Chromium's extension uninstall."""
import json
import sys
from pathlib import Path


def is_icon_diagnostic(path, executable):
    if executable not in ("Weft", "WeftEngine") or not path.name.startswith(f"ExcUserFault_{executable}-"):
        return False
    try:
        with path.open() as stream:
            metadata = json.loads(stream.readline())
            report = json.load(stream)
        if executable == "WeftEngine" and not (
            metadata["bundleID"] == report["bundleInfo"]["CFBundleIdentifier"] == "com.zrr1999.weft.engine"
        ):
            return False
        thread = report["faultingThread"]
        if type(thread) is not int or thread < 0:
            return False
        frames = report["threads"][thread]["frames"]
        symbols = [frame.get("symbol") for frame in frames]
        return (
            metadata["is_simulated"] == report["isSimulated"] == 1
            and report["procName"] == executable
            and report["os_fault"]["subsystem"] == "com.apple.iconservices"
            and report["exception"]["type"] == "EXC_GUARD"
            and report["exception"]["subtype"] == "GUARD_TYPE_USER"
            and report["termination"]["namespace"] == "LIBSYSTEM"
            and report["termination"]["indicator"] == "Application Triggered Fault"
            and symbols.index("-[ISMutableIcns(ImageCoding) addCGImage:scale:error:]")
            < symbols.index("-[NSWorkspace setIcon:forFile:options:]") < symbols.index("ChromeMain")
        )
    except (OSError, ValueError, TypeError, AttributeError, KeyError, IndexError):
        return False  # An unknown or incomplete report must still fail the scenario.


if __name__ == "__main__":
    executable = sys.argv[2] if len(sys.argv) > 2 else "Weft"
    sys.exit(0 if is_icon_diagnostic(Path(sys.argv[1]), executable) else 1)
