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

    /// The page's deadline opens the sheet on its Deadline page; its date,
    /// and every row, on the days.
    @Test func aDeadlineOpensTheSheetOnItsDeadline() {
        let id = UUID()
        #expect(DateSheetRequest(ids: [id], picksDeadline: true).picksDeadline)
        #expect(!DateSheetRequest(ids: [id]).picksDeadline)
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

    /// A sheet's change is made once, when it has gone, however often it's
    /// asked to.
    @Test func aDateSheetsChangeRunsOnce() {
        let followUp = DateSheetFollowUp()
        var runs = 0
        followUp.run()
        followUp.set { runs += 1 }
        followUp.run()
        followUp.run()
        #expect(runs == 1)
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

    /// A repeating leftover moved from the walk asks first: the question is
    /// on its way the moment the day is made, before the walk goes on.
    @Test func aRepeatingStepAsksBeforeTheWalkGoesOn() throws {
        let phone = try TestPhone(seeded: true)
        let planters = try #require(phone.task("Ask Mika to water the planters"))
        #expect(planters.recurrence != nil)
        let tomorrow = TaskWhen.tomorrow(now: phone.env.now, calendar: phone.env.settings.calendar)
        #expect(phone.env.actions.setWhen([planters], to: tomorrow, keepsTime: true))
        #expect(phone.env.actions.asksRepeatMove)
        #expect(MorningWalk.isPaused(settling: false, asksRepeatMove: phone.env.actions.asksRepeatMove,
                                     repeatMoveIsUp: phone.env.actions.pendingRepeatMove != nil))
    }

    // MARK: Filing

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
