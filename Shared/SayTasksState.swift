//
//  SayTasksState.swift
//  Shared between the apps and the widget extensions.
//

import Foundation
import WidgetKit

/// Whether the app is listening for tasks, for the Say tasks control to
/// show: the app sets it as voice capture starts, at each step of it, and as
/// it stops, and reloads the control when it flips. The apps clear it when
/// they quit, and the iPhone whenever it goes to the background, as it never
/// listens there; a listening that never said it stopped still lapses after ten
/// minutes, longer than any capture runs.
nonisolated enum SayTasksState {
    private static let key = "sayTasksListeningSince"
    static let lapse: TimeInterval = 600

    private static var defaults: UserDefaults? { UserDefaults(suiteName: AppGroup.identifier) }

    /// Whether the app said it's listening, within the lapse, at `now`.
    static func isListening(at now: Date = .now, defaults: UserDefaults? = SayTasksState.defaults) -> Bool {
        guard let since = defaults?.object(forKey: key) as? Date else { return false }
        return since <= now.addingTimeInterval(1) && now.timeIntervalSince(since) < lapse
    }

    /// Records it: listening always takes `now`, so it stays fresh while it
    /// goes on. The control reloads only when that flips what it shows.
    /// Returns whether it flipped.
    @discardableResult
    static func set(listening: Bool, at now: Date = .now, defaults: UserDefaults? = SayTasksState.defaults,
                    reload: () -> Void = { ControlCenter.shared.reloadControls(ofKind: WidgetKind.sayTasks) }) -> Bool {
        guard let defaults else { return false }
        let was = isListening(at: now, defaults: defaults)
        if listening {
            defaults.set(now, forKey: key)
        } else if defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
        guard was != listening else { return false }
        reload()
        return true
    }
}
