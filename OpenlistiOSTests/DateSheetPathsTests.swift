//
//  DateSheetPathsTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// The date sheet where the old date picker was: a task page's date and
/// deadline, the morning walk, and Filing's day.
@MainActor
struct DateSheetPathsTests {
    // MARK: The task page

    @Test func shortcutsFollowTheActiveFieldEvenWithDifferentTimes() {
        let calendar = TestClock.calendar, now = TestClock.mockupNow
        let today = TaskWhen.today(now: now, calendar: calendar)
        let tonight = TaskWhen.tonight(now: now, calendar: calendar)
        let tomorrow = TaskWhen.tomorrow(now: now, calendar: calendar)
        let first = Block(kind: .task, text: "First")
        let second = Block(kind: .task, text: "Second")
        first.when = .day(now, hour: 9, calendar: calendar)
        second.when = .day(now, hour: 10, calendar: calendar)
        first.deadline = tomorrow.date
        second.deadline = tomorrow.date
        let timed = TaskDateSelection(tasks: [first, second], calendar: calendar)
        #expect(timed.selects(today, deadline: false, calendar: calendar))
        #expect(!timed.selects(tonight, deadline: false, calendar: calendar))
        #expect(timed.selects(tomorrow, deadline: true, calendar: calendar))
        #expect(!timed.selects(today, deadline: true, calendar: calendar))
        second.when = tonight
        second.deadline = today.date
        let mixed = TaskDateSelection(tasks: [first, second], calendar: calendar)
        #expect(!mixed.selects(today, deadline: false, calendar: calendar))
        #expect(!mixed.selects(tonight, deadline: false, calendar: calendar))
        #expect(!mixed.selects(tomorrow, deadline: true, calendar: calendar))
        let evening = TaskDateSelection(when: tonight, deadline: today.date, calendar: calendar)
        #expect(evening.selects(tonight, deadline: false, calendar: calendar))
        #expect(!evening.selects(today, deadline: false, calendar: calendar))
        #expect(!evening.selects(tonight, deadline: true, calendar: calendar))
        #expect(evening.selects(today, deadline: true, calendar: calendar))
        let someday = TaskDateSelection(when: .someday, deadline: nil, calendar: calendar)
        #expect(someday.selects(.someday, deadline: false, calendar: calendar))
        #expect(!someday.selects(.someday, deadline: true, calendar: calendar))
    }

    /// The page's deadline opens the sheet with its Deadline row on; its
    /// date, and every row, with it off.
    @Test func aDeadlineOpensTheSheetOnItsDeadline() {
        let navigator = PhoneNavigator()
        let deadline = UUID(), day = UUID()
        navigator.openDateSheet([deadline], picksDeadline: true)
        #expect(navigator.dateSheet?.picksDeadline == true)
        navigator.openDateSheet([day])
        #expect(navigator.dateSheet?.ids == [deadline], "A second request must not replace the open sheet")
        navigator.dateSheet = nil
        navigator.openDateSheet([day])
        #expect(navigator.dateSheet?.ids == [day] && navigator.dateSheet?.picksDeadline == false)
    }

    /// A repeating task's day picked in the sheet asks there, as `setWhen`
    /// would: another day or the evening asks; Someday, the same day, or a
    /// task that doesn't repeat doesn't. A day tapped keeps its time.
    @Test func theSheetAsksAboutARepeatingTaskInItsPlace() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let now = phone.env.now
        let planters = try #require(phone.task("Ask Mika to water the planters"))
        let tomorrow = TaskWhen.tomorrow(now: now, calendar: calendar)
        let question = try #require(PhoneDateSheet.question(moving: planters, to: tomorrow, keepsTime: true, calendar: calendar))
        #expect(question.taskID == planters.id && calendar.isDate(question.to, inSameDayAs: tomorrow.date!))
        #expect(question.target == planters.when.moved(to: tomorrow.date!, calendar: calendar))
        #expect(PhoneDateSheet.question(moving: planters, to: .tonight(now: now, calendar: calendar), keepsTime: false,
                                        calendar: calendar) == nil, "Its own day's evening is the same day")
        #expect(PhoneDateSheet.question(moving: planters, to: .someday, keepsTime: false, calendar: calendar) == nil)
        #expect(PhoneDateSheet.question(moving: planters, to: .today(now: now, calendar: calendar), keepsTime: true,
                                        calendar: calendar) == nil)
        let tap = try #require(phone.task("Fix the dripping bathroom tap"))
        #expect(PhoneDateSheet.question(moving: tap, to: tomorrow, keepsTime: true, calendar: calendar) == nil)
        // Answered in the sheet: one step, with Undo.
        let due = planters.dueDate
        RepeatMoveQuestion.move(question, fromNowOn: false, env: phone.env)
        #expect(planters.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow.date!) } == true)
        #expect(phone.env.tray.message?.text.hasSuffix("just this time") == true)
        phone.env.tray.performAction()
        #expect(planters.dueDate == due)
    }

    /// The morning card greets by the hour, and not at all in the small hours.
    @Test func theMorningCardGreetsByTheHour() throws {
        let calendar = TestClock.calendar
        let day = calendar.startOfDay(for: TestClock.mockupNow)
        func at(_ hour: Int) throws -> Date { try #require(calendar.date(bySettingHour: hour, minute: 19, second: 0, of: day)) }
        #expect(MorningCard.hello(at: try at(2), calendar: calendar) == nil)
        #expect(MorningCard.hello(at: try at(5), calendar: calendar) == "Good morning.")
        #expect(MorningCard.hello(at: try at(13), calendar: calendar) == "Good afternoon.")
        #expect(MorningCard.hello(at: try at(20), calendar: calendar) == "Good evening.")
        let leftover = Block(kind: .task, text: "Reserve the tour")
        leftover.dueDate = calendar.date(byAdding: .day, value: -1, to: day)
        #expect(MorningCard.greeting(count: 1, leftovers: [leftover], now: try at(2), calendar: calendar)
                == "1 left from yesterday.")
        #expect(MorningCard.greeting(count: 1, leftovers: [leftover], now: try at(9), calendar: calendar)
                == "Good morning. 1 left from yesterday.")
    }

    /// The trays under a page's own date sheet stay quiet while it's up,
    /// counted by its id: a sheet that appears twice is still one, and its
    /// going leaves none.
    @Test func aPageDateSheetIsCountedOnce() throws {
        let phone = try TestPhone()
        let navigator = phone.navigator
        let sheet = UUID(), other = UUID()
        navigator.pageDateSheet(sheet, up: true)
        navigator.pageDateSheet(sheet, up: true)
        #expect(navigator.hasPageDateSheet)
        navigator.pageDateSheet(sheet, up: false)
        #expect(!navigator.hasPageDateSheet, "Appearing twice, gone once, is gone")
        navigator.pageDateSheet(other, up: false)
        #expect(!navigator.hasPageDateSheet)
    }

    /// With the Deadline row on, a typed day sets the deadline's day and
    /// "none" takes it off; a time, an evening or Someday isn't a whole day,
    /// so it isn't one, and the box says so. The understood line says what's
    /// set.
    @Test func theDeadlineModeReadsTypedDays() throws {
        let calendar = TestClock.calendar
        let now = TestClock.mockupNow
        let selection = TaskDateSelection(when: .today(now: now, calendar: calendar), deadline: nil, calendar: calendar)
        let panel = DatePanel(title: "Task", selection: selection, now: now, calendar: calendar, startsOnDeadline: true) { _ in }
        let friday = try #require(calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)))
        #expect(panel.deadlineChange(.day(friday, calendar: calendar)) == .deadline(friday))
        #expect(panel.deadlineChange(.unscheduled) == .deadline(nil))
        #expect(panel.deadlineChange(.someday) == nil)
        #expect(panel.deadlineChange(.tonight(now: now, calendar: calendar)) == nil, "Tonight isn't a deadline")
        #expect(panel.deadlineChange(.day(friday, hour: 15, calendar: calendar)) == nil, "Nor is a time")
        for typed in ["tonight", "evening", "3pm", "fri 3pm"] {
            let parsed = try #require(DateParser.parseWhen(typed, reference: now, calendar: calendar), "\(typed)")
            #expect(panel.deadlineChange(parsed) == nil, "\(typed) isn't a deadline")
            #expect(DatePanel.hint(typed: typed, parsed: parsed, deadline: true).hasPrefix("A deadline is a whole day"))
        }
        let fri = try #require(DateParser.parseWhen("fri", reference: now, calendar: calendar))
        #expect(panel.deadlineChange(fri) != nil)
        #expect(DatePanel.hint(typed: "", parsed: nil, deadline: true) == "“fri”, “next week”, “14 dec”, “none”")
        #expect(DatePanel.hint(typed: "blue", parsed: nil, deadline: true).contains("14 Dec"))
        #expect(DatePanel.hint(typed: "", parsed: nil, deadline: false).contains("tonight"))
        #expect(DatePanel.words(.deadline(nil), now: now, calendar: calendar) == "No deadline")
        #expect(DatePanel.words(.deadline(friday), now: now, calendar: calendar)
                == TaskDeadline.label(friday, now: now, calendar: calendar))
    }

    // MARK: The morning walk

    /// "2 of 3" over each step's title, counting those passed over.
    @Test func theWalkSaysWhereItIs() {
        let steps = [UUID(), UUID(), UUID()]
        #expect(MorningWalk.position(of: steps[0], in: steps, total: 3) == "1 of 3")
        #expect(MorningWalk.position(of: steps[1], in: Array(steps.dropFirst()), total: 3) == "2 of 3")
        // The first passed over: the second is still the second.
        #expect(MorningWalk.position(of: steps[1], in: steps, total: 3) == "2 of 3")
        #expect(MorningWalk.position(of: steps[2], in: [steps[2]], total: 3) == "3 of 3")
    }

    /// The next step waits for a picked day to be made, and for a repeat's
    /// question on its way or up.
    @Test func theWalkWaitsForAPickAndARepeatsQuestion() {
        #expect(!MorningWalk.isPaused(settling: false, asksRepeatMove: false, repeatMoveIsUp: false))
        #expect(MorningWalk.isPaused(settling: true, asksRepeatMove: false, repeatMoveIsUp: false))
        #expect(MorningWalk.isPaused(settling: false, asksRepeatMove: true, repeatMoveIsUp: false))
        #expect(MorningWalk.isPaused(settling: false, asksRepeatMove: false, repeatMoveIsUp: true))
    }

    /// A repeating leftover's day, picked in the walk's sheet, is asked
    /// there (`PhoneDateSheet.question`), not by the page after: answering
    /// moves it with nothing else waiting to ask, and the walk holds only
    /// while a pick settles.
    @Test func aRepeatingStepIsAskedInTheSheet() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let planters = try #require(phone.task("Ask Mika to water the planters"))
        let tomorrow = TaskWhen.tomorrow(now: phone.env.now, calendar: calendar)
        let question = try #require(PhoneDateSheet.question(moving: planters, to: tomorrow, keepsTime: true, calendar: calendar))
        RepeatMoveQuestion.move(question, fromNowOn: false, env: phone.env)
        #expect(planters.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow.date!) } == true)
        #expect(!phone.env.actions.asksRepeatMove && phone.env.actions.pendingRepeatMove == nil,
                "Nothing else asks after the sheet has")
        #expect(MorningWalk.isPaused(settling: true, asksRepeatMove: false, repeatMoveIsUp: false))
        #expect(!MorningWalk.isPaused(settling: false, asksRepeatMove: false, repeatMoveIsUp: false))
    }

    /// Moving an overdue repeating task to Tonight asks about tonight.
    @Test func aRepeatsQuestionForTonightSaysTonight() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let now = phone.env.now
        let planters = try #require(phone.task("Ask Mika to water the planters"))
        planters.dueDate = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))
        let question = try #require(RepeatMoveRequest(task: planters, to: .tonight(now: now, calendar: calendar), calendar: calendar))
        #expect(question.dayName(now: now, calendar: calendar) == "tonight")
        let today = try #require(RepeatMoveRequest(task: planters, to: .today(now: now, calendar: calendar), calendar: calendar))
        #expect(today.dayName(now: now, calendar: calendar) == "today")
    }

    // MARK: Gone mid-pick

    /// A press's beat cancelled (the sheet went: a swipe down, a link, its
    /// task gone) doesn't act; one let run does.
    @Test func aPressGoneMidBeatDoesNothing() async throws {
        let dwell = PressDwell()
        var acted = 0
        dwell.start(after: .milliseconds(60)) { acted += 1 }
        dwell.cancel()
        try await Task.sleep(for: .milliseconds(200))
        #expect(acted == 0)
        dwell.start(after: .milliseconds(30)) { acted += 1 }
        try await waitUntil { acted > 0 }
        #expect(acted == 1)
    }

    /// Once the sheet has gone it takes no more picks, so a walk is never
    /// left settling with nothing to settle it; a pick made before it went
    /// is made once, by whoever runs it.
    @Test func aSheetGoneTakesNoMorePicks() {
        let gone = DateSheetFollowUp()
        gone.markGone()
        var runs = 0
        #expect(!gone.set { runs += 1 })
        gone.run()
        #expect(runs == 0 && gone.isGone)
        let picked = DateSheetFollowUp()
        #expect(picked.set { runs += 1 })
        picked.markGone()
        picked.run()
        picked.run()
        #expect(runs == 1)
    }

    // MARK: Clearing a day

    @Test func aPickedEveningMovesOnlyAnInferredWeekday() throws {
        let now = TestClock.mockupNow, calendar = TestClock.calendar
        let friday = try #require(calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)))
        let eight = try #require(calendar.date(bySettingHour: 20, minute: 0, second: 0, of: friday))
        for choice in [CaptureDueDate.evening(friday), .eveningAt(eight)] {
            let weekly = choice.snapshot(CaptureParse("Yoga every week", reference: now), defaultDay: nil, calendar: calendar)
            #expect(weekly.date == (choice == .eveningAt(eight) ? eight : friday))
            #expect(weekly.isEvening && weekly.recurrence?.weekdays == [6])
            let named = choice.snapshot(CaptureParse("Yoga every Monday", reference: now), defaultDay: nil, calendar: calendar)
            #expect(named.recurrence?.weekdays == [2])
        }
    }

    @Test func aNewRepeatReplacesAPickedSomeday() {
        let now = TestClock.mockupNow
        let plain = CaptureParse("Water plants", reference: now)
        let repeatText = CaptureParse("Water plants every Monday", reference: now)
        let choice = CaptureDueDate.someday.afterEditing(from: plain, to: repeatText)
        let saved = choice.snapshot(repeatText, defaultDay: nil, calendar: TestClock.calendar)
        #expect(!saved.isSomeday && saved.date != nil && saved.recurrence?.weekdays == [2])
    }

    /// Capture keeps an evening's own time ("tonight 8pm"), and its date
    /// button is lit, with Clear date, only while there's a day or Someday.
    @Test func captureKeepsTonightsTimeAndShowsItsDate() throws {
        let calendar = TestClock.calendar
        let now = TestClock.mockupNow
        let eight = try #require(calendar.date(bySettingHour: 20, minute: 0, second: 0, of: now))
        let picked = CaptureDueDate(TaskWhen(date: eight, includesTime: true, isEvening: true), calendar: calendar)
        #expect(picked == .eveningAt(eight))
        let parse = CaptureParse("Call home", reference: now)
        let snapshot = picked.snapshot(parse, defaultDay: nil, calendar: calendar)
        #expect(snapshot.date == eight && snapshot.includesTime && snapshot.isEvening)
        #expect(CaptureScreen.showsDate(snapshot))
        #expect(!CaptureScreen.showsDate(CaptureDueDate.cleared.snapshot(parse, defaultDay: now, calendar: calendar)),
                "Cleared, it isn't lit")
        #expect(CaptureScreen.showsDate(CaptureDueDate.automatic.snapshot(parse, defaultDay: now, calendar: calendar)),
                "Today's default is a day to show")
        #expect(!CaptureScreen.showsDate(CaptureDueDate.automatic.snapshot(parse, defaultDay: nil, calendar: calendar)))
        #expect(CaptureScreen.showsDate(CaptureDueDate.someday.snapshot(parse, defaultDay: nil, calendar: calendar)))
    }

    /// The task page's date chip's Clear date: no day, with Undo.
    @Test func theDateChipsClearDateTakesTheDayOff() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Fix the dripping bathroom tap"))
        let due = task.dueDate
        TaskPropertyChips.clearDate(task, actions: phone.env.actions)
        #expect(task.dueDate == nil && !task.isSomeday)
        #expect(phone.env.tray.message?.text == "Date cleared")
        phone.env.tray.performAction()
        #expect(task.dueDate == due)
    }

    /// A task picked for Today without a day of its own shows "Today" on its
    /// chip, so Clear date is offered there too, and takes the pick off.
    @Test func clearDateTakesOffATodayPick() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let now = phone.env.now
        let task = try #require(phone.task("Start Piranesi"))
        task.selectedForDay = calendar.startOfDay(for: now)
        #expect(TaskPropertyChips.dateLabel(for: task, now: now, calendar: calendar) == "Today")
        TaskPropertyChips.clearDate(task, actions: phone.env.actions)
        #expect(task.selectedForDay == nil && task.dueDate == nil)
        #expect(TaskPropertyChips.dateLabel(for: task, now: now, calendar: calendar) == nil)
    }

    // MARK: Filing

    @Test func repeatShortcutsFollowTheShownDayAndKeepTheSeries() throws {
        let now = TestClock.mockupNow, calendar = TestClock.calendar
        let friday = try #require(calendar.date(byAdding: .day, value: 2, to: now))
        let old = Recurrence(frequency: .weekly, weekdays: [4], anchor: .completionDate,
                             occurrenceLimit: 12, completedOccurrences: 7, isPaused: true)
        #expect(RepeatRemindSheet.quickChoice(for: old, day: friday, calendar: calendar) == nil)
        let monthly = try #require(RepeatRemindSheet.rule(for: .monthly, replacing: old, due: friday, now: now, calendar: calendar))
        #expect(monthly.dayOfMonth == calendar.component(.day, from: friday))
        #expect(monthly.isPaused && monthly.anchor == .completionDate)
        #expect(monthly.occurrenceLimit == 12 && monthly.completedOccurrences == 7)
        #expect(RepeatRemindSheet.quickChoice(for: monthly, day: friday, calendar: calendar) == .monthly)
        #expect(RepeatRemindSheet.quickChoice(for: monthly, day: now, calendar: calendar) == nil)
        let ends = Recurrence(frequency: .daily, endDate: friday)
        #expect(RepeatRemindSheet.weekly(on: [2, 4], replacing: ends).endDate == friday)
    }

    /// A day tapped keeps a timed card's time; Tonight and a typed time are
    /// as picked.
    @Test func filingsDayKeepsATimedCardsTime() throws {
        let calendar = TestClock.calendar
        let now = TestClock.mockupNow
        let shown = TaskWhen.day(now, hour: 15, calendar: calendar)
        let friday = try #require(calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)))
        let moved = FilingDateSheet.resolve(.day(friday, calendar: calendar), keepsTime: true, over: shown, calendar: calendar)
        #expect(moved == .day(friday, hour: 15, calendar: calendar))
        let typed = TaskWhen.day(friday, hour: 9, calendar: calendar)
        #expect(FilingDateSheet.resolve(typed, keepsTime: false, over: shown, calendar: calendar) == typed)
        let tonight = TaskWhen.tonight(now: now, calendar: calendar)
        #expect(FilingDateSheet.resolve(tonight, keepsTime: false, over: shown, calendar: calendar) == tonight)
        #expect(FilingDateSheet.resolve(.someday, keepsTime: false, over: shown, calendar: calendar) == .someday)
        // An untimed card takes the day alone.
        let day = TaskWhen.day(friday, calendar: calendar)
        #expect(FilingDateSheet.resolve(day, keepsTime: true, over: .day(now, calendar: calendar), calendar: calendar) == day)
    }

    /// Someday from Filing's date sheet: filed into its list for Someday as
    /// one step, with one Undo.
    @Test func filingForSomedayIsOneStep() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Look into a standing desk for the study"))
        let home = try #require(phone.list("Home"))
        let inbox = task.listID
        #expect(phone.env.actions.file(task, to: home, when: .someday))
        #expect(task.listID == home.id && task.isSomeday && task.dueDate == nil)
        #expect(phone.env.tray.message?.text == "Moved “Look into a standing desk for the study” to Home, for someday")
        phone.env.tray.performAction()
        #expect(task.listID == inbox && !task.isSomeday)
    }

    /// Left in the Inbox for Someday, a card is set aside for this pass; a
    /// No date card leaves its pass.
    @Test func filingForSomedayWithoutAListSetsItAside() throws {
        let phone = try TestPhone(seeded: true)
        let capture = try #require(phone.task("Look into a standing desk for the study"))
        TriageDecider(env: phone.env, mode: .inbox).file(capture, as: TriageDraft(when: .someday))
        #expect(capture.isSomeday)
        #expect(phone.env.triage.later.contains(capture.id))
        #expect(phone.env.tray.message?.text == "“Look into a standing desk for the study” for someday")
        let undated = try #require(phone.task("Start Piranesi"))
        TriageDecider(env: phone.env, mode: .undated).date(undated, as: .someday)
        #expect(undated.isSomeday)
        let context = phone.container.mainContext
        let task = BlockKind.task.rawValue
        let tasks = try context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil && $0.kindRaw == task }))
        let blocks = try context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                                  labels: phone.store.allLabels(), tasks: tasks)
        let queue = library.undatedQueue(blocks: blocks, triage: phone.env.undatedTriage, closing: [], now: phone.env.now)
        #expect(!queue.contains { $0.id == undated.id }, "Someday takes it off No date's pass")
    }

    /// Filing's evenings: this evening is "for tonight"; another day's, or
    /// one with a time, keeps its day and time and says so.
    @Test func filingsEveningsKeepTheirDayAndTime() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let now = phone.env.now
        let today = calendar.startOfDay(for: now)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let first = try #require(phone.task("Start Piranesi"))
        #expect(phone.env.actions.file(first, to: nil, when: .evening(of: tomorrow, calendar: calendar)))
        #expect(first.isEvening && first.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow) } == true)
        #expect(phone.env.tray.message?.text == "“Start Piranesi” for tomorrow evening")
        let eight = try #require(calendar.date(bySettingHour: 20, minute: 0, second: 0, of: today))
        let second = try #require(phone.task("Finish The Overstory"))
        #expect(phone.env.actions.file(second, to: nil, when: TaskWhen(date: eight, includesTime: true, isEvening: true)))
        #expect(second.isEvening && second.includesTime && second.dueDate == eight, "Tonight at 20:00 keeps its 20:00")
        #expect(phone.env.tray.message?.text == "“Finish The Overstory” for tonight, 20:00")
        #expect(PhoneActions.filedWords(.tonight(now: now, calendar: calendar), now: now, calendar: calendar) == "for tonight")
        #expect(PhoneActions.filedWords(.day(tomorrow, calendar: calendar), now: now, calendar: calendar) == "for tomorrow")
        #expect(PhoneActions.filedWords(.someday, now: now, calendar: calendar) == "for someday")
    }

    @Test func filingMovesAReminderFromTheDayItWasPickedAgainst() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let task = try #require(phone.task("Return the library books"))
        let original = TaskWhen.tomorrow(now: now, calendar: calendar)
        let friday = try #require(calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)))
        let shown = TaskWhen.day(friday, calendar: calendar)
        let morning = try #require(calendar.date(bySettingHour: 9, minute: 0, second: 0, of: friday))
        #expect(phone.env.actions.file(task, to: nil, when: original))
        #expect(phone.env.actions.setReminder(morning, for: task))
        var draft = TriageDraft(when: shown, reminderDays: [morning: shown])
        #expect(TriageDecider(env: phone.env, mode: .inbox).file(task, as: draft))
        #expect(task.dueDate == friday && task.reminderAt == morning)
        var reminders: [UUID: [Date: TaskWhen]] = [:]
        let next = UUID()
        draft.changeCard(from: task.id, to: next, reminders: &reminders)
        #expect(draft.isEmpty)
        phone.env.tray.performAction()
        draft.changeCard(from: next, to: task.id, reminders: &reminders)
        #expect(task.when == original && task.reminderAt == morning)
        let saturday = TaskWhen.tomorrow(now: friday, calendar: calendar)
        #expect(phone.env.actions.file(task, to: nil, when: saturday, reminderDays: draft.reminderDays))
        #expect(task.reminderAt == calendar.date(byAdding: .day, value: 1, to: morning))
        phone.env.tray.performAction()
        // A different reminder, for instance after Undo, still follows the saved date.
        let early = try #require(calendar.date(byAdding: .day, value: -1, to: morning))
        #expect(phone.env.actions.setReminder(early, for: task))
        #expect(phone.env.actions.file(task, to: nil, when: shown, reminderDays: draft.reminderDays))
        #expect(task.reminderAt == morning)
    }

    /// "none" in Filing's sheet takes a card's day off when it has one,
    /// with Undo; with no day to take off, there's nothing to file.
    @Test func filingWithNoneTakesTheDayOff() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let task = try #require(phone.task("Return the library books"))
        #expect(!phone.env.actions.file(task, to: nil, when: .unscheduled), "No day to take off")
        let friday = try #require(calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: phone.env.now)))
        #expect(phone.env.actions.file(task, to: nil, when: .day(friday, calendar: calendar)))
        #expect(phone.env.actions.file(task, to: nil, when: .unscheduled))
        #expect(task.dueDate == nil && !task.isSomeday)
        #expect(phone.env.tray.message?.text == "“Return the library books” with no date")
        phone.env.tray.performAction()
        #expect(task.dueDate.map { calendar.isDate($0, inSameDayAs: friday) } == true)
        // Through Filing's card: the day comes off and the card waits aside.
        TriageDecider(env: phone.env, mode: .inbox).file(task, as: TriageDraft(when: .unscheduled))
        #expect(task.dueDate == nil && phone.env.triage.later.contains(task.id))
        // Nil leaves the day as it is.
        #expect(PhoneActions.filedWords(.unscheduled, now: phone.env.now, calendar: calendar) == "with no date")
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: phone.env.now)))
        #expect(PhoneActions.filedWords(.evening(of: yesterday, calendar: calendar), now: phone.env.now, calendar: calendar)
                == "for yesterday evening")
    }

    /// Filing a day takes back a pick for today it no longer keeps, and
    /// "none" clears a Today pick too.
    @Test func filingTakesBackATodayPick() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let today = calendar.startOfDay(for: phone.env.now)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let task = try #require(phone.task("Start Piranesi"))
        task.selectedForDay = today
        #expect(phone.env.actions.file(task, to: nil, when: .day(tomorrow, calendar: calendar)))
        #expect(task.selectedForDay == nil && task.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow) } == true)
        let picked = try #require(phone.task("Finish The Overstory"))
        picked.selectedForDay = today
        #expect(PhoneActions.changesDay(.unscheduled, of: picked))
        #expect(phone.env.actions.file(picked, to: nil, when: .unscheduled))
        #expect(picked.selectedForDay == nil)
    }

    /// A step's words are read once the step has run, so they can say what
    /// it did.
    @Test func aStepsWordsAreReadAfterIt() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        var moved = 0
        let done = phone.env.actions.perform("Moved \(moved) tasks") { changes in
            moved = phone.store.setWhen(.someday, for: [task], calendar: phone.env.settings.calendar,
                                        undoManager: changes).count
            return moved > 0
        }
        #expect(done)
        #expect(phone.env.tray.message?.text == "Moved 1 tasks")
    }

    /// No day at all (none, or Someday) takes back any pick for a day, a
    /// later one too, so Filing's "none" and the store agree on it.
    @Test func noDayTakesBackAnyPick() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let later = try #require(calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: phone.env.now)))
        let task = try #require(phone.task("Start Piranesi"))
        task.selectedForDay = later
        #expect(PhoneActions.changesDay(.unscheduled, of: task))
        #expect(phone.env.actions.file(task, to: nil, when: .unscheduled))
        #expect(task.selectedForDay == nil)
        task.selectedForDay = later
        #expect(phone.env.actions.setWhen([task], to: .someday))
        #expect(task.selectedForDay == nil && task.isSomeday)
    }

    /// Filing's Tonight files the evening itself, as the card shows it.
    @Test func filingForTonightFromTheDraft() throws {
        let phone = try TestPhone(seeded: true)
        let capture = try #require(phone.task("Look into a standing desk for the study"))
        let home = try #require(phone.list("Home"))
        let tonight = TaskWhen.tonight(now: phone.env.now, calendar: phone.env.settings.calendar)
        TriageDecider(env: phone.env, mode: .inbox).file(capture, as: TriageDraft(listID: home.id, when: tonight))
        #expect(capture.listID == home.id && capture.isEvening && !capture.includesTime)
        #expect(phone.env.tray.message?.text.hasSuffix("for tonight") == true)
    }
}
