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
    }

    private(set) var right: TaskSwipeAction
    private(set) var left: TaskSwipeAction
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = ReviewSession.defaults) {
        self.defaults = defaults
        Self.migrateShortcuts(in: defaults)
        let right = defaults.string(forKey: Side.right.key).flatMap(TaskSwipeAction.init(rawValue:)) ?? .date
        let left = defaults.string(forKey: Side.left.key).flatMap(TaskSwipeAction.init(rawValue:)) ?? .select
        self.right = right
        self.left = left == right ? (right == .select ? .date : .select) : left
    }

    /// Earlier versions kept two shortcuts a short right swipe revealed
    /// (`phone.swipe.first`, `phone.swipe.second`). The first becomes the
    /// right swipe and the second the left, where a swipe can still do it
    /// (Flag, saved as `star`, and Complete); Move to list, Tomorrow and
    /// Start working leave that side as it comes. Once, then they're gone.
    static func migrateShortcuts(in defaults: UserDefaults) {
        let old: [(key: String, side: Side)] = [("phone.swipe.first", .right), ("phone.swipe.second", .left)]
        guard old.contains(where: { defaults.object(forKey: $0.key) != nil }) else { return }
        for (key, side) in old {
            if defaults.object(forKey: side.key) == nil,
               let value = defaults.string(forKey: key), let action = TaskSwipeAction(rawValue: value),
               action == .star || action == .complete {
                defaults.set(action.rawValue, forKey: side.key)
            }
            defaults.removeObject(forKey: key)
        }
    }

    func action(for side: Side) -> TaskSwipeAction { side == .right ? right : left }

    /// "Date · Select": right, then left, as Settings' row says it.
    var summary: String { "\(right.title) · \(left.title)" }

    var instructions: String {
        Side.allCases.map { side in
            let purpose = switch action(for: side) {
            case .date: "change its date"
            case .select: "select it"
            case .complete: "complete it"
            case .star: "flag or unflag it"
            case .trash: "move it to Trash"
            }
            return "\(side.title) on a task to \(purpose)."
        }.joined(separator: " ")
    }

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
