import Foundation

/// Each undo step keeps the previous drawing. Typing in a text box or dragging an item makes one step.
public struct DrawingHistory: Sendable {
    public private(set) var undos: [(drawing: CaptureDrawing, name: String)] = []
    public private(set) var redos: [(drawing: CaptureDrawing, name: String)] = []
    /// How many steps are kept.
    public static let limit = 100

    public init() {}

    /// Before a change named `name` (Move, Delete, Paste…): the drawing as it is now.
    public mutating func record(_ before: CaptureDrawing, _ name: String) {
        if let last = undos.last, last.drawing == before, last.name == name { return }
        undos.append((before, name))
        if undos.count > Self.limit { undos.removeFirst(undos.count - Self.limit) }
        redos.removeAll()
    }

    public var canUndo: Bool { !undos.isEmpty }
    public var canRedo: Bool { !redos.isEmpty }
    public var undoName: String? { undos.last?.name }
    public var redoName: String? { redos.last?.name }

    /// The drawing to go back to, given the one showing now.
    public mutating func undo(_ current: CaptureDrawing) -> CaptureDrawing? {
        guard let step = undos.popLast() else { return nil }
        redos.append((current, step.name))
        return step.drawing
    }

    public mutating func redo(_ current: CaptureDrawing) -> CaptureDrawing? {
        guard let step = redos.popLast() else { return nil }
        undos.append((current, step.name))
        return step.drawing
    }
}
