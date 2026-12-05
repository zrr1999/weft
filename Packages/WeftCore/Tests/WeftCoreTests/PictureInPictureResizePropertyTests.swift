import Foundation
import Testing
@testable import WeftCore

struct PictureInPictureResizePropertyTests {
    @Test(.bug("https://github.com/crest-browser/Crest/issues/1383"),
          .bug("https://github.com/crest-browser/Crest/issues/1467"), arguments: 0..<64)
    func resizingFromTheRightOfADisplayKeepsTheVideoAndItsAnchor(seed: Int) throws {
        var rng = SplitMix(seed: UInt64(seed))
        let aspects: [CGFloat] = [9.0 / 16, 1, 4.0 / 3, 16.0 / 9, 21.0 / 9]
        let aspect = aspects[seed % aspects.count]
        let display = CGRect(x: Int.random(in: -3000...3000, using: &rng), y: Int.random(in: -2000...1000, using: &rng),
                             width: Int.random(in: 1024...2200, using: &rng), height: Int.random(in: 800...1400, using: &rng))
        let height = CGFloat(Int.random(in: 190...340, using: &rng))
        let width = (height * aspect).rounded()
        let frame = CGRect(x: display.maxX - 10 - width, y: display.maxY - 10 - height, width: width, height: height)
        let limits = PictureInPictureLayout.sizeLimits(aspect: width / height, screen: display, visible: display)
        let grips = [CGPoint(x: frame.minX + 1, y: frame.midY), CGPoint(x: frame.midX, y: frame.minY + 1),
                     CGPoint(x: frame.minX + 1, y: frame.minY + 1)]
        for (index, start) in grips.enumerated() {
            var drag = PictureInPictureGesture(mouse: start, frame: frame)
            let room = drag.room(in: display)
            let maximum = CGSize(width: min(room.width, limits.max.width), height: min(room.height, limits.max.height))
            for step in [-135, 55, -410, 87, -26] {
                let cursor = CGPoint(x: start.x + CGFloat(step), y: start.y + CGFloat(step))
                let updated = drag.frame(mouse: cursor, minSize: limits.min, maxSize: maximum)
                let next = try #require(updated)
                #expect(abs(next.height - next.width * height / width) <= 0.501)
                #expect(next.maxY == frame.maxY)
                if index == 1 {
                    #expect(next.minX == frame.minX)
                } else {
                    #expect(next.maxX == frame.maxX)
                }
                var direct = PictureInPictureGesture(mouse: start, frame: frame)
                let directFrame = direct.frame(mouse: cursor, minSize: limits.min, maxSize: maximum)
                #expect(directFrame == next)
            }
        }
    }
}
