import CoreGraphics

/// The + as a press (`PhoneMagicPlus`): a tap types a task; held, it lifts;
/// let go in place it listens for one; moved while lifted, it's dragged to
/// where the task goes, and dropped there.
struct CapturePress {
    enum Action { case typed, voice }

    private(set) var isPressed = false
    /// Held: the + is up, following the finger once it moves.
    private(set) var isLifted = false
    /// Lifted and moved: it's being dragged to a place.
    private(set) var isDragging = false
    private var start: CGPoint?

    /// How far a lifted + moves before it's a drag rather than a hold.
    static let dragDistance: CGFloat = 12

    mutating func begin() {
        guard !isPressed else { return }
        isPressed = true
        isLifted = false
        isDragging = false
        start = nil
    }

    /// The hold: the + lifts, once a press.
    mutating func recognizeHold(at point: CGPoint = .zero) -> Bool {
        guard isPressed, !isLifted else { return false }
        isLifted = true
        start = point
        return true
    }

    /// The finger moving while the + is lifted: whether it's a drag now.
    mutating func move(to point: CGPoint) -> Bool {
        guard isLifted else { return false }
        if !isDragging, let start, hypot(point.x - start.x, point.y - start.y) > Self.dragDistance { isDragging = true }
        return isDragging
    }

    /// The hold let go: in place, it listens; dragged, the drop is the
    /// caller's, and nil.
    mutating func endHold() -> Action? {
        defer { reset() }
        guard isLifted else { return nil }
        return isDragging ? nil : .voice
    }

    /// A lift inside types, unless the press was a hold, whose end is
    /// `endHold`'s. `heldLongEnough`, a finger kept in place past the hold's
    /// time by the touches' own clock, is a hold whose recognizer the lift
    /// beat: a busy main thread handles a waiting lift before a hold's due
    /// timer.
    mutating func end(inside: Bool, heldLongEnough: Bool = false) -> Action? {
        guard !isLifted else { return nil }
        defer { reset() }
        guard isPressed, inside else { return nil }
        return heldLongEnough ? .voice : .typed
    }

    /// The touch went off the control: a tap is off; a lifted + is still
    /// the hold's to end.
    mutating func cancel() {
        guard !isLifted else { return }
        reset()
    }

    /// Ended or cancelled however: back at rest.
    mutating func reset() {
        isPressed = false
        isLifted = false
        isDragging = false
        start = nil
    }
}
