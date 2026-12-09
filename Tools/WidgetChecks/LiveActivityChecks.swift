import Foundation

/// The Live Activity's state: its pomodoro, and one an earlier version
/// encoded.
func liveActivityChecks() {
    let now = WidgetSnapshot.canvasNow(calendar: calendar)
    let round2 = Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: true, breakSince: nil, now: now)
    let content = FocusActivityState(phase: .working, title: "Excellence proposal", listLine: "Work", endsAt: round2.end,
                                     startedAt: round2.start, pomodoro: round2)
    let encoder = JSONEncoder()
    let decoded = try? JSONDecoder().decode(FocusActivityState.self, from: try encoder.encode(content))
    check(decoded == content && decoded?.clock(at: now) == round2, "the Live Activity's state round-trips with its pomodoro")
    let older = #"{"phase":"paused","title":"Draft","listLine":"Work","endsAt":800000000,"startedAt":799998000,"pausedMinutesLeft":12}"#
    let old = try? JSONDecoder().decode(FocusActivityState.self, from: Data(older.utf8))
    check(old?.pomodoro == nil && old?.clock(at: now).isPaused == true && old?.clock(at: now).remaining(at: now) == 720,
          "an activity an earlier version started still decodes, as one held round")
}
