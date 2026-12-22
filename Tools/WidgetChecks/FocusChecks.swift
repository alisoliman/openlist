import Foundation

/// The pomodoro the Live Activity and Up next draw, read from the work
/// session as the Mac's Focus counts it.
func focusChecks() {
    let now = WidgetSnapshot.canvasNow(calendar: calendar)

    let round2 = Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: true, breakSince: nil, now: now)
    check(round2.round == 2 && round2.phase == .focus && !round2.isPaused && round2.label == "Focus · round 2 of 4"
          && round2.phaseName == "Focus" && round2.roundsReached == 2,
          "31 recorded minutes are the second round")
    check(Pomodoro.clock(round2.remaining(at: now)) == "18:42" && abs(round2.remainingFraction(at: now) - 1122.0 / 1500) < 0.0001,
          "with 18:42 of it left, as the artboard's Live Activity")
    check(round2.end == now.addingTimeInterval(1122) && round2.start == now.addingTimeInterval(-378),
          "its clock runs from where the round began to where it ends")
    let held = Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: false, breakSince: nil, now: now)
    check(held.isPaused && held.remaining(at: now.addingTimeInterval(600)) == 1122 && held.label == "Paused · round 2 of 4"
          && held.phaseName == "Paused",
          "paused, the clock holds")
    let rest = Pomodoro.at(recorded: 50 * 60, running: false, breakSince: now.addingTimeInterval(-120), now: now)
    check(rest.phase == .rest && rest.round == 2 && !rest.isPaused && rest.remaining(at: now) == 180
          && rest.label == "Break · then round 3 of 4" && rest.phaseName == "Break" && rest.roundsReached == 2, "a pause for a break is the break's five minutes, running")
    check(round2.roundTitle == "Round 2 of 4" && held.roundTitle == "Paused · Round 2 of 4" && rest.roundTitle == "Break",
          "The current round, pause and break are legible without the dots")
    check(Pomodoro.at(recorded: 50 * 60, running: false, breakSince: now.addingTimeInterval(-400), now: now).phase == .focus,
          "a break over is the next round, held")
    // Skip to break on the Mac before round one is done.
    let early = Pomodoro.at(recorded: 12 * 60, running: false, breakSince: now.addingTimeInterval(-60), now: now)
    check(early.phase == .rest && early.round == 0 && early.remaining(at: now) == 240 && early.label == "Break · then round 1 of 4"
          && early.roundsReached == 0,
          "a break taken before round one's end is a break too")
    let resumed = Pomodoro.at(recorded: 12 * 60, running: false, breakSince: now.addingTimeInterval(-60), now: now.addingTimeInterval(300))
    check(resumed.phase == .focus && resumed.round == 1 && resumed.pausedRemaining == 13 * 60,
          "and round one goes on after it from where it stopped")
    let afterEarly = early.advanced(to: early.end)
    check(afterEarly.round == 1 && afterEarly.phase == .focus && afterEarly.pausedRemaining == 13 * 60
          && afterEarly.end == early.end.addingTimeInterval(13 * 60) && afterEarly.start == early.end.addingTimeInterval(-12 * 60),
          "the activity's own clock goes on to round one at 13:00, as `at` does, not at 25:00")
    let earlyActivity = FocusActivityState(phase: .paused, title: "Draft", endsAt: early.end, startedAt: early.start,
                                           pomodoro: early)
    check(earlyActivity.clock(at: early.end.addingTimeInterval(30)).pausedRemaining == 13 * 60,
          "so the Live Activity shows 13:00 once the break is over, with no update to correct it")
    let decoded = try? JSONDecoder().decode(Pomodoro.self, from: Data(#"{"round":2,"phase":"rest","start":0,"end":300}"#.utf8))
    check(decoded?.afterRestRemaining == nil && decoded?.advanced(to: Date(timeIntervalSinceReferenceDate: 300)).pausedRemaining == 25 * 60,
          "a break kept before the round's remainder was, decodes, and the round after it holds at 25:00")
    check(Pomodoro.at(recorded: 120 * 60, running: true, breakSince: nil, now: now).round == 4
          && Pomodoro.at(recorded: 120 * 60, running: true, breakSince: nil, now: now).remaining(at: now) == 0,
          "past four rounds it stays on the fourth, done")
    let rolled = round2.advanced(to: round2.end.addingTimeInterval(60))
    check(rolled.round == 3 && rolled.phase == .focus && rolled.start == round2.end && rolled.remaining(at: round2.end.addingTimeInterval(60)) == 1440,
          "a round that runs out while the work records gives way to the next on the activity's clock")
    check(held.advanced(to: now.addingTimeInterval(3600)) == held, "a held round stays put")
    let afterBreak = rest.advanced(to: rest.end.addingTimeInterval(90))
    check(afterBreak.round == 3 && afterBreak.phase == .focus && afterBreak.isPaused
          && afterBreak.remaining(at: rest.end.addingTimeInterval(90)) == Pomodoro.focusLength,
          "a break gives way to the next round held at 25:00, as the paused work is")
    let read = Pomodoro.at(recorded: 50 * 60, running: false, breakSince: now.addingTimeInterval(-120),
                           now: rest.end.addingTimeInterval(90))
    check(read.round == afterBreak.round && read.phase == afterBreak.phase && read.pausedRemaining == afterBreak.pausedRemaining,
          "the same round `at` reads once the break is over")
    check(afterBreak.advanced(to: rest.end.addingTimeInterval(3600)) == afterBreak, "and it holds until the work resumes")

    // When a widget's countdown must start the next round.
    let ends = round2.roundEnds(after: now, until: now.addingTimeInterval(4 * 3600))
    check(ends == [round2.end, round2.end.addingTimeInterval(1500), round2.end.addingTimeInterval(3000)],
          "a running round's end and the rounds after it, to the fourth")
    check(held.roundEnds(after: now, until: now.addingTimeInterval(3600)).isEmpty && rest.roundEnds(after: now, until: now.addingTimeInterval(3600)).isEmpty,
          "nothing while paused or on a break")
    let done = Pomodoro.at(recorded: 120 * 60, running: true, breakSince: nil, now: now)
    check(done.isFinished(at: now) && !round2.isFinished(at: now), "four rounds run are finished")
}
