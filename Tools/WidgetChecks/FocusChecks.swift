import Foundation

/// The pomodoro the Live Activity and Up next draw, read from the work
/// session as the Mac's Focus counts it.
func focusChecks() {
    let now = WidgetSnapshot.canvasNow(calendar: calendar)

    let round2 = Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: true, breakSince: nil, now: now)
    check(round2.round == 2 && round2.phase == .focus && !round2.isPaused && round2.label == "Pomodoro 2 of 4",
          "31 recorded minutes are the second round")
    check(Pomodoro.clock(round2.remaining(at: now)) == "18:42" && abs(round2.remainingFraction(at: now) - 1122.0 / 1500) < 0.0001,
          "with 18:42 of it left, as the artboard's Live Activity")
    check(round2.end == now.addingTimeInterval(1122) && round2.start == now.addingTimeInterval(-378),
          "its clock runs from where the round began to where it ends")
    let held = Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: false, breakSince: nil, now: now)
    check(held.isPaused && held.remaining(at: now.addingTimeInterval(600)) == 1122 && held.label == "Paused · 2 of 4",
          "paused, the clock holds")
    let rest = Pomodoro.at(recorded: 50 * 60, running: false, breakSince: now.addingTimeInterval(-120), now: now)
    check(rest.phase == .rest && rest.round == 2 && !rest.isPaused && rest.remaining(at: now) == 180
          && rest.label == "Break · then 3 of 4", "a pause for a break is the break's five minutes, running")
    check(Pomodoro.at(recorded: 50 * 60, running: false, breakSince: now.addingTimeInterval(-400), now: now).phase == .focus,
          "a break over is the next round, held")
    check(Pomodoro.at(recorded: 120 * 60, running: true, breakSince: nil, now: now).round == 4
          && Pomodoro.at(recorded: 120 * 60, running: true, breakSince: nil, now: now).remaining(at: now) == 0,
          "past four rounds it stays on the fourth, done")
    let rolled = round2.advanced(to: round2.end.addingTimeInterval(60))
    check(rolled.round == 3 && rolled.phase == .focus && rolled.start == round2.end && rolled.remaining(at: round2.end.addingTimeInterval(60)) == 1440,
          "a round that runs out while the work records gives way to the next on the activity's clock")
    check(held.advanced(to: now.addingTimeInterval(3600)) == held, "a held round stays put")
    check(rest.advanced(to: rest.end).round == 3 && rest.advanced(to: rest.end).phase == .focus, "a break gives way to the next round")
}
