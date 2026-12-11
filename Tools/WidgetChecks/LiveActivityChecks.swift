import Foundation

/// The Live Activity's state: its pomodoro, and one an earlier version
/// encoded.
func liveActivityChecks() {
    let now = WidgetSnapshot.canvasNow(calendar: calendar)
    let round2 = Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: true, breakSince: nil, now: now)
    let content = FocusActivityState(phase: .working, title: "Excellence proposal", endsAt: round2.end,
                                     startedAt: round2.start, pomodoro: round2)
    let encoder = JSONEncoder()
    let decoded = try? JSONDecoder().decode(FocusActivityState.self, from: try encoder.encode(content))
    check(decoded == content && decoded?.clock(at: now) == round2, "the Live Activity's state round-trips with its pomodoro")
    let older = #"{"phase":"paused","title":"Draft","listLine":"Work","endsAt":800000000,"startedAt":799998000,"pausedMinutesLeft":12}"#
    let old = try? JSONDecoder().decode(FocusActivityState.self, from: Data(older.utf8))
    check(old?.pomodoro == nil && old?.clock(at: now).isPaused == true && old?.clock(at: now).remaining(at: now) == 720
          && old?.todayFraction == nil,
          "an activity an earlier version started still decodes, as one held round with an empty Today ring")

    // The throttle: what `PhoneLiveActivity.sync` builds at each check, and
    // whether it's worth an update over what's showing.
    func state(recorded: TimeInterval, running: Bool, breakSince: Date? = nil, at moment: Date) -> FocusActivityState {
        let pomodoro = Pomodoro.at(recorded: recorded, running: running, breakSince: breakSince, now: moment)
        return FocusActivityState(phase: running ? .working : .paused, title: "Draft", endsAt: pomodoro.end,
                                  startedAt: pomodoro.start,
                                  pausedMinutesLeft: pomodoro.pausedRemaining.map { Int(($0 / 60).rounded(.up)) },
                                  pomodoro: pomodoro)
    }
    let later = now.addingTimeInterval(5 * 60)
    let running = state(recorded: 1878, running: true, at: now)
    // On an early break, what the round holds at afterwards changing by a
    // minute or more (time recorded elsewhere) is worth an update.
    let onBreak = state(recorded: 12 * 60, running: false, breakSince: now, at: now)
    let moreRecorded = state(recorded: 18 * 60, running: false, breakSince: now, at: now)
    check(onBreak.clock(at: now).phase == .rest && moreRecorded.needsUpdate(from: onBreak, at: now)
          && !onBreak.needsUpdate(from: onBreak, at: now),
          "on a break, a change to what the next round holds at sends an update; the same break doesn't")
    check(!state(recorded: 1878 + 300, running: true, at: later).needsUpdate(from: running, at: later),
          "running on, the activity's own clock keeps up: no update")
    check(running.staleDate(at: now) == running.pomodoro?.end, "a running round goes stale when it ends")
    let paused = state(recorded: 1878, running: false, at: now)
    check(!state(recorded: 1878, running: false, at: later).needsUpdate(from: paused, at: later),
          "paused, the clock holds: minutes passing are no change, though its end moves with the time")
    check(paused.staleDate(at: now) == nil, "and a paused activity never goes stale")
    check(state(recorded: 1878, running: false, at: now).needsUpdate(from: running, at: now),
          "pausing is an update")
    let breakStart = state(recorded: 50 * 60, running: false, breakSince: now, at: now)
    check(breakStart.needsUpdate(from: state(recorded: 50 * 60 - 1, running: true, at: now), at: now)
          && breakStart.pomodoro?.phase == .rest && breakStart.staleDate(at: now) == now.addingTimeInterval(Pomodoro.breakLength),
          "a break starting is an update, stale when the break ends")
    check(!state(recorded: 50 * 60, running: false, breakSince: now, at: later.addingTimeInterval(-120))
            .needsUpdate(from: breakStart, at: later.addingTimeInterval(-120)),
          "during the break nothing changes")
    let finished = state(recorded: 100 * 60, running: true, at: now)
    check(finished.pomodoro?.isFinished(at: now) == true && finished.staleDate(at: now) == nil,
          "with four rounds run nothing counts down, so it never goes stale")
    check(!state(recorded: 100 * 60 + 300, running: true, at: later).needsUpdate(from: finished, at: later),
          "and its end moving with the time is no update")
    // Today's ring: a task done while Focus runs fills it, an update; the
    // same day is none.
    var filled = running
    filled.todayFraction = 0.62
    var same = filled
    same.todayFraction = 0.62
    var dark = filled
    dark.prefersDark = true
    check(dark.needsUpdate(from: filled, at: now) && old?.prefersDark == nil
          && (try? JSONDecoder().decode(FocusActivityState.self, from: try encoder.encode(dark)))?.prefersDark == true,
          "the appearance turning is an update, carried in the state; an earlier version's has none")
    check(filled.needsUpdate(from: running, at: now) && !same.needsUpdate(from: filled, at: now)
          && (try? JSONDecoder().decode(FocusActivityState.self, from: try encoder.encode(filled)))?.todayFraction == 0.62,
          "Today's ring filling is an update, carried in the activity's state; the same ring isn't")
    check(state(recorded: 1878, running: true, at: now).needsUpdate(from: nil, at: now)
          && running.needsUpdate(from: FocusActivityState(phase: .working, title: "Other", endsAt: running.endsAt,
                                                          startedAt: running.startedAt, pomodoro: running.pomodoro), at: now),
          "a first showing, or another task, is an update")

    // Rounds rolling over while the work records: the app sends one update
    // as each round runs out, so the next round's end is a stale date again.
    let started = now
    var sent = state(recorded: 0, running: true, at: started)
    var updates = 0
    var minute = started
    while minute < started.addingTimeInterval(2 * Pomodoro.focusLength + 600) {
        minute = minute.addingTimeInterval(60)
        let fresh = state(recorded: minute.timeIntervalSince(started), running: true, at: minute)
        if fresh.needsUpdate(from: sent, at: minute) {
            updates += 1
            sent = fresh
        }
    }
    check(updates == 2, "running from round 1 into round 3, the activity is updated once as each round runs out")
    check(sent.pomodoro?.round == 3 && sent.staleDate(at: minute) == started.addingTimeInterval(3 * Pomodoro.focusLength),
          "and it then shows round 3, going stale as round 3 ends")
    check(sent.clock(at: minute).label == "Focus · round 3 of 4", "so it never sits on 2 of 4 at 0:00")
    let legacy = FocusActivityState(phase: .working, title: "Draft", endsAt: now.addingTimeInterval(600),
                                    startedAt: now.addingTimeInterval(-600))
    check(state(recorded: 600, running: true, at: now).needsUpdate(from: legacy, at: now),
          "an activity from before the pomodoro is updated to carry one")
}
