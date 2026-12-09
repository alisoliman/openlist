//
//  Pomodoro.swift
//  Shared between the apps and the widget extensions.
//

import Foundation

/// Focus's pomodoro, read from the work session the way both apps record it:
/// 25 minutes of focus, then a 5-minute break, four rounds. The session
/// records only focus (a break pauses the work, with "Break" as the pause's
/// reason), so the rounds are the recorded time in 25-minute steps, and a
/// break is the five minutes after a pause for one. The Mac's Focus and the
/// iPhone's Live Activity count the same rounds from the same record.
nonisolated struct Pomodoro: Codable, Hashable, Sendable {
    static let focusLength: TimeInterval = 25 * 60
    static let breakLength: TimeInterval = 5 * 60
    static let rounds = 4
    /// The pause reason a break records on the work session.
    static let breakReason = "Break"

    enum Phase: String, Codable, Hashable, Sendable {
        case focus
        /// The break after `round`.
        case rest
    }

    /// 1 to `rounds`.
    var round: Int
    var phase: Phase
    /// Where the phase's clock started, as if it had run without a pause:
    /// what a live ring and timer count from.
    var start: Date
    /// When the phase ends, if it runs on from the moment this was read.
    var end: Date
    /// Seconds left while the work is paused (not for a break), when the
    /// clock holds still; nil while it runs.
    var pausedRemaining: TimeInterval?

    var isPaused: Bool { pausedRemaining != nil }
    var length: TimeInterval { phase == .focus ? Self.focusLength : Self.breakLength }

    /// Seconds left of the phase at `now`.
    func remaining(at now: Date) -> TimeInterval {
        pausedRemaining ?? max(0, end.timeIntervalSince(now))
    }

    /// What's left of the phase as a share of it, 1 at its start: the ring
    /// drains as the round runs.
    func remainingFraction(at now: Date) -> Double {
        min(1, max(0, remaining(at: now) / length))
    }

    /// The pomodoro at `now` for work that has recorded `recorded` seconds of
    /// focus on its occurrence, `running` or not; `breakSince` is when it
    /// paused for a break, if that's why it's paused.
    static func at(recorded: TimeInterval, running: Bool, breakSince: Date?, now: Date) -> Pomodoro {
        let recorded = max(0, recorded)
        let done = min(rounds, Int(recorded / focusLength))
        if !running, let breakSince, done >= 1, done < rounds, now < breakSince.addingTimeInterval(breakLength) {
            return Pomodoro(round: done, phase: .rest, start: breakSince, end: breakSince.addingTimeInterval(breakLength))
        }
        let round = min(rounds, done + 1)
        let inRound = done >= rounds ? focusLength : recorded - Double(done) * focusLength
        let left = max(0, focusLength - inRound)
        return Pomodoro(round: round, phase: .focus, start: now.addingTimeInterval(-inRound), end: now.addingTimeInterval(left),
                        pausedRemaining: running ? nil : left)
    }

    /// "Pomodoro 2 of 4", "Break · then 3 of 4", "Paused · 2 of 4".
    var label: String {
        switch phase {
        case .rest: "Break · then \(min(Self.rounds, round + 1)) of \(Self.rounds)"
        case .focus: isPaused ? "Paused · \(round) of \(Self.rounds)" : "Pomodoro \(round) of \(Self.rounds)"
        }
    }

    /// "18:42": what's left, rounded up so 0:00 is the end.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, seconds).rounded(.up))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

nonisolated extension Pomodoro {
    /// The pomodoro as it stands at `now`, when its phase has run out since
    /// it was read: a running round gives way to the next (the work records
    /// on), a break to the round after it. Paused, it holds.
    func advanced(to now: Date) -> Pomodoro {
        var current = self
        while !current.isPaused, now >= current.end, current.round < Self.rounds || current.phase == .rest {
            current = Pomodoro(round: min(Self.rounds, current.round + 1), phase: .focus, start: current.end,
                               end: current.end.addingTimeInterval(Self.focusLength))
        }
        return current
    }
}
