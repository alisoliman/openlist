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

print("✅ \(checks) Mac 2030 checks passed")
