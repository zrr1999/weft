// Render the installer at 144 dpi. Finder places its icons at the positions in resources/dmg/settings.py.
//   swift scripts/make-dmg-background.swift
import Cocoa

let W: CGFloat = 800, H: CGFloat = 400, scale: CGFloat = 2

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)  // points, so the PNG is written at 144 dpi
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let art = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("resources/brand/weft-weave.jpg")
guard let backdrop = NSImage(contentsOf: art) else { fatalError("Missing installer artwork at \(art.path)") }
backdrop.draw(in: NSRect(x: 0, y: 0, width: W, height: H))

let size: CGFloat = 17
let ink = NSColor.white, grey = NSColor.white.withAlphaComponent(0.82)
let regular = NSFont.systemFont(ofSize: size, weight: .regular)
let bold = NSFont.systemFont(ofSize: size, weight: .semibold)
let line = NSMutableAttributedString()
for (text, strong) in [("To install, drag ", false), ("weft", true), (" to ", false), ("Applications", true)] {
    line.append(NSAttributedString(string: text, attributes: [
        .font: strong ? bold : regular, .foregroundColor: strong ? ink : grey, .kern: -0.1,
    ]))
}
let textSize = line.size()
line.draw(at: NSPoint(x: (W - textSize.width) / 2, y: H - 53 - textSize.height / 2))

// Chevrons: three, fading in toward Applications, centred between the icons.
let chevronY = H - 193, step: CGFloat = 16.5, half: CGFloat = 10
for (i, alpha) in [0.22, 0.5, 1.0].enumerated() {
    let x = W / 2 - step + CGFloat(i) * step
    let p = NSBezierPath()
    p.move(to: NSPoint(x: x - 4.5, y: chevronY + half))
    p.line(to: NSPoint(x: x + 4.5, y: chevronY))
    p.line(to: NSPoint(x: x - 4.5, y: chevronY - half))
    p.lineWidth = 3.4
    p.lineCapStyle = .round
    p.lineJoinStyle = .round
    ink.withAlphaComponent(alpha).setStroke()
    p.stroke()
}

NSGraphicsContext.restoreGraphicsState()
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "resources/dmg/background.png")
try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
try rep.representation(using: .png, properties: [:])!.write(to: out)
print("Wrote \(out.path)")
