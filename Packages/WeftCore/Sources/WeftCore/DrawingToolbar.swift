import CoreGraphics
import Foundation

extension CaptureDrawing.Tool {
    /// The key that picks the tool while the canvas has the keyboard (Arc 1.173.1, 17 Nov 2026:
    /// the letters Arc draws in the buttons; R, O and V were pressed and picked the rectangle,
    /// the ellipse and the pointer).
    public var key: Character {
        switch self {
        case .pointer: "v"
        case .image: "i"
        case .text: "t"
        case .ellipse: "o"
        case .rectangle: "r"
        case .arrow: "a"
        case .freehand: "p"
        }
    }

    /// The letter in the button's corner while the pointer is over it or the tool is picked.
    /// Arc's pointer button shows none.
    public var keyHint: String? { self == .pointer ? nil : String(key) }

    /// The tool a key press picks: its letter alone, in either case. With ⌘, ⌃ or ⌥ the press is
    /// a shortcut or another character, not a tool.
    public static func picked(byKey characters: String, command: Bool = false, control: Bool = false, option: Bool = false) -> CaptureDrawing.Tool? {
        guard !command, !control, !option, characters.count == 1, let c = characters.lowercased().first else { return nil }
        return allCases.first { $0.key == c }
    }
}

/// Layout and hover feedback for the seven capture tools.
public enum DrawingToolbarLayout {

    /// A button's backing: nothing, the pointer over it, or the picked tool.
    public enum Fill: Equatable, Sendable { case none, hovered, picked }

    public struct Look: Equatable, Sendable {
        public var fill: Fill
        /// The key letter in the corner, if it shows.
        public var hint: String?
        public init(fill: Fill, hint: String?) { (self.fill, self.hint) = (fill, hint) }
    }

    public static let height: CGFloat = 44
    public static let inset: CGFloat = 4
    public static let button: CGFloat = 36
    public static let pitch: CGFloat = 38
    /// The letter: 10 pt bold, its right edge this far inside the button's and its baseline this
    /// far above the button's bottom.
    public static let hintSize: CGFloat = 10
    public static let hintTrailing: CGFloat = 5.5
    public static let hintBaseline: CGFloat = 4.2

    public static var width: CGFloat { inset * 2 + CGFloat(CaptureDrawing.Tool.allCases.count - 1) * pitch + button }

    public static func rect(of tool: CaptureDrawing.Tool) -> CGRect {
        let index = CaptureDrawing.Tool.allCases.firstIndex(of: tool)!
        return CGRect(x: inset + CGFloat(index) * pitch, y: inset, width: button, height: button)
    }

    public static func item(at point: CGPoint) -> CaptureDrawing.Tool? {
        CaptureDrawing.Tool.allCases.first { rect(of: $0).contains(point) }
    }

    public static func look(of tool: CaptureDrawing.Tool, picked: CaptureDrawing.Tool, hovered: CaptureDrawing.Tool?) -> Look {
        let isPicked = tool == picked, isHovered = tool == hovered
        return Look(fill: isPicked ? .picked : isHovered ? .hovered : .none,
                    hint: isPicked || isHovered ? tool.keyHint : nil)
    }
}
