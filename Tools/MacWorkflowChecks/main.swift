import AppKit
import CoreData
import Foundation
import SwiftData
import SwiftUI
@testable import OpenlistWorkbench

// The Mac's working surfaces through the app's own Workbench: the Calendar's
// hours, free time and Plan, Focus's pomodoro over the work session, and the
// rest of the surfaces around them. Built with the whole app
// target, as the today suite is (WidgetWorkbenchChecks/Support.swift stands
// in for the entry point and the MCP package).

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    guard value() else { fatalError("FAIL: \(message)") }
}

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = .current
calendar.firstWeekday = 2
func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}
func span(_ start: Date, _ minutes: Int) -> DateInterval { DateInterval(start: start, duration: TimeInterval(minutes * 60)) }

// MARK: - The Calendar's sums

// Saturday 5 December 2026, 13:40, the artboard's moment.
let saturday = at(2026, 12, 5, 13, 40)
let dayEnd = at(2026, 12, 5, 17, 30)
check(CalendarFreeTime.window(now: saturday, busy: [span(at(2026, 12, 5, 14), 60)], dayEnd: dayEnd)
      == DateInterval(start: saturday, end: at(2026, 12, 5, 14)), "free until the next meeting: Free until 14:00")
check(CalendarFreeTime.label(DateInterval(start: saturday, end: at(2026, 12, 5, 14)), now: saturday) == "Free until 14:00",
      "the card says it as the design does")
let pushed = CalendarFreeTime.window(now: saturday, busy: [span(at(2026, 12, 5, 13), 60), span(at(2026, 12, 5, 14), 30),
                                                           span(at(2026, 12, 5, 16), 30)], dayEnd: dayEnd)
check(pushed == DateInterval(start: at(2026, 12, 5, 14, 30), end: at(2026, 12, 5, 16)),
      "busy now, and busy straight after, push the free time on")
check(pushed.map { CalendarFreeTime.label($0, now: saturday) } == "Free 14:30–16:00", "a later stretch names both ends")
check(CalendarFreeTime.window(now: saturday, busy: [span(at(2026, 12, 5, 13), 300)], dayEnd: dayEnd) == nil,
      "no free time left today offers nothing")
check(CalendarFreeTime.window(now: saturday, busy: [], dayEnd: dayEnd)?.end == dayEnd, "with nothing on, free until the day's hours end")

let nineToFive = [AvailabilityWindow(startMinute: 9 * 60, endMinute: 17 * 60 + 30)]
let planningNow = at(2026, 12, 4, 10, 40)
let plannedDay = at(2026, 12, 5, 0)
check(CalendarFreeTime.proposedStart(on: plannedDay, at: nil, windows: nineToFive, now: planningNow,
                                     calendar: calendar) == at(2026, 12, 5, 9),
      "Plan At suggests the selected day’s first working hour")
check(CalendarFreeTime.proposedStart(on: plannedDay, at: at(2026, 12, 5, 13, 30), windows: nineToFive, now: planningNow,
                                     calendar: calendar) == at(2026, 12, 5, 13, 30),
      "Plan At preserves the task’s time on the selected day")
check(CalendarFreeTime.proposedStart(on: planningNow, at: at(2026, 12, 5, 13, 30), windows: [], now: planningNow,
                                     calendar: calendar) == at(2026, 12, 4, 10, 45),
      "A time for another day does not override today’s next quarter hour")
check(NXCal.openingOffset(range: 6...23, hourHeight: 64, around: planningNow, calendar: calendar) == 192,
      "A long day opens near the current hour")
let fullMorning = NXDayExtras.height(rows: 9)
check(NXCal.openingOffset(range: 9...18, hourHeight: 64, around: planningNow, calendar: calendar,
                          beforeHours: fullMorning) == fullMorning,
      "A long list of all-day items cannot push the current hour out of view")
check(NXCal.openingOffset(range: 9...23, hourHeight: 64, around: at(2026, 12, 4, 21, 15), calendar: calendar,
                          beforeHours: fullMorning) == fullMorning + 11 * 64,
      "A link to a late meeting opens an hour before it, accounting for all-day items")
check(NXCal.openingOffset(range: 9...18, hourHeight: 64, around: planningNow, calendar: calendar) == 0
      && NXCal.openingOffset(range: 6...23, hourHeight: 64, around: nil, calendar: calendar) == 0
      && NXCal.openingOffset(range: nil, hourHeight: 64, around: planningNow, calendar: calendar) == 0,
      "No offset for a short morning, another date or Agenda")
check(CalendarFreeTime.hourRange(windows: nineToFive, items: [], now: nil, calendar: calendar) == 9...18,
      "working hours 09:00–17:30 draw 09:00 to 18:00, as the artboard")
check(CalendarFreeTime.hourRange(windows: [AvailabilityWindow(startMinute: 540, endMinute: 1020)], items: [], now: nil,
                                 calendar: calendar) == 9...18, "and 17:00 keeps a row for its last hour")
check(CalendarFreeTime.hourRange(windows: nineToFive, items: [(at(2026, 12, 5, 7, 30), at(2026, 12, 5, 8))], now: at(2026, 12, 5, 20, 10),
                                 calendar: calendar) == 7...21, "stretched to an early meeting and to the evening's now line")
check(CalendarFreeTime.hourRange(windows: [], items: [], now: nil, calendar: calendar) == 9...18, "no hours fall back to the design's")
var profile = AvailabilityProfile.workDefault
profile.weekly[6] = [AvailabilityWindow(startMinute: 9 * 60, endMinute: 17 * 60 + 30)]
check(CalendarFreeTime.workingHours(profile) == "09:00–17:30", "the footnote's working hours: earliest start to latest end")
check(CalendarFreeTime.workingHours(AvailabilityProfile(weekly: [:])) == nil, "none, and the footnote leaves them out")
check(CalendarFreeTime.estimate(15) == "15 min" && CalendarFreeTime.estimate(60) == "1 h" && CalendarFreeTime.estimate(90) == "1 h 30 min",
      "estimates as Not planned yet says them")
let week = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: at(2026, 11, 30))! }
check(CalendarFreeTime.month(of: week, calendar: calendar) == "December", "a week from Monday 30 November is December")

let newYearDays = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: at(2026, 12, 30))! }
check(CalendarFreeTime.upcomingMonth(of: newYearDays, now: at(2026, 12, 25), calendar: calendar) == 1
      && CalendarFreeTime.upcomingMonth(of: newYearDays, now: at(2027, 1, 14), calendar: calendar) == 0
      && CalendarFreeTime.upcomingMonth(of: newYearDays, now: at(2027, 2, 1), calendar: calendar) == nil,
      "Calendar's title opens the displayed month across years and past months stay headings")

// MARK: - The app

_ = NSApplication.shared

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self,
                     WorkSession.self, CompletionRecord.self, SchedulePlacement.self])
let configuration = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("MacWorkflow.store"), cloudKitDatabase: .none)
let container = try ModelContainer(for: schema, configurations: [configuration])
let store = Store(context: container.mainContext)
store.bootstrap()
let defaults = ReviewSession.defaults
defer { defaults.removePersistentDomain(forName: ReviewSession.suiteName) }
let coordinator = CalendarCoordinator(store: store, defaults: defaults,
                                      externalCalendars: ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: []))
coordinator.bootstrap(now: .now, monitorsEnabled: false)
let workbench = Workbench(store: store, navigator: Navigator(defaults: defaults), settings: AppSettings(defaults: defaults),
                          calendar: coordinator, defaults: defaults)
let undoManager = UndoManager()
workbench.undoManager = undoManager
workbench.installCompletionUndo()

let home = store.createList(title: "Home", icon: "🏡", accent: .green, in: store.defaultSection())
var nextIndex = 0.0
func task(_ title: String, in list: TaskList = home, parent: Block? = nil) -> Block {
    nextIndex += 1
    let task = Block(kind: .task, text: title, listID: list.id, parentID: parent?.id, sortIndex: nextIndex)
    store.context.insert(task)
    store.save()
    return task
}
func spin(_ seconds: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

// MARK: - Zoom

workbench.calendarHourHeight = NXCal.hourHeight
workbench.zoomCalendar(by: 1)
check(workbench.calendarHourHeight == NXCal.hourHeight * 1.25, "⌘+ makes the hours a step taller")
for _ in 0..<20 { workbench.zoomCalendar(by: 1) }
check(workbench.calendarHourHeight == NXCal.hourHeights.upperBound, "no taller than the most a pinch reaches")
for _ in 0..<40 { workbench.zoomCalendar(by: -1) }
check(workbench.calendarHourHeight == NXCal.hourHeights.lowerBound, "⌘− no shorter than the least")
check(Workbench.clampHourHeight(.infinity) == NXCal.hourHeights.upperBound && Workbench.clampHourHeight(-4) == NXCal.hourHeights.lowerBound,
      "a pinch's height is kept within them")

// MARK: - Focus

let essay = task("Draft the spring design workshop proposal")
let first = task("Collect the group's suggestions", parent: essay)
_ = task("Pick three themes", parent: essay)
store.toggleCompletion(first)
store.save()

check(Pomodoro.clock(18 * 60 + 42) == "18:42" && Pomodoro.clock(0.2) == "0:01" && Pomodoro.clock(0) == "0:00",
      "the timer's words, rounded up so 0:00 is the end")
let artboardRound = Pomodoro.at(recorded: 31 * 60 + 18, running: false, breakSince: nil, now: .now)
check(artboardRound.spoken(at: .now) == "18 minutes 42 seconds left of a 25-minute pomodoro", "the ring's label, as the design's")
check(artboardRound.next(at: .now) == "then a 5-min break", "a round says what follows it")
check(Pomodoro.at(recorded: 80 * 60, running: true, breakSince: nil, now: .now).next(at: .now) == "last round", "the fourth is the last")
let allRun = Pomodoro.at(recorded: 100 * 60, running: true, breakSince: nil, now: .now)
check(allRun.next(at: .now) == "all 4 rounds done" && allRun.spoken(at: .now) == "All 4 pomodoros done",
      "and once it has run, it says so")

/// The round, the phase and the time left, as words to compare.
func shown(_ clock: Pomodoro?, at moment: Date) -> String? {
    clock.map { clock in
        (clock.phase == .rest ? "break after \(clock.round)" : "round \(clock.round)") + (clock.isPaused ? " paused" : "")
            + " " + Pomodoro.clock(clock.remaining(at: moment))
    }
}
/// What Focus shows at `moment`.
func focusShows(at moment: Date) -> String? { shown(workbench.focus?.clock(at: moment), at: moment) }
/// What the widgets (and, through the synced work, the iPhone) show at
/// `moment`, from the snapshot the Mac publishes.
let publisher = WidgetSnapshotPublisher(store: store, sources: WidgetSnapshotSources.live(
    calendar: coordinator, settings: workbench.settings, libraryID: nil, isAppActive: { true }))
func widgetsShow(at moment: Date) -> String? { shown(publisher.buildSnapshot(now: moment).work?.pomodoro(at: moment), at: moment) }
func lastPauseReason(_ task: Block) -> String? {
    store.workSessions(taskID: task.id).lastPause?.pauseReason
}

// The work's own times, three hours back, so nothing this sets runs out
// while the checks run: Focus reads the work at the moment each step names.
let focusBase = Date.now.addingTimeInterval(-3 * 3600)
func minute(_ minutes: Double) -> Date { focusBase.addingTimeInterval(minutes * 60) }

check(coordinator.start(task: essay, now: minute(0)), "(work on the essay since minute 0)")
workbench.openFocus(on: essay.id, now: minute(10))
check(workbench.focus?.taskID == essay.id && coordinator.activeSession?.taskID == essay.id && workbench.focus?.shrunk == false,
      "Focus opens on the work's task, over the window")
check(focusShows(at: minute(10)) == "round 1 15:00", "opened ten minutes into the work, Focus has 15:00 left of round one")
check(widgetsShow(at: minute(10)) == "round 1 15:00", "as the widgets do, from the same work")
check(focusShows(at: minute(11)) == "round 1 14:00", "and it runs on with the work")
workbench.toggleFocusPause(now: minute(11))
check(workbench.focus?.isRunning == false && coordinator.activeSession == nil && lastPauseReason(essay) == "Paused",
      "Pause stops the work, and the clock with it")
check(focusShows(at: minute(20)) == "round 1 paused 14:00" && widgetsShow(at: minute(20)) == focusShows(at: minute(20)),
      "paused, the time left doesn't move, here or on the widgets")
check(workbench.focus?.canSkip(at: minute(20)) == false, "and there's no break to skip to while it's paused")
workbench.toggleFocusPause(now: minute(20))
check(workbench.focus?.isRunning == true && coordinator.activeSession?.taskID == essay.id && focusShows(at: minute(20)) == "round 1 14:00",
      "Play sets the work going again from where it stopped")

// Skip to break, and back.
workbench.skipFocusPhase(now: minute(21))
check(coordinator.activeSession == nil && lastPauseReason(essay) == Pomodoro.breakReason,
      "Skip to break pauses the work for a break")
check(publisher.buildSnapshot(now: minute(21)).work?.breakSince == minute(21), "which the widget snapshot carries as breakSince")
check(focusShows(at: minute(21)) == "break after 0 5:00" && widgetsShow(at: minute(21)) == "break after 0 5:00",
      "a five-minute break, here and on the widgets, though round one isn't done")
check(workbench.focus?.clock(at: minute(21)).next(at: minute(21)) == "break · then round 1 of 4", "after it, round one goes on")
check(focusShows(at: minute(23)) == "break after 0 3:00" && workbench.focus?.isRunning == false, "the break counts down")
check(focusShows(at: minute(27)) == "round 1 paused 13:00" && widgetsShow(at: minute(27)) == "round 1 paused 13:00",
      "and Focus's own clock has round one held at 13:00 after it, as the widgets read it, not at 25:00")
workbench.checkFocus()
check(workbench.focus != nil, "a break's paused work keeps Focus open")
workbench.skipFocusPhase(now: minute(23))
check(coordinator.activeSession?.taskID == essay.id && focusShows(at: minute(23)) == "round 1 13:00"
      && widgetsShow(at: minute(23)) == "round 1 13:00", "Skip break sets the work going, on the round the break cut short")
workbench.skipFocusPhase(now: minute(24))
workbench.toggleFocusPause(now: minute(25))
check(coordinator.activeSession?.taskID == essay.id && focusShows(at: minute(25)) == "round 1 12:00",
      "Play on a break ends it early too")

// A round's end: its break, then the round after it.
let firstRound = workbench.focus!.pomodoro
check(firstRound.end == minute(37), "round one ends 25 minutes of work in")
workbench.syncFocusWithWork(now: firstRound.end.addingTimeInterval(-0.0004))
check(workbench.focus?.pomodoro == firstRound, "rounding the work up to 25 minutes leaves the break to its timer")
workbench.focusRoundEnded(firstRound, now: firstRound.end.addingTimeInterval(-0.0004))
check(lastPauseReason(essay) == Pomodoro.breakReason && focusShows(at: minute(37)) == "break after 1 5:00"
      && widgetsShow(at: minute(37)) == "break after 1 5:00", "a round's end is its break, even a hair early")
let firstBreak = workbench.focus!.pomodoro
check(workbench.focus?.clock(at: minute(37)).next(at: minute(37)) == "break · then round 2 of 4", "then round two")
workbench.focusBreakEnded(firstBreak, now: firstBreak.end)
let afterBreak = firstBreak.advanced(to: firstBreak.end)
check(coordinator.activeSession?.taskID == essay.id && workbench.focus?.isRunning == true,
      "the break running out sets the work going again")
check(workbench.focus.map { $0.pomodoro.round == afterBreak.round && $0.pomodoro.phase == afterBreak.phase
          && $0.pomodoro.remaining(at: minute(42)) == afterBreak.remaining(at: minute(42)) } == true
      && focusShows(at: minute(42)) == "round 2 25:00" && widgetsShow(at: minute(42)) == "round 2 25:00",
      "into the round Pomodoro.advanced has after it, at 25:00")

// Round two to its break; one that runs out with nobody here waits.
let secondRound = workbench.focus!.pomodoro
// A calendar heartbeat can reach Focus just before the round's timer.
workbench.syncFocusWithWork(now: secondRound.end.addingTimeInterval(0.025))
check(workbench.focus?.pomodoro == secondRound && coordinator.activeSession?.taskID == essay.id,
      "a calendar refresh leaves a just-ended round to its pending timer")
workbench.focusRoundEnded(workbench.focus!.pomodoro, now: secondRound.end.addingTimeInterval(0.025))
let secondBreak = workbench.focus!.pomodoro
check(secondBreak.phase == .rest && secondBreak.round == 2, "round two's end is its break")
workbench.focusBreakEnded(secondBreak, now: minute(82))
check(coordinator.activeSession == nil && focusShows(at: minute(82)) == "round 3 paused 25:00"
      && widgetsShow(at: minute(82)) == "round 3 paused 25:00",
      "a break that ran out while the Mac slept leaves round three held, as the widgets show it")
workbench.toggleFocusPause(now: minute(82))
check(focusShows(at: minute(82)) == "round 3 25:00", "until Play")

// Past the fourth round.
workbench.focusRoundEnded(workbench.focus!.pomodoro, now: minute(107))
workbench.focusBreakEnded(workbench.focus!.pomodoro, now: minute(112))
check(focusShows(at: minute(112)) == "round 4 25:00" && workbench.focus?.clock(at: minute(112)).next(at: minute(112)) == "last round",
      "the fourth round, the last")
let lastRound = workbench.focus!.pomodoro
workbench.focusRoundEnded(lastRound, now: lastRound.end)
check(workbench.focus != nil && coordinator.activeSession == nil && workbench.tray?.text == "Focus done · 4 rounds",
      "after the fourth round the work pauses, and Focus says it's done")
check(focusShows(at: minute(140)) == "round 4 paused 0:00" && widgetsShow(at: minute(140)) == "round 4 paused 0:00"
      && workbench.focus?.clock(at: minute(140)).isFinished(at: minute(140)) == true,
      "and shows what Pomodoro does: the fourth round, run")
check(workbench.focus?.canSkip(at: minute(140)) == false, "with nothing to skip to")
workbench.toggleFocusPause(now: minute(140))
check(coordinator.activeSession?.taskID == essay.id && focusShows(at: minute(141)) == "round 4 0:00"
      && widgetsShow(at: minute(141)) == "round 4 0:00", "Play records on past it, still the fourth, run")
workbench.endFocus()
check(workbench.focus == nil && coordinator.activeSession == nil && workbench.workTask == nil, "Stop ends the work and Focus")
let overtime = task("Review the onboarding guide")
check(coordinator.start(task: overtime, now: minute(0)), "(work on the guide since minute 0)")
workbench.openFocus(on: overtime.id, now: minute(110))
check(focusShows(at: minute(110)) == "round 4 0:00" && workbench.focus?.clock(at: minute(110)).next(at: minute(110)) == "all 4 rounds done",
      "Focus opened on work past four rounds shows them run")
workbench.endFocus()

// Another device's work during a break: its end leaves the work be.
let launch = task("Sketch the launch plan")
check(coordinator.start(task: launch, now: minute(0)), "(work on the launch plan since minute 0)")
workbench.openFocus(on: launch.id, now: minute(10))
workbench.skipFocusPhase(now: minute(12))
let launchBreak = workbench.focus!.pomodoro
check(launchBreak.phase == .rest && launchBreak.end == minute(17), "(a break from minute 12)")
let phone = WorkSession(task: launch, deviceID: "iPhone", startedAt: minute(13))
phone.endedAt = minute(15)
phone.lastHeartbeatAt = minute(15)
phone.pauseReason = "Paused"
store.context.insert(phone)
store.save()
workbench.scheduleFocusSync()
spin(0.1)
check(focusShows(at: minute(16)) == "round 1 paused 11:00" && widgetsShow(at: minute(16)) == "round 1 paused 11:00",
      "two minutes the iPhone recorded and paused reach Focus: the break is over, round one held")
workbench.focusBreakEnded(launchBreak, now: minute(17))
check(coordinator.activeSession == nil && focusShows(at: minute(17)) == "round 1 paused 11:00",
      "and the break's end, as it was set, doesn't start the work again")
let laterPause = WorkSession(task: launch, deviceID: "iPhone", startedAt: minute(14))
laterPause.endedAt = minute(15)
check([phone, laterPause].lastPause === laterPause && [laterPause, phone].lastPause === laterPause,
      "of two pauses that ended together, the later start's stands")
laterPause.endedAt = minute(14.5)
check([phone, laterPause].lastPause === phone, "otherwise the one that ended last, whenever it started")
workbench.endFocus()

// Work stopped during a break: the break's end doesn't start it again.
let stopped = task("Draft the hiring rubric")
check(coordinator.start(task: stopped, now: minute(0)), "(work on the rubric since minute 0)")
workbench.openFocus(on: stopped.id, now: minute(10))
workbench.skipFocusPhase(now: minute(12))
let stoppedBreak = workbench.focus!.pomodoro
coordinator.dismissResume()
workbench.focusBreakEnded(stoppedBreak, now: minute(17))
check(coordinator.activeSession == nil, "work stopped during its break stays stopped when the break ends")
workbench.endFocus()

// A round's end the Mac slept through is the calendar's to settle.
let review = task("Outline the design review")
check(coordinator.start(task: review, now: minute(0)), "(work on the design review since minute 0)")
workbench.openFocus(on: review.id, now: minute(5))
let sleptRound = workbench.focus!.pomodoro
check(sleptRound.end == minute(25), "(round one ends at minute 25)")
coordinator.activeSession?.startedAt = minute(1)
workbench.focusRoundEnded(sleptRound, now: minute(25))
check(coordinator.activeSession?.taskID == review.id && workbench.focus?.pomodoro.end == minute(26),
      "a correction to the recorded time moves a pending end even if its old timer fires first")
coordinator.activeSession?.startedAt = minute(0)
workbench.syncFocusWithWork(now: minute(24))
workbench.focusRoundEnded(sleptRound, now: minute(27))
check(coordinator.activeSession?.taskID == review.id && lastPauseReason(review) == nil,
      "a round's end that went by two minutes ago doesn't pause the work as a break")
check(focusShows(at: minute(27)) == "round 2 23:00" && widgetsShow(at: minute(27)) == "round 2 23:00",
      "Focus reads the work again instead, as the widgets do")
workbench.focusRoundEnded(workbench.focus!.pomodoro, now: minute(50.5))
check(lastPauseReason(review) == Pomodoro.breakReason, "one that's only just gone by is still its break")
workbench.endFocus()

// Shrunk to the menu bar and back; opened again on its task, as it was.
let offsite = task("Plan the team offsite")
check(coordinator.start(task: offsite, now: minute(150)), "(work on the offsite)")
workbench.openFocus(on: offsite.id, now: minute(150))
workbench.shrinkFocus()
check(workbench.focus?.shrunk == true, "Shrink to menu bar keeps it running out of the window")
workbench.expandFocus()
check(workbench.focus?.shrunk == false, "and the menu bar brings it back")
workbench.shrinkFocus()
let shrunkClock = workbench.focus?.pomodoro
workbench.openFocus(on: offsite.id, now: minute(151))
check(workbench.focus?.shrunk == false && workbench.focus?.pomodoro == shrunkClock, "Focus on the same task again comes back as it was")
// A pause made elsewhere (the Work panel, the menu bar, the Mac sleeping) stops the clock, and work going on starts it.
coordinator.pause(reason: "Mac slept", now: minute(152))
workbench.syncFocusWithWork(now: minute(152))
check(workbench.focus?.isRunning == false && focusShows(at: minute(152)) == "round 1 paused 23:00",
      "work paused elsewhere pauses Focus's clock")
check(focusShows(at: minute(170)) == "round 1 paused 23:00" && widgetsShow(at: minute(170)) == "round 1 paused 23:00",
      "and it holds while the work does")
check(coordinator.start(task: offsite, now: minute(170)), "(the work goes on)")
workbench.syncFocusWithWork(now: minute(170))
check(workbench.focus?.isRunning == true && focusShows(at: minute(170)) == "round 1 23:00", "work going on starts it again")
// Kept across launches.
check(workbench.savedFocus?.taskID == offsite.id, "Focus is kept as it runs")
workbench.stopWork()
workbench.syncFocusWithWork(now: minute(171))
check(workbench.focus == nil && workbench.savedFocus == nil, "and forgotten once the work stops")
// A relaunch finds the work kept, paused: Focus comes back on its round and time.
let hiringPlan = task("Draft the hiring plan")
check(coordinator.start(task: hiringPlan, now: minute(180)), "(six minutes of work on the hiring plan)")
coordinator.pause(reason: "Openlist closed", now: minute(186))
workbench.restoreFocus(from: NXFocus.Saved(taskID: hiringPlan.id, savedAt: minute(186)), now: minute(200))
check(workbench.focus?.shrunk == true && workbench.focus?.isRunning == false && focusShows(at: minute(200)) == "round 1 paused 19:00"
      && widgetsShow(at: minute(200)) == "round 1 paused 19:00", "a relaunch brings back its round and time from the work, paused in the menu bar")
workbench.endFocus()
// Focus kept by an earlier version, with a clock of its own, is forgotten.
check(coordinator.start(task: essay, now: minute(210)), "(work on the essay)")
defaults.set(Data(#"{"focus":{"taskID":"\#(essay.id.uuidString)","round":2,"phase":"focus","banked":60,"shrunk":true},"savedAt":0}"#.utf8),
             forKey: NXFocus.Saved.key)
check(workbench.savedFocus == nil, "Focus an earlier version kept doesn't read")
workbench.restoreFocus(from: workbench.savedFocus)
check(workbench.focus == nil && defaults.data(forKey: NXFocus.Saved.key) == nil, "and is forgotten, not restored")
workbench.stopWork()
let shelved = store.createList(title: "Shelved", icon: "📦", accent: .brown, in: store.defaultSection())
shelved.isArchived = true
let shelvedTask = task("In an archived list", in: shelved)
workbench.openFocus(on: shelvedTask.id)
check(workbench.focus == nil, "work that can't start opens no Focus")
workbench.restoreFocus(from: NXFocus.Saved(taskID: shelvedTask.id, savedAt: .now))
check(workbench.focus == nil, "nor comes back on a task in an archived list")

workbench.openFocus(on: essay.id)
workbench.shrinkFocus()
workbench.stopWork()
workbench.checkFocus()
check(workbench.focus == nil, "work stopped from the Work panel ends Focus, shrunk or not")
let done = task("Already done")
store.toggleCompletion(done)
store.save()
workbench.openFocus(on: done.id)
check(workbench.focus == nil, "a done task opens no Focus")
spin(0.2)

// MARK: - Agent changes on Today

let log = AgentChangeLog(store: store, fileURL: nil)
let todayStart = Calendar.current.startOfDay(for: .now)
let added = task("Pick two test groups")
store.setDueDate(Calendar.current.date(byAdding: .day, value: 9, to: todayStart), for: added)
log.record(.added, taskID: added.id, title: added.text, agent: "Claude", before: nil, after: AgentTaskState(added))
let flights = task("Book Vienna flights")
store.setDueDate(todayStart, for: flights)
let flightsBefore = AgentTaskState(flights)
let tuesday = Calendar.current.date(byAdding: .day, value: 3, to: todayStart)!
store.setDueDate(tuesday, for: flights)
log.record(.moved, taskID: flights.id, title: flights.text, agent: "Claude", before: flightsBefore, after: AgentTaskState(flights))
check(log.review?.summary == "Claude added 1 task and moved 1", "the expanded description names the author")
check(log.review?.breakdown == "1 added · 1 moved", "the compact review only shows what changed")
let movedWords = NXAgentWords.when(log.change(for: flights.id)!, task: flights, now: .now)
check(movedWords.before == "Today" && movedWords.after == TaskWhen.day(tuesday).label(now: .now),
      "a moved row says Today → its new day")
check(NXAgentWords.when(log.change(for: added.id)!, task: added, now: .now).before == nil, "an added row says only its day")
added.deadline = added.dueDate
check(NXAgentWords.when(log.change(for: added.id)!, task: added, now: .now).after == nil,
      "an untimed date beside its matching deadline is redundant")
added.includesTime = true
check(NXAgentWords.when(log.change(for: added.id)!, task: added, now: .now).after != nil,
      "a timed plan is still useful beside a deadline on the same day")
added.includesTime = false
added.deadline = nil
let wordsLog = AgentChangeLog(store: store, fileURL: nil)
let unscheduled = task("Sort the receipts")
store.setDueDate(todayStart, for: unscheduled)
let undatedBefore = AgentTaskState(unscheduled)
store.setDueDate(nil, for: unscheduled)
wordsLog.record(.moved, taskID: unscheduled.id, title: unscheduled.text, agent: "Claude", before: undatedBefore,
                after: AgentTaskState(unscheduled))
let undated = NXAgentWords.when(wordsLog.change(for: unscheduled.id)!, task: unscheduled, now: .now)
check(undated.before != nil && undated.after == nil, "a move to no day strikes the old day and names no new one")
check(NXAgentWords.label(nil, now: .now) == nil && NXAgentWords.label(.someday, now: .now) == "Someday",
      "no day says nothing; Someday says Someday")
check(NextInboxScreen.countText(3) == "3 to file" && NextInboxScreen.countText(0, meetings: 1) == "1 to file"
      && NextInboxScreen.countText(1, meetings: 2) == "3 to file" && NextInboxScreen.countText(0) == nil,
      "the Inbox counts meetings and captures, hiding the count when clear")
check(NXAgentBanner.ago(Date.now.addingTimeInterval(-125), now: .now) == "2 min ago"
      && NXAgentBanner.ago(Date.now, now: .now) == "just now", "and when it happened")
check(log.undo(log.change(for: flights.id)!.id) && flights.dueDate == todayStart, "Undo this puts the day back")
check(log.review?.summary == "Claude added 1 task", "and the banner's count goes down")
log.keep()
check(log.review == nil && store.block(id: added.id) != nil, "Keep ends the review and keeps what was added")

// MARK: - All done (PhoneAllDone on the Mac)

check(NXTodayModel(progress: (done: 7, total: 7)).isAllDone && !NXTodayModel(progress: (done: 6, total: 7)).isAllDone
      && !NXTodayModel(progress: (done: 0, total: 0)).isAllDone,
      "Today is all done once every task it holds is, and not with none")
check(NXTodayAllDone.tomorrowLine(4) == "Tomorrow has 4 tasks." && NXTodayAllDone.tomorrowLine(1) == "Tomorrow has 1 task."
      && NXTodayAllDone.tomorrowLine(0) == nil, "it says what tomorrow holds, and nothing when it holds nothing")

// MARK: - Suggested steps

let offer = NXStepOffer()
offer.assumesAvailable = true
var asked: [String] = []
offer.suggest = { title, _ in
    asked.append(title)
    try? await Task.sleep(for: .milliseconds(80))
    return ["Book flights", "Find a place in Neubau", "Pack"]
}
let trip = task("Vienna trip")
check(offer.offersSteps(for: trip) && !offer.offersSteps(for: trip, now: trip.createdAt.addingTimeInterval(600)),
      "only a project less than ten minutes old gets an automatic offer")
check(!offer.offersSteps(for: task("Buy milk")), "a simple task opens without suggestions")
offer.ask(.task(trip.id), title: "Vienna tr", after: 0.05)
offer.ask(.task(trip.id), title: "Vienna trip", after: 0.05)
check(eventually(offer.shows(.task(trip.id)) && offer.steps.map(\.text) == ["Book flights", "Find a place in Neubau", "Pack"]),
      "the steps arrive for the task")
check(asked == ["Vienna trip"], "typing on asks again, and the half-typed title is never asked")
var keptSteps: [String] = []
offer.keep(offer.steps[0].id) { keptSteps.append($0) }
check(keptSteps == ["Book flights"] && offer.steps[0].kept, "✓ adds the step and turns its ring solid")
offer.settle(offer.steps[0].id)
check(offer.steps.count == 2, "then it leaves the offer, a task of its own")
offer.dismiss(offer.steps[0].id)
check(offer.steps.map(\.text) == ["Pack"], "× takes a step away")
offer.keepAll { keptSteps.append($0) }
check(keptSteps == ["Book flights", "Pack"] && !offer.shows(.task(trip.id)), "Keep all adds the rest and ends the offer")
offer.ask(.task(trip.id), title: "Vienna trip", after: 0.05)
guard eventually(!offer.steps.isEmpty) else { fatalError("No second offer to dismiss") }
offer.dismissAll()
offer.ask(.task(trip.id), title: "Vienna trip", after: 0.05)
spin(0.3)
check(!offer.shows(.task(trip.id)), "Dismiss doesn't offer the same title again")
check(!offer.offersSteps(for: trip), "a settled task does not ask automatically again")
offer.requestSteps(for: trip)
check(eventually(offer.shows(.task(trip.id)) && !offer.steps.isEmpty), "asking explicitly works after dismissal")
offer.dismissAll()
offer.ask(.list(home.id), title: "Garden", after: 0.05)
offer.cancel(.list(home.id))
spin(0.3)
check(!offer.shows(.list(home.id)) && !asked.contains("Garden"), "leaving stops the request before the model is asked")
offer.assumesAvailable = false
if !StepSuggester.isAvailable() {
    offer.ask(.task(trip.id), title: "Plan the move", after: 0.05)
    spin(0.2)
    check(!offer.shows(.task(trip.id)), "without Apple Intelligence nothing is offered")
}
workbench.addSuggestedStep("Book flights", to: .task(trip.id))
check(store.children(of: trip.id, listID: home.id).map(\.text) == ["Book flights"], "a kept step becomes the task's step")
workbench.addSuggestedStep("Water the herbs", to: .list(home.id))
check(store.children(of: nil, listID: home.id).last?.text == "Water the herbs", "and a list's, a task at its end")

// MARK: - Meeting notes

let meetingStart = Date.now.addingTimeInterval(-3600)
let friday = Calendar.current.date(byAdding: .day, value: 6, to: todayStart)!
let heard = MeetingNotes(title: "Product guild sync", summary: "Two groups try the workshop in March.",
                         actionItems: [.init(title: "Draft the workshop proposal", day: friday),
                                       .init(title: "Move reviews to alternate Tuesdays", day: nil)],
                         transcript: "One. Two. Three. Four. Five. Six.", startedAt: meetingStart, duration: 32 * 60, usedIntelligence: true)
let meetingDoc = store.createMeeting(from: heard, deviceID: "this-mac", yourNotes: "Keep to five measures.")!
check(meetingDoc.waitsInInbox && meetingDoc.title == "Product guild sync" && meetingDoc.summary == heard.summary,
      "the notes are a document named for the meeting, waiting in the Inbox, its summary the document's")
check(meetingDoc.meeting?.eyebrow(thisDevice: "this-mac", waitsInInbox: true) == "Meeting · 32 min · recorded on this Mac · in Inbox",
      "its eyebrow, as MacMeeting's")
let items = store.meetingActionItems(of: meetingDoc)
check(items.map(\.text) == ["Draft the workshop proposal", "Move reviews to alternate Tuesdays"], "each action item a task, in order")
check(items[0].dueDate == friday && items[1].dueDate == nil, "on the day said for it")
check(items.allSatisfy { TaskSource.decode($0.sourceData)?.kind == .meeting && TaskSource.decode($0.sourceData)?.title == "Product guild sync" },
      "and each comes from the meeting")
check(store.meetingNotesBlocks(of: meetingDoc).map(\.text) == ["Keep to five measures."], "your notes under their heading")
let transcriptHeading = store.children(of: nil, listID: meetingDoc.id).first { $0.text == Store.meetingTranscriptHeading }
check(transcriptHeading?.isCollapsed == true && store.meetingTranscript(of: meetingDoc).map(\.text) == ["One. Two. Three. Four.", "Five. Six."],
      "the transcript in paragraphs under a folded Transcript")
check(store.meetingsWaitingInInbox().map(\.id) == [meetingDoc.id], "the Inbox has it to file")
check(Store.transcriptParagraphs("  ") == [], "no transcript, no paragraphs")
check(NXMeetingSession.eventUnderWay([
    FixedBusyTime(id: "a", title: "Standup", start: Date.now.addingTimeInterval(-3600), end: Date.now.addingTimeInterval(-1800)),
    FixedBusyTime(id: "b", title: "Product guild sync", start: Date.now.addingTimeInterval(-600), end: Date.now.addingTimeInterval(1200)),
    FixedBusyTime(id: "c", title: "Busy", start: Date.now.addingTimeInterval(-300), end: Date.now.addingTimeInterval(600), isBusyOnly: true),
], at: .now)?.title == "Product guild sync", "a recording is named after the meeting under way, not busy time")
let markdown = try MarkdownExporter.markdown(for: meetingDoc, store: store)
check(markdown.contains("Meeting · ") && markdown.contains("in Inbox") && markdown.contains("## Summary"), "the export says it's a meeting's notes")
check(store.fileMeeting(meetingDoc, under: home) && !meetingDoc.waitsInInbox && meetingDoc.parentListID == home.id,
      "filing puts it under a list and out of the Inbox")
check(store.meetingsWaitingInInbox().isEmpty && !store.fileMeeting(meetingDoc, under: nil), "and it's filed once")
let second = store.createMeeting(from: heard, deviceID: nil)!
check(second.meeting?.eyebrow(thisDevice: "this-mac", waitsInInbox: true).contains("recorded on another Mac") == true,
      "notes from another Mac say so")
check(store.fileMeeting(second, under: nil) && second.isPinned && second.sectionID != nil, "or as a list of its own in the sidebar")

// MARK: - ⌘K's Record meeting

let named = NXCommandPanel.sections(hits: [], query: "record", picksList: false, state: NXCommandState(), lists: [], currentListIDs: [])
check(named.map(\.title) == ["Commands"] && named.first?.items == [.command(.recordMeeting)], "⌘K finds Record meeting by name")
var recording = NXCommandState()
recording.recordsMeeting = true
check(NXAppCommand.recordMeeting.title(recording) == "Stop recording meeting"
      && NXAppCommand.recordMeeting.menuTitle(recording) == "Stop Recording Meeting", "while one records, it stops it")

// MARK: - Overlaps

typealias DayItem = CalendarFreeTime.DayItem

/// The first way a day's layout breaks its promises, or nil: (a) no two
/// items drawn over each other; (b) each item drawn once or in one pill, at
/// most 18pt above it, and no pill empty; (c) the work going on drawn; (d) a
/// meeting hidden only when there are columns in view and each has the work
/// or a meeting at its time; (e) columns at least 40pt where the day has
/// room for one and a pill; (f) nothing at a negative x or width, nor
/// outside the day; (g) no pill over another, (h) nor over an item.
func dayViolation(_ items: [DayItem], width: CGFloat) -> String? {
    let layout = CalendarFreeTime.day(items, width: width)
    let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let inner = max(0, width - 6)
    let tiny = 0.000_1
    // What shows: the frame less the 1pt it's inset at its top and bottom.
    func shows(_ x: CGFloat, _ w: CGFloat, _ top: Double, _ h: Double) -> CGRect {
        CGRect(x: x, y: top + 1, width: w, height: max(0, h - 2))
    }
    func meet(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX - tiny && b.minX < a.maxX - tiny && a.minY < b.maxY - tiny && b.minY < a.maxY - tiny
    }
    let drawn = layout.frames.map { (id: $0.key, frame: $0.value, rect: shows($0.value.x, $0.value.width, byID[$0.key]!.top, byID[$0.key]!.height)) }
    let pills = layout.overflows.map { shows($0.x, $0.width, $0.top, $0.height) }
    for i in drawn.indices {
        for j in drawn.indices where j > i && meet(drawn[i].rect, drawn[j].rect) { return "(a) \(drawn[i].id) over \(drawn[j].id)" }
    }
    var listed: [String: Int] = [:]
    for pill in layout.overflows where pill.hidden.isEmpty { return "(b) an empty pill at \(pill.top)" }
    for pill in layout.overflows {
        for id in pill.hidden {
            listed[id, default: 0] += 1
            guard let item = byID[id], pill.top >= item.top - 18 - tiny, pill.top <= item.top + tiny else { return "(b) pill for \(id)" }
        }
    }
    for item in items where (layout.frames[item.id] == nil ? 0 : 1) + listed[item.id, default: 0] != 1 { return "(b) \(item.id)" }
    for item in items where item.tier == 0 && layout.frames[item.id] == nil { return "(c) \(item.id)" }
    for meeting in items where meeting.tier == 1 && layout.frames[meeting.id] == nil {
        guard let visible = layout.visible[meeting.id], visible > 0 else { return "(d) \(meeting.id) hidden with no column in view" }
        for column in 0..<visible where !items.contains(where: {
            layout.columns[$0.id] == column && $0.tier <= 1 && $0.overlaps(meeting)
        }) { return "(d) \(meeting.id) hidden beside column \(column), which has no work or meeting then" }
    }
    let roomy = inner >= CalendarFreeTime.minimumColumn + CalendarFreeTime.columnGap + CalendarFreeTime.narrowestPillStrip
    for item in drawn where roomy && item.frame.width < CalendarFreeTime.minimumColumn - tiny { return "(e) \(item.id)" }
    let right = max(3, width - 3) + tiny
    for item in drawn where item.frame.x < 0 || item.frame.width < 0 || item.frame.x + item.frame.width > right { return "(f) \(item.id)" }
    for pill in layout.overflows where pill.x < 0 || pill.width < 0 || pill.height < 0 || pill.x + pill.width > right { return "(f) pill" }
    for i in pills.indices {
        for j in pills.indices where j > i && meet(pills[i], pills[j]) { return "(g) pills \(i) and \(j)" }
        for item in drawn where meet(pills[i], item.rect) { return "(h) pill over \(item.id)" }
    }
    return nil
}

/// SplitMix64, so every run draws the same days.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A day as the Calendar draws one, at 64pt an hour over 15 hours: items
/// bunched at a few times and scattered, meetings at least 16pt tall and
/// blocks 18pt, some with no length, some running past midnight, some
/// recorded work keeping its whole box, at most one piece of work going on.
func randomDay(_ random: inout SeededRandom) -> [DayItem] {
    let dayHeight = 15.0 * 64
    let count = Int.random(in: 0..<100, using: &random) < 3 ? Int.random(in: 100...300, using: &random)
        : Int.random(in: 0...14, using: &random)
    let anchors = (0..<4).map { _ in (Double.random(in: 0...dayHeight, using: &random) * 4).rounded() / 4 }
    var working = false
    return (0..<count).map { index in
        let start = Int.random(in: 0..<10, using: &random) < 6
            ? anchors.randomElement(using: &random)! + Double(Int.random(in: 0...3, using: &random)) * Double.random(in: 0...9, using: &random)
            : (Double.random(in: 0...dayHeight, using: &random) * 4).rounded() / 4
        let length: Double
        switch Int.random(in: 0..<10, using: &random) {
        case 0: length = 0
        case 1: length = Double.random(in: 0.5...14, using: &random)
        case 2: length = dayHeight * 1.6 - start
        default: length = Double.random(in: 8...260, using: &random)
        }
        let meeting = Bool.random(using: &random)
        let keepsBox = !meeting && Int.random(in: 0..<6, using: &random) == 0
        var tier = meeting ? 1 : 2
        if !meeting, !working, Int.random(in: 0..<6, using: &random) == 0 {
            tier = 0
            working = true
        }
        let focused = !meeting && tier == 2 && Int.random(in: 0..<10, using: &random) == 0
        return DayItem(id: "i\(index)", top: start + 1, height: max(meeting ? 16 : 18, length - 2),
                       end: keepsBox ? nil : start + length + 1, tier: tier, focused: focused)
    }
}

var random = SeededRandom(state: 2030)
var layoutsTried = 0
var firstViolation: String?
for _ in 0..<2000 where firstViolation == nil {
    let items = randomDay(&random)
    for width: CGFloat in [0, 40, 64, 72, 88, 108, 130, 140] {
        layoutsTried += 1
        if let violation = dayViolation(items, width: width) {
            firstViolation = "width \(width), \(items.count) items: \(violation)"
            break
        }
    }
}
check(firstViolation == nil && layoutsTried == 16_000,
      "2,000 random days at eight widths keep every promise\(firstViolation.map { " — broke: \($0)" } ?? "")")

// Two at once in a narrow day share it evenly.
let together = CalendarFreeTime.day([DayItem(id: "a", top: 64, height: 64), DayItem(id: "b", top: 64, height: 32)], width: 108)
check(together.frames["a"].map { ($0.x, $0.width, $0.shared) == (3, 50, true) } == true
      && together.frames["b"].map { ($0.x, $0.width) == (55, 50) } == true && together.overflows.isEmpty
      && together.frames["a"]!.reading == 0 && together.frames["b"]!.reading == 1,
      "two at once share the day's width evenly, side by side, read left to right")
// Four at once where two columns and a pill fit: the work, then a meeting; the rest at their time.
let crowd = [DayItem(id: "meeting", top: 64, height: 32, tier: 1), DayItem(id: "task", top: 64, height: 32),
             DayItem(id: "working", top: 64, height: 32, tier: 0), DayItem(id: "second", top: 64, height: 32, tier: 1)]
let four = CalendarFreeTime.day(crowd, width: 130)
check(Set(four.frames.keys) == ["working", "meeting"] && four.overflows.map(\.hidden) == [["second", "task"]],
      "past what fits, the work and a meeting stay, and the rest are a +N")
let pill = four.overflows[0]
check(pill.x >= 3 && pill.x + pill.width <= 127 && pill.top == 64 && pill.height == Double(CalendarFreeTime.pillHeight)
      && pill.layer >= crowd.count, "the +N is a pill on the right at their time, over every item")
let wide = CalendarFreeTime.day((0..<3).map { DayItem(id: "\($0)", top: 64, height: 32) }, width: 260)
check(wide.frames.count == 3 && wide.overflows.isEmpty && Set(wide.frames.values.map(\.width)).count == 1,
      "with room, three sit side by side in equal lanes")
// An hour's meeting beside four back-to-back quarter hours: two columns, no pill.
let quarters = CalendarFreeTime.day([DayItem(id: "hour", top: 1, height: 62, end: 65, tier: 1)]
                                    + (0..<4).map { DayItem(id: "q\($0)", top: 1 + 16 * Double($0), height: 18, end: 17 + 16 * Double($0)) },
                                    width: 108)
check(quarters.overflows.isEmpty && quarters.frames["hour"]?.x == 3
      && (0..<4).allSatisfy { quarters.frames["q\($0)"].map { $0.x == 55 && $0.width == 50 } == true },
      "back-to-back quarter hours beside an hour's meeting take turns in one column, none in a +N")
// A meeting from 10:00 to 14:00, two quarter-hour tasks at 10:00, and a meeting at 13:30.
let longDay = { (late: Int) in
    [DayItem(id: "B", top: 65, height: 254, end: 321, tier: 1), DayItem(id: "A", top: 65, height: 18, end: 81),
     DayItem(id: "C", top: 65, height: 18, end: 81), DayItem(id: "M", top: 289, height: 30, end: 321, tier: late)]
}
let laterMeeting = CalendarFreeTime.day(longDay(1), width: 108)
check(laterMeeting.overflows.map(\.hidden) == [["A", "C"], ["M"]] && laterMeeting.overflows.map(\.top) == [65, 289]
      && dayViolation(longDay(1), width: 108) == nil,
      "a later meeting past the columns is a pill at its own time, never in one hours earlier")
check(CalendarFreeTime.day(longDay(0), width: 108).frames["M"] != nil, "work going on that starts later is drawn")
let atOnce = CalendarFreeTime.day([DayItem(id: "z1", top: 50, height: 18, end: 50),
                                   DayItem(id: "z2", top: 50, height: 18, end: 50)],
                                  width: 108)
check(Set(atOnce.frames.values.map(\.x)).count == 2, "two items with no length at one time each get a visible column")
// The re-check's cases: work in a column another takes again, a crowd in a 40pt day, the
// work beside the keyboard's task and meetings, and a hidden column long after.
let reusedWork = [DayItem(id: "X", top: 0, height: 200, tier: 1), DayItem(id: "Y", top: 0, height: 20),
                  DayItem(id: "R", top: 50, height: 70, tier: 0), DayItem(id: "Z", top: 50, height: 70)]
check(CalendarFreeTime.day(reusedWork, width: 108).frames["R"] != nil && dayViolation(reusedWork, width: 108) == nil,
      "work going on is drawn, and nothing covers it")
let staircase = (0..<12).map { DayItem(id: "s\($0)", top: Double($0) * 20, height: 300) }
check(dayViolation(staircase, width: 40) == nil && dayViolation(staircase, width: 72) == nil,
      "a staircase of long items in a narrow day: each drawn or in a pill at its time")
let tie = [DayItem(id: "focused", top: 64, height: 64, focused: true), DayItem(id: "work", top: 64, height: 64, tier: 0),
           DayItem(id: "m1", top: 64, height: 64, tier: 1), DayItem(id: "m2", top: 64, height: 64, tier: 1)]
check(CalendarFreeTime.day(tie, width: 72).frames.keys.contains("work") && CalendarFreeTime.day(tie, width: 108).frames.keys.contains("work"),
      "the task with the keyboard never pushes the work into a +N")
let longAfter = [DayItem(id: "A", top: 0, height: 400, tier: 1), DayItem(id: "B", top: 0, height: 30, tier: 1),
                 DayItem(id: "C", top: 0, height: 400), DayItem(id: "L", top: 300, height: 30)]
let longAfterDay = CalendarFreeTime.day(longAfter, width: 108)
check((longAfterDay.frames["L"] != nil || longAfterDay.overflows.contains { $0.hidden.contains("L") && $0.top == 300 })
      && dayViolation(longAfter, width: 108) == nil, "an item long after is drawn, or a pill at its own time")
let activityWidths: [CGFloat] = [640 - NXShellMetrics.sidebarColumn - NXShellMetrics.inset - 2 * NXShellMetrics.pageSide,
                                 318, 334, 370, 420, 580, 860]
for width in activityWidths {
    let grid = NXHeat.Grid(width: width, weeks: 12)
    check(grid.labels + grid.labelGap + 12 * grid.cell + 11 * grid.gap <= width + 0.01,
          "Activity keeps the current week in the viewport at width \(width)")
    check(grid.cell + grid.gap >= 21 && grid.cell <= 40, "Activity preserves the space for each day")
}
let laptopCalendar = NXCalendarLayout(width: 990 - NXShellMetrics.sidebarColumn, inspecting: false)
check(!laptopCalendar.docked && laptopCalendar.canExpand && laptopCalendar.split,
      "At 990 points the calendar keeps planning below the header, inside the page")
let dayCalendar = NXCalendarLayout(width: 1280 - NXShellMetrics.sidebarColumn, inspecting: false, display: .day)
check(dayCalendar.docked && !dayCalendar.canExpand && dayCalendar.content >= 500,
      "A single day leaves room for the planning list on a laptop")
let pastDay = NXCalendarLayout(width: 1280 - NXShellMetrics.sidebarColumn, inspecting: false, display: .day, canPlan: false)
check(!pastDay.docked && !pastDay.canExpand && pastDay.content > dayCalendar.content,
      "Reading a past day leaves the full width for its hours")
let inspectedDay = NXCalendarLayout(width: 1280 - NXShellMetrics.sidebarColumn, inspecting: true, display: .day)
check(!inspectedDay.docked && !inspectedDay.canExpand, "The inspector makes room by closing the planning list")
let desktopCalendar = NXCalendarLayout(width: 1480 - NXShellMetrics.sidebarColumn, inspecting: false)
check(desktopCalendar.docked && !desktopCalendar.canExpand, "A wide week keeps its planning column")
check(NXCalendarLayout.gridWidth <= laptopCalendar.content && NXCalendarLayout.gridWidth <= desktopCalendar.content,
      "A complete week of equal, readable days fits on laptop and desktop")
let detailCalendar = NXCalendarLayout(width: 360, inspecting: true)
check(!detailCalendar.docked && !detailCalendar.canExpand && detailCalendar.content < NXCalendarLayout.gridWidth,
      "Beside details, only the week grid needs to scroll sideways")
check(NXCal.moreHeight(rows: 3) == 110 && NXCal.moreHeight(rows: 40) == 334, "the +N list fits its rows, and scrolls past ten")
// Selecting never moves what's in view: J/K over four staggered tasks walks all four, each where it was.
let walk = [("A", 0.0, 15.0), ("B", 10, 25), ("C", 20, 35), ("X", 30, 40)]
let walked = (["-"] + walk.map(\.0)).map { focus in
    CalendarFreeTime.day(walk.map { DayItem(id: $0.0, top: $0.1, height: 18, end: $0.2, focused: $0.0 == focus) }, width: 108)
}
check(walked.allSatisfy { $0.frames == walked[0].frames && $0.frames.count == 4 && $0.overflows.isEmpty },
      "J/K over four staggered tasks walks all four, nothing hidden and nothing moving")
let clicked = [DayItem(id: "meeting", top: 0, height: 64, tier: 1), DayItem(id: "task", top: 0, height: 64)]
check(CalendarFreeTime.day(clicked.map { DayItem(id: $0.id, top: $0.top, height: $0.height, tier: $0.tier, focused: $0.id == "task") },
                           width: 108).frames == CalendarFreeTime.day(clicked, width: 108).frames,
      "clicking a block in the second column leaves it under the pointer")
// A focused task that would be hidden trades places with a task alone, never a meeting.
let crowdedTasks = [DayItem(id: "m", top: 0, height: 64, tier: 1), DayItem(id: "t1", top: 0, height: 64),
                    DayItem(id: "t2", top: 0, height: 64, focused: true), DayItem(id: "t3", top: 0, height: 64)]
let promoted = CalendarFreeTime.day(crowdedTasks, width: 130)
check(promoted.frames["t2"] != nil && promoted.frames["m"] != nil && promoted.overflows.map(\.hidden) == [["t1", "t3"]]
      && dayViolation(crowdedTasks, width: 130) == nil, "a hidden focused task comes into view in a task's place")
let behindMeetings = [DayItem(id: "m1", top: 0, height: 64, tier: 1), DayItem(id: "m2", top: 0, height: 64, tier: 1),
                      DayItem(id: "t", top: 0, height: 64, focused: true)]
check(CalendarFreeTime.day(behindMeetings, width: 108).frames["m1"] != nil && dayViolation(behindMeetings, width: 108) == nil,
      "but not in a meeting's")
// Overflowing, the columns that fit beside the strip all show, at the compact padding.
let narrowWeekMeetings = CalendarFreeTime.day([DayItem(id: "review", top: 0, height: 60, tier: 1),
                                                DayItem(id: "design", top: 15, height: 30, tier: 1)],
                                               width: 104, minimumColumn: 56)
check(narrowWeekMeetings.frames["review"].map { $0.width >= 56 } == true && narrowWeekMeetings.overflows.first?.hidden == ["design"],
      "Two meetings in a narrow week keep a readable title and a count at the hidden meeting's start")
let scheduleCrowd = CalendarFreeTime.day(crowd, width: 320 - 44, minimumColumn: NXCal.scheduleMinimum)
check(Set(scheduleCrowd.frames.keys) == ["working", "meeting"]
      && scheduleCrowd.frames.values.allSatisfy { $0.width >= NXCal.scheduleMinimum }
      && scheduleCrowd.overflows.map(\.hidden) == [["second", "task"]],
      "Today keeps a readable task and meeting with one count for every other appointment at that time")
let atWidth120 = CalendarFreeTime.day((0..<4).map { DayItem(id: "w\($0)", top: 0, height: 64) }, width: 120)
check(atWidth120.frames.count == 2 && atWidth120.frames.values.allSatisfy { $0.width >= CalendarFreeTime.minimumColumn && $0.shared },
      "at 120pt, two 40pt columns and the strip")
// Bringing the focused task into view empties the hidden column: no pill, and the columns take the strip back.
let released = CalendarFreeTime.day([DayItem(id: "W", top: 80, height: 20, tier: 0), DayItem(id: "M", top: 65, height: 35, tier: 1),
                                     DayItem(id: "b", top: 25, height: 40), DayItem(id: "focus", top: 55, height: 25, focused: true)],
                                    width: 120)
check(released.overflows.isEmpty && released.frames.count == 4
      && released.frames.values.allSatisfy { $0.width > CalendarFreeTime.minimumColumn + 10 },
      "a focused task brought into view with nothing left hidden gives the strip back: \(released.frames.mapValues(\.width))")
let oneAndPill = CalendarFreeTime.day((0..<3).map { DayItem(id: "o\($0)", top: 0, height: 64) }, width: 72)
check(oneAndPill.frames.count == 1 && oneAndPill.frames.values.allSatisfy(\.shared), "one column beside a pill is compact too")
let blockAt = { (id: String, task: UUID, minute: Int) in
    PlannedBlock(id: id, taskID: task, occurrenceID: UUID(), start: todayStart.addingTimeInterval(Double(minute) * 60),
                 end: todayStart.addingTimeInterval(Double(minute + 30) * 60), isPinned: false, placementID: UUID())
}
let shownTask = UUID(), pilledTask = UUID()
check(NextCalendarScreen.blockRows([blockAt("shown", shownTask, 600), blockAt("pilled", pilledTask, 600)], from: todayStart,
                                   to: todayStart.addingTimeInterval(86_400), pilled: ["pilled"]) == [shownTask],
      "J/K passes by a block in a +N pill")
let pointTask = Block(kind: .task, text: "Call before lunch")
let timeMarker = NXCalendarTime(task: pointTask, time: todayStart.addingTimeInterval(9 * 3600))
check(NextCalendarScreen.blockRows([blockAt("shown", shownTask, 600)], from: todayStart,
                                   to: todayStart.addingTimeInterval(86_400), pilled: [], timed: [timeMarker]) == [pointTask.id, shownTask],
      "A task with a time participates in keyboard navigation before a later slot")
check(NextCalendarScreen.blockRows([], from: todayStart, to: todayStart.addingTimeInterval(86_400),
                                   pilled: [timeMarker.id], timed: [timeMarker]).isEmpty,
      "A hidden time marker is reached through the overlap count")
let agendaMeetingTomorrow = FixedBusyTime(id: "future", title: "Design review", start: todayStart.addingTimeInterval(38 * 3600),
                                 end: todayStart.addingTimeInterval(39 * 3600))
check(NXMeetingDetails.when(agendaMeetingTomorrow, now: todayStart) == NXFormat.dayLabel(agendaMeetingTomorrow.start, now: todayStart),
      "Calendar details use a date for a future meeting outside today")
check(NXCal.wraps("Draft Q3 OKRs", in: 60) && !NXCal.wraps("Design sync", in: 30) && NXCal.wraps("Design sync", in: .infinity),
      "a title wraps between words, and keeps to one line rather than breaking a word its column can't hold")
check(CalendarFreeTime.titleLines(height: 60, padding: 6, line: 15) == 3 && CalendarFreeTime.titleLines(height: 20, padding: 6, line: 15) == 1,
      "a block's title takes the lines its height holds")
check(CalendarFreeTime.workingHours(AvailabilityProfile(weekly: [2: [AvailabilityWindow(startMinute: 9 * 60, endMinute: 1440)]])) == "09:00–24:00",
      "the end of the day is 24:00")

// MARK: - Waiting meetings stay out of the lists

let waitingNotes = store.createMeeting(from: heard, deviceID: nil)!
check(!store.allLists().contains { $0.id == waitingNotes.id } && store.allLists(includeWaitingMeetings: true).contains { $0.id == waitingNotes.id },
      "meetings' notes waiting in the Inbox aren't lists, unless asked for")
check(!workbench.newTaskDraft.captureLists.contains { $0.id == waitingNotes.id }, "so the new-task row's @ and voice's lists don't offer them")
check(store.meetingsWaitingInInbox().contains { $0.id == waitingNotes.id }, "while the Inbox has them")

// MARK: - Spotlight

/// Core Spotlight's stand-in: answers on a background queue, as the real
/// index does, so a flush that waited on the main actor would stall.
nonisolated final class RecordedIndex: SpotlightIndexing, @unchecked Sendable {
    private let lock = NSLock()
    private var state = (domainDeletes: 0, deleted: [String](), indexed: [String]())
    var domainDeletes: Int { lock.withLock { state.domainDeletes } }
    var deleted: [String] { lock.withLock { state.deleted } }
    var indexed: [String] { lock.withLock { state.indexed } }

    private func later(_ change: @escaping @Sendable (RecordedIndex) -> Void, _ done: @escaping @Sendable () -> Void) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) {
            change(self)
            done()
        }
    }

    func deleteDomain(_ domain: String, done: @escaping @Sendable () -> Void) {
        later({ index in index.lock.withLock { index.state.domainDeletes += 1; index.state.indexed = [] } }, done)
    }

    func delete(_ ids: [String], done: @escaping @Sendable () -> Void) {
        later({ index in index.lock.withLock { index.state.deleted += ids; index.state.indexed.removeAll { ids.contains($0) } } }, done)
    }

    func index(_ entries: [SpotlightEntry], domain: String, done: @escaping @Sendable () -> Void) {
        let ids = entries.map(\.id.uuidString)
        later({ index in index.lock.withLock { index.state.indexed += ids.filter { !index.state.indexed.contains($0) } } }, done)
    }
}
let spotlightSettings = AppSettings(defaults: defaults)
spotlightSettings.indexesTasksInSpotlight = true
let recorded = RecordedIndex()
let spotlight = SpotlightIndex(store: store, settings: spotlightSettings, index: recorded)
let findable = task("Water the herbs on the balcony")
// Quitting just after launch: the first rebuild, flushed, lands without stalling.
spotlight.refreshSoon(after: 30)
check(spotlight.flush() && !spotlight.isPending,
      "a flush as Openlist quits lands the first launch's rebuild at once, with nothing left pending")
check(recorded.domainDeletes == 1 && recorded.indexed.contains(findable.id.uuidString), "a launch's first refresh rebuilds the domain")
check(!recorded.indexed.contains(first.id.uuidString), "done tasks aren't indexed")
check(!recorded.indexed.contains(shelvedTask.id.uuidString), "nor those in an archived list")
check(!store.meetingActionItems(of: waitingNotes).contains { recorded.indexed.contains($0.id.uuidString) },
      "nor a waiting meeting's action items")
check(SpotlightIndex.entries([findable], lists: [home.id: "Home"]) == [SpotlightIndex.Entry(id: findable.id, title: findable.text, list: "Home", note: "")],
      "each with its title and list")
store.toggleCompletion(findable)
store.save()
spotlight.refresh()
spotlight.flush()
check(recorded.deleted.contains(findable.id.uuidString) && !recorded.indexed.contains(findable.id.uuidString),
      "a task done since leaves the index, waited for before a quit goes on")
// Two refreshes in quick succession: the newer one wins, the older never lands over it.
let briefly = task("Here a moment")
spotlight.refresh()
_ = store.trashBlocks([briefly])
spotlight.refresh()
spotlight.flush()
check(!recorded.indexed.contains(briefly.id.uuidString), "a refresh overtaken by a newer one doesn't put back what the newer one took away")
let relaunched = SpotlightIndex(store: store, settings: spotlightSettings, index: recorded)
relaunched.refresh()
relaunched.flush()
check(recorded.domainDeletes == 2, "the next launch reconciles by rebuilding, whatever changed while Openlist was closed")
spotlightSettings.indexesTasksInSpotlight = false
relaunched.refresh()
relaunched.refresh()
relaunched.flush()
check(recorded.domainDeletes == 3 && recorded.indexed.isEmpty, "turned off, the domain is emptied, once")
let following = SpotlightIndex(store: store, settings: spotlightSettings, index: recorded)
following.start()
check(eventually(!following.isPending), "a launch brings the index up to date at once")
store.readAgain()
check(eventually(following.isPending), "and so does a change from iCloud, with nothing saved here")

// MARK: - Widgets leave waiting meetings out

let beforeMeeting = WidgetSnapshotPublisher(store: store).buildSnapshot()
let dueToday = MeetingNotes(title: "Ops sync", summary: "", actionItems: [.init(title: "Send the ops notes today", day: .now)],
                            transcript: "Send the ops notes today.", startedAt: .now, duration: 600, usedIntelligence: true)
let opsNotes = store.createMeeting(from: dueToday, deviceID: nil)!
let withMeeting = WidgetSnapshotPublisher(store: store).buildSnapshot()
check(!withMeeting.todayItems.contains { $0.title == "Send the ops notes today" } && withMeeting.dueTodayCount == beforeMeeting.dueTodayCount
      && withMeeting.totalOpenCount == beforeMeeting.totalOpenCount && !withMeeting.lists.contains { $0.title == "Ops sync" },
      "a waiting meeting's action items stay out of the widgets until it's filed")
_ = store.fileMeeting(opsNotes, under: home)
check(WidgetSnapshotPublisher(store: store).buildSnapshot().todayItems.contains { $0.title == "Send the ops notes today" },
      "and come in once it is")

// MARK: - Meeting notes kept

let notesDoc = store.createMeeting(from: heard, deviceID: nil, yourNotes: "First thoughts")!
for line in store.meetingNotesBlocks(of: notesDoc) { store.context.delete(line) }
store.save()
check(store.setMeetingNotes("Written after the line went", of: notesDoc)
      && store.meetingNotesBlocks(of: notesDoc).map(\.text) == ["Written after the line went"],
      "notes written after their line was deleted go into a new one under Your notes")
let headingGone = store.children(of: nil, listID: notesDoc.id).first { $0.text == Store.meetingNotesHeading }!
for line in store.meetingNotesBlocks(of: notesDoc) { store.context.delete(line) }
store.context.delete(headingGone)
store.save()
check(store.setMeetingNotes("And again", of: notesDoc) && store.meetingNotesBlocks(of: notesDoc).map(\.text) == ["And again"]
      && store.meetingTranscript(of: notesDoc).count == 2, "and under a new heading before the transcript when that went too")
check(!store.setMeetingNotes("And again", of: notesDoc), "the same notes change nothing")
let session = workbench.meeting
session.saveNotes = { _ in nil }
session.save(heard)
check(session.unsaved == heard && session.phase == .failed("The meeting's notes could not be saved."),
      "notes that couldn't be saved are kept, for Retry")
session.saveNotes = nil
session.retrySave()
check(session.unsaved == nil && session.phase == .idle && store.meetingsWaitingInInbox().filter { $0.title == heard.title }.count >= 2,
      "Retry saves them")
session.saveNotes = { _ in nil }
session.save(heard)
var recordingNamed: String?? = .none
session.startRecorder = { recordingNamed = .some($0) }
session.start()
check(session.unsaved == nil && session.phase == .starting && recordingNamed != nil,
      "a new recording lets go of the last one's unsaved notes")
session.saveNotes = nil
session.stopForQuit()

// MARK: - A kept step's beat

let beat = NXStepOffer()
beat.assumesAvailable = true
beat.suggest = { _, _ in ["Book flights", "Pack"] }
let vienna = task("Plan the Vienna trip")
beat.ask(.task(vienna.id), title: "Plan the Vienna trip", after: 0)
spin(0.2)
beat.keep(beat.steps[0].id) { _ in }
check(beat.shows(.task(vienna.id)) && beat.steps.first?.kept == true, "a kept step stays while its ring goes solid")
beat.dismissAll()
check(beat.shows(.task(vienna.id)) && beat.steps.map(\.text) == ["Book flights"], "Dismiss doesn't cut its beat short")
beat.dismiss(beat.steps[0].id)
check(beat.shows(.task(vienna.id)) && beat.steps.count == 1, "nor does × on the kept step")
beat.settle(beat.steps[0].id)
check(!beat.shows(.task(vienna.id)), "then it settles and the offer ends")

// MARK: - The date panel's typed phrase

func enterDatePhrase(_ text: String, on task: Block) -> Bool {
    workbench.openDatePanel([task.id], anchor: NXDatePanelAnchor.row(task.id))
    guard let request = workbench.datePanel else { return false }
    guard let input = NXDatePhrase(text, request: request, now: .now, calendar: .current) else {
        workbench.closeDatePanel()
        return false
    }
    workbench.applyDatePanel(input.when, recurrence: input.recurrence)
    spin(0.1)
    return true
}

let cleaning = task("Collect the dry cleaning")
cleaning.dueDate = at(2026, 12, 1, 15)
cleaning.includesTime = true
store.save()
check(enterDatePhrase("tonight", on: cleaning), "the picker takes a typed tonight")
check(cleaning.isEvening && !cleaning.includesTime && cleaning.dueDate == Calendar.current.startOfDay(for: .now),
      "typed tonight plans it for this evening, its time given up, as the Tonight pill does")
check(cleaning.when == .tonight(), "the same when the pill sets")
undoManager.undo()
check(!cleaning.isEvening && cleaning.includesTime && cleaning.dueDate == at(2026, 12, 1, 15), "one Undo puts its old time back")
check(enterDatePhrase("tomorrow at 6pm every week", on: cleaning)
      && !cleaning.isEvening && cleaning.includesTime && cleaning.recurrence?.frequency == .weekly,
      "a day, a time and a repeat typed are all set")
let again = DateParser.parse("tomorrow at 6pm every week")
// The step just taken closed (the run loop ends its group) and its toast
// gone: the same when and repeat again add neither.
spin(0.1)
workbench.dismissTray()
let revision = workbench.undoRevision
check(workbench.setWhen([cleaning.id], to: again.when!, recurrence: again.recurrence).isEmpty
      && workbench.tray == nil && workbench.undoRevision == revision,
      "the same when and repeat again is no Undo step, and no toast")
undoManager.undo()
check(cleaning.recurrence == nil && cleaning.dueDate == at(2026, 12, 1, 15), "in one step")
check(!enterDatePhrase("whenever", on: cleaning) && cleaning.dueDate == at(2026, 12, 1, 15),
      "words that name no day change nothing")
// Its chip says what it'll set: the evening as the date panel names it.
check(NXFormat.typedWhen(DateParser.parse("tonight").when!) == "Tonight", "typed tonight previews as Tonight, not today's date")
check(NXFormat.typedWhen(.tonight(), repeat: "Every day") == "Tonight · Every day", "with the repeat after it")
check(NXFormat.typedWhen(TaskWhen(date: at(2026, 12, 1, 15), includesTime: true))
      == NXFormat.typedSchedule(at(2026, 12, 1, 15), includesTime: true), "any other day as before")

check(!enterDatePhrase("tomorrow every week and some prose", on: cleaning) && cleaning.recurrence == nil,
      "a repeat rule cannot turn a partially understood phrase into a save")

// A completed task has no date editor.
let returned = task("Return the library books")
returned.dueDate = at(2026, 12, 1)
store.toggleCompletion(returned)
store.save()
check(returned.isCompleted, "(a done task)")
check(!enterDatePhrase("tonight", on: returned) && !returned.isEvening
      && returned.dueDate == at(2026, 12, 1), "a phrase for a done task is refused and changes nothing")
check(workbench.setWhen([returned.id], to: .tonight()).isEmpty, "nor does the date panel's move")
check(workbench.datePanel == nil && !Workbench.isSchedulable(returned) && Workbench.isSchedulable(cleaning),
      "dates stay unavailable to completed tasks, even from a keyboard command")
// Nor do T, M, Due Today and Tomorrow, Clear Due Date, or a date set
// outright; their commands are off for done tasks alone.
workbench.schedule([returned.id], offset: 0)
workbench.schedule([returned.id], offset: 1)
workbench.schedule([returned.id], offset: nil)
workbench.setDue(returned.id, date: at(2026, 12, 3), includesTime: false)
check(returned.dueDate == at(2026, 12, 1), "no date command changes a done task's date")
check(!workbench.canSchedule([returned]) && workbench.canSchedule([returned, cleaning]),
      "the date commands are off for done tasks alone, on with an open one among them")
// Its own Undo step, apart from the done task's completion above.
spin(0.1)
let mixedDue = cleaning.dueDate
workbench.schedule([returned.id, cleaning.id], offset: 1)
check(returned.dueDate == at(2026, 12, 1) && cleaning.dueDate != mixedDue, "with both, only the open one moves")
check(workbench.tray.map { $0.text.contains("Collect the dry cleaning") && !$0.text.contains("Return the library books") } == true,
      "and its toast names the open one alone")
undoManager.undo()
check(cleaning.dueDate == mixedDue && returned.isCompleted, "(and Undo puts it back, the done task still done)")
// Repeat on an undated done task sets the rule alone: no date, Someday kept.
let undatedDone = task("Sort the recycling")
undatedDone.somedayChosen = true
store.toggleCompletion(undatedDone)
store.save()
spin(0.1)
workbench.setRecurrence(undatedDone.id, .weekly)
check(undatedDone.recurrence?.frequency == .weekly && undatedDone.dueDate == nil && undatedDone.somedayChosen,
      "a repeat on a done task without a date gives it no date")
check(workbench.tray.map { $0.text.hasPrefix("Repeats") } == true, "(set, as a step of its own)")
undoManager.undo()
check(undatedDone.recurrence == nil && undatedDone.isCompleted, "and Undo takes the rule back alone")
// Given a monthly repeat while done, and reopened: it repeats from today,
// its day of the month anchored there, and only then lists what's next.
spin(0.1)
workbench.setRecurrence(undatedDone.id, .monthly)
check(undatedDone.dueDate == nil && RecurrencePicker.nextOccurrences(undatedDone).isEmpty,
      "a done task without a date lists no next occurrences")
spin(0.1)
workbench.reopen([undatedDone.id])
let reopenedDay = Calendar.current.startOfDay(for: .now)
check(!undatedDone.isCompleted && undatedDone.dueDate == reopenedDay && !undatedDone.somedayChosen
      && undatedDone.recurrence?.dayOfMonth == Calendar.current.component(.day, from: reopenedDay),
      "reopened, a repeat given while done starts today, anchored to today's day of the month")
check(!RecurrencePicker.nextOccurrences(undatedDone).isEmpty, "and lists what comes next")
check(undatedDone.recurrence?.matchesQuickPick(.monthly, day: reopenedDay) == true,
      "the anchored monthly rule still lights Every month")
let pausedRepeat = Block(kind: .task)
pausedRepeat.dueDate = reopenedDay
pausedRepeat.recurrence = Recurrence(isPaused: true)
check(RecurrencePicker.nextOccurrences(pausedRepeat).isEmpty, "a paused rule shows no Next occurrences section")
undoManager.undo()
check(undatedDone.isCompleted && undatedDone.dueDate == nil && undatedDone.somedayChosen,
      "Undo puts it back done, without a date, someday")
// The details card's chips (MacTask): a done task keeps its date to read,
// and its + offers no deadline or estimate; an open one's offers what
// isn't set, in the menu's order, and goes once everything is.
check(NXDetailsChips.addable(for: returned, hasLabels: false) == [.repeatRule, .reminder, .label, .flag],
      "a done task's + offers a repeat, a reminder, a label and the flag")
check(NXDetailsChips.addable(for: cleaning, hasLabels: true).first == .deadline
      && !NXDetailsChips.addable(for: cleaning, hasLabels: true).contains(.label),
      "an open one's starts with the deadline, and has no label once it has one")
check(NXDetailsChips.chips(for: returned, labels: []).first == .date, "the done task's date stays, to read")
let waiting = task("Pick up the parcel")
waiting.deferredUntil = at(2026, 12, 6)
check(NXDetailsChips.chips(for: waiting, labels: [], now: at(2026, 12, 5)).contains(.deferred)
      && !NXDetailsChips.chips(for: waiting, labels: [], now: at(2026, 12, 6)).contains(.deferred),
      "The snooze chip expires at the start of the return day")
let chipped = task("Record the demo GIF")
chipped.dueDate = at(2026, 12, 6)
chipped.deadline = at(2026, 12, 7)
chipped.source = TaskSource(.linear, title: "APP-142", url: URL(string: "https://linear.app/x/APP-142"))
chipped.isStarred = true
chipped.schedulingEstimateMinutes = 45
let releaseLabel = TaskLabel(name: "release", accent: .blue)
store.context.insert(releaseLabel)
chipped.labelIDs = [releaseLabel.id]
store.save()
check(NXDetailsChips.chips(for: chipped, labels: [releaseLabel])
      == [.date, .deadline, .label(releaseLabel.id), .source, .flag, .estimate, .add],
      "chips go date, red deadline, labels, the source's link, then what else is set, and the +")
check(TaskSource(.linear, title: "APP-142").label == "Linear · APP-142", "the source chip says Linear · APP-142")
check(NXTaskHistory.deadlineChip(at(2026, 12, 7), now: at(2026, 12, 5, 10)) == "Due Mon 7"
      && NXTaskHistory.deadlineChip(at(2026, 12, 6), now: at(2026, 12, 5, 10)) == "Due tomorrow",
      "the deadline chip says Due Mon 7, and tomorrow's in words")

// Its History: the agent's change by name, the saved history in a few
// words, and how the task came, newest first, with short times.
let made = at(2026, 12, 1, 9)
func historyEvent(_ kind: ActivityKind, at moment: Date, before: TaskActivityState? = nil,
                  after: TaskActivityState? = nil) -> ActivityEvent {
    let event = ActivityEvent(kind: kind, title: "Record the demo GIF", blockID: chipped.id, listID: home.id, listTitle: "Home")
    event.timestamp = moment
    if before != nil || after != nil { event.change = TaskActivityChange(before: before, after: after) }
    return event
}
func historyState(due: Date?, deadline: Date? = nil, list: String = "Home") -> TaskActivityState {
    TaskActivityState(title: "Record the demo GIF", dueDate: due, includesTime: false, isCompleted: false, listID: home.id,
                      listTitle: list, listIcon: "", occurrenceID: UUID(), isSomeday: false, isEvening: false,
                      deadline: deadline)
}
let saved = [historyEvent(.created, at: made),
             historyEvent(.scheduled, at: made.addingTimeInterval(600), before: historyState(due: at(2026, 12, 6)),
                          after: historyState(due: at(2026, 12, 6), deadline: at(2026, 12, 7))),
             historyEvent(.scheduled, at: at(2026, 12, 3, 9), before: historyState(due: nil),
                          after: historyState(due: at(2026, 12, 4))),
             historyEvent(.moved, at: at(2026, 12, 3, 10), before: historyState(due: nil),
                          after: historyState(due: nil, list: "Side projects"))]
let agentBefore = AgentTaskState(chipped)
var agentAfter = agentBefore
var agentEarlier = agentBefore
agentEarlier.dueDate = at(2026, 12, 5)
agentAfter.dueDate = at(2026, 12, 6)
let agentMove = AgentChange(kind: .moved, taskID: chipped.id, title: chipped.text, agent: "Claude", at: at(2026, 12, 5, 10, 38),
                            before: agentEarlier, after: agentAfter)
let historyNow = at(2026, 12, 5, 10, 40)
let history = NXTaskHistory.lines(source: chipped.source, createdAt: made, events: saved, agentChange: agentMove, now: historyNow)
check(history.map(\.text) == ["Moved to tomorrow by Claude", "Moved to Side projects", "Scheduled for Fri 4",
                              "Deadline set to Mon 7", "Created from Linear"], "History reads \(history.map(\.text))")
let duplicate = historyEvent(.scheduled, at: at(2026, 12, 5, 10, 38), before: historyState(due: at(2026, 12, 5)),
                             after: historyState(due: at(2026, 12, 6)))
check(NXTaskHistory.lines(source: nil, createdAt: made, events: saved + [duplicate], agentChange: agentMove,
                          now: historyNow).count == history.count,
      "the agent's change isn't said twice")
check(NXTaskHistory.lines(source: nil, createdAt: made, events: [], agentChange: nil).map(\.text) == ["Created"],
      "a task older than its history still says it was made")
var historyCalendar = calendar
historyCalendar.locale = Locale(identifier: "en_GB")
check(NXTaskHistory.time(at(2026, 12, 5, 10, 38), now: historyNow, calendar: historyCalendar) == "2 min"
      && NXTaskHistory.time(at(2026, 12, 5, 8, 5), now: historyNow, calendar: historyCalendar) == "08:05"
      && NXTaskHistory.time(at(2026, 12, 4, 9), now: historyNow, calendar: historyCalendar) == "Yesterday"
      && NXTaskHistory.time(made, now: historyNow, calendar: historyCalendar) == "Tue"
      && NXTaskHistory.time(at(2026, 11, 2), now: historyNow, calendar: historyCalendar) == "2 Nov", "History's times read 2 min, 08:05, Yesterday, Tue, 2 Nov")
var americanHistoryCalendar = historyCalendar
americanHistoryCalendar.locale = Locale(identifier: "en_US")
check(NXTaskHistory.time(at(2026, 11, 2), now: historyNow, calendar: americanHistoryCalendar) == "Nov 2",
      "History's older dates respect the calendar's locale")
var pacificHistoryCalendar = historyCalendar
pacificHistoryCalendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
let pacificLate = pacificHistoryCalendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 23, minute: 30))!
let pacificRecent = pacificHistoryCalendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 30))!
check(NXTaskHistory.time(pacificLate, now: historyNow, calendar: pacificHistoryCalendar) == "2 Nov"
      && NXTaskHistory.time(pacificRecent, now: historyNow, calendar: pacificHistoryCalendar) == "Tue",
      "History's older dates and weekdays respect the calendar's time zone near midnight")

// Add a step: a task after the last, one Undo step, logged.
spin(0.1)
let stepsBefore = store.children(of: chipped.id, listID: home.id).count
workbench.addStep("Record at 2x", to: chipped.id)
let addedStep = store.children(of: chipped.id, listID: home.id).last
check(store.children(of: chipped.id, listID: home.id).count == stepsBefore + 1 && addedStep?.text == "Record at 2x"
      && addedStep?.isTask == true, "Add a step adds a task under it, last")
check(workbench.log.first?.label.hasPrefix("Added step “Record at 2x”") == true, "logged as an added step")
undoManager.undo()
check(store.children(of: chipped.id, listID: home.id).count == stepsBefore, "and Undo takes it away")

// The card has the keys once it's clicked: D, ⌫ and ⌘↩ act on its task,
// not the row the focus was on.
workbench.navigator.openTask(chipped.id)
workbench.focusID = cleaning.id
check(workbench.targetIDs == [cleaning.id], "the focused row is the target while the page has the keys")
workbench.detailsHaveKeys = true
check(workbench.targetIDs == [chipped.id], "the card's task once the card has them")
workbench.selection = [cleaning.id]
workbench.visibleIDs = [cleaning.id]
check(workbench.targetIDs == [cleaning.id], "a selection still comes first")
workbench.selection = []
workbench.detailsHaveKeys = false
workbench.navigator.closeTask()
// Opening a list page's open card's task in the details closes the card.
workbench.expandedTaskID = chipped.id
workbench.inspect(chipped.id)
check(workbench.expandedTaskID == nil && workbench.navigator.openTaskID == chipped.id,
      "its details take the place of the list page's open card")
workbench.navigator.closeTask()
// A date panel opened in a task's own window shows in that window alone,
// and its keys answer there alone: not in another task's window, nor the main one.
let windowA = UUID(), windowB = UUID()
let fromA = NXDatePanelAnchor.details(windowA, "deadline", in: .window)
check(NXDatePanelAnchor.taskWindow(of: fromA) == windowA && NXDatePanelAnchor.taskWindow(of: NXDatePanelAnchor.details(windowA)) == nil,
      "a task window's anchor names its task, a card's none")
check(NXDatePanelAnchor.shows(fromA, inTaskWindowOf: windowA) && !NXDatePanelAnchor.shows(fromA, inTaskWindowOf: windowB)
      && !NXDatePanelAnchor.shows(fromA, inTaskWindowOf: nil), "A's panel shows in A's window, not B's or the main window")
check(NXDatePanelAnchor.shows(NXDatePanelAnchor.details(windowA), inTaskWindowOf: nil)
      && NXDatePanelAnchor.shows(NXDatePanelAnchor.row(windowA), inTaskWindowOf: nil)
      && !NXDatePanelAnchor.shows(NXDatePanelAnchor.row(windowA), inTaskWindowOf: windowA),
      "the card's and a row's show in the main window alone")
check(NXDatePanelAnchor.isInDetails(fromA) && NXDatePanelAnchor.isInDetails(NXDatePanelAnchor.details(windowA))
      && !NXDatePanelAnchor.isInDetails(NXDatePanelAnchor.row(windowA)), "details chips open the panel from their start")

// The crumb: the heading whose section holds the task, and the task a step is under.
let crumbList = store.createList(title: "Side projects")
let crumbDocument = DocumentContext(listID: crumbList.id)
let loose = store.appendBlock(kind: .task, text: "Before any heading", to: crumbDocument)
let release = store.appendBlock(kind: .heading1, text: "Releases", to: crumbDocument)
let lantern = store.appendBlock(kind: .heading2, text: "Lantern 0.9", to: crumbDocument)
let demo = store.appendBlock(kind: .task, text: "Record the demo GIF", to: crumbDocument)
let demoStep = store.insertChild(kind: .task, text: "Record at 2x", of: demo, at: .last)
let deeper = store.insertChild(kind: .task, text: "Pick the window size", of: demoStep, at: .last)
let other = store.appendBlock(kind: .heading1, text: "Openlist", to: crumbDocument)
let ring = store.appendBlock(kind: .task, text: "Ring icons for lists", to: crumbDocument)
store.save()
let crumbBlocks = store.blocks(inList: crumbList.id)
func crumb(_ block: Block) -> (UUID?, UUID?) {
    let place = NXDetailsCrumb.place(of: block, in: crumbBlocks)
    return (place.heading?.id, place.parent?.id)
}
check(crumb(demo) == (lantern.id, nil), "a task's crumb names the nearest heading over it")
check(crumb(demoStep) == (lantern.id, demo.id) && crumb(deeper) == (lantern.id, demoStep.id),
      "a step's names its heading and the task it's a step of")
check(crumb(ring) == (other.id, nil) && crumb(loose) == (nil, nil) && release.id != lantern.id,
      "a later section's task names its own heading, and one before any heading none")

// The back gesture is a single two-finger scroll sequence, never a vertical scroll,
// a left swipe to reveal Trash, or a cancelled drag.
var backSwipe = NXStepBackSwipe()
check(!backSwipe.update(phase: .began, dx: 4, dy: 1) && !backSwipe.update(phase: .changed, dx: 78, dy: -2)
      && backSwipe.update(phase: .ended, dx: 0, dy: 0) && !backSwipe.update(phase: .ended, dx: 0, dy: 0),
      "a deliberate right swipe goes back only once, on release")
for (dx, dy) in [(-90.0, 0.0), (1.0, 15.0)] {
    check(!backSwipe.update(phase: .began, dx: dx, dy: dy) && !backSwipe.update(phase: .ended, dx: 180, dy: 0),
          "turning a left or vertical scroll to the right does not open a parent")
}
check(!backSwipe.update(phase: .began, dx: 80, dy: 0) && !backSwipe.update(phase: .cancelled, dx: 0, dy: 0),
      "a cancelled swipe stays put")
workbench.inspect(demo.id)
workbench.inspectStep(deeper.id, from: demo.id)
workbench.backFromStep(deeper.id)
check(workbench.inspectedTaskID == demo.id, "opening a nested step directly returns to its source")
workbench.inspectStep(demoStep.id, from: demo.id)
workbench.inspectStep(deeper.id, from: demoStep.id)
workbench.backFromStep(deeper.id)
check(workbench.inspectedTaskID == demoStep.id, "a step opened from its parent returns there first")
workbench.backFromStep(demoStep.id)
check(workbench.inspectedTaskID == demo.id, "a second swipe returns to the original task")

let beforeHandoffs = workbench.navigator.route
workbench.go(.handoffs)
check(workbench.inspectedTaskID == nil && workbench.targetIDs.isEmpty, "Handoffs has no inspector or hidden keyboard target")
workbench.go(beforeHandoffs)
check(workbench.inspectedTaskID == demo.id, "Return to the open task after Handoffs")
workbench.go(.handoffs)
workbench.openHandoffTask(deeper)
check(workbench.inspectedTaskID == deeper.id && workbench.navigator.contentReveal?.ancestorIDs.contains(demo.id) == true,
      "Open task reveals the current list and parent path from Handoffs")
workbench.go(beforeHandoffs)
workbench.inspect(demo.id)

// Swipe to Trash on the task's steps, including completed and nested ones.
let siblingStep = store.insertChild(kind: .task, text: "Publish", of: demo, at: .last)
deeper.isCompleted = true
store.save()
workbench.navigator.openTask(demo.id)
workbench.trashStep(deeper.id, under: ring.id)
check(!workbench.flying.contains(deeper.id), "a stale swipe cannot remove a step from a different task")
workbench.trashStep(deeper.id, under: demo.id)
workbench.flushClosings()
check(deeper.trashID == deeper.id && demoStep.trashID == nil, "a completed nested step can go on its own")
workbench.undoLast()
check(deeper.trashID == nil && deeper.parentID == demoStep.id && deeper.isCompleted, "Undo keeps its parent and checkmark")
workbench.trashStep(demoStep.id, under: demo.id)
workbench.flushClosings()
check(demoStep.trashID == demoStep.id && deeper.trashID == demoStep.id && siblingStep.trashID == nil
      && workbench.navigator.openTaskID == demo.id, "removing a step takes its branch and leaves the parent open")
workbench.undoLast()
check(NXDetailsSteps.steps(of: demo.id, in: store.blocks(inList: crumbList.id)).map(\.id)
      == [demoStep.id, deeper.id, siblingStep.id], "one Undo returns the branch in order")
workbench.navigator.closeTask()

// One Undo for the app: the workbench owns it, every window given it, and
// what's shown over them, undo from it, and closing a window loses nothing.
let fresh = Workbench(store: store, navigator: Navigator(defaults: nil), settings: AppSettings(defaults: defaults),
                      calendar: coordinator, defaults: nil)
check(fresh.undoManager === fresh.sharedUndo, "a workbench undoes into its own shared manager from the start")
// …and watches it from the start: setting the same manager again (as the
// main window does) changes nothing, yet Undo's name and state still follow.
let revisionBefore = fresh.undoRevision
fresh.undoManager = fresh.sharedUndo
fresh.sharedUndo.beginUndoGrouping()
fresh.sharedUndo.registerUndo(withTarget: fresh) { _ in }
fresh.sharedUndo.setActionName("Check")
fresh.sharedUndo.endUndoGrouping()
RunLoop.main.run(until: Date().addingTimeInterval(0.05))
check(fresh.undoRevision > revisionBefore, "a new workbench follows its shared Undo without being handed it again")
fresh.sharedUndo.removeAllActions()
func offscreenWindow() -> NSWindow {
    NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 200, height: 200), styleMask: [.titled, .closable],
             backing: .buffered, defer: true)
}
var taskWindowForUndo: NSWindow? = offscreenWindow()
let mainForUndo = offscreenWindow(), popoverForUndo = offscreenWindow(), unrelated = offscreenWindow()
NXSharedUndo.share(workbench.sharedUndo, with: mainForUndo)
NXSharedUndo.share(workbench.sharedUndo, with: taskWindowForUndo!)
mainForUndo.addChildWindow(popoverForUndo, ordered: .above)
check(mainForUndo.undoManager === workbench.sharedUndo && taskWindowForUndo?.undoManager === workbench.sharedUndo,
      "the main window and a task window undo from the one manager")
check(popoverForUndo.undoManager === workbench.sharedUndo, "so does what's shown over them")
check(unrelated.undoManager != nil && unrelated.undoManager !== workbench.sharedUndo, "and a window not given it keeps its own")
workbench.undoManager = workbench.sharedUndo
spin(0.1)
let stepsShared = store.children(of: chipped.id, listID: home.id).count
workbench.addStep("Added from a task window", to: chipped.id)
spin(0.1)
check(taskWindowForUndo?.undoManager?.undoActionName.hasPrefix("Added step") == true
      && mainForUndo.undoManager?.undoActionName == taskWindowForUndo?.undoManager?.undoActionName,
      "a change made in a task window is Edit ▸ Undo's next in every window")
taskWindowForUndo = nil
check(workbench.sharedUndo.canUndo, "closing that window loses nothing")
mainForUndo.undoManager?.undo()
check(store.children(of: chipped.id, listID: home.id).count == stepsShared, "and the main window's Undo takes it back")
mainForUndo.undoManager?.redo()
check(store.children(of: chipped.id, listID: home.id).count == stepsShared + 1, "Redo puts it back from there too")
mainForUndo.removeChildWindow(popoverForUndo)
// A sheet keeps its own, so ⌘Z in it never reaches past the modal.
let sheetForUndo = offscreenWindow()
mainForUndo.orderFront(nil)
mainForUndo.beginSheet(sheetForUndo)
spin(0.1)
if sheetForUndo.sheetParent === mainForUndo {
    check(sheetForUndo.undoManager !== workbench.sharedUndo, "a sheet over a sharing window keeps its own Undo")
}
mainForUndo.endSheet(sheetForUndo)
mainForUndo.orderOut(nil)
workbench.undoManager = undoManager

// The card's size: the design's 460 inside 24pt sides, narrower in a narrow window.
check(NXDetailsMetrics.width(room: 1166) == 510
      && NXDetailsMetrics.width(room: 700) == NXDetailsMetrics.minimumWidth,
      "the card is 510pt across, and gives way to 380 in a narrow window")
check(NXDetailsMetrics.taken(room: 1166) == 510 + 44 - 28, "and takes its width and margins from the page, less its overlap")
// T, M and D on done tasks alone say why they do nothing; Tonight that
// changes nothing keeps the selection.
workbench.dismissTray()
check(workbench.refusesDates([returned.id]) && workbench.tray?.text == "A done task has no date to change.",
      "a date key on a done task says why it does nothing")
check(!workbench.refusesDates([returned.id, cleaning.id]) && !workbench.refusesDates([]), "but not with an open one, or none")
workbench.selection = [returned.id]
workbench.scheduleTonight([returned.id])
check(workbench.selection == [returned.id], "Tonight that moves nothing leaves the selection")
workbench.selection = []

// MARK: - Quitting

let memo = task("Write the quarterly memo")
check(coordinator.start(task: memo, now: Date.now.addingTimeInterval(-1200)), "(twenty minutes of work on the memo)")
workbench.openFocus(on: memo.id)
NXFocus.Saved.write(nil, to: defaults)
let meetingBeforeQuit = workbench.meeting
meetingBeforeQuit.recorder.start(.fixture("The launch moves to June."), title: "Launch planning")
meetingBeforeQuit.review(.recording(since: .now))
NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
spin(0.2)
// The calendar pauses the work as Openlist quits (its monitor, off here).
coordinator.pause(reason: "Openlist closed")
let keptAtQuit = workbench.savedFocus
check(keptAtQuit.map { $0.taskID == memo.id && abs($0.savedAt.timeIntervalSinceNow) < 2 } == true, "quitting keeps Focus")
let quitMeeting = store.meetingsWaitingInInbox().first
check(meetingBeforeQuit.phase == .idle && quitMeeting?.title == "Launch planning"
          && quitMeeting.map { store.meetingTranscript(of: $0).map(\.text) } == ["The launch moves to June."],
      "and stops a recording, keeping what it had heard")
workbench.focus = nil
workbench.restoreFocus(from: keptAtQuit)
check(workbench.focus.map { $0.shrunk && !$0.isRunning && $0.pomodoro.round == 1
          && abs($0.pomodoro.remaining(at: .now) - 300) < 3 } == true,
      "so a relaunch picks up twenty minutes in, with 5:00 left, not at 25:00")
workbench.focus = nil
NXFocus.Saved.write(NXFocus(taskID: vienna.id, pomodoro: allRun), to: defaults)
workbench.restoreFocus(from: workbench.savedFocus)
check(workbench.focus == nil && workbench.savedFocus == nil, "kept Focus on a task that isn't the work is forgotten")

// MARK: - Select and drag (MacDragSelect)

workbench.dismissTray()
let office = store.createList(title: "Office", icon: "🗂", accent: .blue, in: store.defaultSection())
let lamp = task("Order a new desk lamp"), tickets = task("Expense the train tickets"), oldMonitor = task("Return the old monitor")
let picked = [lamp.id, tickets.id, oldMonitor.id]
workbench.visibleIDs = picked
workbench.selection = []
workbench.click(lamp.id, command: false, shift: false)
check(workbench.focusID == lamp.id && workbench.selection.isEmpty && NXSelectionBar.selected(workbench).isEmpty,
      "a click focuses a row, and no bar is up")
workbench.click(tickets.id, command: true, shift: false)
check(workbench.selection == [lamp.id, tickets.id] && NXSelectionBar.selected(workbench) == [lamp.id, tickets.id]
      && NXSelectionBar.shows(workbench, navigator: workbench.navigator),
      "⌘-clicking a second row selects it with the focused one, and the bar rises: 2 selected")
workbench.click(oldMonitor.id, command: false, shift: true)
check(NXSelectionBar.selected(workbench) == picked && workbench.targetIDs == picked && workbench.focusID == lamp.id,
      "⇧-click extends to the run, the focus staying where it began")
// L and the bar's Move: ⌘K, straight into Move to list….
workbench.pickListToMove()
check(workbench.navigator.isSearchOpen && workbench.commandOpensMove && workbench.selection.count == 3,
      "Move opens ⌘K on Move to list…, the selection kept for it")
workbench.navigator.isSearchOpen = false
workbench.commandOpensMove = false
// Dropped on a list in the sidebar: moved there, with Undo.
workbench.separateUndoStep()
workbench.move(NXSelectionBar.selected(workbench), to: office.id)
check([lamp, tickets, oldMonitor].allSatisfy { $0.listID == office.id } && workbench.selection.isEmpty,
      "dropped on a list, the rows move into it and the bar leaves")
check(workbench.tray?.undoable == true, "with Undo in the tray")
workbench.undoLast()
spin(0.05)
check([lamp, tickets, oldMonitor].allSatisfy { $0.listID == home.id }, "and Undo puts them back")
// Dropped on a Calendar day: planned for it, a timed one keeping its time.
workbench.dismissTray()
let dropDay = calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: .now))!
store.setDueDate(calendar.date(bySettingHour: 9, minute: 30, second: 0, of: .now), includesTime: true, for: oldMonitor)
workbench.selection = Set(picked)
workbench.separateUndoStep()
workbench.plan(picked, forDay: dropDay)
check([lamp, tickets, oldMonitor].allSatisfy { $0.dueDate.map { calendar.isDate($0, inSameDayAs: dropDay) } == true }
      && oldMonitor.includesTime && calendar.component(.hour, from: oldMonitor.dueDate!) == 9 && !lamp.includesTime,
      "dropped on a Calendar day, they're planned for it, a timed one keeping its time")
check(workbench.selection.isEmpty && workbench.tray?.undoable == true && workbench.tray?.text.hasPrefix("Moved to") == true,
      "the bar leaves, and the toast says where, with Undo")
workbench.undoLast()
spin(0.05)
check(lamp.dueDate == nil && tickets.dueDate == nil && oldMonitor.dueDate.map { calendar.isDateInToday($0) } == true
      && oldMonitor.includesTime && calendar.component(.hour, from: oldMonitor.dueDate!) == 9
      && calendar.component(.minute, from: oldMonitor.dueDate!) == 30,
      "Undo takes the day back, the timed one to today at 09:30")
check(NXDayTarget.isOpen(.now, calendar: calendar) && NXDayTarget.isOpen(dropDay, calendar: calendar)
      && !NXDayTarget.isOpen(calendar.date(byAdding: .day, value: -1, to: .now)!, calendar: calendar),
      "a day gone by takes no drop")
// Flag and Delete act on the whole selection as one change.
workbench.dismissTray()
workbench.separateUndoStep()
workbench.star(picked)
check([lamp, tickets, oldMonitor].allSatisfy(\.isFlagged), "Flag flags them all")
workbench.star(picked)
check(![lamp, tickets, oldMonitor].contains(where: \.isFlagged), "and again unflags them")
workbench.selection = []
workbench.focusID = nil

// MARK: - Icon & Colour

// An older list's emoji is drawn as the ring: picking the ring again is no change.
workbench.dismissTray()
workbench.separateUndoStep()
workbench.setAppearance(icon: ListIcon.ring, for: home)
check(home.icon == "🏡" && workbench.tray == nil, "picking the ring on a list with an older emoji changes nothing")
workbench.setAppearance(accent: home.accent, for: home)
check(workbench.tray == nil, "nor does its own colour")
workbench.separateUndoStep()
workbench.setAppearance(icon: "chevron.left.forwardslash.chevron.right", for: home)
check(home.icon == "chevron.left.forwardslash.chevron.right" && workbench.tray?.text.hasSuffix("icon → Code") == true
      && workbench.tray?.icon == "chevron.left.forwardslash.chevron.right",
      "a symbol picked is named in words, its toast drawn with it")
workbench.separateUndoStep()
workbench.setAppearance(icon: ListIcon.ring, for: home)
check(home.icon == ListIcon.ring && workbench.tray?.text.hasSuffix("icon → Ring") == true && workbench.tray?.icon == "circle",
      "and the ring, back from a symbol, is a change, with a circle for its toast")
undoManager.undo()
spin(0.05)
check(home.icon == "chevron.left.forwardslash.chevron.right", "which Undo takes back")

// ⌘K's own commands, for a done task and an open one: last, as a whole
// app's environment beside this one hears its quitting too.
let paletteEnv = AppEnvironment(context: container.mainContext, sync: ICloudSyncMonitor(unavailableReason: "Checks"))
let paletteLibrary = NextLibrary(lists: store.allLists(), sections: store.allSections(), labels: store.allLabels(),
                                 tasks: [returned, cleaning])
paletteEnv.workbench.focusID = returned.id
// ⌘K, as it builds its rows from the page.
let overlays = NXOverlayState()
let doneActions = NXCommandPanel.sections(env: paletteEnv, library: paletteLibrary, overlays: overlays).flatMap(\.items)
check(doneActions.contains(.action(.done)) && doneActions.contains(.action(.moveToList))
      && [.today, .tomorrow, .changeDate, .deadline, .planToday].allSatisfy { !doneActions.contains(.action($0)) },
      "⌘K offers a done task a list, no date or plan")
paletteEnv.workbench.focusID = cleaning.id
let openActions = NXCommandPanel.sections(env: paletteEnv, library: paletteLibrary, overlays: overlays).flatMap(\.items)
check([.today, .tomorrow, .someday, .changeDate, .deadline, .planToday, .moveToList].allSatisfy { openActions.contains(.action($0)) },
      "and an open one its dates, plan and lists")

// Exercise the actual native menu, including what a row intentionally leaves
// to its own controls. An edit to the palette must not grow the row menu.
func taskMenu(_ tasks: [Block], _ surface: NXTaskMenu.Surface, session: PlannedBlock? = nil,
              library: NextLibrary = paletteLibrary) -> [String] {
    let menu = NSHostingMenu(rootView: NXTaskMenu(ids: tasks.map(\.id), surface: surface, session: session)
        .environment(paletteEnv).environment(\.nextLibrary, library))
    return menu.items.filter { !$0.isSeparatorItem }.map(\.title)
}
let rowMenu = taskMenu([cleaning], .row)
check(rowMenu == ["Start Focus", "Open in New Window", "Move to List", "Copy Link", "Duplicate", "Move to Trash"],
      "a row with date and flag buttons offers only its six secondary actions: \(rowMenu)")
let compactMenu = taskMenu([cleaning], .compact)
check(compactMenu.filter { !rowMenu.contains($0) } == ["Change Date…", "Flag"],
      "a compact row provides one way into the picker and a flag: \(compactMenu)")
let cardSurface = NXListRowRole.head(last: false).menuSurface(for: cleaning, narrow: true)
check(taskMenu([cleaning], cardSurface) == compactMenu.filter { $0 != "Change Date…" },
      "the head of a list card has its own date chip and keeps Flag in its menu")
check(taskMenu([cleaning], .upNext) == compactMenu.filter { $0 != "Start Focus" },
      "Up next already lets you start focus")
check(taskMenu([cleaning], .meeting) == compactMenu.filter { $0 != "Move to List" },
      "meeting notes already offer File")
check(taskMenu([cleaning], .calendar) == ["Start Focus", "Open in New Window", "Copy Link"],
      "a calendar block keeps placement and removal on the calendar")
var previousSession = blockAt("previous", cleaning.id, 600)
previousSession.completionID = UUID()
check(taskMenu([cleaning], .calendar, session: previousSession) == ["Open in New Window", "Copy Link"],
      "a completed session never starts focus on the next occurrence")
var finishedSession = blockAt("finished", returned.id, 630)
finishedSession.completionID = UUID()
finishedSession.occurrenceID = returned.occurrenceID
check(taskMenu([returned], .calendar, session: finishedSession) == ["Reopen", "Open in New Window", "Copy Link"],
      "the completed occurrence still offers the calendar's Reopen")
check(taskMenu([cleaning], .row, library: NextLibrary(lists: [home], sections: [], labels: [], tasks: [cleaning]))
        == rowMenu.filter { $0 != "Move to List" }, "no submenu for a move to the same list")
let completedMenu = taskMenu([returned], .compact)
check(completedMenu == ["Reopen", "Open in New Window", "Move to List", "Copy Link", "Duplicate", "Move to Trash"],
      "a completed row has no date or focus command: \(completedMenu)")
let mixedMenu = taskMenu([cleaning, returned], .row)
check(mixedMenu == ["Mark 1 as Done", "Reopen 1", "Change Date…", "Flag", "Move to List", "Move 2 Tasks to Trash"],
      "selection commands name the affected counts and exclude single-task actions: \(mixedMenu)")

// A list page's document undoes into the workbench's, whatever window is key.
let pageEditor = OutlineEditor.forPage(document: DocumentContext(listID: home.id), sorting: .manual, env: paletteEnv)
check(pageEditor.windowUndoManager() === paletteEnv.workbench.undoManager && paletteEnv.workbench.undoManager === paletteEnv.workbench.sharedUndo,
      "a list page's edits go onto the app's one Undo, not the key window's")

// Opening a list must not save: each save reads the whole library again for
// the reminders, calendar and widgets, and goes up to iCloud.
let openLine = store.appendBlock(kind: .paragraph, text: "Bring the folder", to: DocumentContext(listID: home.id))
paletteEnv.store.save()
let afterSave = paletteEnv.store.onDidSave
var savesOnOpening = 0
paletteEnv.store.onDidSave = { savesOnOpening += 1 }
paletteEnv.workbench.namingListID = home.id
let listWindow = offscreenWindow()
listWindow.setContentSize(NSSize(width: 800, height: 640))
listWindow.alphaValue = 0
listWindow.contentView = NSHostingView(rootView: NextListScreen(list: home).environment(paletteEnv)
    .environment(\.nextLibrary, paletteLibrary).modelContainer(container))
// Give SwiftUI a live window for both display passes without taking focus.
// The page publishes its keyboard order from the rows the editor drew.
listWindow.orderBack(nil)
@MainActor
func listShows(_ id: UUID) -> Bool {
    listWindow.layoutIfNeeded()
    listWindow.displayIfNeeded()
    return paletteEnv.workbench.visibleIDs.contains(id)
}
check(eventually(listShows(cleaning.id)), "the open page shows its existing tasks before the import")
check(eventually(paletteEnv.workbench.namingListID == nil), "a list just made opens ready to be named")
spin(0.5)
check(savesOnOpening == 0 && !store.hasUnsavedChanges, "and opening a list saves nothing")

// iCloud writes past the app's context, and a page opened since the last save
// can miss that. This writer announces nothing, so this page does miss it,
// until sync has what's on screen read again.
let importer = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
importer.persistentStoreCoordinator = NSPersistentStoreCoordinator(managedObjectModel: NSManagedObjectModel.makeManagedObjectModel(for: schema)!)
try importer.persistentStoreCoordinator!.addPersistentStore(type: .sqlite, at: configuration.url, options: [NSPersistentHistoryTrackingKey: true])
let importedID = UUID()
NSEntityDescription.insertNewObject(forEntityName: "Block", into: importer)
    .setValuesForKeys(["id": importedID, "text": "Added on the iPhone", "kindRaw": "task", "listID": home.id])
let heldLine = NSFetchRequest<NSManagedObject>(entityName: "Block")
heldLine.predicate = NSPredicate(format: "id == %@", openLine.id as CVarArg)
try importer.fetch(heldLine).first!.setValue("Bring the red folder", forKey: "text")
try importer.save()
paletteEnv.sync.onImported?()
let importedRowShown = eventually(listShows(importedID))
check(openLine.text == "Bring the red folder", "the held line picked up the words an edit here would otherwise save over")
check(paletteEnv.workbench.document?.shows(importedID) == true, "the open editor drew the task iCloud brought in")
check(importedRowShown, "the open list published the imported task in its keyboard order")
check(listShows(cleaning.id), "the import kept the existing row in the open list")
check(savesOnOpening == 0 && !store.hasUnsavedChanges, "showing the import made no local save or edit")
listWindow.orderOut(nil)
listWindow.contentView = nil
paletteEnv.store.onDidSave = afterSave

// Saving a flag can also save a pending title and pick up a deadline
// imported in the meantime. The flag's Undo owns only the flag.
let pendingTitle = task("Call")
let pendingID = pendingTitle.id
let importedDeadline = at(2027, 3, 5)
store.savesWhileTyping = true
store.setText("Call the plumber", for: pendingTitle)
let deadlineWriter = ModelContext(container)
try deadlineWriter.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == pendingID })).first!.deadline = importedDeadline
try deadlineWriter.save()
workbench.separateUndoStep()
workbench.star([pendingID])
check(pendingTitle.isFlagged && pendingTitle.deadline == importedDeadline, "a flag saves the title with the imported deadline")
undoManager.undo()
check(!pendingTitle.isFlagged && pendingTitle.deadline == importedDeadline && pendingTitle.text == "Call the plumber",
      "undoing the flag keeps the imported deadline and the title")
store.savesWhileTyping = false

// MARK: - A task's notification (MacNotify)

coordinator.stopWorking()
coordinator.dismissResume()
workbench.focus = nil
let day = Calendar.current
func todayAt(_ hour: Int, _ minute: Int = 0, _ second: Int = 0, days: Int = 0) -> Date {
    let start = day.date(byAdding: .day, value: days, to: day.startOfDay(for: .now))!
    return day.date(bySettingHour: hour, minute: minute, second: second, of: start)!
}
func respond(_ action: TaskNotificationAction, on task: Block, occurrence: UUID? = nil, remindedAt: Date) -> TaskNotificationResponse {
    TaskNotificationResponse(kind: .action(action), taskID: task.id, occurrenceID: occurrence ?? task.occurrenceID,
                             remindedAt: remindedAt)
}
let plumber = task("Call the plumber about the boiler")
plumber.dueDate = todayAt(10)
plumber.includesTime = true
store.save()
workbench.separateUndoStep()
let tenAfterTen = todayAt(10, 0, 23)
check(workbench.act(on: respond(.inOneHour, on: plumber, remindedAt: todayAt(10)), now: tenAfterTen),
      "In 1 hour acts from the notification")
check(plumber.reminderAt == todayAt(11) && plumber.dueDate == todayAt(10) && plumber.includesTime,
      "and moves the reminder to 11:00, the task staying planned for 10:00")
check(workbench.tray?.text == "Reminds you today 11:00", "the toast says when it reminds you, with Undo")
undoManager.undo()
spin(0.05)
check(plumber.reminderAt == nil, "which Undo takes back to the due time's reminder")
workbench.separateUndoStep()
check(workbench.act(on: respond(.tomorrow, on: plumber, remindedAt: todayAt(10)), now: tenAfterTen),
      "Tomorrow acts from the notification")
check(plumber.dueDate == todayAt(10, days: 1) && plumber.includesTime && plumber.reminderAt == nil,
      "and moves the plan to tomorrow at 10:00, whose own time reminds, as the day changed")
undoManager.undo()
spin(0.05)
check(plumber.dueDate == todayAt(10), "Undo puts the day back")

let filters = task("Buy filters for the boiler")
filters.dueDate = day.startOfDay(for: .now)
filters.reminderAt = todayAt(9)
store.save()
workbench.separateUndoStep()
check(workbench.act(on: respond(.thisEvening, on: filters, remindedAt: todayAt(9)), now: todayAt(9, 1)),
      "This evening acts from the notification")
check(filters.reminderAt == todayAt(Tonight.hour) && filters.dueDate == day.startOfDay(for: .now) && !filters.isEvening,
      "and reminds at the app's evening hour, the task still today's")
check(workbench.act(on: respond(.tomorrow, on: filters, remindedAt: todayAt(Tonight.hour)), now: todayAt(Tonight.hour, 2)),
      "Tomorrow from the evening's reminder")
check(filters.reminderAt == todayAt(Tonight.hour, days: 1) && filters.dueDate == todayAt(0, days: 1),
      "reminds tomorrow at 18:00 and plans the task for tomorrow")

let bins = task("Put the bins out")
bins.dueDate = todayAt(19)
bins.includesTime = true
bins.recurrence = Recurrence(frequency: .daily)
store.save()
let binsOccurrence = bins.occurrenceID
check(workbench.act(on: respond(.tomorrow, on: bins, remindedAt: todayAt(19)), now: todayAt(19, 5)),
      "a repeating task's Tomorrow acts")
check(bins.dueDate == todayAt(19, days: 1) && bins.recurrence != nil && bins.occurrenceID == binsOccurrence,
      "and moves just this time, the repeat kept")
check(!workbench.act(on: respond(.done, on: bins, occurrence: UUID(), remindedAt: todayAt(19)), now: todayAt(19, 6))
      && !bins.isCompleted, "a button on an occurrence that has moved on does nothing to the next one")
check(!workbench.act(on: respond(.pickDay, on: bins, remindedAt: todayAt(19))), "Pick a day… is the window's, not acted here")

workbench.separateUndoStep()
check(workbench.act(on: respond(.done, on: plumber, remindedAt: todayAt(10)), now: tenAfterTen) && plumber.isCompleted,
      "Done completes the task at once, as a widget's tick does")
check(!workbench.act(on: respond(.inOneHour, on: plumber, remindedAt: todayAt(10)), now: tenAfterTen),
      "a done task's snooze does nothing")
undoManager.undo()
spin(0.05)
check(!plumber.isCompleted, "and Undo reopens it")

// Only a click and Pick a day… bring the window forward; Done and the
// snoozes stay in the notification, acted on or not.
check(AppEnvironment.destination(of: respond(.done, on: bins, occurrence: UUID(), remindedAt: todayAt(19))) == nil
      && AppEnvironment.destination(of: respond(.tomorrow, on: plumber, remindedAt: todayAt(10))) == nil,
      "a stale or acted-on button leaves Openlist where it is")
check(AppEnvironment.destination(of: TaskNotificationResponse(kind: .open, taskID: bins.id, occurrenceID: nil, remindedAt: nil)) == .task
      && AppEnvironment.destination(of: respond(.pickDay, on: bins, remindedAt: todayAt(19))) == .pickDay,
      "a click opens the task, and Pick a day… its date panel")

// MARK: - The menu bar (MacMenuBar)

check(NXMenuBarItem.timeLeft(artboardRound, at: .now) == "18:42", "during Focus the menu bar shows the time left: 18:42")
let runningRound = Pomodoro.at(recorded: 31 * 60 + 18, running: true, breakSince: nil, now: .now)
check(NXMenuBarItem.ticks(NXFocus(taskID: UUID(), pomodoro: runningRound), at: .now)
      && !NXMenuBarItem.ticks(NXFocus(taskID: UUID(), pomodoro: artboardRound), at: .now) && !NXMenuBarItem.ticks(nil, at: .now),
      "its clock ticks each second only while Focus runs, not while it's paused")
check(!NXMenuBarItem.ticks(NXFocus(taskID: UUID(), pomodoro: allRun), at: .now),
      "nor once its rounds have run down to 0:00")
func ringAlpha(_ image: NSImage, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 60, height: 60))
    NSGraphicsContext.restoreGraphicsState()
    return rep.colorAt(x: Int(x * 4), y: Int((15 - y) * 4))?.alphaComponent ?? 0
}
let menuRing = NXMenuBarItem.ringImage(fraction: 0.44)
check(menuRing.isTemplate && menuRing.size == NSSize(width: 15, height: 15), "the item is a 15pt template the menu bar inks")
check(ringAlpha(menuRing, 7.5, 13) > 0.5 && ringAlpha(menuRing, 9, 7.5) > 0.5 && ringAlpha(menuRing, 6, 7.5) < 0.1,
      "the ring, its pie filled from twelve o'clock clockwise: the right of the centre at 44%, not the left")
check(ringAlpha(NXMenuBarItem.ringImage(fraction: 0), 9, 7.5) < 0.1 && ringAlpha(NXMenuBarItem.ringImage(fraction: 1), 6, 7.5) > 0.5,
      "empty at the day's start, full once Today is done")

// Keep the panel's clock and rows together. The reminder checks above
// leave an open 10:00 task, which could otherwise win Up next before 10.
let panelNow = todayAt(13)
let soon = task("Draft the workshop proposal")
soon.dueDate = todayAt(14)
soon.includesTime = true
soon.schedulingEstimateMinutes = 90
var panelTasks = [soon]
for title in ["Book Vienna flights", "Reply to Robin about the documents", "Ship Lantern 0.9 notes", "Pair hallway motion sensor",
              "Water the plants", "Pay the electricity bill", "Order a new kettle"] {
    let row = task(title)
    row.dueDate = day.startOfDay(for: panelNow)
    panelTasks.append(row)
}
store.save()
let emptySchedule = TodaySchedule(blocks: [], busy: [], now: panelNow, calendar: day, title: { _ in "" }, isDone: { _ in false })
let panel = NXMenuBarContent.make(tasks: panelTasks, lists: store.allLists(), sections: store.allSections(), schedule: emptySchedule,
                                  workbench: workbench, now: panelNow)
check(panel.upNext?.taskID == soon.id && panel.upNext?.minutes == 90 && panel.upNext?.eyebrow.hasPrefix("Next · ") == true,
      "Up next is the next task with a time today, with how long it takes")
check(!panel.rows.contains { $0.id == soon.id }, "and isn't listed again among the rows")
check(panel.rows.count == NXMenuBarPanel.rowLimit && panel.more > 0 && panel.rows.allSatisfy { !$0.isCompleted },
      "the panel lists Today's open rows up to its limit and counts the rest")
check(panel.fraction >= 0 && panel.fraction < 1, "its ring is Today's progress")
let timedRow = task("Pay the ryokan deposit")
timedRow.dueDate = todayAt(18)
timedRow.includesTime = true
check(NXMenuBarPanel.openLabel(timedRow) == "Open Pay the ryokan deposit, 18:00" && NXMenuBarPanel.openLabel(soon).hasPrefix("Open Draft"),
      "VoiceOver hears a row's time with its title")

let menuBar = NXMenuBarItem.shared
let dockTile = NSApplication.shared.dockTile
dockTile.badgeLabel = "5"
menuBar.install(env: paletteEnv, container: container)
check(dockTile.badgeLabel == nil && dockTile.contentView is NXDockProgress,
      "The Dock shows today's progress by default and clears the numeric badge")
paletteEnv.settings.showsMenuBarExtra = true
check(eventually(menuBar.isShown), "Show in menu bar puts the Today ring there")
menuBar.openPanel()
check(eventually(menuBar.isPanelOpen && menuBar.hasPanelContent), "a click opens its panel")
menuBar.reviewFocusField()
menuBar.reviewEscape()
check(eventually(!menuBar.isPanelOpen && !menuBar.hasPanelContent), "Esc closes it while New task has the keyboard")
menuBar.togglePanel()
check(eventually(menuBar.isPanelOpen && menuBar.hasPanelContent), "The menu bar panel reopens after Escape")
menuBar.togglePanel()
menuBar.togglePanel()
spin(0.35)
check(menuBar.isPanelOpen && menuBar.hasPanelContent, "finishing an old exit leaves the replacement panel open")
menuBar.closePanel(animated: false)
menuBar.togglePanel()
menuBar.togglePanel()
spin(0.1)
check(!menuBar.isPanelOpen && !menuBar.hasPanelContent, "closing before the first frame cancels the queued reveal")
menuBar.togglePanel()
check(eventually(menuBar.isPanelOpen), "a new opening still takes input")
paletteEnv.settings.showsMenuBarExtra = false
check(eventually(!menuBar.isShown), "and turning it off takes it away")
check(!menuBar.hasPanelContent, "the open panel with it, its queries and clock let go")
paletteEnv.workbench.focus = NXFocus(taskID: soon.id, pomodoro: artboardRound, shrunk: true)
check(eventually(menuBar.isShown), "Focus shrunk to the menu bar keeps it there, setting off or not")
check(!menuBar.isTicking, "paused, as Focus kept from the last launch is, it shows its time without ticking")
paletteEnv.workbench.focus = nil
check(eventually(!menuBar.isShown), "until Focus ends")
// Its clock only draws each second: the calendar says when Focus's work ends.
let elsewhere = task("Finish the memo on the iPhone")
paletteEnv.calendar.bootstrap(monitorsEnabled: false)
check(paletteEnv.calendar.start(task: elsewhere), "(work on the memo)")
paletteEnv.workbench.openFocus(on: elsewhere.id)
paletteEnv.workbench.shrinkFocus()
check(eventually(menuBar.isTicking), "Focus running in the menu bar ticks")
paletteEnv.store.toggleCompletion(elsewhere)
check(eventually(paletteEnv.workbench.focus == nil && !menuBar.isShown && !menuBar.isTicking),
      "and goes once its task is finished somewhere else")

// The Dock is independent of both the main window and the menu bar.
let dockTask = task("Test today's progress")
dockTask.dueDate = .now
paletteEnv.store.save()
func currentProgress() -> Double {
    let progress = NXTodayProgress.of(TodayTasks(tasks: paletteEnv.store.tasksInOutlineOrder()))
    return progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total)
}
let beforeTick = currentProgress()
menuBar.refreshProgress(animated: false)
check((dockTile.contentView as? NXDockProgress)?.fraction == beforeTick, "The Dock agrees with Today")
dockTask.isCompleted = true
dockTask.completedAt = .now
paletteEnv.store.save()
let afterTick = currentProgress()
check(afterTick > beforeTick && eventually((dockTile.contentView as? NXDockProgress)?.fraction == afterTick),
      "A saved completion fills the Dock ring while the menu bar is hidden")
// Midnight and a change to the Mac's time change what's on Today with nothing
// saved. Here a tick does, with the hook that follows saves taken away.
let didSave = paletteEnv.store.onDidSave
paletteEnv.store.onDidSave = nil
func checkCountsAgain(after cause: String, _ happens: () -> Void) {
    let before = currentProgress()
    happens()
    dockTask.isCompleted.toggle()
    let after = currentProgress()
    check(after != before && eventually((dockTile.contentView as? NXDockProgress)?.fraction == after),
          "The Dock ring counts Today again after \(cause)")
}
checkCountsAgain(after: "midnight") {
    let midnight = day.dateInterval(of: .day, for: .now)!.end
    menuBar.refreshProgress(animated: false, now: midnight.addingTimeInterval(-0.2))
}
checkCountsAgain(after: "a new time zone") { NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil) }
checkCountsAgain(after: "the clock is set") { NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil) }
paletteEnv.store.onDidSave = didSave
paletteEnv.store.save()
paletteEnv.settings.showsDockProgress = false
check(eventually(dockTile.contentView == nil && dockTile.badgeLabel == nil) && !AppSettings(defaults: defaults).showsDockProgress,
      "Turning Dock progress off restores the normal icon without a badge and persists")

// What the app saves is no news to sync, which would only refresh again;
// what anything else writes to the library is.
spin(ICloudSyncMonitor.pause)
paletteEnv.sync.onImported?()
_ = paletteEnv.sync.hasNews?()
let ownContext = ObjectIdentifier(container.mainContext)
nonisolated(unsafe) var readsAgain = 0
let readingAgain = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { note in
    if let context = note.object as? ModelContext, ObjectIdentifier(context) != ownContext { readsAgain += 1 }
}
dockTask.note = "Written here"
paletteEnv.store.save()
paletteEnv.sync.onImported?()
check(paletteEnv.sync.hasNews?() == false && readsAgain == 0, "the app's own save is no news to sync")
let anotherContext = ModelContext(container)
anotherContext.insert(Block(kind: .task, text: "Written elsewhere", listID: home.id))
try anotherContext.save()
readsAgain = 0
paletteEnv.sync.onImported?()
paletteEnv.sync.onImported?()
check(readsAgain == 1, "what's on screen reads again as another writer's save is announced, once")
check(paletteEnv.sync.hasNews?() == true, "and sync has news")
NotificationCenter.default.removeObserver(readingAgain)

// An edit saves all of a task, so one that only an Undo or a field still holds
// has to take in what iCloud brought. The calendar reads it after each import.
let heldTask = store.appendBlock(kind: .task, text: "Water the plants", to: DocumentContext(listID: home.id))
paletteEnv.store.save()
let heldRow = NSFetchRequest<NSManagedObject>(entityName: "Block")
heldRow.predicate = NSPredicate(format: "id == %@", heldTask.id as CVarArg)
try importer.fetch(heldRow).first!.setValue("Twice a week", forKey: "note")
try importer.save()
check(heldTask.note.isEmpty, "a task held here starts without the change")
paletteEnv.store.prepareForSync()
check(heldTask.note == "Twice a week", "and has it after the refresh that follows an import")

// A typed token's wash in the new-task row and Quick capture: the flag's `!`
// in the ink's fainter well like a label's, never the deadline's red.
check(NXTokenWash(.priority) == .faint && NXTokenWash(.label) == .faint && NXTokenWash(.estimate) == .faint
      && NXTokenWash(.date) == .well && NXTokenWash(.time) == .well && NXTokenWash(.repeatRule) == .well
      && NXTokenWash(.list) == .list, "the flag's token washes as the other tokens do, in the ink")

do {
    let bins = task("Put the bins out")
    let today = NXFormat.day(offset: 0)
    bins.dueDate = today
    bins.selectedForDay = today
    bins.recurrence = Recurrence(frequency: .weekly, occurrenceLimit: 2)
    store.save()
    workbench.schedule([bins.id], offset: 1)
    check(bins.selectedForDay == nil && bins.dueDate == NXFormat.day(offset: 1), "Tomorrow takes a picked repeat off Today")
    store.snooze(bins, until: NXFormat.day(offset: 3))
    workbench.complete([bins.id], settleNow: true, at: NXFormat.day(offset: 1))
    check(bins.dueDate == NXFormat.day(offset: 7) && bins.deferredUntil == nil,
          "A weekly preset returns to its own weekday and leaves the previous snooze behind")
    workbench.complete([bins.id], settleNow: true, at: NXFormat.day(offset: 7))
    check(bins.isCompleted && workbench.tray?.text == "“Put the bins out” done", "The last tick says done, with no next date")
}

// MARK: - New-task handoffs

do {
    let preferences = UserDefaults(suiteName: "Openlist-Capture-\(UUID().uuidString)")!
    let sample = HandoffSample(mode: "connected")
    let connection = ChatGPTConnection(defaults: preferences, storage: sample)
    connection.setEnabled(true)
    let previous = store.onCommittedTaskActivity
    defer {
        store.onCommittedTaskActivity = previous
        connection.setEnabled(false)
    }
    store.connectHandoffs(connection)
    let planner = connection.planner
    planner.delay = .zero
    var classified: [String] = []
    planner.check = { title in
        classified.append(title)
        return HandoffPlan(intent: .research, ask: "Compare stays.", questions: [.init(kind: .stay, label: "When?")])
    }
    let before = try store.saveCapture(.init(title: "Private before opt-in"), destinationID: home.id)
    check(!planner.automatic && planner.entries.isEmpty, "A new account starts with title sharing off")
    planner.setAutomatic(true)
    store.setNote("Already here", for: before)
    let title = "Find hotels in Auckland"
    let saved = try store.saveCapture(.init(title: title, note: "Keep private"), destinationID: home.id)
    check(planner.entries[saved.id]?.candidate.title == title, "Local capture reached the planner after commit")
    _ = try store.saveCapture(.init(title: "Imported by a dot", source: .agent("My dot")), destinationID: home.id)
    let editorTask = task("New task from the editor")
    check(Set(planner.entries.keys) == Set([saved.id, editorTask.id]), "Classified an old or agent-created task")
    // Wait for the serial planner itself, independent of the speed of a
    // loaded simulator host. A missing call, duplicate or wrong order fails.
    var planning: Bool {
        planner.entries.values.contains { if case .checking = $0.phase { true } else { false } }
    }
    check(connection.runningCount == 0, "Automatic title checks should never look like assignments")
    for _ in 0..<100 where planning { spin(0.05) }
    check(!planning, "Title checks are still running")
    check(classified == [title, editorTask.text] && planner.entries.count == 2, "Unexpected classifications \(classified)")
    check(connection.attentionCount == 0 && connection.banner == nil && connection.handoffs.isEmpty,
          "No alert or badge for an unsent suggestion, even with unanswered questions")
    let delegate = NotificationDelegate()
    var opened: [UUID] = []
    connection.wireNotices(delegate: delegate) { opened.append($0) }
    let questionID = planner.entries[saved.id]!.brief!.id
    delegate.onHandoffResponse?(questionID)
    check(opened == [saved.id], "A notification delivered by an earlier version still resolves to the right clarification")
    planner.dismiss(editorTask.id)
    saved.text = "Changed destination"
    try store.persistChanges()
    check(planner.entries.isEmpty, "The original title no longer matches")
    delegate.onHandoffResponse?(questionID)
    check(opened == [saved.id], "An outdated notification reopened the wrong task")
    let failed = Store(context: ModelContext(container), commitContext: { _ in throw CocoaError(.fileWriteNoPermission) })
    failed.connectHandoffs(connection)
    let rolledBack = try? failed.saveCapture(.init(title: "Must not leave"), destinationID: home.id)
    spin(0.1)
    check(rolledBack == nil && classified.count == 2 && planner.entries.isEmpty, "A failed save sent the title")
    store.connectHandoffs(connection)
    planner.delay = .seconds(30)
    _ = task("Queued title")
    check(planning && connection.runningCount == 0, "A new task is silently waiting for its check")
    planner.setAutomatic(false)
    check(!planning && connection.runningCount == 0 && classified.count == 2, "Turning off stopped queued title checks")
}

// MARK: - ChatGPT review and Undo

do {
    let task = task("Plan a short walk")
    store.setNote("Leave before noon.", for: task)
    let manager = UndoManager()
    manager.groupsByEvent = false
    let request = TaskHandoff(taskID: task.id, listID: home.id, title: task.text, note: nil,
                              instructions: "", action: .checklist, agent: .codex, model: "test")
    let steps = try HandoffDraft(text: #"{"tasks":["Choose a route","Pack a snack","Print the map"]}"#, action: .checklist)
    var review = HandoffEdit(request: request, result: steps, placement: .steps, excluded: [2])
    let children = { store.children(of: task.id, listID: home.id) }
    check(store.handoffConflict(review) == nil && children().isEmpty, "Review doesn't write tasks")
    func edited(_ title: String) -> HandoffEdit {
        var result = steps
        result.tasks[1] = title
        return HandoffEdit(request: request, result: result, placement: .steps, excluded: [2])
    }
    check(!store.applyHandoff(edited(" Choose a route  "), undoManager: nil), "Editing cannot introduce a duplicate")
    check(!store.applyHandoff(edited("   "), undoManager: nil), "Reject empty selected titles")
    manager.beginUndoGrouping()
    check(store.applyHandoff(review, undoManager: manager), "Insert approved steps")
    manager.endUndoGrouping()
    check(children().map(\.text) == ["Choose a route", "Pack a snack"] &&
          children().allSatisfy { $0.source?.agentName == "Codex" }, "Only selected steps are filed, in order, attributed")
    check(!store.applyHandoff(review, undoManager: nil), "No duplicate steps on a repeated apply")
    manager.undo()
    check(children().isEmpty && task.note == "Leave before noon.", "One Undo takes back the entire checklist")
    manager.redo()
    check(children().map(\.text) == review.titles, "Redo puts the selected steps back")
    let leaf = store.insertChild(text: "Check the weather", of: children()[0], at: .last)
    let nested = TaskHandoff(taskID: leaf.id, listID: home.id, title: leaf.text, note: nil, instructions: "",
                             action: .checklist, agent: .chatGPT, model: "test")
    var deepEdit = HandoffEdit(request: nested, result: steps, placement: .steps, excluded: [])
    check(!store.applyHandoff(deepEdit, undoManager: nil), "No third level of steps from an agent")
    deepEdit.placement = .list
    check(store.handoffConflict(deepEdit) == nil, "A deeply nested task can still create top-level tasks")
    review.placement = .list
    review.excluded = [0, 1]
    check(store.applyHandoff(review, undoManager: nil), "Can file a to-do directly in the same list")
    check(store.children(of: nil, listID: home.id).contains { $0.text == "Print the map" && $0.source?.agentName == "Codex" },
          "To-do filed at the top level, not under the source")
    let research = TaskHandoff(taskID: task.id, listID: home.id, title: task.text, note: task.note,
                               instructions: "", action: .research, agent: .chatGPT, model: "test")
    let result = try HandoffDraft(text: "Use the east gate.", action: .research,
                                    sources: [.init("https://example.org/park", title: "Park", end: 18)!], searched: true)
    let edit = HandoffEdit(request: research, result: result, placement: .steps, excluded: [])
    manager.beginUndoGrouping()
    check(store.applyHandoff(edit, undoManager: manager), "Research appended")
    manager.endUndoGrouping()
    check(task.note == "Leave before noon.\n\nUse the east gate. [1]\n\n[1] Park\nhttps://example.org/park" && !task.isCompleted,
          "Preserve the user's note, keep sources, never finish the task")
    manager.undo()
    check(task.note == "Leave before noon.", "Undo appending research")
    let tableText = "Stay | Location\n--- | ---\nQuay House | Ferry terminal"
    let table = try HandoffDraft(text: tableText, action: .research,
                                  sources: [.init("https://example.org/stays", title: "Lodgings", end: tableText.count)!], searched: true)
    let comparison = HandoffEdit(request: research, result: table, placement: .steps, excluded: [])
    manager.beginUndoGrouping()
    check(store.applyHandoff(comparison, undoManager: manager), "Append a comparison")
    manager.endUndoGrouping()
    check(task.note.contains("Quay House\nLocation — Ferry terminal [1]") && !task.note.contains("|"),
          "Append a clean, cited note rather than Markdown table syntax")
    manager.undo()
    check(task.note == "Leave before noon.", "Undo the entire comparison in one step")
    store.setNote("Changed elsewhere", for: task)
    check(!store.applyHandoff(edit, undoManager: nil) && task.note == "Changed elsewhere", "Recheck the shared note")
    store.setNote("Leave before noon.", for: task)
    store.setText("Different plan", for: task)
    check(!store.applyHandoff(edit, undoManager: nil), "Refuse a stale title")
    store.setText(request.title, for: task)
    let refusing = Store(context: ModelContext(container), commitContext: { _ in throw CocoaError(.fileWriteNoPermission) })
    check(!refusing.applyHandoff(edit, undoManager: nil), "Never report a failed save as applied")
    check(refusing.block(id: task.id)?.note == "Leave before noon." && !refusing.hasUnsavedChanges, "Roll back failed note")
    check(store.trashBlocks([task], undoManager: nil) && !store.applyHandoff(edit, undoManager: nil),
          "Never apply to a trashed task")
}

print("✅ \(checks) Mac workflow checks passed")
