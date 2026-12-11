//
//  PhoneLiveActivity.swift
//  OpenlistiOS
//

import ActivityKit
import Foundation
import SwiftData
import UIKit

/// Keeps the work Live Activity in step with the calendar: one for the work
/// in hand while it runs or is paused, none once it stops or is done.
///
/// ActivityKit is asked one step at a time, for the latest wanted state: the
/// calendar reports one change several times over, and steps run side by
/// side would each start an activity.
@MainActor
final class PhoneLiveActivity {
    private let environment: () -> PhoneEnvironment?
    private var lastState: WorkActivityAttributes.ContentState?
    private var lastKey: String?
    /// The window scene whose appearance the card follows.
    private weak var watchedScene: UIWindowScene?
    /// Off until the calendar has bootstrapped. Before then no work is in
    /// hand yet, and a sync would end the activity of work still running.
    var isReady = false

    private enum Wanted {
        case none
        case show(ActivityContent<WorkActivityAttributes.ContentState>, WorkActivityAttributes, key: String)
    }

    /// The state the next step brings the activities to.
    private var wanted: Wanted?
    private var updating: Task<Void, Never>?

    init(environment: @escaping () -> PhoneEnvironment?) {
        self.environment = environment
    }

    /// Whether a Live Activity still shows `session`'s work, which bootstrap
    /// carries on rather than pausing at its last heartbeat.
    static func isShowing(_ session: WorkSession) -> Bool {
        Activity<WorkActivityAttributes>.activities.contains {
            $0.attributes.taskID == session.taskID.uuidString && $0.attributes.occurrenceID == session.occurrenceID.uuidString
                && $0.activityState == .active
        }
    }

    /// Starts, updates or ends the activity for how the work stands now.
    func sync() {
        guard isReady, ActivityAuthorizationInfo().areActivitiesEnabled, let env = environment() else { return }
        let now = env.now
        let work = PhoneWork(env: env, now: now)
        guard let task = work.task, work.state != .planned else { return endAll() }
        let key = "\(task.id.uuidString)|\(task.occurrenceID.uuidString)"
        // The activity counts on the system clock; a review session's pinned
        // clock is carried over onto it.
        let shift = Date.now.timeIntervalSince(now)
        // Focus's pomodoro, read from what the work recorded: its round, a
        // break after a pause for one, and the round's clock.
        let breakSince = work.state == .paused ? Self.breakStart(of: task, store: env.store) : nil
        let pomodoro = Pomodoro.at(recorded: work.workedMinutes * 60, running: work.state == .working, breakSince: breakSince,
                                   now: now)
        let state = WorkActivityAttributes.ContentState(
            phase: work.state == .working ? .working : .paused,
            title: task.displayTitle,
            endsAt: pomodoro.end.addingTimeInterval(shift),
            startedAt: pomodoro.start.addingTimeInterval(shift),
            pausedMinutesLeft: pomodoro.pausedRemaining.map { Int(($0 / 60).rounded(.up)) },
            pomodoro: Pomodoro(round: pomodoro.round, phase: pomodoro.phase, start: pomodoro.start.addingTimeInterval(shift),
                               end: pomodoro.end.addingTimeInterval(shift), pausedRemaining: pomodoro.pausedRemaining,
                               afterRestRemaining: pomodoro.afterRestRemaining),
            todayFraction: Self.todayFraction(env: env, now: now),
            prefersDark: prefersDark(env.settings.appearance))
        // The clocks run on the activity's own; only a change of task, phase,
        // round or pause, or a clock a minute off, is worth an update, while
        // the activity is still up (`FocusActivityState.needsUpdate`).
        if key == lastKey, !state.needsUpdate(from: lastState, at: Date.now), Self.isLive(key) {
            return
        }
        lastKey = key
        lastState = state
        // Stale when the round or the break runs out, so the system draws it
        // again then and the next round's clock takes over (`Pomodoro.advanced`).
        let content = ActivityContent(state: state, staleDate: state.staleDate(at: Date.now))
        let attributes = WorkActivityAttributes(taskID: task.id.uuidString, occurrenceID: task.occurrenceID.uuidString)
        want(.show(content, attributes, key: key))
    }

    /// The card's appearance: the app's own, or the system's.
    private func prefersDark(_ appearance: AppSettings.Appearance) -> Bool? {
        switch appearance {
        case .light: false
        case .dark: true
        case .system: systemIsDark()
        }
    }

    /// Whether the system is in dark appearance, from the window scene (the
    /// app's own appearance overrides only its windows), and a watch on it
    /// so the card follows while the app runs. Away, the card catches up
    /// the next time the app runs: as it opens, or for an activity's button.
    private func systemIsDark() -> Bool? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
        if watchedScene !== scene {
            watchedScene = scene
            scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIWindowScene, _) in
                self?.sync()
            }
        }
        return scene.traitCollection.userInterfaceStyle == .dark
    }

    /// What's done of Today, as the dock's Today ring counts it: the ring
    /// the activity wears. Read only while work is in hand, at each save.
    static func todayFraction(env: PhoneEnvironment, now: Date) -> Double {
        let context = env.store.context
        let lists = (try? context.fetch(FetchDescriptor<TaskList>(predicate: TaskList.availablePredicate))) ?? []
        let tasks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil && $0.kindRaw == "task" })))
            ?? []
        let library = NextLibrary(lists: lists, sections: [], labels: [], tasks: tasks)
        let progress = TodayAgenda(tasks: library.tasks, closing: env.actions.closing, now: now,
                                   calendar: env.settings.calendar).progress
        return progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0
    }

    /// When `task`'s work paused for a break, if that's why it's paused: the
    /// end of its last pause, when it was Focus's break.
    static func breakStart(of task: Block, store: Store) -> Date? {
        let last = store.workSessions(taskID: task.id).filter { $0.occurrenceID == task.occurrenceID }.lastPause
        guard let last, last.pauseReason == Pomodoro.breakReason else { return nil }
        return last.endedAt
    }

    /// Queues `state`, replacing any not yet begun, and runs the queue.
    private func want(_ state: Wanted) {
        wanted = state
        guard updating == nil else { return }
        updating = Task { [weak self] in
            while let next = self?.wanted {
                self?.wanted = nil
                switch next {
                case .none:
                    await Self.endEvery()
                case let .show(content, attributes, key):
                    // One the system turned down is asked for again at the next change.
                    if await !Self.show(content, attributes: attributes), self?.lastKey == key { self?.lastState = nil }
                }
            }
            self?.updating = nil
        }
    }

    /// Returns once the updates asked for so far have reached the system.
    func settle() async {
        while let updating { await updating.value }
    }

    /// Whether the activity for `key` is on show, rather than ended or dismissed.
    private static func isLive(_ wanted: String) -> Bool {
        Activity<WorkActivityAttributes>.activities.contains {
            key(of: $0) == wanted && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    /// The one activity for `attributes`' work, updated or started; any other
    /// ends. False when the system wouldn't start one.
    nonisolated private static func show(_ content: ActivityContent<WorkActivityAttributes.ContentState>,
                                         attributes: WorkActivityAttributes) async -> Bool {
        let key = "\(attributes.taskID)|\(attributes.occurrenceID)"
        var found = false
        for activity in Activity<WorkActivityAttributes>.activities {
            let live = activity.activityState == .active || activity.activityState == .stale
            if Self.key(of: activity) == key, live, !found {
                found = true
                await activity.update(content)
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        if found { return true }
        return (try? Activity.request(attributes: attributes, content: content, pushType: nil)) != nil
    }

    nonisolated private static func key(of activity: Activity<WorkActivityAttributes>) -> String {
        "\(activity.attributes.taskID)|\(activity.attributes.occurrenceID)"
    }

    private func endAll() {
        lastKey = nil
        lastState = nil
        guard !Activity<WorkActivityAttributes>.activities.isEmpty || updating != nil else { return }
        want(.none)
    }

    nonisolated private static func endEvery() async {
        for activity in Activity<WorkActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
