#!/bin/bash
# Draw the default and Original palettes using the same macOS rendering the Dock uses.
# The default Icon Composer bundle also supplies the iPhone’s adaptive Home Screen icon.
#   scripts/render-app-icon-preview.sh
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CATALOG=iOS/Weft/Resources/Assets.xcassets

# mac_tile <icon> <png>: 512 px, the tile 412 px and centred, as macOS draws it on its grid.
mac_tile() {
  scripts/render-icon-as-macos.sh "$1" "$2" 512
  echo "$2"
}

# phone <icon> <png> <size>: the tile alone, square, at <size> px. macOS rounds the tile's corners; the iPhone's pickers
# and Home Screen round their own, so the corners get the icon's own background (its top-to-bottom gradient, teal or
# flax) and the alpha channel goes, as App Store Connect wants for every icon picture.
phone() {
  scripts/render-icon-as-macos.sh "$1" "$TMP/mac.png" 1024
  swift - "$TMP/mac.png" "$2" "$3" "$PWD/$1/icon.json" <<'SWIFT'
import AppKit
let args = CommandLine.arguments
let size = Int(args[3])!
// The tile on Apple's grid: 824 of 1024 px from 100 px in.
let image = NSImage(contentsOfFile: args[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let scale = CGFloat(image.width) / 1024
let tile = image.cropping(to: CGRect(x: 100 * scale, y: 100 * scale, width: 824 * scale, height: 824 * scale))!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.interpolationQuality = .high
// The icon's background, "srgb:r,g,b,a" or "gray:w,a" stops from the top of the tile to its bottom.
let icon = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[4]))) as! [String: Any]
let stops = ((icon["fill"] as? [String: Any])?["linear-gradient"] as? [String] ?? ["gray:1,1"]).map { stop -> CGColor in
    let parts = stop.split(separator: ":"), v = parts[1].split(separator: ",").map { CGFloat(Double($0)!) }
    return parts[0] == "gray" ? CGColor(srgbRed: v[0], green: v[0], blue: v[0], alpha: 1) : CGColor(srgbRed: v[0], green: v[1], blue: v[2], alpha: 1)
}
let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: (stops.count > 1 ? stops : stops + stops) as CFArray, locations: nil)!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])
context.draw(tile, in: CGRect(x: 0, y: 0, width: size, height: size))
try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: args[2]))
SWIFT
  echo "$2"
}

mac_tile resources/AppIcon.icon resources/app-icons/segments-glass.png
rm -rf iOS/Weft/Resources/AppIcon.icon
cp -R resources/AppIcon.icon iOS/Weft/Resources/AppIcon.icon
echo "iOS/Weft/Resources/AppIcon.icon"
phone resources/AppIcon.icon "$CATALOG/AppIcon-Preview.imageset/icon.png" 1024

mac_tile resources/AppIcon-Original.icon resources/app-icons/original.png
phone resources/AppIcon-Original.icon "$CATALOG/AppIcon-Original.appiconset/AppIcon.png" 1024
phone resources/AppIcon-Original.icon "$CATALOG/AppIcon-Original-Preview.imageset/icon.png" 512
