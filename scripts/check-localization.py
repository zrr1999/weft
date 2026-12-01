#!/usr/bin/env python3
"""Check the shipped Simplified Chinese catalogs and Swift compiler localization output."""

import argparse
import collections
import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
QUOTED = r'"(?:\\.|[^"\\])*"'
PAIR = re.compile(rf"({QUOTED})\s*=\s*({QUOTED});")
FORMAT = re.compile(r"%%|%(?:(\d+)\$)?[-+ #0]*(?:\d+|\*)?(?:\.(?:\d+|\*))?(ll|hh|l|h|z|t|j|L)?([@diuoxXfFeEgGaAcsp])")
APPKIT_LITERAL = re.compile(
    r'(?:\b(?:NSMenuItem|NSMenu|UIAlertAction|UIAlertController|AppDialog)\(\s*title:'
    r'|\b(?:DialogAction|showToast|showCommandToast|SettingsFootnote)\(|\b(?:panel|alert)\.(?:title|message|prompt)\s*='
    r'|\bNSTextField\(\s*labelWithString:|\bsetAccessibility(?:Label|Help|Value)\('
    r'|\.(?:toolTip|placeholderString|informativeText|messageText)\s*=)\s*"((?:\\.|[^"\\\n])+)"'
)


def read_table(path):
    table = {}
    for line_number, line in enumerate(path.read_text().splitlines(), 1):
        if not line.strip() or line.strip().startswith("/*"):
            continue
        match = PAIR.fullmatch(line.strip())
        if not match:
            raise ValueError(f"{path}:{line_number}: malformed string entry")
        key, value = map(json.loads, match.groups())
        if key in table or not value.strip():
            raise ValueError(f"{path}:{line_number}: duplicate key or empty translation for {key!r}")
        table[key] = value
    return table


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
                entries.extend((table, item["key"], f"{source.name}:{item['location']['startingLine']}")
                               for item in items)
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
        for literal in re.findall(rf"cra\.localize\(({QUOTED})\)", script):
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
    args = parser.parse_args()
    locale = ROOT / "resources/zh-Hans.lproj"
    ios = ROOT / "iOS/Cra/Resources/zh-Hans.lproj"
    tables = {"Localizable": read_table(locale / "Localizable.strings"),
              "LiveFolderPlugins": read_table(locale / "LiveFolderPlugins.strings"),
              "AppShortcuts": read_table(ios / "AppShortcuts.strings"),
              "iOS InfoPlist": read_table(ios / "InfoPlist.strings"),
              "macOS InfoPlist": read_table(locale / "InfoPlist.strings")}
    errors = []
    for name, table in tables.items():
        for key, value in table.items():
            if arguments(key) != arguments(value):
                errors.append(f"{name}: different format arguments in {key!r} and {value!r}")
            tokens = r"\$\{applicationName\}|\{(?:org|icon)\}"
            if collections.Counter(re.findall(tokens, key)) != collections.Counter(re.findall(tokens, value)):
                errors.append(f"{name}: different substitution tokens for {key!r}")
    required = []
    for platform, path in (("iOS", "iOS/Support/Info.plist"), ("macOS", "resources/Info.plist")):
        with (ROOT / path).open("rb") as file:
            info = plistlib.load(file)
        required += [(f"{platform} InfoPlist", k, path) for k in info if k.endswith("UsageDescription")]
        for action in info.get("UIApplicationShortcutItems", []):
            required += [(f"{platform} InfoPlist", action[k], path)
                         for k in ("UIApplicationShortcutItemTitle", "UIApplicationShortcutItemSubtitle") if k in action]
    required += [("LiveFolderPlugins", key, path) for key, path in plugin_keys()]
    for directory in args.stringsdata:
        required += swift_keys(directory)
    for table, key, origin in required:
        # Pure punctuation, glyphs and placeholders have no words to translate.
        if key not in tables[table] and re.search(r"[A-Za-z]", FORMAT.sub("", key)):
            errors.append(f"{origin}: missing {table} translation for {key!r}")
    # AppKit takes plain strings, so the compiler cannot register these labels.
    for directory in ("Sources/Cra", "iOS/Cra", "iOS/CraShare", "iOS/CraWidgets"):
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
    except ValueError as error:
        sys.exit(str(error))
