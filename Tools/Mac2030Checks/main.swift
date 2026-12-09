import AppKit
import Foundation
import SwiftData

// The Mac's 2030 milestone 3 through the app's own Workbench: the Calendar's
// hours, free time and Plan, Focus's pomodoro over the work session, and the
// rest of the milestone's surfaces as they land. Built with the whole app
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

// MARK: - The app

_ = NSApplication.shared

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self,
                     WorkSession.self, CompletionRecord.self, SchedulePlacement.self])
let configuration = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("Mac2030.store"), cloudKitDatabase: .none)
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

let essay = task("Draft the engineering excellence proposal")
let first = task("Collect the team's pain points", parent: essay)
_ = task("Pick three pillars", parent: essay)
store.toggleCompletion(first)
store.save()

check(NXFocus.clock(18 * 60 + 42) == "18:42" && NXFocus.clock(0.2) == "0:01" && NXFocus.clock(0) == "0:00",
      "the timer's words, rounded up so 0:00 is the end")
var sample = NXFocus(taskID: essay.id, round: 2, runningSince: nil, banked: 6 * 60 + 18)
check(sample.remaining(at: .now) == 18 * 60 + 42 && sample.isPaused, "paused, the clock holds what's left")
check(sample.spoken(at: .now) == "18 minutes 42 seconds left of a 25-minute pomodoro", "the ring's label, as the design's")
check(sample.next == "then a 5-min break", "a round says what follows it")
sample.round = 4
check(sample.next == "last round", "the fourth is the last")
sample.phase = .rest
check(sample.length == NXFocus.restLength, "a break is five minutes")

workbench.openFocus(on: essay.id)
check(workbench.focus?.taskID == essay.id && workbench.focus?.round == 1 && workbench.focus?.phase == .focus,
      "Focus opens on the task, round one")
check(coordinator.activeSession?.taskID == essay.id, "and work starts on it")
let opened = Date.now
workbench.toggleFocusPause(now: opened.addingTimeInterval(60))
check(workbench.focus?.isPaused == true && coordinator.activeSession == nil, "Pause stops the clock and the work together")
check(abs((workbench.focus?.remaining(at: .now.addingTimeInterval(600)) ?? 0) - (NXFocus.focusLength - 60)) < 2,
      "paused, the time left doesn't move")
workbench.toggleFocusPause()
check(workbench.focus?.isPaused == false && coordinator.activeSession?.taskID == essay.id, "and Play goes on with both")
workbench.skipFocusPhase()
check(workbench.focus?.phase == .rest && workbench.focus?.round == 1 && coordinator.activeSession == nil,
      "Skip to break: the round gives way to its break, and the work pauses")
workbench.checkFocus()
check(workbench.focus?.phase == .rest, "a break's paused work keeps Focus open")
workbench.skipFocusPhase()
check(workbench.focus?.phase == .focus && workbench.focus?.round == 2 && coordinator.activeSession?.taskID == essay.id,
      "past the break, round two, and the work goes on")
workbench.shrinkFocus()
check(workbench.focus?.shrunk == true, "Shrink to menu bar keeps it running out of the window")
workbench.expandFocus()
check(workbench.focus?.shrunk == false, "and the menu bar brings it back")
workbench.focus?.round = NXFocus.rounds
workbench.advanceFocus()
check(workbench.focus == nil && coordinator.activeSession == nil, "the last round ends Focus and pauses the work")

// Opening Focus on its own task brings it back as it is, round and all.
workbench.openFocus(on: essay.id)
workbench.focus?.round = 3
workbench.shrinkFocus()
workbench.openFocus(on: essay.id)
check(workbench.focus?.round == 3 && workbench.focus?.shrunk == false, "Focus on the same task again comes back as it was")
// A pause made elsewhere (the notch, the menu bar, the Mac sleeping) stops the clock, and work going on starts it.
coordinator.pause(reason: "Away from the Mac")
workbench.syncFocusWithWork()
check(workbench.focus?.isPaused == true, "work paused elsewhere pauses Focus's clock")
let heldLeft = workbench.focus?.remaining(at: .now) ?? 0
spin(0.2)
check(abs((workbench.focus?.remaining(at: .now) ?? 0) - heldLeft) < 0.01, "and it holds while the work does")
_ = coordinator.start(task: essay)
workbench.syncFocusWithWork()
check(workbench.focus?.isPaused == false, "work going on starts it again")
// Kept across launches.
check(workbench.savedFocus?.focus.taskID == essay.id && workbench.savedFocus?.focus.round == 3, "Focus is kept as it runs")
let kept = NXFocus.Saved(focus: NXFocus(taskID: essay.id, round: 2, phase: .focus, runningSince: Date.now.addingTimeInterval(-300),
                                        banked: 60), savedAt: Date.now.addingTimeInterval(-120))
workbench.stopWork()
workbench.checkFocus()
check(workbench.focus == nil && workbench.savedFocus == nil, "and forgotten once it ends")
// A relaunch finds the work kept, paused.
_ = coordinator.start(task: essay)
coordinator.pause(reason: "Openlist quit")
workbench.restoreFocus(from: kept)
check(workbench.focus?.round == 2 && workbench.focus?.isPaused == true && workbench.focus?.shrunk == true
      && abs((workbench.focus?.banked ?? 0) - 240) < 1, "a relaunch brings back its round and time, paused in the menu bar")
workbench.endFocus()
let shelved = store.createList(title: "Shelved", icon: "📦", accent: .brown, in: store.defaultSection())
shelved.isArchived = true
let shelvedTask = task("In an archived list", in: shelved)
workbench.openFocus(on: shelvedTask.id)
check(workbench.focus == nil, "work that can't start opens no Focus")

workbench.openFocus(on: essay.id)
workbench.stopWork()
workbench.checkFocus()
check(workbench.focus == nil, "work stopped from the notch ends Focus, shrunk or not")
workbench.openFocus(on: essay.id)
workbench.endFocus()
check(workbench.focus == nil && coordinator.activeSession == nil && workbench.workTask == nil, "Stop ends the work and Focus")
let done = task("Already done")
store.toggleCompletion(done)
store.save()
workbench.openFocus(on: done.id)
check(workbench.focus == nil, "a done task opens no Focus")

// MARK: - Agent changes on Today

let log = AgentChangeLog(store: store, fileURL: nil)
let todayStart = Calendar.current.startOfDay(for: .now)
let added = task("Pick two pilot teams")
store.setDueDate(Calendar.current.date(byAdding: .day, value: 9, to: todayStart), for: added)
log.record(.added, taskID: added.id, title: added.text, agent: "Claude", before: nil, after: AgentTaskState(added))
let flights = task("Book Lisbon flights")
store.setDueDate(todayStart, for: flights)
let flightsBefore = AgentTaskState(flights)
let tuesday = Calendar.current.date(byAdding: .day, value: 3, to: todayStart)!
store.setDueDate(tuesday, for: flights)
log.record(.moved, taskID: flights.id, title: flights.text, agent: "Claude", before: flightsBefore, after: AgentTaskState(flights))
check(log.review?.summary == "Claude added 1 task and moved 1", "the banner's words")
let movedWords = NXAgentWords.when(log.change(for: flights.id)!, task: flights, now: .now)
check(movedWords.before == "Today" && movedWords.after == TaskWhen.day(tuesday).label(now: .now),
      "a moved row says Today → its new day")
check(NXAgentWords.when(log.change(for: added.id)!, task: added, now: .now).before == nil, "an added row says only its day")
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
check(NextInboxScreen.countText(3) == "3 captures to file" && NextInboxScreen.countText(0, meetings: 1) == "1 meeting to file"
      && NextInboxScreen.countText(1, meetings: 2) == "1 capture and 2 meetings to file" && NextInboxScreen.countText(0) == "Nothing to file",
      "the Inbox counts its meetings beside its captures")
check(NXAgentBanner.ago(Date.now.addingTimeInterval(-125), now: .now) == "2 min ago"
      && NXAgentBanner.ago(Date.now, now: .now) == "just now", "and when it happened")
check(log.undo(log.change(for: flights.id)!.id) && flights.dueDate == todayStart, "Undo this puts the day back")
check(log.review?.summary == "Claude added 1 task", "and the banner's count goes down")
log.keep()
check(log.review == nil && store.block(id: added.id) != nil, "Keep ends the review and keeps what was added")

// MARK: - Suggested steps

let offer = NXStepOffer()
offer.assumesAvailable = true
var asked: [String] = []
offer.suggest = { title, _ in
    asked.append(title)
    try? await Task.sleep(for: .milliseconds(80))
    return ["Book flights", "Find a place in Alfama", "Pack"]
}
let trip = task("Lisbon trip")
offer.ask(.task(trip.id), title: "Lisbon tr", after: 0.05)
offer.ask(.task(trip.id), title: "Lisbon trip", after: 0.05)
spin(0.5)
check(asked == ["Lisbon trip"], "typing on asks again, and the half-typed title is never asked")
check(offer.shows(.task(trip.id)) && offer.steps.map(\.text) == ["Book flights", "Find a place in Alfama", "Pack"],
      "the steps arrive for the task")
var keptSteps: [String] = []
offer.keep(offer.steps[0].id) { keptSteps.append($0) }
check(keptSteps == ["Book flights"] && offer.steps[0].kept, "✓ adds the step and turns its ring solid")
offer.settle(offer.steps[0].id)
check(offer.steps.count == 2, "then it leaves the offer, a task of its own")
offer.dismiss(offer.steps[0].id)
check(offer.steps.map(\.text) == ["Pack"], "× takes a step away")
offer.keepAll { keptSteps.append($0) }
check(keptSteps == ["Book flights", "Pack"] && !offer.shows(.task(trip.id)), "Keep all adds the rest and ends the offer")
offer.ask(.task(trip.id), title: "Lisbon trip", after: 0.05)
spin(0.3)
offer.dismissAll()
offer.ask(.task(trip.id), title: "Lisbon trip", after: 0.05)
spin(0.3)
check(!offer.shows(.task(trip.id)), "Dismiss doesn't offer the same title again")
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
check(StepSuggester.suggestsSteps(forTask: "Plan the Lisbon trip") && !StepSuggester.suggestsSteps(forTask: "Call the notary"),
      "a title that reads like a project gets steps; a single action doesn't")

// MARK: - Meeting notes

let meetingStart = Date.now.addingTimeInterval(-3600)
let friday = Calendar.current.date(byAdding: .day, value: 6, to: todayStart)!
let heard = MeetingNotes(title: "SE community sync", summary: "Two teams pilot the scorecard in January.",
                         actionItems: [.init(title: "Draft the excellence proposal", day: friday),
                                       .init(title: "Move demos to alternate Thursdays", day: nil)],
                         transcript: "One. Two. Three. Four. Five. Six.", startedAt: meetingStart, duration: 32 * 60, usedIntelligence: true)
let meetingDoc = store.createMeeting(from: heard, deviceID: "this-mac", yourNotes: "Keep to five measures.")!
check(meetingDoc.waitsInInbox && meetingDoc.title == "SE community sync" && meetingDoc.summary == heard.summary,
      "the notes are a document named for the meeting, waiting in the Inbox, its summary the document's")
check(meetingDoc.meeting?.eyebrow(thisDevice: "this-mac", waitsInInbox: true) == "Meeting · 32 min · recorded on this Mac · in Inbox",
      "its eyebrow, as MacMeeting's")
let items = store.meetingActionItems(of: meetingDoc)
check(items.map(\.text) == ["Draft the excellence proposal", "Move demos to alternate Thursdays"], "each action item a task, in order")
check(items[0].dueDate == friday && items[1].dueDate == nil, "on the day said for it")
check(items.allSatisfy { TaskSource.decode($0.sourceData)?.kind == .meeting && TaskSource.decode($0.sourceData)?.title == "SE community sync" },
      "and each comes from the meeting")
check(store.meetingNotesBlocks(of: meetingDoc).map(\.text) == ["Keep to five measures."], "your notes under their heading")
let transcriptHeading = store.children(of: nil, listID: meetingDoc.id).first { $0.text == Store.meetingTranscriptHeading }
check(transcriptHeading?.isCollapsed == true && store.meetingTranscript(of: meetingDoc).map(\.text) == ["One. Two. Three. Four.", "Five. Six."],
      "the transcript in paragraphs under a folded Transcript")
check(store.meetingsWaitingInInbox().map(\.id) == [meetingDoc.id], "the Inbox has it to file")
check(Store.transcriptParagraphs("  ") == [], "no transcript, no paragraphs")
check(NXMeetingSession.eventUnderWay([
    FixedBusyTime(id: "a", title: "Standup", start: Date.now.addingTimeInterval(-3600), end: Date.now.addingTimeInterval(-1800)),
    FixedBusyTime(id: "b", title: "SE community sync", start: Date.now.addingTimeInterval(-600), end: Date.now.addingTimeInterval(1200)),
    FixedBusyTime(id: "c", title: "Busy", start: Date.now.addingTimeInterval(-300), end: Date.now.addingTimeInterval(600), isBusyOnly: true),
], at: .now)?.title == "SE community sync", "a recording is named after the meeting under way, not busy time")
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

let named = NXCommandPanel.sections(hits: [], query: "record", picksList: false, selectedCount: 0, lists: [], currentListIDs: [],
                                    commands: [.recordMeeting])
check(named.map(\.title) == ["Commands"] && named.first?.items == [.command(.recordMeeting)], "⌘K finds Record meeting by name")
check(NXCommandPanel.sections(hits: [], query: "", picksList: false, selectedCount: 0, lists: [], currentListIDs: [],
                              commands: [.recordMeeting]).isEmpty, "and lists it only when it's asked for")
check(NXAppCommand.stopRecording.title == "Stop recording meeting", "while one records, it stops it")

// MARK: - Overlaps

let cascade0 = CalendarFreeTime.lane(0, of: 2, in: 108), cascade1 = CalendarFreeTime.lane(1, of: 2, in: 108)
check(cascade0.cascades && cascade0.x == 3 && cascade0.width == 102 && cascade1.x == 15 && cascade1.width == 90,
      "in a narrow day, overlapping items cascade: the first full width, the next 12pt in over it")
let sideBySide = CalendarFreeTime.lane(1, of: 2, in: 200)
check(!sideBySide.cascades && sideBySide.x == 102 && sideBySide.width == 96, "with room, they sit side by side")
check(CalendarFreeTime.lane(0, of: 1, in: 108) == (x: 3, width: 102, cascades: false), "alone, an item takes the day")
let crowded = (0..<8).map { CalendarFreeTime.lane($0, of: 8, in: 108) }
check(crowded.allSatisfy { $0.width >= CalendarFreeTime.cascadeMinimumWidth && $0.x + $0.width <= 105.01 }
      && crowded[7].x > crowded[6].x,
      "eight at once: the step shrinks so the last still shows 56pt, inside the day")
check(CalendarFreeTime.lane(1, of: 3, in: 0).width == 0 && CalendarFreeTime.lane(2, of: 3, in: 4).width == 0,
      "a day with no width draws nothing, never less")
typealias DayItem = CalendarFreeTime.DayItem
// In a narrow day (108pt, under two 84pt lanes), at 64pt an hour.
let together = CalendarFreeTime.day([DayItem(id: "a", top: 64, height: 64, lane: 0, laneCount: 2),
                                     DayItem(id: "b", top: 64, height: 32, lane: 1, laneCount: 2)], width: 108)
check(together.frames["a"].map { ($0.x, $0.width, $0.shared) == (3, 50, true) } == true
      && together.frames["b"].map { ($0.x, $0.width, $0.shared) == (55, 50, true) } == true && together.overflows.isEmpty,
      "two starting together share the day's width evenly, side by side, the first lane's too")
// Three at 10:00 where two can't fit beside a pill: the work stays, then meetings.
let crowd = [DayItem(id: "meeting", top: 64, height: 32, lane: 0, laneCount: 3, priority: 1),
             DayItem(id: "task", top: 64, height: 32, lane: 1, laneCount: 3, priority: 2),
             DayItem(id: "working", top: 64, height: 32, lane: 2, laneCount: 3, priority: 0)]
let three = CalendarFreeTime.day(crowd, width: 108)
check(Set(three.frames.keys) == ["working"] && three.overflows.count == 1
      && three.overflows[0].hidden == ["meeting", "task"] && three.overflows[0].ids == ["meeting", "task", "working"],
      "past what fits, the work going on stays in view and the rest, in time order, are a +N")
let threeWider = CalendarFreeTime.day(crowd, width: 124)
check(Set(threeWider.frames.keys) == ["meeting", "working"] && threeWider.overflows.first?.hidden == ["task"],
      "with room for two, the work and the meeting stay, before another task")
let pill = three.overflows[0]
check(pill.x >= 3 && pill.x + pill.width <= 105 && pill.top == 64 && pill.height == Double(CalendarFreeTime.overflowHeight),
      "the +N is a pill at their top, inside the day, never as tall as what it stands for")
let none = CalendarFreeTime.day(crowd, width: 0)
check(none.overflows.isEmpty && none.frames.values.allSatisfy { $0.x >= 0 && $0.width == 0 },
      "a day with no width draws nothing, and no pill")
let wide = CalendarFreeTime.day((0..<3).map { DayItem(id: "\($0)", top: 64, height: 32, lane: $0, laneCount: 3) }, width: 260)
check(wide.frames.count == 3 && wide.overflows.isEmpty && wide.frames.values.allSatisfy { !$0.shared },
      "with room for lanes, three sit side by side as they always did")
// An hour's meeting beside four back-to-back quarter hours: two columns, no pill.
let quarters = CalendarFreeTime.day([DayItem(id: "hour", top: 1, height: 62, end: 65, lane: 0, laneCount: 2, priority: 1)]
                                    + (0..<4).map { DayItem(id: "q\($0)", top: 1 + 16 * Double($0), height: 18, end: 17 + 16 * Double($0),
                                                            lane: 1, laneCount: 2) }, width: 108)
check(quarters.overflows.isEmpty && quarters.frames["hour"]?.x == 3
      && (0..<4).allSatisfy { quarters.frames["q\($0)"].map { $0.x == 55 && $0.width == 50 } == true },
      "back-to-back quarter hours beside an hour's meeting take turns in one column, none in a +N")
// One starting later while every column's busy cascades in, past what's going on, and over it.
let staggered = CalendarFreeTime.day([DayItem(id: "long", top: 0, height: 128, lane: 0, laneCount: 3),
                                      DayItem(id: "mid", top: 20, height: 64, lane: 1, laneCount: 3),
                                      DayItem(id: "late", top: 40, height: 64, lane: 2, laneCount: 3)], width: 108)
check(staggered.frames["mid"].map { $0.x == 15 && $0.over && !$0.shared } == true
      && staggered.frames["late"].map { $0.x == 27 && $0.over } == true
      && staggered.frames["long"]!.layer < staggered.frames["mid"]!.layer && staggered.frames["mid"]!.layer < staggered.frames["late"]!.layer,
      "starting 20 minutes on, each cascades in over the one before, drawn over it")
// The overlap layout hands lane 0 back to a later item while lane 1 still runs: it's still drawn over and past it.
let reused = CalendarFreeTime.day([DayItem(id: "first", top: 0, height: 32, lane: 0, laneCount: 2),
                                   DayItem(id: "running", top: 20, height: 100, lane: 1, laneCount: 2),
                                   DayItem(id: "after", top: 60, height: 40, lane: 0, laneCount: 2)], width: 108)
check(reused.frames["after"].map { $0.x > reused.frames["running"]!.x && $0.layer > reused.frames["running"]!.layer } == true,
      "a later item in a lane handed back is indented past, and over, one still going")
let afterTogether = CalendarFreeTime.day([DayItem(id: "p", top: 0, height: 128, lane: 0, laneCount: 3),
                                          DayItem(id: "q", top: 0, height: 128, lane: 1, laneCount: 3),
                                          DayItem(id: "r", top: 40, height: 40, lane: 2, laneCount: 3)], width: 108)
check(afterTogether.frames["r"].map { $0.x == 15 && $0.over && !$0.shared } == true,
      "and one after a pair cascades in over them")
let reading = [together.frames["a"]!.reading, together.frames["b"]!.reading, staggered.frames["long"]!.reading,
               staggered.frames["mid"]!.reading]
check(reading == [0, 1, 0, 1] && three.overflows[0].reading > three.frames["working"]!.reading,
      "VoiceOver reads top to bottom, then left to right, the pill in its place")
// A meeting from 10:00 to 14:00 with two quarter-hour tasks at 10:00, and a meeting at 13:30
// in the column a task leaves: it's drawn at 13:30, never folded into the pill at 10:00.
let longDay = { (late: Int) in
    CalendarFreeTime.day([DayItem(id: "B", top: 65, height: 254, end: 321, lane: 0, laneCount: 3, priority: 1),
                          DayItem(id: "A", top: 65, height: 18, end: 81, lane: 1, laneCount: 3),
                          DayItem(id: "C", top: 65, height: 18, end: 81, lane: 2, laneCount: 3),
                          DayItem(id: "M", top: 289, height: 30, end: 321, lane: 1, laneCount: 3, priority: late)], width: 108)
}
let laterMeeting = longDay(1)
check(laterMeeting.frames["M"].map { $0.x > laterMeeting.frames["B"]!.x && $0.over && $0.layer > laterMeeting.frames["B"]!.layer } == true
      && laterMeeting.overflows.map(\.hidden) == [["A", "C"]],
      "a later item never lands in a column the pill hides: it cascades in at its own time")
let laterWork = longDay(0)
check(laterWork.frames["M"] != nil && laterWork.overflows.map(\.hidden) == [["A", "C"]], "nor does work going on that starts later")
let atOnce = CalendarFreeTime.day([DayItem(id: "long", top: 0, height: 200, lane: 0, laneCount: 3),
                                   DayItem(id: "z1", top: 50, height: 18, end: 50, lane: 1, laneCount: 3),
                                   DayItem(id: "z2", top: 50, height: 18, end: 50, lane: 2, laneCount: 3)], width: 108)
check(atOnce.frames["z1"].map { $0.x != atOnce.frames["z2"]!.x } == true, "two items with no length at one time sit apart")
let justUnder = CalendarFreeTime.day([DayItem(id: "x", top: 0, height: 100, lane: 0, laneCount: 2),
                                      DayItem(id: "y", top: 17.9, height: 50, lane: 1, laneCount: 2)], width: 108)
let justAt = CalendarFreeTime.day([DayItem(id: "x", top: 0, height: 100, lane: 0, laneCount: 2),
                                   DayItem(id: "y", top: 18, height: 50, lane: 1, laneCount: 2)], width: 108)
check(justUnder.frames["y"]?.shared == true && justAt.frames["y"].map { !$0.shared && $0.over } == true,
      "17.9pt apart they start together; 18pt apart the later one cascades")
check(three.overflows[0].layer >= crowd.count, "the pill draws over every item")
check(NXCal.moreHeight(rows: 3) == 110 && NXCal.moreHeight(rows: 40) == 334, "the +N list fits its rows, and scrolls past ten")
let blockAt = { (id: String, task: UUID, minute: Int) in
    PlannedBlock(id: id, taskID: task, occurrenceID: UUID(), start: todayStart.addingTimeInterval(Double(minute) * 60),
                 end: todayStart.addingTimeInterval(Double(minute + 30) * 60), isPinned: false, placementID: UUID(), conflicts: [])
}
let shownTask = UUID(), pilledTask = UUID()
check(NextCalendarScreen.blockRows([blockAt("shown", shownTask, 600), blockAt("pilled", pilledTask, 600)], from: todayStart,
                                   to: todayStart.addingTimeInterval(86_400), pilled: ["pilled"]) == [shownTask],
      "J/K passes by a block in a +N pill")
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
check(!workbench.captureLists.contains { $0.id == waitingNotes.id }, "so capture's @ and voice's lists don't offer them")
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
let flushStarted = Date()
check(spotlight.flush() && Date().timeIntervalSince(flushStarted) < 0.4 && !spotlight.isPending,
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

// MARK: - Agent undo, each kind

let agentLog = AgentChangeLog(store: store, fileURL: nil)
let addedByAgent = task("Book a room for the January kickoff")
agentLog.record(.added, taskID: addedByAgent.id, title: addedByAgent.text, agent: "Claude", before: nil, after: AgentTaskState(addedByAgent))
check(agentLog.undo(agentLog.change(for: addedByAgent.id)!.id) && store.block(id: addedByAgent.id) == nil, "Undo takes an added task away")
let finishedByAgent = task("Send the agenda")
let openState = AgentTaskState(finishedByAgent)
store.toggleCompletion(finishedByAgent)
store.save()
agentLog.record(.completed, taskID: finishedByAgent.id, title: finishedByAgent.text, agent: "Claude", before: openState,
                after: AgentTaskState(finishedByAgent))
check(agentLog.undo(agentLog.change(for: finishedByAgent.id)!.id) && !finishedByAgent.isCompleted, "Undo reopens a task it completed")
let trashedByAgent = task("Old draft")
let liveState = AgentTaskState(trashedByAgent)
_ = store.trashBlocks([trashedByAgent])
agentLog.record(.trashed, taskID: trashedByAgent.id, title: trashedByAgent.text, agent: "Claude", before: liveState, after: nil,
                trashID: store.blockIncludingTrash(id: trashedByAgent.id)?.trashID)
check(agentLog.undo(agentLog.change(for: trashedByAgent.id)!.id) && store.block(id: trashedByAgent.id) != nil, "Undo restores a task it trashed")
let editedByAgent = task("Draft the outline")
let titled = AgentTaskState(editedByAgent)
store.setText("Draft the excellence outline", for: editedByAgent)
store.save()
agentLog.record(.edited, taskID: editedByAgent.id, title: editedByAgent.text, agent: "Claude", before: titled, after: AgentTaskState(editedByAgent))
check(agentLog.undo(agentLog.change(for: editedByAgent.id)!.id) && editedByAgent.text == "Draft the outline", "Undo puts an edit back")
let movedA = task("Pack"), movedB = task("Print tickets")
for moved in [movedA, movedB] {
    let before = AgentTaskState(moved)
    store.setDueDate(tuesday, for: moved)
    agentLog.record(.moved, taskID: moved.id, title: moved.text, agent: "Claude", before: before, after: AgentTaskState(moved))
}
check(agentLog.undoAll() == 2 && agentLog.review == nil && movedA.dueDate == nil && movedB.dueDate == nil, "Undo all puts every change back")

// MARK: - A kept step's beat

let beat = NXStepOffer()
beat.assumesAvailable = true
beat.suggest = { _, _ in ["Book flights", "Pack"] }
let lisbon = task("Plan the Lisbon trip")
beat.ask(.task(lisbon.id), title: "Plan the Lisbon trip", after: 0)
spin(0.2)
beat.keep(beat.steps[0].id) { _ in }
check(beat.shows(.task(lisbon.id)) && beat.steps.first?.kept == true, "a kept step stays while its ring goes solid")
beat.dismissAll()
check(beat.shows(.task(lisbon.id)) && beat.steps.map(\.text) == ["Book flights"], "Dismiss doesn't cut its beat short")
beat.dismiss(beat.steps[0].id)
check(beat.shows(.task(lisbon.id)) && beat.steps.count == 1, "nor does × on the kept step")
beat.settle(beat.steps[0].id)
check(!beat.shows(.task(lisbon.id)), "then it settles and the offer ends")

// MARK: - Quitting

workbench.openFocus(on: essay.id)
let started = workbench.focus!.runningSince!
// Twenty minutes into the round, and kept last when it started: a change
// to `focus` keeps it too, so the stale copy is written after.
workbench.focus?.runningSince = started.addingTimeInterval(-1200)
NXFocus.Saved.write(workbench.focus, to: defaults, at: started.addingTimeInterval(-1200))
check(workbench.savedFocus.map { abs($0.savedAt.timeIntervalSince(started) + 1200) < 1 } == true,
      "(the copy kept is twenty minutes old before quitting)")
let meetingBeforeQuit = workbench.meeting
meetingBeforeQuit.review(.recording(since: .now))
NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
spin(0.2)
let keptAtQuit = workbench.savedFocus
check(keptAtQuit.map { abs($0.savedAt.timeIntervalSinceNow) < 2 } == true, "quitting keeps Focus with the time it quit")
check(meetingBeforeQuit.phase == .idle, "and stops a recording")
workbench.focus = nil
workbench.restoreFocus(from: keptAtQuit)
check(workbench.focus.map { abs($0.banked - 1200) < 3 } == true, "so a relaunch picks up twenty minutes in, not at 25:00")
workbench.focus = nil
NXFocus.Saved.write(NXFocus(taskID: lisbon.id, runningSince: .now), to: defaults)
workbench.restoreFocus(from: workbench.savedFocus)
check(workbench.focus == nil && workbench.savedFocus == nil, "kept Focus on a task that isn't the work is forgotten")

print("✅ \(checks) Mac 2030 checks passed")
