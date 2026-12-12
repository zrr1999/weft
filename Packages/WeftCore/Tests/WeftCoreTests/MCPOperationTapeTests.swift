import WeftCore
import CoreGraphics
import Testing

struct MCPOperationTapeTests {
    private let click = MCPOperationTape.Step.click(at: CGPoint(x: 120, y: 40), button: "left", count: 1, modifiers: 0)
    private let typed = MCPOperationTape.Step.key(key: "a", text: "a", modifiers: 0, at: CGPoint(x: 120, y: 40))

    @Test func aNewTapeStartsWhereThePointerStarts() {
        let tape = MCPOperationTape()
        #expect(tape.point == MCPOperationTape.origin)
        #expect(tape.point == CGPoint(x: 8, y: 8))
        #expect(tape.replay().isEmpty)
        #expect(!tape.awaitingUser)
    }

    @Test func clicksAndKeysReplayInOrder() {
        var tape = MCPOperationTape()
        let right = MCPOperationTape.Step.click(at: CGPoint(x: 90, y: 12), button: "right", count: 2, modifiers: 4)
        let inserted = MCPOperationTape.Step.text("hello", at: CGPoint(x: 90, y: 12))
        tape.record(click)
        tape.record(typed)
        tape.record(right)
        tape.record(inserted)
        #expect(tape.replay() == [click, typed, right, inserted])
        #expect(tape.point == CGPoint(x: 90, y: 12))

        var again = MCPOperationTape()
        for step in tape.replay() { again.record(step) }
        #expect(again.replay() == tape.replay())
        #expect(again.point == tape.point)
    }

    @Test func aKeyDoesNotMoveThePointer() {
        var tape = MCPOperationTape()
        tape.record(click)
        tape.record(.key(key: "Enter", text: "\r", modifiers: 0, at: CGPoint(x: 120, y: 40)))
        tape.record(.text("line", at: CGPoint(x: 120, y: 40)))
        #expect(tape.point == CGPoint(x: 120, y: 40))
    }

    @Test func pointerMotionIsNotAReplayableStep() {
        var tape = MCPOperationTape()
        tape.record(click)
        tape.notePointer(CGPoint(x: 210, y: 90))
        #expect(tape.replay() == [click])
        #expect(tape.point == CGPoint(x: 210, y: 90))
    }

    @Test func takeoverKeepsThePointAndTheNextInputLandsThere() {
        var tape = MCPOperationTape()
        tape.record(click)
        tape.record(typed)
        tape.notePointer(CGPoint(x: 210, y: 90))
        let stopped = tape.takeOver()
        #expect(stopped == CGPoint(x: 210, y: 90))
        #expect(tape.point == stopped)
        #expect(tape.point != MCPOperationTape.origin)
        #expect(tape.awaitingUser)
        #expect(tape.replay() == [click, typed])

        // A click that finishes after Take Over still moves the shared pointer, and the user
        // input that follows is attached there, not back at the origin and not at some other point.
        tape.record(.click(at: CGPoint(x: 211, y: 91), button: "left", count: 1, modifiers: 0))
        #expect(tape.awaitingUser)
        #expect(tape.point == CGPoint(x: 211, y: 91))
        let landed = tape.attach(.key(key: "Enter", text: "\r", modifiers: 0))
        #expect(landed == CGPoint(x: 211, y: 91))
        #expect(tape.point == landed)
        #expect(!tape.awaitingUser)
        guard case .key(let key, let text, _, let at) = tape.replay().last else {
            Issue.record("the attached input is missing from the tape")
            return
        }
        #expect(key == "Enter")
        #expect(text == "\r")
        #expect(at == landed)
    }

    @Test func aUserClickIsAttachedAtTheAgentsPoint() {
        var tape = MCPOperationTape()
        tape.notePointer(CGPoint(x: 64, y: 32))
        let stopped = tape.takeOver()
        let landed = tape.attach(.click(button: "right", count: 2, modifiers: 8))
        #expect(landed == stopped)
        #expect(tape.point == stopped)
        #expect(tape.replay() == [.click(at: stopped, button: "right", count: 2, modifiers: 8)])
        #expect(!tape.awaitingUser)
    }

    @Test func theAgentResumingLeavesThePointAndDropsThePendingInput() {
        var tape = MCPOperationTape()
        tape.record(click)
        let stopped = tape.takeOver()
        tape.resumeAgent()
        #expect(!tape.awaitingUser)
        #expect(tape.point == stopped)
        #expect(tape.replay() == [click])
    }

    @Test func modifierBitsMatchChromium() {
        #expect(MCPOperationTape.modifierBits(shift: false, control: false, alt: false, meta: false) == 0)
        #expect(MCPOperationTape.modifierBits(shift: false, control: false, alt: true, meta: false) == 1)
        #expect(MCPOperationTape.modifierBits(shift: false, control: true, alt: false, meta: false) == 2)
        #expect(MCPOperationTape.modifierBits(shift: false, control: false, alt: false, meta: true) == 4)
        #expect(MCPOperationTape.modifierBits(shift: true, control: false, alt: false, meta: false) == 8)
        #expect(MCPOperationTape.modifierBits(shift: true, control: true, alt: true, meta: true) == 15)
    }
}
