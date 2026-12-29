import Foundation

/// The widgets' model: what Next names, the day's rows and their
/// trailing words, the Agenda's day, and the heatmap's last thirty days.
func canvasChecks() {
    let now = WidgetSnapshot.canvasNow(calendar: calendar)
    let day = calendar.startOfDay(for: now)
    func time(_ hours: Double) -> Date { day.addingTimeInterval(hours * 3600) }
    let canvas = WidgetSnapshot.canvas(now: now, calendar: calendar)
    let state = WidgetState(snapshot: canvas, now: now, calendar: calendar)

    // Next and the day's rows.
    let next = DayNext(state: state)
    check(next.phase == .next && next.eyebrow == "Next · 14:00" && next.title == "Workshop proposal" && next.canPlay,
          "Next names the day's next planned block: \"Next · 14:00\", the workshop proposal, with ▶")
    check(state.dayRows(excluding: next.taskID).map(\.title)
            == ["Book Vienna flights", "Reply to Robin", "Ship Lantern notes", "Pair motion sensor", "Pack for Vienna"],
          "the rows beside it are the day's other open tasks in Today's order, Tonight's last")
    let progress = state.dayProgress
    check(progress == (5, 11) && abs(state.dayFraction - 5.0 / 11) < 0.0001, "the ring is done today out of all Today holds")
    let flights = canvas.todayPlan[1]
    check(state.rowTrailing(for: flights).map { $0.text == "Due today" && $0.isDeadline } == true,
          "a deadline today ends its row in red: \"Due today\"")
    var dueMonday = canvas.todayPlan[2]
    dueMonday.deadline = calendar.date(byAdding: .day, value: 5, to: day)
    // The canvas's day is Saturday 5 Dec 2026.
    func deadline(_ days: Int, compact: Bool = false) -> String? {
        var item = canvas.todayPlan[2]
        item.deadline = calendar.date(byAdding: .day, value: days, to: day)
        return state.rowTrailing(for: item, compact: compact).flatMap { $0.isDeadline ? $0.text : nil }
    }
    check(deadline(-1) == "Due yesterday" && deadline(1) == "Due tomorrow", "a deadline a day either side says so")
    check(deadline(-1, compact: true) == "Due 4 Dec" && deadline(0, compact: true) == "Due Sat"
            && deadline(1, compact: true) == "Due Sun", "the medium column keeps Due and shortens the date")
    check(deadline(-6) == "Due 29 Nov" && deadline(6) == "Due Fri", "only upcoming deadlines within six days name their weekday")
    check(deadline(-7) == "Due 28 Nov" && deadline(7) == "Due 12 Dec" && deadline(20) == "Due 25 Dec",
          "a deadline a week or more off names its month, so it can't pass for next week's")
    check(deadline(40) == "Due 14 Jan 2027" && deadline(-340) == "Due 30 Dec 2025",
          "a deadline in another year names it, so last year's can't pass for this year's")
    dueMonday.isCompleted = true
    check(state.rowTrailing(for: dueMonday).map(\.isDeadline) != true, "a done task's deadline isn't drawn")
    var timed = canvas.todayPlan[2]
    timed.dueDate = time(18)
    timed.includesTime = true
    check(state.rowTrailing(for: timed).map { $0.text == "18:00" && !$0.isDeadline } == true, "a time today ends its row in grey")
    var late = canvas.todayPlan[3]
    late.dueDate = calendar.date(byAdding: .day, value: -1, to: day)
    check(state.rowTrailing(for: late).map { $0.text == "Yesterday" && !$0.isDeadline } == true,
          "a past when-date isn't red: it says the day it was planned for")
    check(state.rowTrailing(for: canvas.todayPlan[3]) == nil, "an untimed task for today ends with nothing")

    let atThree = WidgetState(snapshot: canvas, now: time(15), calendar: calendar)
    let during = DayNext(state: atThree)
    check(during.phase == .now && during.eyebrow == "Now · until 15:30", "during its block Next says until when")
    let evening = DayNext(state: WidgetState(snapshot: canvas, now: time(19), calendar: calendar))
    check(evening.phase == .task && evening.eyebrow == "Next" && evening.title == "Workshop proposal",
          "with its block over and nothing after, Next is the day's first open task, its time unsaid")
    let ticked = WidgetState(snapshot: canvas, pending: [WidgetCommand(action: .complete, taskID: flights.id,
                                                                        occurrenceID: flights.occurrenceID,
                                                                        issuedAt: now.addingTimeInterval(-2))],
                             now: now, calendar: calendar)
    check(ticked.dayRows(excluding: next.taskID).first?.id == flights.id && ticked.check(for: flights) == .closing,
          "a ticked row keeps its place, ticked, until the app settles it")
    check(ticked.dayProgress.done == 6, "and the ring fills by it at once")

    var working = WidgetSnapshot.canvas(now: now, work: .working, calendar: calendar)
    let focus = DayNext(state: WidgetState(snapshot: working, now: now, calendar: calendar))
    check(focus.phase == .working && focus.timerOrigin != nil && focus.eyebrow == "Now", "recording work leads, with its live clock")
    working.work = nil
    working.todayPlan = []
    working.todayItems = []
    working.agenda.removeAll { $0.kind == .task }
    let clear = DayNext(state: WidgetState(snapshot: working, now: now, calendar: calendar))
    check(clear.phase == .clear && clear.eyebrow == "Today" && clear.title == "All clear" && !clear.canPlay,
          "a day with nothing open says so, with nothing to start")

    // The Agenda's day.
    let plan = AgendaDayPlan(state: state)
    check(plan.blocks.map(\.title) == ["Morning coffee with Robin", "Workshop proposal", "Pair motion sensor"],
          "the Agenda lists the day's meetings and planned tasks in time order")
    check(plan.blocks.map(\.time) == ["10:30", "14:00–15:30", "18:00"], "meetings say when they start, planned tasks their span")
    check(plan.blocks.map(\.height) == [44, 70, 40], "blocks are as tall as the artboard's: 44 for half an hour, 70 for ninety minutes")
    check(plan.blocks.map(\.calendarHex) == [ListAccent.orange.hex, nil, ListAccent.green.hex],
          "meetings keep their calendar's colour; planned tasks take the ink")
    check(plan.nowIndex == 1, "the now line sits between the coffee and the proposal at 11:20")
    check(plan.untimed.map(\.title) == ["Book Vienna flights", "Reply to Robin", "Ship Lantern notes", "Pair motion sensor"],
          "No time yet holds the open tasks with neither a time nor a block, Tonight's apart")
    check(plan.emptyScheduleText == nil, "a day with blocks needs no empty schedule message")
    var quiet = WidgetSnapshot()
    quiet.generatedAt = now
    check(AgendaDayPlan(state: WidgetState(snapshot: quiet, now: now, calendar: calendar)).emptyScheduleText == "Nothing planned today",
          "an empty Agenda says nothing is planned")
    quiet.todayPlan = canvas.todayPlan.filter(\.isEvening)
    let tonight = AgendaDayPlan(state: WidgetState(snapshot: quiet, now: now, calendar: calendar))
    check(tonight.blocks.isEmpty && tonight.untimed.isEmpty && tonight.emptyScheduleText == "No meetings today",
          "Tonight alone keeps the day from being called empty without adding a No time yet row")
    let column = AgendaLayout.day(now, snapshot: quiet, now: now, calendar: calendar)
    check(AgendaLayout.summary(for: column) == "\(column.label) · No calendar events",
          "A week column reports its empty calendar without ruling out evening tasks")
    let tight = plan.fitting(height: 140, spacing: 8, lineHeight: 18)
    check(tight.blocks.map(\.title) == ["Workshop proposal", "Pair motion sensor"] && tight.nowIndex == 0,
          "short of room, what's begun goes first and what's ahead stays")
    check(tight.blocks.reduce(0) { $0 + $1.height } + 8 + 18 <= 140 && tight.blocks.allSatisfy { $0.height >= 40 },
          "and what stays fits, no block under 40")
    let roomy = plan.fitting(height: 400, spacing: 8, lineHeight: 18)
    check(roomy.blocks.map(\.height) == [44, 70, 40] && roomy.nowIndex == 1, "with room, every block keeps its own height")
    check(AgendaDayPlan(state: WidgetState(snapshot: canvas, now: time(20), calendar: calendar)).nowIndex == 3,
          "after the last, the now line closes the day")

    // The heatmap's thirty days and the streak.
    let days = ActivityGrid.days(30, activity: canvas.activity, now: now, calendar: calendar)
    check(days.count == 30 && days.last?.isToday == true && days.first?.date == calendar.date(byAdding: .day, value: -29, to: day),
          "the small heatmap is the last thirty days, today last")
    check(days.map(\.band) == [4, 2, 2, 4, 0, 3, 1, 0, 1, 0, 2, 3, 1, 3, 4, 0, 4, 1, 0, 1, 3, 2, 1, 0, 1, 1, 1, 4, 4, 3],
          "the sample's days shade as the artboard's cells")
    check(ActivityStats(activity: canvas.activity, now: now, calendar: calendar).streak == 6, "a six-day streak")

    // Meetings' colours reach the snapshot, and a file without them still reads.
    var colours = canvas
    colours.agenda = canvas.agenda.map { var event = $0; if event.kind == .meeting { event.accentHex = nil }; return event }
    check((try? WidgetSnapshotStore.decode(WidgetSnapshotStore.encode(canvas)))?.agenda.first?.accentHex == ListAccent.orange.hex
          && (try? WidgetSnapshotStore.decode(WidgetSnapshotStore.encode(colours)))?.agenda.first?.accentHex == nil,
          "a meeting's calendar colour is written and read, and its absence reads as none")
    // The ring's proportions, the artboard's.
    check([44, 36, 18].map { RingGeometry(size: $0) } .map { [$0.radius, $0.pie] } == [[19, 30], [15, 22], [7, 8]],
          "the ring sits at r 19, 15 and 7 round pies of 30, 22 and 8, as the artboard's 44, 36 and 18")
    // The Live Activity's rings (`PhoneLive`, `PhoneIsland`): 44 with a 2.6
    // stroke, 36 with 2.4, both round a pie a stroke and a point inside.
    let live = [RingGeometry(size: 44, lineWidth: 2.6), RingGeometry(size: 36, lineWidth: 2.4)]
    check(abs(live[0].radius - 19.4) < 0.001 && abs(live[0].pie - 31.6) < 0.001
          && abs(live[1].radius - 15.6) < 0.001 && abs(live[1].pie - 24.4) < 0.001,
          "the Lock Screen's ring sits at r 19.4 round a pie of r 15.8, the island's at r 15.6 round 12.2")

    // A grey calendar's words stay grey.
    for grey: UInt32 in [0x8E8E93, 0x6E6A73, 0x8A8A8A] {
        let (_, saturation, _) = WidgetStyle.hsl(WidgetStyle.deepened(grey))
        check(saturation < WidgetStyle.neutralSaturation, "a grey calendar (\(String(grey, radix: 16))) is deepened to a grey, not a red")
    }
    check(WidgetStyle.hsl(WidgetStyle.deepened(0xF07A3A)).1 >= 0.72, "a colourful one keeps its hue, saturated")

    // Today's timeline starts the next round where the last ends.
    let focusSnapshot = WidgetSnapshot.canvas(now: now, work: .working, calendar: calendar)
    let focusRound = Pomodoro.at(recorded: focusSnapshot.work!.elapsed(at: now), running: true, breakSince: nil, now: now)
    let todayDates = TimelineSchedule.todayPlanDates(for: focusSnapshot, now: now, calendar: calendar)
    // Each lands a hair (10 ms) after its round's end.
    check(todayDates.contains(focusRound.end.addingTimeInterval(0.01))
          && todayDates.contains(focusRound.end.addingTimeInterval(Pomodoro.focusLength + 0.01)),
          "while the work records, Today's timeline has an entry as each round ends")
    var onBreak = WidgetSnapshot.canvas(now: now, work: .paused, calendar: calendar)
    onBreak.work?.priorSeconds = 50 * 60
    onBreak.work?.breakSince = now.addingTimeInterval(-60)
    check(TimelineSchedule.focusEnds(of: onBreak, after: now, calendar: calendar) == [now.addingTimeInterval(240.01)],
          "on a break, the break's end")
    check(DayNext(state: WidgetState(snapshot: onBreak, now: now, calendar: calendar)).pomodoro?.phase == .rest,
          "and Next shows the break")
    onBreak.work?.breakSince = nil
    check(TimelineSchedule.focusEnds(of: onBreak, after: now, calendar: calendar).isEmpty, "paused, nothing")

    // A task planned for today, not due: ticking it moves it to done, out of
    // Today's planned, so 5 of 11 becomes 6 of 11, not 6 of 12.
    var planned = canvas
    var extra = canvas.todayPlan[0]
    extra.id = UUID()
    extra.occurrenceID = UUID()
    extra.title = "Plan the offsite"
    extra.dueDate = nil
    planned.todayPlan.append(extra)
    planned.plannedTodayCount = 1
    let plannedState = WidgetState(snapshot: planned, now: now, calendar: calendar)
    check(plannedState.dayProgress == (5, 12), "a planned task counts toward the day")
    let tickPlanned = WidgetCommand(action: .complete, taskID: extra.id, occurrenceID: extra.occurrenceID,
                                    issuedAt: now.addingTimeInterval(-2))
    let plannedTicked = WidgetState(snapshot: planned, pending: [tickPlanned], now: now, calendar: calendar)
    check(plannedTicked.dayProgress == (6, 12) && plannedTicked.snapshot.plannedTodayCount == 0
          && plannedTicked.check(for: extra) == .closing,
          "ticked from a widget, it moves to done and leaves the planned count: the total holds")
    var plannedDone = planned
    plannedDone.todayPlan[plannedDone.todayPlan.count - 1].isCompleted = true
    plannedDone.todayPlan[plannedDone.todayPlan.count - 1].completedAt = now.addingTimeInterval(-60)
    plannedDone.plannedTodayCount = 0
    plannedDone.completedTodayCount += 1
    let reopenPlanned = WidgetCommand(action: .reopen, taskID: extra.id, occurrenceID: extra.occurrenceID,
                                      issuedAt: now.addingTimeInterval(-2))
    let plannedReopened = WidgetState(snapshot: plannedDone, pending: [reopenPlanned], now: now, calendar: calendar)
    check(plannedReopened.dayProgress == (5, 12) && plannedReopened.snapshot.plannedTodayCount == 1
          && plannedReopened.snapshot.todayPlan.last?.isCompleted == false,
          "reopened, it's open and planned again, the total still holding")

    // Entries at Focus's round ends land on the next round, whatever the
    // fractions: a real clock and time recorded in earlier segments.
    var fractional = WidgetSnapshot.canvas(now: now, work: .working, calendar: calendar)
    let fractionalNow = now.addingTimeInterval(0.123_456_789)
    fractional.work?.priorSeconds = 437.123_456
    fractional.work?.segmentStartedAt = fractionalNow.addingTimeInterval(-33.987_654_321)
    let roundEnds = TimelineSchedule.focusEnds(of: fractional, after: fractionalNow, calendar: calendar)
    check(roundEnds.count == 4, "four round ends ahead")
    for (index, end) in roundEnds.enumerated() {
        let next = DayNext(state: WidgetState(snapshot: fractional, now: end, calendar: calendar))
        let round = next.pomodoro
        check(round.map { $0.round == min(Pomodoro.rounds, index + 2) || index == 3 } == true
              && (index == 3 || (round?.remaining(at: end) ?? 0) > Pomodoro.focusLength - 1),
              "at round end \(index + 1) Next shows the next round from its start, not the last at 0:00")
    }

    // A Start from a widget on a task in Today's plan alone.
    var planOnly = canvas
    var onlyPlanned = canvas.todayPlan[0]
    onlyPlanned.id = UUID()
    onlyPlanned.occurrenceID = UUID()
    onlyPlanned.title = "Sketch the offsite"
    planOnly.todayPlan.append(onlyPlanned)
    let started = WidgetState(snapshot: planOnly, pending: [WidgetCommand(action: .startWork, taskID: onlyPlanned.id,
                                                                          occurrenceID: onlyPlanned.occurrenceID,
                                                                          issuedAt: now.addingTimeInterval(-2))],
                              now: now, calendar: calendar)
    check(started.snapshot.work?.taskID == onlyPlanned.id && started.snapshot.work?.title == "Sketch the offsite",
          "Start finds a task that's only in Today's plan")

    // Work in a snapshot written before `breakSince`.
    let legacyWork = #"{"state":"paused","taskID":"\#(UUID().uuidString)","occurrenceID":"\#(UUID().uuidString)","title":"Draft","listName":"Work","listIcon":"","accentHex":1118740,"priorSeconds":600,"estimateMinutes":30}"#
    let work = try? JSONDecoder().decode(WidgetSnapshot.Work.self, from: Data(legacyWork.utf8))
    check(work != nil && work?.breakSince == nil && work?.priorSeconds == 600,
          "a work session written before breakSince decodes, as no break")
}
