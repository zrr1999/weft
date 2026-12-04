import CoreGraphics
import WeftCore
import Testing

/// Arc's CaptureDrawing toolbar (Arc 1.173.1, 17 Nov 2026): the tools' keys, where the buttons sit and
/// what each shows under the pointer.
struct DrawingToolbarTests {
    @Test func eachToolHasArcsKey() {
        #expect(CaptureDrawing.Tool.allCases.map(\.key) == ["v", "i", "t", "o", "r", "a", "p"])
        #expect(CaptureDrawing.Tool.picked(byKey: "r") == .rectangle)
        #expect(CaptureDrawing.Tool.picked(byKey: "O") == .ellipse)
        #expect(CaptureDrawing.Tool.picked(byKey: "v") == .pointer)
        #expect(CaptureDrawing.Tool.picked(byKey: "p") == .freehand)
    }

    @Test func aShortcutOrAnotherKeyPicksNoTool() {
        #expect(CaptureDrawing.Tool.picked(byKey: "r", command: true) == nil)
        #expect(CaptureDrawing.Tool.picked(byKey: "a", control: true) == nil)
        #expect(CaptureDrawing.Tool.picked(byKey: "p", option: true) == nil)
        #expect(CaptureDrawing.Tool.picked(byKey: "x") == nil)
        #expect(CaptureDrawing.Tool.picked(byKey: "") == nil && CaptureDrawing.Tool.picked(byKey: "rr") == nil)
    }

    @Test func thePointersButtonShowsNoLetter() {
        #expect(CaptureDrawing.Tool.pointer.keyHint == nil)
        #expect(CaptureDrawing.Tool.freehand.keyHint == "p")
    }

    @Test func buttonsSitWhereArcsDo() {
        typealias L = DrawingToolbarLayout
        #expect(L.rect(of: .pointer) == CGRect(x: 4, y: 4, width: 36, height: 36))
        #expect(L.rect(of: .image).minX == 42)
        #expect(L.rect(of: .freehand) == CGRect(x: 232, y: 4, width: 36, height: 36))
        #expect(L.width == 272 && L.height == 44)
    }

    @Test func aPointFindsItsButton() {
        typealias L = DrawingToolbarLayout
        #expect(L.item(at: CGPoint(x: 20, y: 20)) == .pointer)
        #expect(L.item(at: CGPoint(x: 250, y: 20)) == .freehand)
        // Between two buttons, in the divider's gap and on the bar's rim: nothing.
        #expect(L.item(at: CGPoint(x: 41, y: 20)) == nil)
        #expect(L.item(at: CGPoint(x: 270.5, y: 20)) == nil)
        #expect(L.item(at: CGPoint(x: 20, y: 2)) == nil)
    }

    @Test func aButtonUnderThePointerShowsItsFillAndLetter() {
        typealias L = DrawingToolbarLayout
        let over = L.look(of: .freehand, picked: .pointer, hovered: .freehand)
        #expect(over == L.Look(fill: .hovered, hint: "p"))
        #expect(L.look(of: .arrow, picked: .pointer, hovered: .freehand) == L.Look(fill: .none, hint: nil))
    }

    @Test func thePickedToolKeepsItsFillAndShowsItsLetter() {
        typealias L = DrawingToolbarLayout
        #expect(L.look(of: .rectangle, picked: .rectangle, hovered: nil) == L.Look(fill: .picked, hint: "r"))
        #expect(L.look(of: .rectangle, picked: .rectangle, hovered: .rectangle) == L.Look(fill: .picked, hint: "r"))
        // The pointer, picked or under the pointer, has no letter.
        #expect(L.look(of: .pointer, picked: .pointer, hovered: nil) == L.Look(fill: .picked, hint: nil))
        #expect(L.look(of: .pointer, picked: .rectangle, hovered: .pointer) == L.Look(fill: .hovered, hint: nil))
    }
}
