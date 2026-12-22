//
//  PhoneFocus.swift
//  OpenlistiOS
//

import Foundation
import Observation

/// Focus's pomodoro, run as the Mac's Focus runs it (`Workbench
/// .focusRoundEnded` and `.focusBreakEnded`): once Focus opens on work, the
/// end of rounds one to three pauses it for a break (`Pomodoro.breakReason`),
/// the fourth's pauses it for good, and a break's end sets the work going
/// again, if it's still the break the work is on. Open or minimised to the
/// Live Activity, it runs on until Stop, or until its task is no longer the
/// work (done, switched, stopped elsewhere). The round, phase and time left
/// are the work session's, read as the widgets and the Mac read them.
///
/// Only phases that end while the app runs are acted on: an end a minute or
/// more past when the app wakes went by with no one here, so the work is
/// only read again, as the widgets show it.
@MainActor
@Observable
final class PhoneFocus {
    /// The task Focus is on, open or minimised; nil once it's over.
    private(set) var taskID: UUID?

    @ObservationIgnored private let calendar: CalendarCoordinator
    @ObservationIgnored private let clock: AppClock
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let report: (_ text: String, _ failed: Bool) -> Void
    /// The phase the timer is set for, as last read.
    @ObservationIgnored private var reading: Pomodoro?
    @ObservationIgnored private var phaseEnd: Task<Void, Never>?
    @ObservationIgnored private var watching = false

    static let savedKey = "focus.phone.task"

    init(calendar: CalendarCoordinator, clock: AppClock, defaults: UserDefaults,
         report: @escaping (_ text: String, _ failed: Bool) -> Void) {
        self.calendar = calendar
        self.clock = clock
        self.defaults = defaults
        self.report = report
    }

    private var store: Store { calendar.store }

    /// The pomodoro of `taskID`'s work at `now`, while it's the work
    /// (running, paused or on a break).
    func pomodoro(for taskID: UUID, at now: Date) -> Pomodoro? {
        guard let work = WidgetSnapshotSources.work(at: now, coordinator: calendar), work.taskID == taskID else { return nil }
        return work.pomodoro(at: now)
    }

    /// Focus opens on `id`'s work, or goes on with it.
    func open(_ id: UUID) {
        let now = clock.now
        guard pomodoro(for: id, at: now) != nil else { return }
        if taskID != id {
            taskID = id
            defaults.set(id.uuidString, forKey: Self.savedKey)
        }
        watch()
        sync(now: now)
    }

    /// Stop, or the work gone: nothing more runs.
    func close() {
        phaseEnd?.cancel()
        phaseEnd = nil
        reading = nil
        guard taskID != nil else { return }
        taskID = nil
        defaults.removeObject(forKey: Self.savedKey)
    }

    /// At launch: Focus on the task it was on, if that's still the work.
    func restore() {
        guard taskID == nil, let saved = defaults.string(forKey: Self.savedKey).flatMap(UUID.init(uuidString:)) else { return }
        guard pomodoro(for: saved, at: clock.now) != nil else { return defaults.removeObject(forKey: Self.savedKey) }
        open(saved)
    }

    /// Reads the work again wherever it changed (here, the Live Activity, a
    /// widget, another device) and sets the timer for the phase under way.
    /// Work that's no longer Focus's task ends Focus.
    func sync(now: Date? = nil) {
        guard let id = taskID else { return }
        let now = now ?? clock.now
        guard let current = pomodoro(for: id, at: now) else { return close() }
        reading = current
        schedule(current, taskID: id, now: now)
    }

    // MARK: Phase ends

    /// A running round's end, `ended` as it was read: the work pauses for its
    /// break, or after the fourth, for good. An end long gone by (the app
    /// suspended through it) is only read again.
    func roundEnded(_ ended: Pomodoro, now: Date) {
        guard let id = taskID, calendar.activeSession?.taskID == id, now.timeIntervalSince(ended.end) < 60 else {
            return sync(now: now)
        }
        // At least the whole round recorded, should the timer fire a hair
        // early, so the pause reads as the round's end.
        let end = max(now, ended.end)
        if ended.round < Pomodoro.rounds {
            calendar.pause(reason: Pomodoro.breakReason, now: end)
            reportPauseFailure()
        } else {
            calendar.pause(reason: "Paused", now: end)
            reportPauseFailure()
            if calendar.activeSession == nil { report("Focus done · \(Pomodoro.rounds) rounds", false) }
        }
        sync(now: end)
    }

    /// A break's end: the work goes on into the next round, but only while
    /// it's still the work to resume and the break is still its last pause:
    /// not after Stop, a switch or work recorded since, here or elsewhere,
    /// nor when the break ran out with no one here. That round is then held,
    /// as the widgets show it, until Play.
    func breakEnded(_ ended: Pomodoro, now: Date) {
        guard let id = taskID else { return }
        if now.timeIntervalSince(ended.end) < 60, calendar.activeSession == nil, isStillOnBreak(ended, taskID: id),
           let task = store.block(id: id) {
            if !calendar.start(task: task, now: now) {
                report(calendar.notice ?? "Couldn’t start working on it. Try again.", true)
                calendar.notice = nil
            }
        }
        sync(now: now)
    }

    /// Whether `rest` is still the work's last pause: the task is still the
    /// work to resume, no session is open on any device, and none closed
    /// since the break began.
    private func isStillOnBreak(_ rest: Pomodoro, taskID: UUID) -> Bool {
        guard let task = calendar.resumableTask, task.id == taskID else { return false }
        let sessions = store.workSessions(taskID: taskID).filter { $0.occurrenceID == task.occurrenceID }
        guard !sessions.contains(where: { $0.endedAt == nil }), let last = sessions.lastPause, let ended = last.endedAt
        else { return false }
        return last.pauseReason == Pomodoro.breakReason && abs(ended.timeIntervalSince(rest.start)) < 1
    }

    private func reportPauseFailure() {
        guard calendar.activeSession != nil else { return }
        report(calendar.notice ?? "Work could not be paused. Try again.", true)
        calendar.notice = nil
    }

    // MARK: Timer

    /// Sets the end of the phase under way: a running round's, or a break's.
    /// Nothing while paused, or once all four rounds have run.
    private func schedule(_ phase: Pomodoro, taskID: UUID, now: Date) {
        phaseEnd?.cancel()
        phaseEnd = nil
        guard !phase.isPaused, !phase.isFinished(at: now) else { return }
        let delay = max(0, phase.end.timeIntervalSince(now))
        phaseEnd = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int((delay * 1000).rounded(.up))))
            guard !Task.isCancelled, let self else { return }
            // Only the phase this was set for.
            guard self.taskID == taskID, let current = self.reading, current.round == phase.round,
                  current.phase == phase.phase, !current.isPaused else { return }
            self.phaseEnd = nil
            if phase.phase == .rest { self.breakEnded(phase, now: self.clock.now) } else { self.roundEnded(phase, now: self.clock.now) }
        }
    }

    /// Reads the work again whenever the calendar's work changes, while
    /// Focus is on.
    private func watch() {
        guard !watching else { return }
        watching = true
        _ = withObservationTracking {
            (calendar.activeSession?.id, calendar.activeSession?.endedAt, calendar.resumableTask?.id)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.watching = false
                guard self.taskID != nil else { return }
                self.watch()
                self.sync()
            }
        }
    }
}
