import WeftCore
import Foundation
import Testing

/// Arc 1.172's drawing objects beyond pictures, text and outlines: palette colours, layering, link
/// cards, captures that can show the live page, and undo (DrawingObjects.swift, DrawingHistory.swift).
struct DrawingObjectsTests {
    @Test func shapesTakeArcsColoursFromThePalette() {
        #expect(CaptureDrawing.defaultShade(.rectangle) == .lightGreen && CaptureDrawing.defaultShade(.ellipse) == .red)
        #expect(CaptureDrawing.defaultShade(.arrow(from: .init(0, 0), to: .init(1, 1))) == .lightBlue)
        #expect(CaptureDrawing.defaultShade(.freehand([])) == .black && CaptureDrawing.defaultShade(.image(file: "a.png")) == nil)
        // Arc 1.172.2 starts on Vibrant.
        #expect(CaptureDrawing.hex(.red, palette: nil, dark: true) == "#F53714" && CaptureDrawing.hex(.red, palette: .chill, dark: true) == "#D74807")
        #expect(CaptureDrawing.hex(.lightGreen, palette: nil, dark: true) == "#34E895" && CaptureDrawing.Palette.menu.map(\.title) == ["Vibrant", "Chill"])
        #expect(CaptureDrawing.hex(.lightGreen, palette: .chill, dark: false) == "#D0D87F")
        // Black is the ink: white on a dark canvas, as Arc's colour assets have it.
        #expect(CaptureDrawing.hex(.black, palette: .chill, dark: true) == "#FFFFFF" && CaptureDrawing.hex(.white, palette: .chill, dark: true) == "#000000")
        #expect(CaptureDrawing.isDisplayP3(.lightGreen) && CaptureDrawing.isDisplayP3(.lightBlue) && !CaptureDrawing.isDisplayP3(.red))
        #expect(CaptureDrawing.Shade.allCases.count == 11 && Set(CaptureDrawing.pickerRows.joined()) == Set(CaptureDrawing.Shade.allCases))
    }

    /// Arc 1.172.2: a click with the rectangle or ellipse tool places a 200 pt shape centred there.
    @Test func aClickPlacesArcsShapeADragDrawsOne() {
        #expect(CaptureDrawing.shape(.rectangle, from: .init(500, 500), to: .init(501, 502))?.frame == .init(x: 400, y: 400, width: 200, height: 200))
        #expect(CaptureDrawing.shape(.ellipse, from: .init(300, 300), to: .init(300, 300))?.kind == .ellipse)
        #expect(CaptureDrawing.shape(.rectangle, from: .init(0, 0), to: .init(50, 30))?.frame == .init(x: 0, y: 0, width: 50, height: 30))
        #expect(CaptureDrawing.shape(.arrow, from: .init(0, 0), to: .init(1, 1)) == nil)
    }

    @Test func bringToFrontAndSendToBackRestack() {
        let a = CaptureDrawing.Item(kind: .rectangle, frame: .init(x: 0, y: 0, width: 100, height: 100))
        let b = CaptureDrawing.Item(kind: .ellipse, frame: .init(x: 50, y: 50, width: 100, height: 100))
        let c = CaptureDrawing.Item(kind: .rectangle, frame: .init(x: 60, y: 60, width: 10, height: 10))
        var e = CaptureDrawing(items: [a, b, c])
        e.bringToFront(a.id)
        #expect(e.items.map(\.id) == [b.id, c.id, a.id] && e.isFront(a.id))
        #expect(e.item(at: .init(65, 65))?.id == a.id)
        e.sendToBack(a.id)
        #expect(e.items.map(\.id) == [a.id, b.id, c.id] && e.isBack(a.id))
        e.sendToBack(UUID())
        #expect(e.items.map(\.id) == [a.id, b.id, c.id])
    }

    @Test func aCopyIsANewItemOffset() {
        let a = CaptureDrawing.Item(kind: .arrow(from: .init(0, 0), to: .init(10, 10)), frame: .init(x: 0, y: 0, width: 10, height: 10))
        let c = CaptureDrawing.copy(of: a)
        #expect(c.id != a.id && c.frame.x == 20 && c.kind == .arrow(from: .init(20, 20), to: .init(30, 30)))
    }

    @Test func undoAndRedoStepThroughWholeDrawings() {
        var h = DrawingHistory()
        var e = CaptureDrawing()
        #expect(!h.canUndo && h.undo(e) == nil)
        h.record(e, "Draw")
        e.items.append(CaptureDrawing.Item(kind: .rectangle, frame: .init(x: 0, y: 0, width: 10, height: 10)))
        h.record(e, "Move")
        let drawn = e
        e.items[0] = e.items[0].moved(by: .init(5, 5))
        #expect(h.undoName == "Move")
        let back = h.undo(e)!
        #expect(back == drawn && h.canRedo && h.redoName == "Move")
        #expect(h.redo(back) == e)
        // A new change after an undo drops what could be redone.
        _ = h.undo(e)
        h.record(drawn, "Delete")
        #expect(!h.canRedo)
        // The same drawing recorded twice for the same change is one step.
        h.record(drawn, "Delete")
        #expect(h.undos.count == 2)
        for _ in 0..<(DrawingHistory.limit + 10) { h.record(CaptureDrawing(), "Edit") }
        #expect(h.undos.count == DrawingHistory.limit)
    }
}

/// Arc's alignment guides (drawing.useSnapguides).
struct DrawingSnapTests {
    @Test func edgesAndCentresSnapWithinAFewPoints() {
        let other = CaptureDrawing.Rect(x: 100, y: 100, width: 200, height: 100)
        // Left edge 4 pt right of the other's left: it lines up, with a vertical guide down both.
        let (f, g) = CaptureDrawing.snapped(.init(x: 104, y: 300, width: 50, height: 50), to: [other])
        #expect(f.x == 100 && f.y == 300)
        #expect(g == [CaptureDrawing.Guide(axis: .vertical, position: 100, from: 100, to: 350)])
        // Centre on centre, both ways.
        let (c, cg) = CaptureDrawing.snapped(.init(x: 173, y: 127, width: 50, height: 50), to: [other])
        #expect(c.x == 175 && c.y == 125 && cg.count == 2)
        // Too far: nothing moves.
        let far = CaptureDrawing.Rect(x: 120, y: 400, width: 50, height: 50)
        #expect(CaptureDrawing.snapped(far, to: [other]) == (far, []))
        #expect(CaptureDrawing.snapped(far, to: []).guides.isEmpty)
    }

    @Test func theNearestEdgeWins() {
        let a = CaptureDrawing.Rect(x: 0, y: 0, width: 100, height: 10), b = CaptureDrawing.Rect(x: 103, y: 50, width: 10, height: 10)
        // Its right edge at 105 is 5 pt from a's right (100) and 2 pt from b's left (103): b wins.
        let (f, _) = CaptureDrawing.snapped(.init(x: 55, y: 200, width: 50, height: 10), to: [a, b])
        #expect(f.x + f.width == 103)
    }
}

/// Colours for text on an drawing, Weft's own (GitHub #658).
struct DrawingTextColourTests {
    @Test(.bug("https://github.com/VictorKildahl/cra/issues/658"))
    func theColourPickerAppliesToTextToo() {
        #expect(CaptureDrawing.takesShade(.text("Hello", size: 24)))
        #expect(CaptureDrawing.defaultShade(.text("Hello", size: 24)) == nil, "a text with no colour picked keeps the canvas's ink")
        #expect(CaptureDrawing.takesShade(.rectangle) && !CaptureDrawing.takesShade(.image(file: "a.png")))
    }

    @Test(.bug("https://github.com/VictorKildahl/cra/issues/658"))
    func thePickerShowsOverTextOrShapesNotBoth() {
        let text = CaptureDrawing.Item.Kind.text("Hello", size: 24)
        #expect(CaptureDrawing.pickerApplies(to: [text]) && CaptureDrawing.pickerApplies(to: [text, .text("Hi", size: 18)]))
        #expect(CaptureDrawing.pickerApplies(to: [.rectangle, .ellipse]))
        #expect(!CaptureDrawing.pickerApplies(to: [.rectangle, text]), "text among shapes keeps it hidden, as #580 shipped")
        #expect(!CaptureDrawing.pickerApplies(to: []) && !CaptureDrawing.pickerApplies(to: [.image(file: "a.png")]))
    }
}
