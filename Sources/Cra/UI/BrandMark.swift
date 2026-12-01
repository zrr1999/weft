import SwiftUI

struct BrandMark: View {
    var size: CGFloat = 48
    var mono = false

    private static let colour = load("weft-mark")
    static let monochrome = load("weft-mark-mono")

    private static func load(_ name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "brand") else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        if let image = mono ? Self.monochrome : Self.colour {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityLabel("weft")
        }
    }
}
