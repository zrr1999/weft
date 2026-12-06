import Foundation
import CoreGraphics

/// One tab's agent clicks, keys and committed text, in the order they were sent, plus the page
/// point the shared pointer is on. `replay` is those steps again. Nothing here moves the Mac
/// pointer: the on-screen agent face is still a click-through panel, and a system mouse event
/// still hits wherever that pointer is.
public struct MCPOperationTape: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        /// A button press at a page CSS point. `button` is left, right or middle.
        /// Modifier bits match Chromium: Alt 1, Control 2, Meta 4, Shift 8.
        case click(at: CGPoint, button: String, count: Int, modifiers: Int)
        /// A key sent at `at`. `text` is what it inserts, empty when it inserts nothing.
        case key(key: String, text: String, modifiers: Int, at: CGPoint)
        /// Text committed in one insertion (a long `page_type` / `page_fill`), not key by key.
        case text(String, at: CGPoint)
    }

    /// A user's click or key joined onto the pointer. It has no page point of its own.
    public enum UserInput: Equatable, Sendable {
        case click(button: String, count: Int, modifiers: Int)
        case key(key: String, text: String, modifiers: Int)
    }

    /// Where a tab's pointer starts, before the agent has moved it.
    public static let origin = CGPoint(x: 8, y: 8)

    public private(set) var steps: [Step]
    /// The page CSS point the pointer is on.
    public private(set) var point: CGPoint
    /// Take Over has armed the tape and the next user input has not been attached yet.
    public private(set) var awaitingUser: Bool

    public init(point: CGPoint = origin) {
        steps = []
        self.point = point
        awaitingUser = false
    }

    /// Alt 1, Control 2, Meta 4, Shift 8, the same bits `Input.dispatchKeyEvent` uses.
    public static func modifierBits(shift: Bool, control: Bool, alt: Bool, meta: Bool) -> Int {
        (alt ? 1 : 0) | (control ? 2 : 0) | (meta ? 4 : 0) | (shift ? 8 : 0)
    }

    public mutating func record(_ step: Step) {
        switch step {
        case .click(let at, _, _, _):
            point = at
        case .key, .text:
            break
        }
        steps.append(step)
    }

    /// A hover, scroll or drag moved the pointer and was not itself a click or a key.
    /// The steps stay as they are, so a replay does not invent a path the tape never stored.
    public mutating func notePointer(_ point: CGPoint) {
        self.point = point
    }

    /// The agent's socket closing is separate. This keeps `point` and arms the next user input.
    public mutating func takeOver() -> CGPoint {
        awaitingUser = true
        return point
    }

    /// The agent started another action after Take Over, so the pending user input is no longer
    /// the next thing on this pointer. The point stays where the agent left it.
    public mutating func resumeAgent() {
        awaitingUser = false
    }

    /// The next user input is applied at `point`. The pointer does not jump to another page point.
    @discardableResult
    public mutating func attach(_ input: UserInput) -> CGPoint {
        let at = point
        switch input {
        case .click(let button, let count, let modifiers):
            record(.click(at: at, button: button, count: count, modifiers: modifiers))
        case .key(let key, let text, let modifiers):
            record(.key(key: key, text: text, modifiers: modifiers, at: at))
        }
        awaitingUser = false
        return at
    }

    /// The same steps, in order. Performing them again is a page operation, not a Mac mouse move.
    public func replay() -> [Step] { steps }
}
