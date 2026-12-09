import Foundation

/// How a swiped row moves, kept apart from the gesture so its boundaries
/// are tested: it follows the finger one for one, then rubber-bands, and
/// past `threshold` (distance, never flick velocity) letting go acts.
nonisolated enum TaskSwipeMotion {
    /// How far the finger travels before letting go acts.
    static let threshold: CGFloat = 88
    /// Where the row stops following the finger one for one.
    static let follows: CGFloat = 60
    /// How much further the rubber band gives, at most.
    static let stretch: CGFloat = 80

    static func isHorizontal(x: CGFloat, y: CGFloat) -> Bool { abs(x) > abs(y) * 1.3 }

    /// Where the row sits for the finger's `translation`: with it up to
    /// `follows`, then less and less, never past `follows + stretch`.
    static func offset(for translation: CGFloat) -> CGFloat {
        let distance = abs(translation)
        guard distance > follows else { return translation }
        let beyond = distance - follows
        let given = stretch * (1 - 1 / (beyond / stretch * 0.55 + 1))
        return (follows + given) * (translation < 0 ? -1 : 1)
    }

    /// Whether letting go at `translation` acts.
    static func commits(_ translation: CGFloat) -> Bool { abs(translation) >= threshold }
}
