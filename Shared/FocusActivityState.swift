//
//  FocusActivityState.swift
//  Shared between the apps and the widget extensions.
//

import Foundation

/// What the work Live Activity draws (`WorkActivityAttributes.ContentState`
/// on the iPhone), kept here so the render harness can draw it on the Mac.
nonisolated struct FocusActivityState: Codable, Hashable, Sendable {
    enum Phase: String, Codable, Hashable, Sendable { case working, paused }

    var phase: Phase
    var title: String
    /// When the round under way ends (earlier versions: the block or the
    /// estimate), what the timer counts down to.
    var endsAt: Date
    /// Where the round's clock started.
    var startedAt: Date
    /// Minutes left when it paused, from earlier versions.
    var pausedMinutesLeft: Int?
    /// Focus's round, its break, and its clock; absent from activities an
    /// earlier version started, which draw as one round of `startedAt…endsAt`.
    var pomodoro: Pomodoro?
    /// What's done of Today, 0–1: the Today ring the activity wears, as the
    /// dock's Today tab does. Absent from earlier versions' (empty).
    var todayFraction: Double?
    /// Whether the Lock Screen card is dark: the app's own appearance if it
    /// sets one, else the system's as the app last saw it (it updates the
    /// activity when that changes). The Lock Screen hands the card a dark
    /// scheme in either appearance (iOS 27), so the card can't tell. Absent
    /// from earlier versions', whose card follows the Lock Screen's scheme.
    var prefersDark: Bool?

    init(phase: Phase, title: String, endsAt: Date, startedAt: Date, pausedMinutesLeft: Int? = nil,
         pomodoro: Pomodoro? = nil, todayFraction: Double? = nil, prefersDark: Bool? = nil) {
        self.phase = phase
        self.title = title
        self.endsAt = endsAt
        self.startedAt = startedAt
        self.pausedMinutesLeft = pausedMinutesLeft
        self.pomodoro = pomodoro
        self.todayFraction = todayFraction
        self.prefersDark = prefersDark
    }

    /// The pomodoro to draw at `now`.
    func clock(at now: Date) -> Pomodoro {
        if let pomodoro { return pomodoro.advanced(to: now) }
        return Pomodoro(round: 1, phase: .focus, start: startedAt, end: endsAt,
                        pausedRemaining: phase == .paused ? Double(pausedMinutesLeft ?? 0) * 60 : nil)
    }

    /// Whether showing `self` where `shown` is up needs an update. The
    /// timers run on the activity's own clock, so only a change of task,
    /// phase, round or pause, a round run out since `shown` was sent, a
    /// clock more than a minute off, Today's ring filling (a task done or
    /// reopened), or the appearance changing, is worth one. Paused, the clock is
    /// what's left, which doesn't drift; with all four rounds run, nothing
    /// counts down, so its moving end is no change.
    func needsUpdate(from shown: FocusActivityState?, at now: Date) -> Bool {
        guard let shown, shown.title == title, shown.phase == phase else { return true }
        if abs((shown.todayFraction ?? 0) - (todayFraction ?? 0)) >= 0.005 || shown.prefersDark != prefersDark { return true }
        // An activity from before the pomodoro, now with one.
        if shown.pomodoro == nil, pomodoro != nil { return true }
        // A round (or a break) the shown one ran past: its stale date is
        // spent, so without this update the next round's end would never
        // draw it again, and its clock would stop at 0:00. One per round.
        if let sent = shown.pomodoro, !sent.isPaused, now >= sent.end, let next = staleDate(at: now), next > now {
            return true
        }
        let old = shown.clock(at: now), new = clock(at: now)
        guard old.round == new.round, old.phase == new.phase, old.isPaused == new.isPaused else { return true }
        if new.isPaused { return abs((old.pausedRemaining ?? 0) - (new.pausedRemaining ?? 0)) >= 60 }
        // On a break, what the next round holds at when it ends.
        if new.phase == .rest, abs((old.afterRestRemaining ?? Pomodoro.focusLength)
                                   - (new.afterRestRemaining ?? Pomodoro.focusLength)) >= 60 { return true }
        if new.isFinished(at: now), old.isFinished(at: now) { return false }
        return abs(old.end.timeIntervalSince(new.end)) >= 60
    }

    /// When the activity goes stale, so the system draws it again and the
    /// next round's clock takes over: the end of a running round or a break.
    /// None while paused or once all four rounds have run.
    func staleDate(at now: Date) -> Date? {
        let clock = clock(at: now)
        guard !clock.isPaused, !clock.isFinished(at: now) else { return nil }
        return clock.end
    }
}
