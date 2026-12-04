import WeftCore
import Foundation
import Testing

/// Arc's CaptureDrawing model (Arc 1.172.1): what the toolbar's tools make, hit-testing and the saved file.
struct CaptureDrawingTests {
    @Test func dragsDrawShapesWhicheverWayTheyGo() {
        let r = CaptureDrawing.Item.drawn(.rectangle, from: .init(200, 150), to: .init(100, 50))
        #expect(r?.kind == .rectangle && r?.frame == .init(x: 100, y: 50, width: 100, height: 100))
        let a = CaptureDrawing.Item.drawn(.arrow, from: .init(10, 10), to: .init(60, 30))
        #expect(a?.kind == .arrow(from: .init(10, 10), to: .init(60, 30)))
        #expect(CaptureDrawing.Item.drawn(.pointer, from: .init(0, 0), to: .init(5, 5)) == nil)
    }

    @Test func thePointerPicksTheTopmostItem() {
        var e = CaptureDrawing()
        let low = CaptureDrawing.Item(kind: .rectangle, frame: .init(x: 0, y: 0, width: 100, height: 100))
        let high = CaptureDrawing.Item(kind: .ellipse, frame: .init(x: 50, y: 50, width: 100, height: 100))
        e.items = [low, high]
        #expect(e.item(at: .init(75, 75))?.id == high.id)
        #expect(e.item(at: .init(10, 10))?.id == low.id)
        #expect(e.item(at: .init(400, 400)) == nil)
    }

    @Test func movingCarriesArrowsAndStrokes() {
        let stroke = CaptureDrawing.freehand([.init(0, 0), .init(10, 20), .init(30, 5)])!
        #expect(stroke.frame == .init(x: 0, y: 0, width: 30, height: 20))
        let moved = stroke.moved(by: .init(5, 5))
        #expect(moved.kind == .freehand([.init(5, 5), .init(15, 25), .init(35, 10)]) && moved.frame.x == 5)
    }

    @Test func aaCyclesArcsFourStyles() {
        #expect(CaptureDrawing.FontStyle.allCases.count == 4)
        var f = CaptureDrawing.FontStyle.standard
        var seen: [CaptureDrawing.FontStyle] = []
        for _ in 0..<4 { seen.append(f); f = f.next }
        #expect(seen == [.standard, .serif, .wide, .mono] && f == .standard)
    }
}
