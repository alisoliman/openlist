import Foundation
import Observation

/// What swiping a row each way does, a device preference, isolated with the
/// rest of a review session's defaults. Right is Date and left Select
/// unless changed; the two sides always differ.
@Observable
@MainActor
final class TaskSwipePreferences {
    enum Side: String, CaseIterable {
        case right, left

        var title: String { self == .right ? "Swipe right" : "Swipe left" }
        var key: String { "phone.swipe.\(rawValue)" }
        var standard: TaskSwipeAction { self == .right ? .date : .select }
    }

    private(set) var right: TaskSwipeAction
    private(set) var left: TaskSwipeAction
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = ReviewSession.defaults) {
        self.defaults = defaults
        let right = defaults.string(forKey: Side.right.key).flatMap(TaskSwipeAction.init(rawValue:)) ?? .date
        let left = defaults.string(forKey: Side.left.key).flatMap(TaskSwipeAction.init(rawValue:)) ?? .select
        self.right = right
        self.left = left == right ? (right == .select ? .date : .select) : left
    }

    func action(for side: Side) -> TaskSwipeAction { side == .right ? right : left }

    /// "Date · Select": right, then left, as Settings' row says it.
    var summary: String { "\(right.title) · \(left.title)" }

    /// Picking the other side's action exchanges the two, keeping them distinct.
    func set(_ action: TaskSwipeAction, for side: Side) {
        switch side {
        case .right:
            if left == action { left = right }
            right = action
        case .left:
            if right == action { right = left }
            left = action
        }
        defaults.set(right.rawValue, forKey: Side.right.key)
        defaults.set(left.rawValue, forKey: Side.left.key)
    }
}
