//
//  TaskPagesTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import OpenlistiOS

/// The pages a task, a list and the day open:
/// moving a repeating task, its repeat and reminder choices, its chips and
/// footer, the morning prompt, Trash's rows, a list's cover, filing and the
/// badge, against the mockups' Wednesday 23 September, 10:40.
@MainActor
struct TaskPagesTests {
    private func day(_ offset: Int, _ phone: TestPhone) -> Date {
        let calendar = phone.env.settings.calendar
        return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: phone.env.now))!
    }

    // MARK: Moving a repeating task (PhoneRepeatMove)

    @Test func movingARepeatingTaskAsksFirst() async throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Ask Mika to water the planters"))
        let calendar = phone.env.settings.calendar
        let friday = day(2, phone)
        let question = try #require(RepeatMoveRequest(task: task, to: friday, calendar: calendar))
        #expect(question.rule == "Repeats every Wednesday")
        #expect(question.fromNowOnTitle == "Repeat on Fridays from now on")
        #expect(question.dayName(now: phone.env.now, calendar: calendar) == "Friday")

        // The day isn't changed until it's answered.
        let due = task.dueDate
        phone.env.actions.schedule([task], on: friday)
        #expect(task.dueDate == due)
        try await waitUntil { !phone.env.actions.asksRepeatMove }
        #expect(phone.env.actions.pendingRepeatMove == question)

        // Just this time: the occurrence moves, the series stays on Wednesdays.
        #expect(phone.store.moveOccurrence(task, to: friday, fromNowOn: false, now: phone.env.now))
        #expect(calendar.isDate(try #require(task.dueDate), inSameDayAs: friday))
        #expect(task.recurrence?.weekdays == [calendar.component(.weekday, from: phone.env.now)])
    }

    @Test func onlyADayChangeOfARepeatAsks() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let planters = try #require(phone.task("Ask Mika to water the planters"))
        #expect(RepeatMoveRequest(task: planters, to: day(0, phone), calendar: calendar) == nil, "Its own day")
        let passports = try #require(phone.task("Renew passports"))
        #expect(RepeatMoveRequest(task: passports, to: day(1, phone), calendar: calendar) == nil, "It doesn't repeat")
        planters.recurrence = .daily
        let daily = try #require(RepeatMoveRequest(task: planters, to: day(1, phone), calendar: calendar))
        #expect(daily.fromNowOnTitle == nil, "A daily repeat has no day to move: just this time")
    }

    // MARK: Repeat and remind (PhoneRepeat)

    @Test func repeatChoicesReadTheRule() {
        #expect(RepeatRemindSheet.kind(of: nil) == .never)
        #expect(RepeatRemindSheet.kind(of: .daily) == .daily)
        #expect(RepeatRemindSheet.kind(of: .weekdaysOnly) == .weekdays)
        var mondays = Recurrence.weekly
        mondays.weekdays = [2]
        #expect(RepeatRemindSheet.kind(of: mondays) == .weekly)
        #expect(RepeatRemindSheet.kind(of: .monthly) == .monthly)
        let calendar = Calendar(identifier: .gregorian)
        let wednesday = calendar.date(from: DateComponents(year: 2026, month: 9, day: 23))!
        #expect(RepeatRemindSheet.repeatingDays(.weekly, due: wednesday, calendar: calendar) == [4],
                "A weekly rule with no days of its own repeats on its due day")
        #expect(RepeatRemindSheet.repeatingDays(mondays, due: wednesday, calendar: calendar) == [2])
        #expect(RepeatRemindSheet.repeatingDays(.daily, due: wednesday, calendar: calendar).isEmpty)
    }

    @Test func remindersCountFromTheTasksDay() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let undated = try #require(phone.task("Book the boiler service"))
        let days = RepeatRemindSheet.reminders(for: undated, calendar: calendar)
        #expect(days.map(\.title) == ["None", "On the day, 09:00", "On the day, 18:00", "The day before, 18:00"])
        #expect(days[1].date == calendar.date(bySettingHour: 9, minute: 0, second: 0, of: try #require(undated.dueDate)))
        let timed = try #require(phone.task("Order new water filters"))
        let times = RepeatRemindSheet.reminders(for: timed, calendar: calendar)
        #expect(times.map(\.title) == ["None", "At the time", "15 minutes before", "1 hour before", "The day before"])
        #expect(times[2].date == timed.dueDate?.addingTimeInterval(-15 * 60))
        let none = try #require(phone.task("Start Piranesi"))
        #expect(RepeatRemindSheet.reminders(for: none, calendar: calendar).map(\.title) == ["None"])
    }

    // MARK: The task's page (PhoneTask)

    @Test func theDateChipSaysWhenItsPlanned() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let okrs = try #require(phone.task("Draft Q3 OKRs"))
        #expect(TaskPropertyChips.dateLabel(for: okrs, now: now, calendar: calendar) == "Today",
                "Picked for today without a day of its own")
        let ryokan = try #require(phone.task("Book the ryokan"))
        #expect(TaskPropertyChips.dateLabel(for: ryokan, now: now, calendar: calendar) == "Tomorrow")
        let guide = try #require(phone.task("Write the interviewers' onboarding guide"))
        #expect(TaskPropertyChips.dateLabel(for: guide, now: now, calendar: calendar) == "Someday")
        let piranesi = try #require(phone.task("Start Piranesi"))
        #expect(TaskPropertyChips.dateLabel(for: piranesi, now: now, calendar: calendar) == nil)
    }

    @Test func theFootSaysWhenItWasMade() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 10))!
        func made(_ days: Int) -> String {
            TaskDetailPage.created(calendar.date(byAdding: .day, value: -days, to: now)!, now: now, calendar: calendar)
        }
        #expect(made(0) == "Created today")
        #expect(made(1) == "Created yesterday")
        #expect(made(4) == "Created Tuesday")
        #expect(made(20) == "Created 15 November")
    }

    // MARK: The morning (PhoneMorning)

    @Test func theMorningNamesWhatsLeft() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let leftovers = phone.store.leftoverTasks(now: now, calendar: calendar)
        #expect(Set(leftovers.map(\.text)) == ["Fix the dripping bathroom tap", "Close out Q2 retro actions",
                                              "Reserve the Nishiki market tour"])
        #expect(MorningCard.greeting(count: leftovers.count, leftovers: leftovers, now: now, calendar: calendar)
                == "Good morning. 3 left from earlier.")
        let yesterdays = leftovers.filter { $0.text == "Fix the dripping bathroom tap" }
        #expect(MorningCard.greeting(count: 1, leftovers: yesterdays, now: now, calendar: calendar)
                == "Good morning. 1 left from yesterday.")
        #expect(MorningCard.dayKey(now, calendar: calendar) == "2026-09-23")

        // Move all to today: one step, and Undo puts them back.
        let undo = UndoManager()
        #expect(phone.store.moveLeftoversToToday(now: now, undoManager: undo) == 3)
        #expect(phone.store.leftoverTasks(now: now, calendar: calendar).isEmpty)
        undo.undo()
        #expect(phone.store.leftoverTasks(now: now, calendar: calendar).count == 3)
    }

    // MARK: Trash (PhoneTrash)

    @Test func trashsRowsSayWhereAndWhen() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now
        let entries = try phone.store.trashEntries()
        let packing = try #require(entries.first { $0.title == "Old packing list draft" })
        #expect(TrashScreen.detail(packing, now: now) == "Weekend in Kyoto · yesterday")
        #expect(TrashScreen.ago(now.addingTimeInterval(-15 * 86_400), now: now) == "2 weeks ago")
        #expect(TrashScreen.ago(now.addingTimeInterval(-8 * 86_400), now: now) == "1 week ago")
    }

    // MARK: A list's cover (PhoneListStyle)

    @Test func aListsCoverKeepsItsNameReadable() {
        for accent in ListAccent.allCases {
            let (from, to) = ListAppearanceSheet.coverHexes(accent)
            #expect(OLColorMath.contrast(from, 0xFFFFFF) >= 4.5, "\(accent) cover's first colour")
            #expect(OLColorMath.contrast(to, 0xFFFFFF) >= 4.5, "\(accent) cover's second colour")
        }
        // A colour dark enough already is drawn as it is.
        #expect(ListAppearanceSheet.coverHexes(.indigo).0 == ListAccent.indigo.hex)
    }

    // MARK: Filing (PhoneInbox) and the badge

    @Test func everyCaptureHasASuggestion() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                                  labels: phone.store.allLabels(), tasks: phone.store.tasksInOutlineOrder())
        let queue = library.inboxQueue(triage: phone.env.triage, closing: [], now: now)
        #expect(!queue.isEmpty)
        for capture in queue {
            let suggestion = try #require(library.inboxSuggestion(for: capture, now: now, calendar: calendar))
            #expect(suggestion.listID != capture.listID, "It files into a list, not back into the Inbox")
        }
        #expect(PhoneBadge.count(.inbox, env: phone.env, library: library) == queue.count)
        #expect(PhoneBadge.defaultKind == .none)
        #expect(PhoneBadge.count(PhoneBadge.defaultKind, env: phone.env, library: library) == 0)
    }

    // MARK: Suggested steps (PhoneDraft)

    @Test func anOfferIsMadeOnce() {
        let id = UUID()
        #expect(!StepOffers.shared.isSettled(id))
        StepOffers.shared.settle(id)
        #expect(StepOffers.shared.isSettled(id))
        #expect(StepSuggester.suggestsSteps(forTask: "Plan the Vienna trip"))
        #expect(!StepSuggester.suggestsSteps(forTask: "Call the bakery"))
    }
}
