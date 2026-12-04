import CoreGraphics
import Foundation
import ImageIO
import Testing

/// The bundled icon follows system appearances and stays legible at Dock sizes.
struct AppIconCatalogTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/739")) func theBundledIconHasALightADarkAndATintedLook() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("weft-app-icon-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let compiled = try Self.run(Self.root.appendingPathComponent("scripts/compile-app-icon.sh").path, out.path)
        #expect(compiled.status == 0, "compile-app-icon.sh: \(compiled.output)")

        let plist = try #require(NSDictionary(contentsOf: out.appendingPathComponent("partial.plist")))
        #expect(plist["CFBundleIconName"] as? String == "AppIcon")

        let info = try Self.run("/usr/bin/xcrun", "--sdk", "macosx", "assetutil", "--info", out.appendingPathComponent("Assets.car").path)
        let entries = try #require(try JSONSerialization.jsonObject(with: Data(info.output.utf8)) as? [[String: Any]])
        let looks = Set(entries.filter { $0["AssetType"] as? String == "IconImageStack" && $0["Name"] as? String == "AppIcon" }
            .compactMap { $0["Appearance"] as? String })
        #expect(looks.isSuperset(of: ["NSAppearanceNameAqua", "NSAppearanceNameDarkAqua", "ISAppearanceTintable"]), "\(looks)")
    }

    private static let adaptiveIcons = ["AppIcon.icon", "AppIcon-Original.icon"]

    private static func design(_ name: String) throws -> [String: Any] {
        let url = root.appendingPathComponent("resources/\(name)/icon.json")
        return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/739"))
    func bothAdaptiveIconsKeepTheirSystemHighlights() throws {
        for name in Self.adaptiveIcons {
            let icon = try Self.design(name)
            #expect(Set(icon["features"] as? [String] ?? []) == ["refractivity", "specular-location"])
            let groups = try #require(icon["groups"] as? [[String: Any]])
            #expect(!groups.isEmpty && groups.count <= 4)
            for group in groups { #expect(group["specular"] as? String == "inside") }
        }
    }

    /// Icon Composer can draw stroked SVGs that Finder clips or fills differently.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/935"))
    func theAdaptiveIconsUseTheFilledPathsOfTheMark() throws {
        let mark = try Self.drawing(at: Self.root.appendingPathComponent("resources/brand/weft-mark.svg"))
        let paths = try mark.elements(forLocalName: "path", uri: mark.uri).map { path in
            (try #require(path.attribute(forName: "id")?.stringValue), try #require(path.attribute(forName: "d")?.stringValue))
        }
        for name in Self.adaptiveIcons {
            let groups = try #require(try Self.design(name)["groups"] as? [[String: Any]])
            let layers = groups.flatMap { $0["layers"] as? [[String: Any]] ?? [] }
            #expect(layers.compactMap { $0["name"] as? String } == paths.map { $0.0 })
            for (layer, expected) in zip(layers, paths) {
                let file = try #require(layer["image-name"] as? String)
                let svg = try Self.drawing(at: Self.root.appendingPathComponent("resources/\(name)/Assets/\(file)"))
                let shapes = (svg.children ?? []).compactMap { $0 as? XMLElement }
                #expect(shapes.count == 1)
                let shape = try #require(shapes.first)
                #expect(shape.localName == "path" && shape.attribute(forName: "d")?.stringValue == expected.1)
                #expect(shape.attribute(forName: "stroke") == nil && shape.attribute(forName: "fill")?.stringValue != "none")
            }
        }
    }

    private static func drawing(at url: URL) throws -> XMLElement {
        try #require(XMLDocument(contentsOf: url, options: []).rootElement())
    }

    /// Read the shipped pixels at 16 px. Both valleys of the W must survive against the
    /// space between them, including on Original's light tile where contrast is reversed.
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/935"))
    func bothValleysAreVisibleAtMenuSize() throws {
        for (name, polarity) in [("segments-glass", 1), ("original", -1)] {
            let url = Self.root.appendingPathComponent("resources/app-icons/\(name).png")
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            var pixels = [UInt8](repeating: 0, count: 16 * 16)
            try pixels.withUnsafeMutableBytes { buffer in
                let context = try #require(CGContext(data: buffer.baseAddress, width: 16, height: 16, bitsPerComponent: 8,
                    bytesPerRow: 16, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            }
            let row = 9 * 16
            for x in [6, 10] {
                #expect(polarity * (Int(pixels[row+x]) - Int(pixels[row+8])) > 40, "\(name) loses a fold at 16 px")
            }
        }
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/935"))
    func theRibbonKeepsItsMarginInBothAdaptiveIcons() throws {
        for name in Self.adaptiveIcons {
            let folder = Self.root.appendingPathComponent("resources/\(name)/Assets")
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                let layer = try Self.drawing(at: file)
                #expect(layer.attribute(forName: "viewBox")?.stringValue == "-10 -10 84 84")
            }
        }
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/935"))
    func theThreeInksStaySolidAndSupportTinting() throws {
        for name in Self.adaptiveIcons {
            let groups = try #require(try Self.design(name)["groups"] as? [[String: Any]])
            var inks = Set<String>()
            for group in groups {
                #expect((group["translucency"] as? [String: Any])?["enabled"] as? Bool == false)
                #expect(group["blur-material"] as? Double == 0)
                let layers = try #require(group["layers"] as? [[String: Any]])
                for layer in layers {
                    let fills = try #require(layer["fill-specializations"] as? [[String: Any]])
                    let light = try #require(fills.first { $0["appearance"] == nil }?["value"] as? [String: String])
                    let ink = try #require(light["solid"])
                    #expect(ink.hasSuffix(",1.00000"))
                    inks.insert(ink)
                    #expect(fills.contains { $0["appearance"] as? String == "tinted" })
                }
            }
            #expect(inks.count == 3)
        }
    }

    private static func run(_ tool: String, _ arguments: String...) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
