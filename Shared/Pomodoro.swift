//
//  Pomodoro.swift
//  Shared between the apps and the widget extensions.
//

import Foundation

/// Focus's pomodoro, read from the work session: 25 minutes of focus, then a
/// 5-minute break, four rounds. The session records only focus (a break
/// pauses the work, with "Break" as the pause's reason), so the rounds are
/// the recorded time in 25-minute steps, and a break is the five minutes
/// after a pause for one. The iPhone's Live Activity, the widgets and the
/// Mac's Focus (`NXFocus`) all count rounds this way, so they agree on the
/// round, the phase and the time left whenever Focus opens.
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

    /// 1 to `rounds`; for a break, the rounds done before it, 0 for a break
    /// taken before the first round's end.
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
    /// For a break, what's left of the round after it: less than 25 minutes
    /// when the break cut that round short (Skip to break). Nil for a focus
    /// round, and in pomodoros from before it was kept, read as 25:00.
    var afterRestRemaining: TimeInterval? = nil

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
    /// paused for a break, if that's why it's paused. A break taken partway
    /// through a round (Skip to break) is the break after the rounds done,
    /// and the round it cut short goes on after it from where it stopped.
    static func at(recorded: TimeInterval, running: Bool, breakSince: Date?, now: Date) -> Pomodoro {
        // To the millisecond: a timeline entry at a round's end reads the
        // time recorded a hair short of it in floating point, which would
        // leave the round just run on show at 0:00 for the next 25 minutes.
        let recorded = (max(0, recorded) * 1000).rounded() / 1000
        let done = min(rounds, Int(recorded / focusLength))
        if !running, let breakSince, done < rounds, now < breakSince.addingTimeInterval(breakLength) {
            return Pomodoro(round: done, phase: .rest, start: breakSince, end: breakSince.addingTimeInterval(breakLength),
                            afterRestRemaining: focusLength - (recorded - Double(done) * focusLength))
        }
        let round = min(rounds, done + 1)
        let inRound = done >= rounds ? focusLength : recorded - Double(done) * focusLength
        let left = max(0, focusLength - inRound)
        return Pomodoro(round: round, phase: .focus, start: now.addingTimeInterval(-inRound), end: now.addingTimeInterval(left),
                        pausedRemaining: running ? nil : left)
    }

    /// "Focus · round 2 of 4", "Break · then round 3 of 4", "Paused · round
    /// 2 of 4", as the Dynamic Island (`PhoneIsland`) heads the task.
    var label: String {
        switch phase {
        case .rest: "Break · then round \(min(Self.rounds, round + 1)) of \(Self.rounds)"
        case .focus: "\(phaseName) · round \(round) of \(Self.rounds)"
        }
    }

    /// The current round, separate from what follows the countdown.
    /// An early break can happen before a full round has been recorded.
    var roundTitle: String {
        if phase == .rest { return "Break" }
        let number = "Round \(round) of \(Self.rounds)"
        return isPaused ? "Paused · \(number)" : number
    }

    /// "Focus", "Paused" or "Break": the Lock Screen's word before its round dots.
    var phaseName: String {
        phase == .rest ? "Break" : isPaused ? "Paused" : "Focus"
    }

    /// How many of the four round dots are filled: the rounds up to the one
    /// on now (`PhoneLive` fills two in round 2), or done before a break.
    var roundsReached: Int {
        min(Self.rounds, max(0, round))
    }

    /// "18:42": what's left, rounded up so 0:00 is the end.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, seconds).rounded(.up))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

nonisolated extension Pomodoro {
    /// The pomodoro as it stands at `now`, when its phase has run out since
    /// it was read. A running round gives way to the next, running: the work
    /// records on. A break gives way to the round after it held, at 25:00 or
    /// at what the break cut it short at, as `at` reads it: the work is still
    /// paused until someone resumes it.
    /// Paused, it holds.
    func advanced(to now: Date) -> Pomodoro {
        var current = self
        while !current.isPaused, now >= current.end, current.round < Self.rounds || current.phase == .rest {
            let next = min(Self.rounds, current.round + 1)
            if current.phase == .rest {
                let left = current.afterRestRemaining ?? Self.focusLength
                return Pomodoro(round: next, phase: .focus, start: current.end.addingTimeInterval(left - Self.focusLength),
                                end: current.end.addingTimeInterval(left), pausedRemaining: left)
            }
            current = Pomodoro(round: next, phase: .focus, start: current.end, end: current.end.addingTimeInterval(Self.focusLength))
        }
        return current
    }

    /// All four rounds have run: nothing more counts down.
    func isFinished(at now: Date) -> Bool {
        phase == .focus && round >= Self.rounds && remaining(at: now) <= 0
    }

    /// When each running focus round still to come ends, from `now` to
    /// `until`: where a widget's countdown must start the next round. None
    /// while paused or on a break, whose clocks a reload starts.
    func roundEnds(after now: Date, until limit: Date) -> [Date] {
        guard phase == .focus, !isPaused else { return [] }
        var ends: [Date] = []
        var end = self.end
        var round = self.round
        while end <= limit {
            if end > now { ends.append(end) }
            guard round < Self.rounds else { break }
            round += 1
            end = end.addingTimeInterval(Self.focusLength)
        }
        return ends
    }
}

nonisolated extension WidgetSnapshot.Work {
    /// A heartbeat can arrive just before Focus's timer. Leave that timer
    /// alone only if the same round is due, allowing for the millisecond
    /// rounding in `at`. A correction to the recorded work moves its end.
    func isEndingRound(_ phase: Pomodoro, at now: Date) -> Bool {
        guard state == .working, phase.phase == .focus, !phase.isPaused,
              (-0.001..<60).contains(now.timeIntervalSince(phase.end)) else { return false }
        return abs(elapsed(at: phase.end) - Double(phase.round) * Pomodoro.focusLength) < 0.001
    }

    /// Focus's pomodoro at `now`, from the time recorded and the break: the
    /// one reading the widgets and the Mac's Focus share. Here rather than
    /// beside the snapshot, which some check suites build without Pomodoro.
    func pomodoro(at now: Date) -> Pomodoro {
        Pomodoro.at(recorded: elapsed(at: now), running: state == .working,
                    breakSince: state == .paused ? breakSince : nil, now: now)
    }
}
