#!/usr/bin/env python3
"""Check the shipped Simplified Chinese catalogs and Swift compiler localization output."""

import argparse
import collections
import json
import plistlib
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QUOTED = r'"(?:\\.|[^"\\])*"'
FORMAT = re.compile(r"%%|%(?:(\d+)\$)?[-+ #0]*(?:\d+|\*)?(?:\.(?:\d+|\*))?(ll|hh|l|h|z|t|j|L)?([@diuoxXfFeEgGaAcsp])")
APPKIT_LITERAL = re.compile(
    r'(?:\b(?:NSMenuItem|NSMenu|UIAlertAction|UIAlertController|AppDialog)\(\s*title:'
    r'|\b(?:DialogAction|showToast|showCommandToast|SettingsFootnote)\(|\b(?:panel|alert)\.(?:title|message|prompt)\s*='
    r'|\bNSTextField\(\s*labelWithString:|\bsetAccessibility(?:Label|Help|Value)\('
    r'|\.(?:toolTip|placeholderString|informativeText|messageText)\s*=)\s*"((?:\\.|[^"\\\n])+)"'
)


def unique_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate catalog key {key!r}")
        result[key] = value
    return result


def string_units(localization):
    if "stringUnit" in localization:
        yield localization["stringUnit"]
    for variants in localization.get("variations", {}).values():
        for variant in variants.values():
            yield from string_units(variant)


def read_catalog(path, info=None):
    catalog = json.loads(path.read_bytes(), object_pairs_hook=unique_keys)
    if catalog["sourceLanguage"] != "en":
        raise ValueError(f"{path}: the development language is English")
    keys = set()
    for key, entry in catalog["strings"].items():
        locales = entry.get("localizations", {})
        chinese = locales.get("zh-Hans", {})
        units = list(string_units(chinese))
        if not units and not re.search(r"[A-Za-z]", FORMAT.sub("", key)):
            continue  # Standalone numbers, punctuation and formatting placeholders.
        plurals = chinese.get("variations", {}).get("plural")
        if plurals is not None and "other" not in plurals:
            raise ValueError(f"{path}: missing zh-Hans plural form 'other' for {key!r}")
        if not units or any(u["state"] != "translated" or not u["value"].strip() for u in units):
            raise ValueError(f"{path}: missing or unreviewed zh-Hans translation for {key!r}")
        source = locales.get("en", {}).get("stringUnit", {}).get("value", key)
        if info is not None and key.endswith("UsageDescription") and source != info.get(key):
            raise ValueError(f"{path}: English {key} differs from Info.plist")
        tokens = r"\$\{applicationName\}|\{(?:org|icon)\}"
        for unit in units:
            value = unit["value"]
            if arguments(source) != arguments(value):
                raise ValueError(f"{path}: different format arguments in {key!r} and {value!r}")
            if collections.Counter(re.findall(tokens, source)) != collections.Counter(re.findall(tokens, value)):
                raise ValueError(f"{path}: different substitution tokens for {key!r}")
        keys.add(key)
    return keys


def check_bundle(bundle, catalogs):
    if not bundle.is_dir():
        raise ValueError(f"missing product bundle: {bundle}")
    if (bundle / "Contents").is_dir():
        root = bundle / "Contents/Resources"
        names = ("Localizable", "LiveFolderPlugins", "macOS InfoPlist")
    else:
        root = bundle
        names = ("Localizable",) if bundle.suffix == ".appex" else ("Localizable", "AppShortcuts", "iOS InfoPlist")
    with tempfile.TemporaryDirectory() as temporary:
        reference = Path(temporary)
        for name in names:
            subprocess.run(["xcrun", "xcstringstool", "compile", catalogs[name], "--output-directory",
                            reference, "--serialization-format", "binary"], check=True)
        for compiled in reference.glob("*.lproj/*.strings*"):
            relative = compiled.relative_to(reference)
            shipped = plistlib.loads((root / relative).read_bytes())
            for key, value in plistlib.loads(compiled.read_bytes()).items():
                if shipped.get(key) != value:
                    raise ValueError(f"{bundle}: missing or outdated {relative} entry {key!r}")


def arguments(template):
    result = collections.Counter()
    ordinal = 0
    for match in FORMAT.finditer(template):
        if match[0] == "%%":
            continue
        ordinal += 1
        result[int(match[1] or ordinal), (match[2] or "") + match[3]] += 1
    return result


def swift_keys(directory):
    entries = []
    for path in directory.rglob("*.stringsdata"):
        document = json.loads(path.read_bytes())
        source = Path(document["source"])
        if any(part.endswith("Tests") for part in source.parts):
            continue
        for table, items in document["tables"].items():
            if table in {"Localizable", "AppShortcuts"}:
                for item in items:
                    line = item.get("location", {}).get("startingLine")
                    origin = f"{source.name}:{line}" if line is not None else source.name
                    entries.append((table, item["key"], origin))
    if not entries:
        raise ValueError(f"{directory}: no app localization keys emitted by Swift")
    return entries


def plugin_keys():
    for manifest in sorted((ROOT / "resources/live-folder-plugins").glob("*/manifest.json")):
        metadata = json.loads(manifest.read_bytes())
        for field in ("title", "description"):
            yield metadata["command"][field], manifest
        entry = manifest.parent / metadata["entry"]
        script = entry.read_text()
        for literal in re.findall(rf"weft\.localize\(({QUOTED})\)", script):
            yield json.loads(literal), entry
        # The canonical folder title is also used to recognize pre-localization folders on disk.
        for literal in re.findall(rf"\bfolderTitle:\s*({QUOTED})", script):
            yield json.loads(literal), entry
        # Static presentation fields must also go through the host at runtime.
        for match in re.finditer(
            r'\b(?:menuTitle|title|description|message|invalidTitle|invalidMessage|'
            r'notSignedIn|rateLimited|unexpectedPage|network|emptyText|failureText|warning):\s*"', script
        ):
            raise ValueError(f"{entry}:{script.count(chr(10), 0, match.start()) + 1}: unlocalized plugin field")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stringsdata", type=Path, action="append", default=[])
    parser.add_argument("--bundle", type=Path, action="append", default=[],
                        help="also verify the Chinese resources inside a built .app or .appex")
    args = parser.parse_args()
    mac = ROOT / "resources"
    ios = ROOT / "iOS/Weft/Resources"
    catalogs = {"Localizable": mac / "Localizable.xcstrings",
                "Installer": mac / "dmg/Installer.xcstrings",
                "LiveFolderPlugins": mac / "LiveFolderPlugins.xcstrings",
                "AppShortcuts": ios / "AppShortcuts.xcstrings",
                "iOS InfoPlist": ios / "InfoPlist.xcstrings",
                "macOS InfoPlist": mac / "InfoPlist.xcstrings"}
    plists = {"iOS InfoPlist": ROOT / "iOS/Support/Info.plist", "macOS InfoPlist": mac / "Info.plist"}
    infos = {name: plistlib.loads(path.read_bytes()) for name, path in plists.items()}
    tables = {name: read_catalog(path, infos.get(name)) for name, path in catalogs.items()}
    for bundle in args.bundle:
        check_bundle(bundle, catalogs)
    errors = []
    required = []
    for name, info in infos.items():
        path = plists[name]
        required += [(name, k, path) for k in info if k.endswith("UsageDescription")]
        for action in info.get("UIApplicationShortcutItems", []):
            required += [(name, action[k], path)
                         for k in ("UIApplicationShortcutItemTitle", "UIApplicationShortcutItemSubtitle") if k in action]
    required += [("LiveFolderPlugins", key, path) for key, path in plugin_keys()]
    bindings = ROOT / "Sources/Weft/App/KeyBindings.swift"
    for title in re.findall(rf"KeyAction\(\s*id:\s*{QUOTED},\s*name:\s*({QUOTED})", bindings.read_text()):
        required.append(("Localizable", json.loads(title), bindings.name))
    for directory in args.stringsdata:
        required += swift_keys(directory)
    for table, key, origin in required:
        # Pure punctuation, glyphs and placeholders have no words to translate.
        if key not in tables[table] and re.search(r"[A-Za-z]", FORMAT.sub("", key)):
            errors.append(f"{origin}: missing {table} translation for {key!r}")
    # AppKit takes plain strings, so the compiler cannot register these labels.
    for directory in ("Sources/Weft", "iOS/Weft", "iOS/WeftShare", "iOS/WeftWidgets"):
        for path in (ROOT / directory).rglob("*.swift"):
            source = path.read_text()
            for match in APPKIT_LITERAL.finditer(source):
                key = match[1]
                words = re.sub(r"\\\([^()]*\)", "", key)
                if key != "weft" and re.search(r"[A-Za-z]", words):
                    errors.append(f"{path.relative_to(ROOT)}:{source.count(chr(10), 0, match.start()) + 1}: "
                                  f"AppKit or UIKit displays {key!r} without localization")
    if errors:
        print("\n".join(sorted(set(errors))), file=sys.stderr)
        return 1
    print(f"Checked {sum(map(len, tables.values()))} Chinese strings and "
          f"{len(set((name, key) for name, key, _ in required))} required keys.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, plistlib.InvalidFileException) as error:
        sys.exit(str(error))
