//
//  SayTasksState.swift
//  Shared between the apps and the widget extensions.
//

import Foundation
import WidgetKit

/// Whether the app is listening for tasks, for the Say tasks control to
/// show: the app sets it as voice capture starts and stops, and reloads the
/// control. A listening that never said it stopped (the app was ended mid
/// sentence) lapses after two minutes, longer than any capture runs.
nonisolated enum SayTasksState {
    private static let key = "sayTasksListeningSince"
    static let lapse: TimeInterval = 120

    private static var defaults: UserDefaults? { UserDefaults(suiteName: AppGroup.identifier) }

    /// Whether the app said it's listening, within the lapse, at `now`.
    static func isListening(at now: Date = .now, defaults: UserDefaults? = SayTasksState.defaults) -> Bool {
        guard let since = defaults?.object(forKey: key) as? Date else { return false }
        return since <= now.addingTimeInterval(1) && now.timeIntervalSince(since) < lapse
    }

    /// Records the change and reloads the control, only when it changed.
    static func set(listening: Bool, at now: Date = .now, defaults: UserDefaults? = SayTasksState.defaults) {
        guard let defaults, isListening(at: now, defaults: defaults) != listening else { return }
        if listening { defaults.set(now, forKey: key) } else { defaults.removeObject(forKey: key) }
        ControlCenter.shared.reloadControls(ofKind: WidgetKind.sayTasks)
    }
}
