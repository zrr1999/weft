// Render the installer at 144 dpi. Finder places its icons at the positions in resources/dmg/settings.py.
//   swift scripts/make-dmg-background.swift
import Cocoa

let W: CGFloat = 800, H: CGFloat = 400, scale: CGFloat = 2
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let tables = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: tables) }
let compiler = Process()
compiler.executableURL = root.appendingPathComponent("scripts/compile-localizations.sh")
compiler.arguments = [tables.path, root.appendingPathComponent("resources/dmg/Installer.xcstrings").path]
try compiler.run()
compiler.waitUntilExit()
precondition(compiler.terminationStatus == 0, "Could not compile the installer instructions")

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)  // points, so the PNG is written at 144 dpi
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let art = root.appendingPathComponent("resources/brand/weft-weave.jpg")
guard let backdrop = NSImage(contentsOf: art) else { fatalError("Missing installer artwork at \(art.path)") }
backdrop.draw(in: NSRect(x: 0, y: 0, width: W, height: H))

// Finder uses one background image for every language.
let ink = NSColor.white
let rows: [(String, CGFloat, NSFont, NSColor)] = [
    ("zh-Hans", 42, .systemFont(ofSize: 17, weight: .semibold), ink),
    ("en", 66, .systemFont(ofSize: 15), ink.withAlphaComponent(0.86)),
]
for (language, centerY, font, color) in rows {
    let bundle = Bundle(url: tables.appendingPathComponent("\(language).lproj"))!
    let instruction = bundle.localizedString(forKey: "install.instruction", value: nil, table: "Installer")
    precondition(instruction != "install.instruction", "Missing \(language) installer instruction")
    let line = NSAttributedString(string: instruction, attributes: [.font: font, .foregroundColor: color])
    let size = line.size()
    line.draw(at: NSPoint(x: (W - size.width) / 2, y: H - centerY - size.height / 2))
}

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
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/dmg/background.png")
try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
try rep.representation(using: .png, properties: [:])!.write(to: out)
print("Wrote \(out.path)")
