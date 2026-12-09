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
    /// The list's name.
    var listLine: String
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

    var isPaused: Bool { phase == .paused && pomodoro?.phase != .rest }

    init(phase: Phase, title: String, listLine: String, endsAt: Date, startedAt: Date, pausedMinutesLeft: Int? = nil,
         pomodoro: Pomodoro? = nil) {
        self.phase = phase
        self.title = title
        self.listLine = listLine
        self.endsAt = endsAt
        self.startedAt = startedAt
        self.pausedMinutesLeft = pausedMinutesLeft
        self.pomodoro = pomodoro
    }

    /// The pomodoro to draw at `now`.
    func clock(at now: Date) -> Pomodoro {
        if let pomodoro { return pomodoro.advanced(to: now) }
        return Pomodoro(round: 1, phase: .focus, start: startedAt, end: endsAt,
                        pausedRemaining: phase == .paused ? Double(pausedMinutesLeft ?? 0) * 60 : nil)
    }

    /// How far through the block it is at `now`, 0–1 (earlier versions' bar).
    func progress(at now: Date) -> Double {
        let length = endsAt.timeIntervalSince(startedAt)
        guard length > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(startedAt) / length))
    }
}
