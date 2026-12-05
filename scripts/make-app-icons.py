#!/usr/bin/env python3
"""Export the weft mark, Dock presets and iPhone assets from one drawing."""
import json
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BRAND = ROOT / "resources/brand"
PHONE = ROOT / "iOS/Weft/Resources"
CATALOG = PHONE / "Assets.xcassets"
MARK = BRAND / "weft-mark.svg"
# Top and bottom of the tile, then the fold, ribbon and shuttle of the W.
# Keys are persisted by the Dock and the iOS alternate-icon API.
PALETTES = {
    "segments":     ("235052", "102c32", "55b7aa", "a1efd5", "f4cd91"),
    "original":     ("faf3de", "e1d5b9", "518e86", "185958", "ad652e"),
    "midnight":     ("212d47", "101527", "607cbb", "c3d6fa", "f2c998"),
    "mono":         ("484c50", "24282e", "aeaead", "f7f5ef", "d8d8d5"),
    "violet":       ("4d3965", "292338", "a48dbf", "ebd8f6", "efbd99"),
    "candy":        ("ffdbda", "eda2a7", "b14963", "7c294b", "a75a1d"),
    "hologram":     ("e0f4ef", "bcbfe3", "6885b1", "3d426c", "875194"),
    "neon":         ("25274c", "12172c", "946ee6", "98f9df", "fd87af"),
    "fluted-glass": ("d6e9e7", "a6c7cf", "527f8c", "244a5c", "497065"),
    "schoolbook":   ("6c3740", "412332", "d4907a", "ffe1b9", "eeab52"),
    "colorful":     ("3b485e", "263041", "8ecedf", "ffc69b", "ee8ca0"),
    "canary":       ("ffe291", "e3b756", "a46b32", "503a30", "8e482a"),
    "early-birds":  ("4c6376", "303e54", "8ab9c2", "fae2ca", "f3ac8e"),
}

def svg(body, viewbox="0 0 64 64", size=1024):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
            f'viewBox="{viewbox}">\n{body}\n</svg>\n')

def paths(layers, colours):
    return "\n".join(f'  <path d="{d}" fill="#{colour}"/>' for (_, d), colour in zip(layers, colours))

def tile(layers, palette, dock=False, square=False):
    top, bottom, *colours = palette
    paint = (f'<defs><linearGradient id="tile" x2="0" y2="1">'
             f'<stop stop-color="#{top}"/><stop offset="1" stop-color="#{bottom}"/>'
             f'</linearGradient></defs>')
    rect = f'<rect width="64" height="64" rx="{0 if square else 14.3}" fill="url(#tile)"/>'
    # This artboard is also used by Icon Composer.
    mark = f'<svg width="64" height="64" viewBox="-10 -10 84 84">\n{paths(layers, colours)}\n</svg>'
    picture = paint + "\n" + rect + "\n" + mark
    if dock:
        picture = f'<svg x="100" y="100" width="824" height="824" viewBox="0 0 64 64">{picture}</svg>'
        return svg(picture, viewbox="0 0 1024 1024")
    return svg(picture)

def write_png(art, size, destination):
    subprocess.run(["rsvg-convert", "--width", str(size), "--height", str(size),
                    "--output", str(destination)], input=art.encode(), check=True)

def srgb(hex_colour):
    channels = [int(hex_colour[i:i+2], 16) / 255 for i in (0, 2, 4)]
    return "srgb:" + ",".join(f"{c:.5f}" for c in channels) + ",1.00000"

def composer(folder, layers, palette):
    assets = folder / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    top, bottom, *colours = palette
    groups = []
    for (name, d), colour in zip(layers, colours):
        filename = f"{name}.svg"
        (assets / filename).write_text(svg(f'  <path d="{d}"/>', viewbox="-10 -10 84 84"))
        groups.append({
            "name": name,
            "layers": [{"name": name, "image-name": filename, "fill-specializations": [
                {"value": {"solid": srgb(colour)}},
                {"appearance": "tinted", "value": {"solid": "gray:0.85,1.0"}},
            ]}],
            "specular": "inside", "blur-material": 0,
            "shadow": {"kind": "neutral", "opacity": 0},
            "translucency": {"enabled": False, "value": 0},
        })
    icon = {
        "features": ["refractivity", "specular-location"],
        "fill": {"linear-gradient": [srgb(top), srgb(bottom)],
                 "orientation": {"start": {"x": 0.5, "y": 1}, "stop": {"x": 0.5, "y": 0}}},
        "groups": groups,
        "supported-platforms": {"squares": "shared", "circles": ["watchOS"]},
    }
    (folder / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")

def main():
    layers = [(p.attrib["id"], p.attrib["d"]) for p in ET.parse(MARK).getroot()]
    (BRAND / "weft-mark-mono.svg").write_text(svg(paths(layers, ["000000"] * len(layers)), size=256))
    for imageset in [CATALOG / "LaunchMark.imageset", ROOT / "iOS/WeftWidgets/Assets.xcassets/WidgetMark.imageset"]:
        shutil.copyfile(MARK, imageset / MARK.name)

    desktop = ROOT / "resources/app-icons"
    for name, palette in PALETTES.items():
        if name in ("segments", "original"):
            folder = "AppIcon.icon" if name == "segments" else "AppIcon-Original.icon"
            composer(ROOT / "resources" / folder, layers, palette)
        if name == "segments":
            primary = tile(layers, palette)
            (ROOT / "brand/weft-icon.svg").write_text(primary)
            write_png(primary, 32, BRAND / "weft-product-32.png")
        if name != "original":
            write_png(tile(layers, palette, dock=True), 512, desktop / f"{name}.png")
        if name not in ("segments", "original"):
            mobile = "AppIcon-" + name.title().replace("-", "")
            phone_icon = tile(layers, palette, square=True)
            write_png(phone_icon, 1024, CATALOG / f"{mobile}.appiconset/AppIcon.png")
            write_png(phone_icon, 512, CATALOG / f"{mobile}-Preview.imageset/icon.png")

    # Use the platform renderer for both adaptive icons, their picker previews
    # and the .icns also used by Chromium and the developer build.
    subprocess.run([ROOT / "scripts/render-app-icon-preview.sh"], cwd=ROOT, check=True)
    with tempfile.TemporaryDirectory() as output:
        subprocess.run([ROOT / "scripts/compile-app-icon.sh", output], cwd=ROOT, check=True)
        shutil.copyfile(Path(output) / "AppIcon.icns", ROOT / "resources/AppIcon.icns")

if __name__ == "__main__":
    main()
