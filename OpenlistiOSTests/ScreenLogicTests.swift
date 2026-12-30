//
//  ScreenLogicTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import OpenlistiOS

/// What the screens read from the fixture, and the steps they take, against
/// the mockups' Wednesday 23 September, 10:40.
@MainActor
struct ScreenLogicTests {
    private func library(_ phone: TestPhone) throws -> NextLibrary {
        let task = BlockKind.task.rawValue
        let tasks = try phone.container.mainContext.fetch(FetchDescriptor<Block>(
            predicate: #Predicate { $0.trashID == nil && $0.kindRaw == task }))
        return NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                           labels: phone.store.allLabels(), tasks: tasks)
    }

    private func blocks(_ phone: TestPhone) throws -> [Block] {
        try phone.container.mainContext.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))
    }

    @Test func onlyADeliberateDownwardCardPullCanTrash() {
        let down = CGPoint(x: 6, y: 170)
        #expect(FilingCardDrag.direction(velocity: down, canPullDown: false) == nil)
        #expect(FilingCardDrag.direction(velocity: down, canPullDown: true) == .down)
        #expect(FilingCardDrag.direction(velocity: CGPoint(x: 0, y: -170), canPullDown: true) == nil)
        #expect(FilingCardDrag.direction(velocity: CGPoint(x: 120, y: 120), canPullDown: true) == nil)
        #expect(FilingCardDrag(direction: .down, translation: down).decision == .trash)
        #expect(FilingCardDrag(direction: .down, translation: CGPoint(x: 0, y: 90)).decision == nil)
        #expect(FilingCardDrag(direction: .down, translation: CGPoint(x: 140, y: 160)).decision == nil)
        #expect(FilingCardDrag(direction: .down, translation: CGPoint(x: 0, y: -200)).decision == nil)
        #expect(FilingCardDrag(direction: .across, translation: down).decision == nil)
        #expect(FilingCardDrag(direction: .across, translation: CGPoint(x: 140, y: 5)).decision == .file)
        #expect(FilingCardDrag(direction: .across, translation: CGPoint(x: -140, y: 5)).decision == .snooze)
    }

    @Test func filingSwipesOnlyCommitTheActionTheCardOffered() {
        func across(_ x: CGFloat) -> FilingCardDrag {
            FilingCardDrag(direction: .across, translation: CGPoint(x: x, y: 0))
        }
        let file = across(140), snooze = across(-140), short = across(55)
        #expect(short.horizontalProgress == 0.5)
        #expect(snooze.horizontalProgress == 1)
        #expect(file.armed(canFile: false) == nil)
        #expect(file.released(after: file, canFile: false) == nil)
        #expect(file.released(after: nil, canFile: true) == nil)
        #expect(file.released(after: short, canFile: true) == nil)
        #expect(short.released(after: file, canFile: true) == nil)
        #expect(snooze.released(after: file, canFile: true) == nil)
        #expect(file.released(after: file, canFile: true) == .file)
        #expect(snooze.released(after: snooze, canFile: false) == .snooze)
        let down = FilingCardDrag(direction: .down, translation: CGPoint(x: 0, y: 150))
        #expect(down.released(after: short, canFile: false) == nil)
        #expect(down.released(after: down, canFile: false) == .trash)
    }

    @Test func taskDetailExpandsNestedStepsInOrderWithLocalProgress() throws {
        let phone = try TestPhone(seeded: true)
        let parent = try #require(phone.task("Book the ryokan"))
        let listID = try #require(parent.listID)
        let child = try #require(phone.task("Pay the ryokan deposit"))
        let first = phone.store.insertChild(text: "Find the invoice", of: child, at: .last)
        let second = phone.store.insertChild(text: "Send the transfer", of: child, at: .last)
        let nested = phone.store.insertChild(text: "Save the receipt", of: second, at: .last)
        first.isCompleted = true
        phone.store.save()
        let outline = PhoneTaskOutline(library: try library(phone), listIDs: [listID])
        let roots = try #require(outline.children[parent.id])
        let folded = outline.rows(for: roots, expanded: [second.id], closing: [])
        #expect(folded.map(\.id) == roots.map(\.id))
        let rows = outline.rows(for: roots, expanded: [child.id, second.id], closing: [nested.id])
        let branch = Array(rows.drop(while: { $0.id != child.id }).prefix(4))
        #expect(branch.map(\.id) == [child.id, first.id, second.id, nested.id])
        #expect(branch.map(\.depth) == [0, 1, 1, 2])
        #expect(branch.first?.progress?.done == 1 && branch.first?.progress?.total == 2)
        #expect(branch.first { $0.id == second.id }?.progress?.done == 1)
        #expect(branch.last?.progress == nil)
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    // MARK: Adding and triaging

    /// A row's ring is red for late and nothing else: a priority shows as
    /// its marks before the title.
    @Test func theRingIsRedOnlyWhenLate() throws {
        let phone = try TestPhone(seeded: true)
        let okrs = try #require(phone.task("Draft Q3 OKRs"))
        #expect(okrs.priority == .high)
        #expect(PhoneTaskRow.check(for: okrs, closing: false, now: TestClock.mockupNow, calendar: TestClock.calendar) == .open)
        let late = try #require(phone.task("Close out Q2 retro actions"))
        #expect(PhoneTaskRow.check(for: late, closing: false, now: TestClock.mockupNow, calendar: TestClock.calendar) == .late)
    }

    /// History the Store dates by the system clock reads on the app's: a
    /// review session's pinned clock moves a change made in the session onto
    /// the fixture's day, and leaves the fixture's own history where it is.
    @Test func storeDatesReadOnThePinnedClock() throws {
        let phone = try TestPhone(seeded: false, clock: .pinned(at: TestClock.mockupNow))
        let stamped = Date.now
        #expect(abs(phone.env.appDate(stamped).timeIntervalSince(TestClock.mockupNow)) < 5)
        let earlier = TestClock.mockupNow.addingTimeInterval(-3600)
        #expect(phone.env.appDate(earlier) == earlier)
        let system = try TestPhone(seeded: false, clock: .system)
        #expect(system.env.appDate(stamped) == stamped)
    }

    @Test func libraryFailureAdviceFitsTheDevice() {
        let advice = LibraryFailureScreen.advice(device: "iPad")
        #expect(advice.contains("restart your iPad"))
    }

    @Test func linesPastedOverASelectionArriveWhole() {
        var text = "Buy milk"
        var pasted: [String] = []
        var takesRows = true
        let field = CaptureTextView(text: Binding(get: { text }, set: { text = $0 }), isFocused: .constant(false),
                                    prompt: "New task", runs: [], onLines: { lines in
                                        pasted.append(lines)
                                        return takesRows ? nil : lines.trimmingCharacters(in: .newlines)
                                    }, onReturn: {})
        let coordinator = field.makeCoordinator()
        let view = CaptureTextView.FieldView()
        view.text = text
        #expect(!coordinator.textView(view, shouldChangeTextIn: NSRange(location: 0, length: 8), replacementText: "Buy eggs\nBuy bread"))
        #expect(pasted == ["Buy eggs\nBuy bread"] && text == "Buy milk" && view.text == "Buy milk", "Taken as rows, the field stays")
        takesRows = false
        #expect(!coordinator.textView(view, shouldChangeTextIn: NSRange(location: 4, length: 4), replacementText: "eggs\n"))
        #expect(text == "Buy eggs" && view.text == "Buy eggs", "One line's words go in its place")
        #expect(coordinator.textView(view, shouldChangeTextIn: NSRange(location: 8, length: 0), replacementText: " now"))
        let note = CaptureTextView(text: .constant(""), isFocused: .constant(false), prompt: "Note", runs: [],
                                   lineLimit: 4, onReturn: nil).makeCoordinator()
        for lines in ["\n", "Buy eggs\nBuy bread"] {
            #expect(note.textView(view, shouldChangeTextIn: NSRange(location: 8, length: 0), replacementText: lines),
                    "A note keeps its lines")
        }
    }

    @Test func snoozeTakesACardOffTheQueueUntilItsDay() throws {
        let phone = try TestPhone(seeded: true)
        let gift = try #require(phone.task("Gift ideas for Mika’s birthday"))
        let now = phone.env.now
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)))
        phone.env.actions.snooze([gift], until: tomorrow)
        #expect(gift.deferredUntil == tomorrow && gift.selectedForDay == nil)
        var lib = try library(phone)
        #expect(!lib.inboxQueue(triage: phone.env.triage, closing: [], now: now).contains { $0.id == gift.id })
        #expect(lib.snoozedInbox(now: now).map(\.id) == [gift.id])
        #expect(lib.inboxQueue(triage: phone.env.triage, closing: [], now: tomorrow).contains { $0.id == gift.id },
                "Back on its day")
        phone.env.actions.undoLatest()
        lib = try library(phone)
        #expect(gift.deferredUntil == nil && lib.inboxQueue(triage: phone.env.triage, closing: [], now: now).first?.id == gift.id)
    }

    // MARK: Today and the work in hand

    @Test func theWorkInHandIsTheFixturesSession() throws {
        let phone = try TestPhone(seeded: true)
        let work = PhoneWork(env: phone.env, now: phone.env.now)
        #expect(work.task?.displayTitle == "Draft Q3 OKRs")
        #expect(work.state == .working)
        #expect(work.leftText == "50 min left")
        let start = try #require(work.start), end = try #require(work.end)
        #expect(OLFormat.range(start, end) == "10:00–11:30")
    }

    @Test func pausedWorkStaysInHand() throws {
        let phone = try TestPhone(seeded: true)
        phone.env.calendar.pause(now: phone.env.now)
        let work = PhoneWork(env: phone.env, now: phone.env.now)
        #expect(work.state == .paused)
        #expect(work.task?.displayTitle == "Draft Q3 OKRs")
    }

    // MARK: Today's schedule

    /// Today's tasks with no time yet are the ones the Timeline offers to
    /// plan: late, due or planned today, with no slot and no time of day.
    @Test func todayCountsTheTasksWithNoTimeYet() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let slots = PhoneWork.slots(phone.env.calendar, on: now, calendar: calendar)
        let agenda = TodayAgenda(tasks: lib.tasksInOutlineOrder(blocks: try blocks(phone)), now: now, calendar: calendar,
                                 order: .schedule, time: { slots[$0.id] })
        let work = PhoneWork(env: phone.env, now: now)
        let unplaced = PhoneSchedule.unplaced(agenda.scheduled, slotted: { slots[$0] != nil }, workID: work.task?.id,
                                              closing: phone.env.actions.closing)
        #expect(unplaced.map(\.displayTitle) == ["Close out Q2 retro actions", "Reserve the Nishiki market tour",
                                                  "Fix the dripping bathroom tap", "Ask Mika to water the planters"])
        let timeline = TimelineSchedule(env: phone.env, library: lib, day: calendar.startOfDay(for: now), now: now)
        #expect(Set(timeline.toPlan.map(\.id)) == Set(unplaced.map(\.id)))
        // A tick still settling leaves the count straight away.
        phone.env.actions.complete([unplaced[0]])
        #expect(PhoneSchedule.unplaced(agenda.scheduled, slotted: { slots[$0] != nil }, workID: work.task?.id,
                                       closing: phone.env.actions.closing).count == 3)
    }

    /// The fixture's calendar is allowed; the device's own, never connected
    /// in a review session, isn't yet, and nor is one connected once with
    /// no access since: "See your events next to your tasks" asks for it.
    @Test func theCalendarsAccess() {
        let defaults = TestDefaults.make()
        #expect(ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: []).access == .allowed)
        #expect(ExternalCalendarSource(defaults: defaults).access != .allowed)
        defaults.set(true, forKey: "calendar.connected")
        #expect(ExternalCalendarSource(defaults: defaults).access != .allowed)
    }

    /// `OpenlistReviewMeetings` gives a review session no calendar, or an
    /// empty one, for the empty states; otherwise the fixture's meetings.
    @Test func reviewSessionsChooseTheirMeetings() throws {
        let defaults = TestDefaults.make()
        let now = TestClock.mockupNow
        #expect(PhoneEnvironment.reviewMeetings(defaults: defaults, now: now, environment: ["OpenlistReviewMeetings": "NO"]) == nil)
        let none = try #require(PhoneEnvironment.reviewMeetings(defaults: defaults, now: now,
                                                                environment: ["OpenlistReviewMeetings": "none"]))
        #expect(none.isFixture && none.busyTimes(in: DateInterval(start: now.addingTimeInterval(-86_400), duration: 172_800)).isEmpty)
        let fixture = try #require(PhoneEnvironment.reviewMeetings(defaults: defaults, now: now, environment: [:]))
        #expect(fixture.busyTimes(in: DateInterval(start: now.addingTimeInterval(-86_400), duration: 172_800)).map(\.title)
                == ["Team standup", "Design sync"])
        // Online, their places are links, which the card names as the service.
        let links = try #require(PhoneEnvironment.reviewMeetings(defaults: defaults, now: now,
                                                                 environment: ["OpenlistReviewMeetings": "links"]))
        let online = links.busyTimes(in: DateInterval(start: now.addingTimeInterval(-86_400), duration: 172_800))
        #expect(online.map(\.title) == ["Team standup", "Design sync"])
        #expect(online.allSatisfy { $0.location?.hasPrefix("https://") == true })
        #expect(online.map(\.place) == ["Zoom", "Microsoft Teams"])
    }

    /// A meeting's details say how far off it is, in the schedule's words.
    @Test func aMeetingsDetailsSayWhen() throws {
        let calendar = TestClock.calendar
        let now = TestClock.mockupNow
        func at(_ hour: Int, _ minute: Int = 0, days: Int = 0) throws -> Date {
            let day = try #require(calendar.date(byAdding: .day, value: days, to: now))
            return try #require(calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day))
        }
        #expect(OLMeetingDetails.when(start: try at(14), end: try at(15), now: now, calendar: calendar) == "In 3h 20m")
        #expect(OLMeetingDetails.when(start: try at(10, 30), end: try at(11), now: now, calendar: calendar) == "Now · 20 min left")
        #expect(OLMeetingDetails.when(start: try at(9, 30), end: try at(9, 45), now: now, calendar: calendar) == "Ended 55 min ago")
        #expect(OLMeetingDetails.when(start: try at(9, days: 1), end: try at(10, days: 1), now: now, calendar: calendar)
                == CompactText.day(try at(9, days: 1), now: now, calendar: calendar))
        #expect(OLMeetingDetails.spoken(start: try at(14), end: try at(15), location: "Studio", calendarTitle: "Work",
                                        calendar: calendar) == "14:00 to 15:00, Studio, Work calendar")
    }

    @Test func todaysRowsSayWhatTodayDoesnt() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        func trailing(_ title: String, _ context: PhoneRowContext) throws -> OLTrailing? {
            PhoneTaskRow.trailing(for: try #require(phone.task(title)), context: context, now: now, calendar: calendar)
        }
        /// A due date, which the row's date menu changes.
        func due(_ text: String, tone: OLTrailing.Tone, hasTime: Bool = false) -> OLTrailing {
            var trailing = OLTrailing.text(text, tone: tone)
            trailing.isDue = true
            trailing.hasTime = hasTime
            return trailing
        }
        // A planned day gone by says the day, not how late, and isn't red.
        let late = try #require(phone.task("Close out Q2 retro actions")?.dueDate)
        #expect(try trailing("Close out Q2 retro actions", .today)
                == due(CompactText.day(late, now: now, calendar: calendar), tone: .late))
        // A timed plan wears the clock, as the Mac's chip does.
        #expect(try trailing("Pay the ryokan deposit", .today) == due("18:00", tone: .due, hasTime: true))
        // Planned for today with no time: Today says only that it repeats.
        #expect(try trailing("Ask Mika to water the planters", .today)?.symbol == "repeat")
        #expect(try trailing("Ask Mika to water the planters", .today)?.text == nil)
        #expect(try trailing("Ask Mika to water the planters", .list)?.text == "Today")
        // A deadline is the value, ahead of the flag, which the row marks itself.
        #expect(try trailing("Book the ryokan", .list)?.symbol == nil)
        // Red whatever its day: every deadline is (MacList's "Due Mon").
        #expect(try trailing("Book the ryokan", .list)?.tone == .deadline)
        #expect(try trailing("Renew passports", .list)?.text == "Sat")
        #expect(try trailing("Reply to Kasuga about the tatami room", .list) == .text("08:28"))
        #expect(try trailing("Compare Gion vs Arashiyama", .list) == .text("Yesterday", tone: .done))
    }

    @Test func todaysScheduleRunsByTime() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let slots = PhoneWork.slots(phone.env.calendar, on: now, calendar: calendar)
        let agenda = TodayAgenda(tasks: lib.tasksInOutlineOrder(blocks: try blocks(phone)), now: now, calendar: calendar,
                                 order: .schedule, time: { slots[$0.id] })
        #expect(agenda.scheduled.map(\.displayTitle) == [
            "Close out Q2 retro actions", "Reserve the Nishiki market tour", "Fix the dripping bathroom tap",
            "Draft Q3 OKRs", "Write interview feedback for Priya", "Update the design role scorecard",
            "Order new water filters", "Pay the ryokan deposit", "Ask Mika to water the planters",
        ])
        #expect(agenda.tonight.map(\.displayTitle) == ["Pay the ryokan deposit"])
        #expect(!agenda.due.contains { $0.displayTitle == "Pay the ryokan deposit" })
        #expect(agenda.starred.map(\.displayTitle) == ["Book the ryokan", "Finish The Overstory"])
        // Only flagged, those two aren't Today's, nor in its count.
        #expect(agenda.progress == (2, 11))
    }

    // MARK: Timeline

    @Test func theTimelineDrawsTheMockupsDay() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now
        var meetings = PhoneFixture.meetings(now: now)
        let sync = try #require(meetings.firstIndex { $0.title == "Design sync" })
        meetings[sync].colorHex = 0x3A86F0
        phone.env.calendar.externalCalendars.editFixture(meetings)
        let schedule = TimelineSchedule(env: phone.env, library: try library(phone),
                                        day: phone.env.settings.calendar.startOfDay(for: now), now: now)
        let drawn = Dictionary(schedule.items.map { ($0.title, $0) }, uniquingKeysWith: { first, _ in first })
        #expect(drawn["Standup notes"]?.kind == .done)
        #expect(drawn["Draft Q3 OKRs"]?.kind == .working)
        #expect(drawn["Draft Q3 OKRs"]?.detail == "Now · 50 min left")
        #expect(drawn["Draft Q3 OKRs"]?.emphasis == .now)
        // What comes next is a step heavier; the rest are plain cards.
        #expect(drawn["Write interview feedback for Priya"]?.kind == .planned)
        #expect(drawn["Write interview feedback for Priya"]?.emphasis == .next)
        #expect(drawn["Update the design role scorecard"]?.emphasis == OLTimelineItem.Emphasis.none)
        #expect(drawn["Order new water filters"]?.movable == true)
        #expect(drawn["Design sync"]?.kind == .event)
        #expect(drawn["Design sync"]?.calendarColor == OLColorPair.color(0x3A86F0))
        #expect(drawn["Design sync"]?.location == "Studio, 3rd floor" && drawn["Design sync"]?.isPast == false)
        #expect(drawn["Team standup"]?.kind == .event && drawn["Team standup"]?.isPast == true)
        let timed = try #require(drawn["Pay the ryokan deposit"])
        #expect(timed.kind == .timed)
        #expect(OLTimeline.spoken(timed, calendar: TestClock.calendar) == "Pay the ryokan deposit, 18:00")
        #expect(OLTimeline.spoken(try #require(drawn["Write interview feedback for Priya"]), calendar: TestClock.calendar)
                == "Write interview feedback for Priya, 11:30 to 11:50, next")
        #expect(OLTimeline.spoken(try #require(drawn["Design sync"]), calendar: TestClock.calendar)
                == "Design sync, meeting, 14:00 to 15:00, Studio, 3rd floor, Work calendar")
        #expect(schedule.hours == 0...24)
        #expect(schedule.scrollHour == 9, "Open the day an hour before now")
        #expect(Set(schedule.toPlan.map(\.displayTitle)) == ["Close out Q2 retro actions", "Reserve the Nishiki market tour",
                                                              "Fix the dripping bathroom tap", "Ask Mika to water the planters"])
    }

    /// A slot gone by without work is missed, dashed, and can still be
    /// dragged to a new time; on another day nothing is now or next.
    @Test func aSlotGoneByIsMissed() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Fix the dripping bathroom tap"))
        let today = TestClock.calendar.startOfDay(for: TestClock.mockupNow)
        _ = try #require(phone.store.setPlacement(for: task, start: today.addingTimeInterval(8 * 3600),
                                                  end: today.addingTimeInterval(8.5 * 3600), isPinned: true))
        phone.env.calendar.replan(now: phone.env.now)
        let schedule = TimelineSchedule(env: phone.env, library: try library(phone), day: today, now: phone.env.now)
        let missed = try #require(schedule.items.first { $0.title == "Fix the dripping bathroom tap" && $0.end <= phone.env.now })
        #expect(missed.kind == .missed && missed.movable && missed.emphasis == .none)
        #expect(OLTimeline.spoken(missed, calendar: TestClock.calendar) == "Fix the dripping bathroom tap, missed, carried forward, 08:00 to 08:30")
        // Read the same populated day from the evening before. An empty
        // tomorrow would pass even if the first upcoming slot were highlighted.
        let next = TimelineSchedule(env: phone.env, library: try library(phone), day: today,
                                    now: today.addingTimeInterval(-3600))
        #expect(next.items.contains { $0.taskID == task.id } && next.items.allSatisfy { $0.emphasis == .none })
    }

    @Test func toPlanFitsTasksIntoFreeTimeWithUndo() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Fix the dripping bathroom tap"))
        #expect(phone.store.placements(taskID: task.id).isEmpty)
        #expect(phone.env.actions.fit([task]) == 1)
        let placement = try #require(phone.store.placements(taskID: task.id).first)
        #expect(placement.start >= phone.env.now)
        // Clear of the meeting and the other slots.
        #expect(phone.env.calendar.visibleBlocks.filter { $0.taskID != task.id && !$0.isCompleted }
            .allSatisfy { $0.end <= placement.start || $0.start >= placement.end })
        #expect(phone.env.tray.message?.text.hasPrefix("Planned “Fix the dripping bathroom tap” · Today") == true)
        phone.env.tray.performAction()
        #expect(phone.store.placements(taskID: task.id).isEmpty)
    }

    // MARK: Inbox and triage

    @Test func inboxGroupsKeepTheFilingCountSeparateFromRowsAndOtherLists() throws {
        let phone = try TestPhone(seeded: true)
        let env = phone.env
        let now = env.now
        let calendar = env.settings.calendar
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        let photos = try #require(phone.task("Send Jun the photos from Nara"))
        let books = try #require(phone.task("Return the library books"))
        let gift = try #require(phone.task("Gift ideas for Mika’s birthday"))
        let gym = try #require(phone.task("Cancel the gym trial before it renews"))
        let child = phone.store.insertChild(text: "Choose photos", of: photos, at: .last)
        child.createdAt = now.addingTimeInterval(-10 * 86400)
        let lib = try library(phone)

        func page(at date: Date, closing: Set<UUID> = []) -> InboxContents {
            InboxContents(library: lib, triage: env.triage, undatedTriage: env.undatedTriage,
                          closing: closing, expanded: [photos.id], now: date, calendar: calendar)
        }
        let initial = page(at: now)
        #expect(initial.sections.map(\.id) == [.today, .earlier])
        #expect(initial.sections.first?.rows.map(\.id) == [photos.id, child.id, gym.id])
        #expect(initial.toFile == 6 && initial.undated == 3)
        env.triage.keep(books.id)
        gift.deferredUntil = tomorrow
        let closing = Set([gym.id])
        let mixed = page(at: now, closing: closing)
        #expect(mixed.sections.map(\.id) == [.today, .earlier, .reviewed, .snoozed])
        #expect(mixed.sections.first { $0.id == .reviewed }?.rows.map(\.id) == [books.id])
        #expect(mixed.sections.first { $0.id == .snoozed }?.rows.map(\.id) == [gift.id])
        #expect(mixed.toFile == 3)
        #expect(mixed.toFile == lib.inboxQueue(triage: env.triage, closing: closing, now: now).count)
        #expect(Set(mixed.rows.map(\.id)).count == 7)
        #expect(mixed.rows.count == 7)
        env.triage.reviewKept()
        let returned = page(at: tomorrow)
        #expect(returned.sections.map(\.id) == [.earlier])
        #expect(returned.toFile == 6)
    }

    @Test func triageKeepsWhatItSetsAside() throws {
        let phone = try TestPhone(seeded: true)
        let session = phone.env.triage
        session.begin()
        let libraryAtStart = try library(phone)
        // The list leads with the newest capture. Filing starts with the oldest.
        #expect(InboxContents.captures(in: libraryAtStart, closing: []).first?.displayTitle == "Send Jun the photos from Nara")
        var queue = libraryAtStart.inboxQueue(triage: session, closing: [], now: phone.env.now)
        let gift = try #require(queue.first)
        #expect(gift.displayTitle == "Gift ideas for Mika’s birthday")
        session.keep(gift.id)
        queue = libraryAtStart.inboxQueue(triage: session, closing: [], now: phone.env.now)
        #expect(session.reviewed(queue: queue) == 1)
        #expect(queue.first?.displayTitle == "Return the library books")
        // Scheduled from the card, a task stays in the Inbox with its day.
        let books = try #require(phone.task("Return the library books"))
        phone.env.actions.schedule([books], on: TaskWhen.tomorrow(now: phone.env.now, calendar: phone.env.settings.calendar).date!)
        session.schedule(books.id, due: try #require(books.dueDate))
        #expect(books.listID == phone.store.inboxList()?.id)
        #expect(CompactText.dayOffset(from: phone.env.now, to: try #require(books.dueDate)) == 1)
        #expect(phone.env.tray.message?.text == "“Return the library books” planned for tomorrow")
        queue = try library(phone).inboxQueue(triage: session, closing: [], now: phone.env.now)
        #expect(session.reviewed(queue: queue) == 2)
        // Its Undo puts the card back on the queue, and out of the count.
        phone.env.tray.performAction()
        #expect(books.dueDate == nil)
        queue = try library(phone).inboxQueue(triage: session, closing: [], now: phone.env.now)
        #expect(queue.first?.displayTitle == "Return the library books")
        #expect(session.reviewed(queue: queue) == 1)
        // A card filed and then taken back is on the queue again too.
        let desk = try #require(phone.task("Look into a standing desk for the study"))
        #expect(phone.env.actions.move([desk], to: try #require(phone.list("Home"))))
        session.finish(desk.id)
        #expect(session.reviewed(queue: try library(phone).inboxQueue(triage: session, closing: [], now: phone.env.now)) == 2)
        phone.env.tray.performAction()
        #expect(session.reviewed(queue: try library(phone).inboxQueue(triage: session, closing: [], now: phone.env.now)) == 1)
        session.reviewKept()
        #expect(session.kept { _ in nil }.isEmpty)
    }

    /// Triage files a card into a list with a day as one step, with one Undo.
    @Test func triageFilesToAListWithADayInOneStep() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let task = try #require(phone.task("Look into a standing desk for the study"))
        let home = try #require(phone.list("Home"))
        let (inbox, due) = (task.listID, task.dueDate)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: phone.env.now)))
        #expect(phone.env.actions.file(task, to: home, when: .day(tomorrow, calendar: calendar)))
        let filed = try #require(phone.task("Look into a standing desk for the study"))
        #expect(filed.listID == home.id)
        #expect(filed.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow) } == true)
        #expect(phone.env.tray.message?.text == "Moved “Look into a standing desk for the study” to Home, for tomorrow")
        phone.env.tray.performAction()
        let back = try #require(phone.task("Look into a standing desk for the study"))
        #expect(back.listID == inbox && back.dueDate == due)
    }

    /// A day alone leaves the card in the Inbox, dated.
    @Test func triageDatesACardInPlace() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Return the library books"))
        let inbox = task.listID
        let friday = TestClock.mockupNow.addingTimeInterval(2 * 86_400)
        #expect(phone.env.actions.file(task, to: nil, when: .day(friday, calendar: TestClock.calendar)))
        #expect(task.listID == inbox && task.dueDate != nil)
        #expect(phone.env.tray.message?.text == "“Return the library books” for Fri")
        #expect(!phone.env.actions.file(task, to: nil, when: nil), "Nothing picked, nothing filed")
    }

    // MARK: Triage without a date

    /// No date deals the lists' open tasks with no day, in the lists' order:
    /// not the Inbox's, not Draft Q3 OKRs, planned for today, nor a subtask
    /// its open parent's card carries.
    @Test func noDateDealsTheListsUndatedTasksInTheirOrder() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let queue = lib.undatedQueue(blocks: try blocks(phone), kept: [], closing: [])
        #expect(queue.map(\.displayTitle) == ["Finish The Overstory", "Start Piranesi", "Share the OKR draft with leads"])
        #expect(lib.undatedCount(kept: [], closing: []) == 3)
        #expect(phone.env.triage(for: .undated) === phone.env.undatedTriage)
        #expect(phone.env.triage(for: .inbox) === phone.env.triage)
    }

    @Test func trashingAnUndatedCardMovesItsBranchAndUndoReturnsItInPlace() throws {
        let phone = try TestPhone(seeded: true)
        let env = phone.env
        let session = env.undatedTriage
        let task = try #require(phone.task("Finish The Overstory"))
        let listID = task.listID
        let child = phone.store.insertChild(text: "Read the last chapter", of: task, at: .last)
        func queue() throws -> [Block] {
            try library(phone).undatedQueue(blocks: blocks(phone), triage: session, closing: [], now: env.now)
        }
        let original = try queue().map(\.id)
        #expect(original.first == task.id)
        #expect(!original.contains(child.id))

        let decider = TriageDecider(env: env, mode: .undated)
        #expect(decider.trash(task))
        #expect(env.tray.message?.text == "Moved “Finish The Overstory” to Trash")
        #expect(env.haptics.lastPlayed == .warning)
        #expect(task.trashID == task.id && child.trashID == task.id)
        #expect(try phone.store.trashEntries().first { $0.id == task.id }?.subtaskCount == 1)
        #expect(!task.isCompleted && task.dueDate == nil)
        #expect(try queue().map(\.id) == Array(original.dropFirst()))
        #expect(session.reviewed(queue: try queue()) == 1)
        #expect(env.triage.finished.isEmpty)

        env.tray.performAction()
        #expect(task.trashID == nil && task.listID == listID)
        #expect(child.trashID == nil && child.parentID == task.id)
        #expect(try queue().map(\.id) == original)
        #expect(session.reviewed(queue: try queue()) == 0)
    }

    /// A day from a No date card dates it in one step, which takes it off the
    /// pass; Undo puts it back. Later sets a card aside until it's reviewed
    /// again, and Already done leaves the pass as it dwells.
    @Test func noDateDatesACardInOneStepWithUndo() throws {
        let phone = try TestPhone(seeded: true)
        let session = phone.env.undatedTriage
        func queue() throws -> [Block] {
            try library(phone).undatedQueue(blocks: try blocks(phone), triage: session, closing: phone.env.actions.closing, now: phone.env.now)
        }
        session.begin()
        let overstory = try #require(phone.task("Finish The Overstory"))
        let reading = overstory.listID
        let tomorrow = TaskWhen.tomorrow(now: phone.env.now, calendar: phone.env.settings.calendar).date!
        #expect(phone.env.actions.file(overstory, to: nil, when: .day(tomorrow, calendar: phone.env.settings.calendar)))
        session.finish(overstory.id)
        #expect(phone.env.tray.message?.text == "“Finish The Overstory” for tomorrow")
        #expect(overstory.listID == reading && overstory.dueDate.map { CompactText.dayOffset(from: phone.env.now, to: $0) } == 1)
        #expect(try queue().first?.displayTitle == "Start Piranesi")
        #expect(session.reviewed(queue: try queue()) == 1)
        // Undo: no date again, so back on the pass and out of the count.
        phone.env.tray.performAction()
        #expect(overstory.dueDate == nil)
        #expect(try queue().first?.displayTitle == "Finish The Overstory")
        #expect(session.reviewed(queue: try queue()) == 0)
        // Later: aside for this session, in No date's pass only.
        session.keep(overstory.id)
        #expect(try queue().first?.displayTitle == "Start Piranesi")
        #expect(try library(phone).undatedCount(triage: session, closing: [], now: phone.env.now) == 2)
        #expect(phone.env.triage.kept { _ in nil }.isEmpty)
        // Done: off the pass while it dwells, and once it's written.
        let piranesi = try #require(phone.task("Start Piranesi"))
        phone.env.actions.complete([piranesi])
        session.finish(piranesi.id)
        #expect(try queue().first?.displayTitle == "Share the OKR draft with leads")
        phone.env.actions.settleAll()
        #expect(piranesi.isCompleted)
        #expect(try queue().map(\.displayTitle) == ["Share the OKR draft with leads"])
        #expect(session.reviewed(queue: try queue()) == 2)
        session.reviewKept()
        #expect(try queue().first?.displayTitle == "Finish The Overstory")
    }

    // MARK: Capture

    @Test func aCaptureAddsWithUndo() throws {
        let phone = try TestPhone(seeded: true)
        let parse = CaptureParse("Buy yen for the trip fri 6pm ~15m #travel", reference: phone.env.now)
        let snapshot = parse.snapshot()
        #expect(snapshot.title == "Buy yen for the trip")
        #expect(snapshot.estimateMinutes == 15)
        #expect(snapshot.labels == ["travel"])
        #expect(CompactText.captureWhen(try #require(snapshot.date), includesTime: snapshot.includesTime, now: phone.env.now)
            == "Fri 25, 18:00")
        let block = try phone.store.saveCapture(snapshot, destinationID: nil)
        phone.env.actions.reportCapture(block)
        #expect(phone.env.tray.message?.text == "Added to Inbox")
        let id = block.id
        phone.env.tray.performAction()
        #expect(phone.store.block(id: id) == nil)
    }

    @Test func aPickedCaptureDayWorksWithoutDateParsing() throws {
        let phone = try TestPhone()
        let calendar = phone.env.settings.calendar
        let tomorrow = TaskWhen.tomorrow(now: phone.env.now, calendar: calendar).date!
        let picked = try #require(calendar.date(bySettingHour: 18, minute: 45, second: 30, of: tomorrow))
        let parse = CaptureParse("Buy yen tomorrow #travel !high ~15m", parsesDates: false, reference: phone.env.now)
        let snapshot = CaptureDueDate.chosen(picked, includesTime: false)
            .snapshot(parse, defaultDay: nil, calendar: calendar)
        let task = try phone.store.saveCapture(snapshot, destinationID: nil)
        let reader = ModelContext(phone.container)
        let id = task.id
        let saved = try #require(reader.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })).first)
        #expect(saved.displayTitle == "Buy yen tomorrow")
        #expect(saved.dueDate == calendar.startOfDay(for: tomorrow))
        #expect(!saved.includesTime)
        #expect(saved.priority == .high && saved.schedulingEstimateMinutes == 15)
        #expect(phone.store.labels(for: task).map(\.name) == ["travel"])
    }

    @Test func aPickedCaptureTimeSavesWithUndo() throws {
        let phone = try TestPhone()
        let calendar = phone.env.settings.calendar
        let tomorrow = TaskWhen.tomorrow(now: phone.env.now, calendar: calendar).date!
        let picked = try #require(calendar.date(bySettingHour: 18, minute: 45, second: 0, of: tomorrow))
        let snapshot = CaptureDueDate.chosen(picked, includesTime: true)
            .snapshot(CaptureParse("Pay the deposit", reference: phone.env.now), defaultDay: phone.env.now, calendar: calendar)
        let task = try phone.store.saveCapture(snapshot, destinationID: nil)
        #expect(task.dueDate == picked && task.includesTime)
        let id = task.id
        phone.env.actions.reportCapture(task)
        phone.env.tray.performAction()
        #expect(phone.store.block(id: id) == nil)
    }

    @Test func typingSomedayOverridesTheCurrentPlanningDay() {
        let now = TestClock.mockupNow
        let parsed = CaptureParse("Visit the museum someday", reference: now)
        let snapshot = CaptureDueDate.automatic.snapshot(parsed, defaultDay: now, calendar: TestClock.calendar)
        #expect(snapshot.isSomeday && snapshot.date == nil)
        let tomorrow = CaptureParse("Visit the museum tomorrow", reference: now)
        let choice = CaptureDueDate.someday.afterEditing(from: parsed, to: tomorrow)
        let dated = choice.snapshot(tomorrow, defaultDay: nil, calendar: TestClock.calendar)
        #expect(!dated.isSomeday && dated.date != nil)
    }

    @Test func somedayAndLabelDefaultsYieldToTheWordsAndClear() {
        let now = TestClock.mockupNow
        func snapshot(_ words: String, choice: CaptureDueDate = .automatic) -> CaptureSnapshot {
            let parse = CaptureParse(words, reference: now)
            return choice.snapshot(parse, defaultDay: nil, calendar: TestClock.calendar,
                                   defaultSomeday: true, labels: ["travel"])
        }
        let plain = snapshot("Plan the trip")
        #expect(plain.isSomeday && plain.date == nil && plain.labels == ["travel"])
        let dated = snapshot("Plan the trip tomorrow #travel")
        #expect(!dated.isSomeday && dated.date != nil && dated.labels == ["travel"])
        let repeating = snapshot("Plan the trip every week")
        #expect(!repeating.isSomeday && repeating.recurrence != nil)
        let cleared = snapshot("Plan the trip tomorrow", choice: .cleared)
        #expect(!cleared.isSomeday && cleared.date == nil)
    }

    @Test func clearingCaptureDueDateSuppressesTypedAndTodayDefaults() throws {
        let phone = try TestPhone()
        let calendar = phone.env.settings.calendar
        for text in ["Call mum", "Call mum tomorrow 6pm #home"] {
            let parse = CaptureParse(text, reference: phone.env.now)
            #expect(CaptureDueDate.automatic.snapshot(parse, defaultDay: phone.env.now, calendar: calendar).date != nil)
            let snapshot = CaptureDueDate.cleared.snapshot(parse, defaultDay: phone.env.now, calendar: calendar)
            let task = try phone.store.saveCapture(snapshot, destinationID: nil)
            #expect(task.dueDate == nil && !task.includesTime)
            #expect(task.displayTitle == "Call mum")
        }
    }

    @Test func editingCaptureTitleKeepsPickedDateWhileANewDateTakesOver() {
        let now = TestClock.mockupNow, calendar = TestClock.calendar
        let picked = CaptureDueDate.chosen(TaskWhen.tomorrow(now: now, calendar: calendar).date!, includesTime: false)
        let old = CaptureParse("Pay deposit #travel", reference: now)
        let renamed = CaptureParse("Pay the ryokan deposit #home ~15m", reference: now)
        #expect(picked.afterEditing(from: old, to: renamed) == picked)
        #expect(CaptureDueDate.cleared.afterEditing(from: old, to: renamed) == .cleared)
        let superseded = CaptureParse("Pay deposit tomorrow 6pm #travel", reference: now)
        let withoutTime = CaptureParse("Pay deposit tomorrow #travel", reference: now)
        #expect(picked.afterEditing(from: superseded, to: withoutTime) == picked)
        #expect(picked.afterEditing(from: withoutTime, to: old) == picked)
        let cleared = CaptureDueDate.cleared.afterEditing(from: superseded, to: old)
        #expect(cleared == .cleared)
        #expect(cleared.snapshot(old, defaultDay: now, calendar: calendar).date == nil)
        let dated = CaptureParse("Pay the ryokan deposit friday 6pm #home ~15m", reference: now)
        let choice = picked.afterEditing(from: renamed, to: dated)
        #expect(choice == .automatic)
        let snapshot = choice.snapshot(dated, defaultDay: now, calendar: calendar)
        #expect(snapshot.date == dated.schedule?.date && snapshot.includesTime)
        let repeating = CaptureParse("Pay deposit every monday #travel", reference: now)
        #expect(CaptureDueDate.cleared.afterEditing(from: old, to: repeating) == .automatic)
    }

    @Test func overridingTypedCaptureDatePreservesDateWordsInTheTitleAndMetadata() throws {
        let phone = try TestPhone()
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let parse = CaptureParse("Review Friday document tomorrow 6pm #work !high ~15m", reference: now)
        #expect(parse.title == "Review Friday document")
        let picked = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 3, to: now)!)
        let snapshot = CaptureDueDate.chosen(picked, includesTime: false)
            .snapshot(parse, defaultDay: nil, calendar: calendar)
        let task = try phone.store.saveCapture(snapshot, destinationID: nil)
        #expect(task.displayTitle == "Review Friday document")
        #expect(task.dueDate == picked && !task.includesTime)
        #expect(task.priority == .high && task.schedulingEstimateMinutes == 15)
        #expect(phone.store.labels(for: task).map(\.name) == ["work"])
        let cleared = CaptureDueDate.cleared.snapshot(parse, defaultDay: now, calendar: calendar)
        #expect(cleared.title == "Review Friday document" && cleared.date == nil && !cleared.includesTime)
        #expect(cleared.labels == ["work"] && cleared.priority == .high && cleared.estimateMinutes == 15)
    }

    @Test func aPickedCaptureDayAnchorsCadenceAndPreservesNamedWeekdays() throws {
        let phone = try TestPhone()
        let calendar = phone.env.settings.calendar
        let friday = try #require(calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: phone.env.now)))
        let choice = CaptureDueDate.chosen(friday, includesTime: false)
        let weekly = choice.snapshot(CaptureParse("Review every week", reference: phone.env.now), defaultDay: nil, calendar: calendar)
        let task = try phone.store.saveCapture(weekly, destinationID: nil)
        #expect(task.dueDate == friday)
        #expect(task.recurrence?.weekdays == [calendar.component(.weekday, from: friday)])
        let named = choice.snapshot(CaptureParse("Review every monday", reference: phone.env.now), defaultDay: nil, calendar: calendar)
        #expect(named.date == friday && named.recurrence?.weekdays == [2])
        let monthly = choice.snapshot(CaptureParse("Review monthly", reference: phone.env.now), defaultDay: nil, calendar: calendar)
        let monthlyTask = try phone.store.saveCapture(monthly, destinationID: nil)
        #expect(monthlyTask.recurrence?.dayOfMonth == calendar.component(.day, from: friday))
    }

    // MARK: Lists

    @Test func listsAreMadeRenamedArchivedAndTrashedWithUndo() throws {
        let phone = try TestPhone(seeded: true)
        let actions = phone.env.actions
        let garden = try #require(actions.createList(named: "  Garden "))
        #expect(garden.displayTitle == "Garden")
        let id = garden.id
        phone.env.tray.performAction()
        #expect(phone.store.list(id: id) == nil)

        let home = try #require(phone.list("Home"))
        actions.rename(home, to: "House")
        #expect(home.title == "House")
        phone.env.tray.performAction()
        #expect(home.title == "Home")

        actions.setArchived(true, for: home)
        #expect(home.isArchived)
        phone.env.tray.performAction()
        #expect(!home.isArchived)

        #expect(actions.trashList(home))
        #expect(home.trashID != nil)
        phone.env.tray.performAction()
        #expect(phone.list("Home")?.trashID == nil)
    }

    // MARK: Find

    @Test func findReadsLabelsAndDone() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let language = lib.findQuery
        let travel = FindScreen.results(for: "#travel ", language: language, library: lib, blocks: try blocks(phone),
                                        now: phone.env.now, calendar: phone.env.settings.calendar)
        #expect(travel.map(\.displayTitle) == ["Reserve the Nishiki market tour", "Book the ryokan", "Renew passports",
                                               "Pick up JR passes at Kyoto Station"])
        let withDone = FindScreen.results(for: "#travel done", language: language, library: lib, blocks: try blocks(phone),
                                          now: phone.env.now, calendar: phone.env.settings.calendar)
        #expect(withDone.count == 5)
        #expect(withDone.last?.displayTitle == "Reply to Kasuga about the tatami room")
    }

    /// Find still accepts Someday and Done as search terms. Completed tasks
    /// appear most recently finished first.
    @Test func theSomedayAndDoneQueriesFindTheirTasks() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let someday = FindScreen.results(for: "someday", language: lib.findQuery, library: lib,
                                         blocks: try blocks(phone), now: now, calendar: calendar)
        let titles = someday.map(\.displayTitle)
        #expect(titles.contains("Write the interviewers' onboarding guide"))
        #expect(titles.contains("Send Jun the photos from Nara"))
        #expect(titles.contains("Finish The Overstory"))
        #expect(!titles.contains("Draft Q3 OKRs"))
        #expect(someday.allSatisfy { !$0.isCompleted && $0.dueDate == nil })
        let done = FindScreen.results(for: "done", language: lib.findQuery, library: lib, blocks: try blocks(phone),
                                      now: now, calendar: calendar)
        #expect(!done.isEmpty && done.allSatisfy { $0.isCompleted })
        let times = done.compactMap(\.completedAt)
        #expect(times == times.sorted(by: >))
    }

    @Test func upcomingKeepsThePlanWhenTheDeadlineTakesTheTrailingPosition() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Reserve the Nishiki market tour"))
        let now = TestClock.mockupNow, calendar = TestClock.calendar
        let today = calendar.startOfDay(for: now)
        func detail(_ timing: UpcomingTasks.Timing? = nil) -> String? {
            UpcomingScreen.planDetail(for: task, timing: timing, now: now, calendar: calendar)
        }
        task.when = .day(today, calendar: calendar)
        task.deadline = now
        #expect(detail() == nil)
        task.when = .tomorrow(now: now, calendar: calendar)
        let differentDay = UpcomingTasks.Timing(day: today, time: nil, coversPlannedDay: false)
        #expect(detail(differentDay) == "Planned Tomorrow")
        let onDay = UpcomingTasks.Timing(day: today, time: nil, coversPlannedDay: true)
        task.when = .evening(of: today, calendar: calendar)
        #expect(detail(onDay) == "Evening")
        task.when = .day(today, hour: 11, minute: 15, calendar: calendar)
        let timed = UpcomingTasks.Timing(day: today, time: task.dueDate, coversPlannedDay: true)
        #expect(detail(timed) == "11:15")
        task.deadline = nil
        #expect(detail(timed) == nil, "The row has room for the time itself")
    }

    /// A deadline is the row's value, red however far off (MacList's "Due
    /// Mon"); the flag sits at the title's end until the task is done.
    @Test func deadlinesAndTheFlagShowOnTheRow() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let tour = try #require(phone.task("Reserve the Nishiki market tour"))
        let due = try #require(PhoneTaskRow.trailing(for: tour, context: .today, now: now, calendar: calendar))
        #expect(due.symbol == nil && due.tone == .deadline && due.text == "Due today")
        tour.deadline = calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: now))
        let ahead = try #require(PhoneTaskRow.trailing(for: tour, context: .list, now: now, calendar: calendar))
        #expect(ahead.symbol == nil && ahead.tone == .deadline && ahead.text == "Due Sat", "Red before its day too")
        // Ticked, it's no longer a deadline to meet.
        #expect(PhoneTaskRow.trailing(for: tour, closing: true, context: .list, now: now, calendar: calendar)?.tone != .deadline)

        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.setFlagged(true, for: [task])
        #expect(OLTaskChipRow<EmptyView>.showsFlag(state: .open, flagged: task.isFlagged))
        #expect(!OLTaskChipRow<EmptyView>.showsFlag(state: .done, flagged: task.isFlagged))
        phone.env.actions.setFlagged(false, for: [task])
        #expect(!OLTaskChipRow<EmptyView>.showsFlag(state: .open, flagged: task.isFlagged))
    }

    /// A tick dwells for the undo window, drawn done where it was, its
    /// countdown draining to the write; ticking it again takes it back.
    @Test func aTickDwellsWithItsCountdown() throws {
        let phone = try TestPhone(seeded: true)
        let actions = phone.env.actions
        let task = try #require(phone.task("Start Piranesi"))
        actions.complete([task])
        #expect(actions.isClosing(task.id) && !task.isCompleted)
        let window = try #require(actions.dwells[task.id])
        #expect(abs(window.upperBound.timeIntervalSince(window.lowerBound) - (actions.dwell + 0.3)) < 0.001)
        #expect(PhoneTaskRow.check(for: task, closing: true, now: phone.env.now, calendar: phone.env.settings.calendar) == .done)
        #expect(OLUndoCountdown.left(of: window, at: window.lowerBound) == 1)
        let middle = window.lowerBound.addingTimeInterval(window.upperBound.timeIntervalSince(window.lowerBound) / 2)
        #expect(abs(OLUndoCountdown.left(of: window, at: middle) - 0.5) < 0.001)
        #expect(OLUndoCountdown.left(of: window, at: window.upperBound.addingTimeInterval(1)) == 0)
        actions.toggle(task)
        #expect(!actions.isClosing(task.id) && actions.dwells[task.id] == nil && !task.isCompleted)
    }

    @Test func agendaKeepsMeetingsSlotsAndPlainDatesDistinct() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Amsterdam"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 25)))
        func at(_ hour: Int) -> Date { day.addingTimeInterval(Double(hour) * 3600) }
        let list = TaskList(title: "Reading")
        func task(_ title: String, _ when: TaskWhen) -> Block {
            let item = Block(kind: .task, text: title)
            item.listID = list.id
            item.when = when
            return item
        }
        let untimed = task("Choose a book", .day(day, calendar: calendar))
        let timed = task("Phone the shop", .day(day, hour: 10, calendar: calendar))
        let placed = task("Read", .day(day, hour: 16, calendar: calendar))
        let next = task("Return it", .day(at(24), hour: 0, calendar: calendar))
        let library = NextLibrary(lists: [list], sections: [], labels: [], tasks: [untimed, timed, placed, next])
        let slots = [9, 14].map { hour in
            PlannedBlock(id: "read-\(hour)", taskID: placed.id, occurrenceID: placed.occurrenceID,
                         start: at(hour), end: at(hour + 1), isPinned: true, placementID: UUID())
        }
        let hold = FixedBusyTime(id: "hold", title: "Holiday", start: day, end: at(24))
        let call = FixedBusyTime(id: "call", title: "Check in", start: at(10), end: at(11))
        let overnight = FixedBusyTime(id: "night", title: "Travel", start: at(-1), end: at(1))
        let agenda = CalendarAgenda(containing: day, now: at(8), calendar: calendar, library: library,
                                    blocks: slots, busy: [call, hold, overnight])
        let today = try #require(agenda.days.first { $0.isToday })
        #expect(today.schedule.holds == [hold])
        #expect(today.schedule.items.compactMap(\.block).count == 2)
        #expect(today.schedule.items.compactMap(\.meeting) == [overnight, call])
        #expect(today.rows.map(\.time) == [day, at(9), at(10), at(10), nil])
        #expect(today.tasks.map(\.id) == [placed.id, timed.id, untimed.id])
        #expect(today.rows[2].task == nil)
        #expect(today.rows.filter(\.fromSlot).compactMap(\.task).map(\.id) == [placed.id])
        #expect(agenda.load[day] == 6)
        let tomorrow = try #require(agenda.days.first { $0.offset == 1 })
        #expect(tomorrow.tasks.map(\.id) == [next.id])
        #expect(tomorrow.schedule.holds.isEmpty)
        let sections = agenda.sections(selected: day)
        #expect(sections.past.map(\.offset) == [-1])
        #expect(sections.visible(earlier: false).map(\.offset) == [0, 1])
        #expect(sections.visible(earlier: true).map(\.offset) == [-1, 0, 1])
        let empty = agenda.sections(selected: at(48))
        #expect(empty.main.map(\.offset) == [0, 1, 2])
    }

    @Test func calendarFollowsWeekStartAcrossTheClockChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Amsterdam"))
        calendar.firstWeekday = 1
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 10)))
        let library = NextLibrary(lists: [], sections: [], labels: [], tasks: [])
        let agenda = CalendarAgenda(containing: now, now: now, calendar: calendar, library: library,
                                    blocks: [], busy: [])
        #expect(agenda.days.map(\.offset) == [-1, 0, 1, 2, 3, 4, 5])
        #expect(agenda.dates.allSatisfy { calendar.component(.hour, from: $0) == 0 })
        #expect(agenda.dates[1].timeIntervalSince(agenda.dates[0]) == 23 * 3600)
        #expect(agenda.isEmpty)
        #expect(agenda.sections(selected: agenda.dates[1]).main.map(\.offset) == [0])
        calendar.firstWeekday = 2
        let monday = CalendarAgenda(containing: now, now: now, calendar: calendar, library: library,
                                    blocks: [], busy: [])
        #expect(monday.days.map(\.offset) == Array(0...6))
    }

    @Test func aBusyOnlyCalendarNeverShowsPrivateDetails() throws {
        let start = TestClock.calendar.startOfDay(for: Date.now)
        let busy = FixedBusyTime(id: "limited", title: "Client visit", start: start, end: start.addingTimeInterval(1800),
                                 location: "Office", calendarTitle: "Personal", colorHex: 0x112233, isBusyOnly: true)
        var hold = busy
        hold.id = "hold"
        hold.end = start.addingTimeInterval(23 * 3600)
        let schedule = TodaySchedule(blocks: [], busy: [busy, hold], now: start, calendar: TestClock.calendar)
        let meeting = try #require(schedule.items.first?.meeting)
        let allDay = try #require(schedule.holds.first)
        for event in [meeting, allDay] {
            #expect(event.isBusyOnly && event.title == "Busy")
            #expect(event.colorHex == nil && event.location == nil && event.calendarTitle == nil)
        }
    }

    /// Calendar keeps a ticked task's row on its day while it dwells, so
    /// its countdown shows there too.
    @Test func calendarKeepsADwellingTickOnItsDay() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let today = calendar.startOfDay(for: now)
        func current(_ library: NextLibrary) throws -> CalendarDay {
            let agenda = CalendarAgenda(containing: today, now: now, calendar: calendar, library: library,
                                        coordinator: phone.env.calendar, meetings: WidgetSnapshotSources.MeetingCache(),
                                        closing: phone.env.actions.closing)
            return try #require(agenda.days.first { $0.isToday })
        }
        let day = try current(lib)
        // One that doesn't repeat: a repeat rolls on to its next day at once.
        let task = try #require(day.tasks.first { $0.recurrence == nil })
        phone.env.actions.complete([task])
        #expect(phone.env.actions.isClosing(task.id))
        let dwelling = try current(library(phone))
        #expect(dwelling.tasks.contains { $0.id == task.id })
    }

    /// Where and when a capture came in, the hours run together ("2h ago").
    @Test func aCapturesSourceSaysWhen() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let task = try #require(phone.task("Start Piranesi"))
        task.createdAt = now.addingTimeInterval(-(2 * 3600 + 300))
        #expect(InboxContents.source(of: task, now: now, calendar: calendar).hasSuffix("2h ago"))
        task.createdAt = now.addingTimeInterval(-25 * 60)
        #expect(InboxContents.source(of: task, now: now, calendar: calendar).hasSuffix("25 min ago"))
    }

    // MARK: Activity, Settings, Trash

    @Test func activityFindsFinishedTasksAndKeepsTheStreak() throws {
        let phone = try TestPhone(seeded: true)
        let heatmap = try phone.store.activityHeatmap(now: phone.env.now, calendar: phone.env.settings.calendar)
        #expect(heatmap.total == 81)
        #expect(heatmap.streak == 6)
        let found = ActivityScreen.finished(matching: "STANDUP notes", in: heatmap)
        #expect(found.map(\.title) == ["Standup notes"])
        let item = try #require(found.first)
        #expect(!item.listTitle.isEmpty)
        #expect(ActivityScreen.finished(matching: "standUP \(item.listTitle)", in: heatmap).map(\.title) == ["Standup notes"])
        #expect(heatmap.finished(matching: item.listTitle).contains(item))
        #expect(ActivityScreen.finished(matching: "  ", in: heatmap).isEmpty)
        #expect(ActivityScreen.finished(matching: "no such task", in: heatmap).isEmpty)
    }

    @Test func planHoursReadAsTheMockupDoes() {
        #expect(PlanHours.summary(CalendarPreferences()) == "09–17 · 18–21")
        #expect(PlanHours.clock(9 * 60 + 30) == "09:30")
        var off = AvailabilityProfile.workDefault
        off.weekly = [:]
        #expect(PlanHours.summary(off) == "Off")
    }

    /// Saving without a change keeps the hours, breaks and a 24:00 end as
    /// they were; a change moves only the usual hours.
    @Test func planHoursChangeOnlyWhatWasChanged() {
        var profile = AvailabilityProfile.workDefault
        profile.weekly[6] = [AvailabilityWindow(startMinute: 10 * 60, endMinute: 24 * 60)]
        var draft = PlanHoursDraft(profile, default: AvailabilityWindow(startMinute: 9 * 60, endMinute: 17 * 60))
        #expect(draft.applied(to: profile, days: []) == profile)
        draft.end = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now)!
        let changed = draft.applied(to: profile, days: [])
        #expect(changed.weekly[2] == [AvailabilityWindow(startMinute: 9 * 60, endMinute: 18 * 60)])
        // Friday's own hours, and the lunch break, stay.
        #expect(changed.weekly[6] == [AvailabilityWindow(startMinute: 10 * 60, endMinute: 24 * 60)])
        #expect(changed.breaks == profile.breaks)
    }

    /// Planning a task moves its slot rather than adding a second, and Undo
    /// puts the old one back.
    @Test func planningReplacesATasksSlot() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Update the design role scorecard"))
        let before = try #require(phone.store.placements(taskID: task.id).first)
        let (start, end) = (before.start, before.end)
        #expect(phone.env.actions.fit([task]) == 1)
        let after = phone.store.placements(taskID: task.id).filter { $0.occurrenceID == task.occurrenceID }
        #expect(after.count == 1)
        phone.env.tray.performAction()
        let restored = phone.store.placements(taskID: task.id)
        #expect(restored.count == 1)
        #expect(restored.first?.start == start)
        #expect(restored.first?.end == end)
    }

    @Test func aTaskComesOffTheCalendarWithUndo() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Order new water filters"))
        #expect(phone.env.actions.unplace(task))
        #expect(phone.store.placements(taskID: task.id).isEmpty)
        #expect(!phone.env.actions.unplace(task))
        phone.env.tray.performAction()
        #expect(phone.store.placements(taskID: task.id).count == 1)
    }

    // MARK: Widgets

    /// The widgets count Today as the iPhone's Today does, planned work too
    /// and not what's only flagged: "2 of 11 done", "9 open", in the order it
    /// draws the day.
    @Test func theWidgetsCountTodayAsTheAppDoes() throws {
        let phone = try TestPhone(seeded: true)
        let publisher = WidgetSnapshotPublisher(store: phone.store, sources: .live(
            calendar: phone.env.calendar, settings: phone.env.settings, libraryID: phone.env.libraryID, isAppActive: { true }))
        let snapshot = publisher.buildSnapshot(now: phone.env.now)
        // The widget's total: done, overdue, due and the rest of Today.
        let done = snapshot.completedTodayCount
        #expect(done == 2)
        #expect(done + snapshot.overdueCount + snapshot.dueTodayCount + snapshot.plannedTodayCount == 11)
        #expect(snapshot.overdueCount == 3)
        let titles: [String] = snapshot.todayPlan.prefix(5).map { $0.title }
        #expect(titles == [
            "Close out Q2 retro actions", "Reserve the Nishiki market tour", "Fix the dripping bathroom tap",
            "Draft Q3 OKRs", "Write interview feedback for Priya",
        ])
    }

    // MARK: Estimate and the view toggle

    @Test func estimatesReadAsTime() {
        #expect(OLEstimateSlider.label(45) == "45 min")
        #expect(OLEstimateSlider.label(60) == "1 h")
        #expect(OLEstimateSlider.label(90) == "1 h 30 min")
        #expect(OLEstimateSlider.spoken(90) == "1 hour 30 minutes")
        #expect(OLEstimateSlider.spoken(120) == "2 hours")
    }

    // MARK: Work

    /// Done on running work stops it at once, as on the Mac; Undo in the
    /// dwell offers it again, paused.
    @Test func doneStopsTheWorkAndUndoOffersItAgain() throws {
        let phone = try TestPhone(seeded: true)
        let draft = try #require(phone.task("Draft Q3 OKRs"))
        #expect(phone.env.calendar.activeSession?.taskID == draft.id)
        phone.env.actions.complete([draft])
        #expect(phone.env.calendar.activeSession == nil)
        #expect(phone.env.calendar.resumableTask == nil)
        phone.env.tray.performAction()
        #expect(!draft.isCompleted)
        #expect(phone.env.calendar.resumableTask?.id == draft.id)
    }

    /// Starting work is a step Activity can take back: the work stops, its
    /// session goes, and what was running before is offered again.
    @Test func startingWorkCanBeUndone() throws {
        let phone = try TestPhone(seeded: true)
        let draft = try #require(phone.task("Draft Q3 OKRs"))
        let priya = try #require(phone.task("Write interview feedback for Priya"))
        #expect(phone.env.actions.startWork(priya))
        let session = try #require(phone.env.calendar.activeSession)
        #expect(session.taskID == priya.id)
        #expect(phone.env.actions.latest?.sessionID == session.id)
        phone.env.actions.undoLatest()
        #expect(phone.env.calendar.activeSession == nil)
        #expect(phone.store.workSessions(taskID: priya.id).isEmpty)
        #expect(phone.env.calendar.resumableTask?.id == draft.id)
    }

    /// Start working on the task already running starts nothing, so it
    /// offers no Undo that could take its recorded time.
    @Test func startingTheRunningTaskOffersNoUndo() throws {
        let phone = try TestPhone(seeded: true)
        let draft = try #require(phone.task("Draft Q3 OKRs"))
        let running = try #require(phone.env.calendar.activeSession)
        let offered = try #require(phone.env.actions.latest)
        Thread.sleep(forTimeInterval: 0.02)
        #expect(phone.env.actions.startWork(draft))
        #expect(phone.env.calendar.activeSession?.id == running.id)
        #expect(phone.env.actions.latest?.at == offered.at, "No new step, so no new Undo")
    }

    /// The fixture's running work is the session's latest step, as the
    /// design's Activity draws it with Undo; Undo stops it and takes it out.
    @Test func theFixturesRunningWorkCanBeUndone() throws {
        let phone = try TestPhone(seeded: true)
        let draft = try #require(phone.task("Draft Q3 OKRs"))
        let session = try #require(phone.env.calendar.activeSession)
        #expect(session.taskID == draft.id && session.endedAt == nil)
        #expect(phone.env.actions.latest?.sessionID == session.id)
        #expect(phone.env.actions.latest?.text == "Started “Draft Q3 OKRs”")
        phone.env.actions.undoLatest()
        #expect(phone.env.calendar.activeSession == nil)
        #expect(phone.store.workSessions(taskID: draft.id).allSatisfy { $0.id != session.id })
        #expect(phone.env.actions.latest == nil)
    }

    // MARK: Timeline

    /// A drop lands on the nearest quarter hour, ends by midnight, and on
    /// today never before the next quarter hour from now; a day gone, or too
    /// little of today left, takes none.
    @Test func aDropStartsOnTheQuarterHour() throws {
        let calendar = TestClock.calendar
        let now = TestClock.mockupNow
        let today = calendar.startOfDay(for: now)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        func y(_ hour: Double) -> CGFloat { OLTimeline.inset + CGFloat(hour) * 44 }
        func start(_ hour: Double, day: Date, minutes: Int = 30, now: Date = now) -> String {
            guard let date = TimelinePlanning.start(atContentY: y(hour), day: day, minutes: minutes, now: now,
                                                    hourHeight: 44, calendar: calendar) else { return "none" }
            return "\(calendar.isDate(date, inSameDayAs: day) ? "" : "other ")\(CompactText.clock(date, calendar: calendar))"
        }
        #expect(start(14 + 7 / 60, day: today) == "14:00")
        #expect(start(14 + 8 / 60, day: today) == "14:15")
        #expect(start(9, day: today) == "10:45")
        #expect(start(9, day: tomorrow) == "09:00")
        #expect(start(23.9, day: tomorrow, minutes: 90) == "22:30")
        #expect(start(-1, day: tomorrow) == "00:00")
        #expect(start(15, day: yesterday) == "none")
        let late = today.addingTimeInterval(23 * 3600 + 20 * 60)
        #expect(start(23.5, day: today, minutes: 30, now: late) == "23:30")
        #expect(start(23.5, day: today, minutes: 60, now: late) == "none")
    }

    @Test func crowdedHoursKeepWorkingVisibleAndAccountForEveryItem() throws {
        let start = TestClock.mockupNow
        let first = (0..<5).map { index in
            OLTimelineItem(id: "task-\(index)", kind: index == 4 ? .working : .event, title: "Task \(index)",
                           start: start.addingTimeInterval(Double(index * 60)), end: start.addingTimeInterval(3600))
        }
        let later = first.map { item in
            OLTimelineItem(id: "later-\(item.id)", kind: .event, title: item.title,
                           start: item.start.addingTimeInterval(7200), end: item.end.addingTimeInterval(7200))
        }
        let items = first + later
        let frames = OLTimeline.frames(items, top: { $0.timeIntervalSince(start) / 60 }, minimum: OLTimeline.minimumHeight)
        let narrow = OLTimelineColumns(items: items, frames: frames, width: 290)
        #expect(narrow.blocks["task-4"] != nil)
        #expect(narrow.blocks["later-task-1"] != nil, "The active slot only displaces items at its own time")
        #expect(narrow.blocks.values.allSatisfy { $0.width >= 92 && $0.maxX <= 290 - OLTimeline.minimumHeight })
        #expect(narrow.more.count == 2)
        let found = Array(narrow.blocks.keys) + narrow.more.flatMap { $0.items.map(\.id) }
        #expect(found.sorted() == items.map(\.id).sorted())
        let wide = OLTimelineColumns(items: items, frames: frames, width: 580)
        #expect(wide.more.isEmpty)
        #expect(wide.blocks.count == items.count)
    }

    /// Blocks that overlap share the width, each in the first free column.
    @Test func overlappingBlocksShareTheWidth() throws {
        let base = TestClock.calendar.startOfDay(for: TestClock.mockupNow)
        func at(_ hour: Double) -> Date { base.addingTimeInterval(hour * 3600) }
        let items = [
            OLTimelineItem(id: "a", kind: .event, title: "A", start: at(14), end: at(15)),
            OLTimelineItem(id: "b", kind: .planned, title: "B", start: at(14.5), end: at(16)),
            OLTimelineItem(id: "c", kind: .planned, title: "C", start: at(15.25), end: at(15.75)),
            OLTimelineItem(id: "d", kind: .planned, title: "D", start: at(17), end: at(17.5)),
        ]
        let frames = OLTimeline.frames(items, top: { CGFloat($0.timeIntervalSince(base) / 3600) * 44 }, minimum: 22)
        #expect(frames["a"]?.index == 0 && frames["a"]?.count == 2)
        #expect(frames["b"]?.index == 1 && frames["b"]?.count == 2)
        #expect(frames["c"]?.index == 0 && frames["c"]?.count == 2, "C takes A's column once A has ended")
        #expect(frames["d"]?.index == 0 && frames["d"]?.count == 1)
        #expect(frames["b"]?.height == 66)

        let short = OLTimelineItem(id: "short", kind: .event, title: "Standup", start: at(16.75), end: at(17))
        func clock(_ date: Date) -> CGFloat { date.timeIntervalSince(base) / 3600 * 44 }
        let pair = [short, items[3]]
        let scale = OLTimelineScale(pair, top: clock)
        let touching = OLTimeline.frames(pair, top: { scale.position(clock($0)) }, minimum: OLTimeline.minimumHeight)
        let meeting = try #require(touching["short"])
        let task = try #require(touching["d"])
        #expect(meeting.height == 44 && meeting.count == 1 && task.count == 1)
        #expect(meeting.top + meeting.height <= task.top, "Both targets are clear at 16:45 and 17:00")
        #expect(scale.clock(task.top) == clock(at(17)))
        #expect(scale.clock(meeting.top + meeting.height / 2) == 16.875 * 44, "Drops follow the stretched grid")
        #expect(TimelinePlanning.start(atContentY: task.top + OLTimeline.inset, day: base, minutes: 15,
                                       now: TestClock.mockupNow, hourHeight: 44, calendar: TestClock.calendar,
                                       scale: scale) == at(17))
        #expect(scale.position(18 * 44) - task.top == 44, "The next hour keeps its usual scale")
        let margins = 2 * OLTimeline.inset
        #expect(scale.fittingHeight(in: 90 + margins, from: 16, through: 24, hourHeight: 44) == 77 + margins,
                "The iPad fits the stretched hour, keeping the 17:00 label intact")
        #expect(scale.fittingHeight(in: 90 + margins, from: 23, through: 24, hourHeight: 44) == 88 + margins,
                "An evening day opens on the last two full hours")
        #expect(scale.fittingHeight(in: 34, from: 16, through: 24, hourHeight: 44) == 34,
                "A compact window never grows beyond the space available")
    }

    /// Dropping a planned task moves its slot there, pinned, for its
    /// estimate; Undo puts it back.
    @Test func droppingAPlannedTaskMovesItsSlot() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Update the design role scorecard"))
        let before = try #require(phone.store.placements(taskID: task.id).first)
        let (oldStart, oldEnd, wasPinned) = (before.start, before.end, before.isPinned)
        let start = oldStart.addingTimeInterval(2 * 3600)
        #expect(phone.env.actions.place(task, at: start))
        let after = phone.store.placements(taskID: task.id)
        #expect(after.count == 1 && after[0].id == before.id)
        #expect(after[0].start == start && after[0].isPinned)
        #expect(after[0].end == start.addingTimeInterval(TimeInterval(phone.env.actions.planMinutes(for: task) * 60)))
        #expect(phone.env.tray.message?.text == "Planned “Update the design role scorecard” · Today 15:00")
        phone.env.tray.performAction()
        let back = phone.store.placements(taskID: task.id)
        #expect(back.count == 1 && back[0].start == oldStart && back[0].end == oldEnd)
        #expect(back[0].id == before.id && back[0].isPinned == wasPinned)
    }

    /// A dragged slot moves alone and keeps its length; the task's other
    /// slots stay, and Undo puts it back.
    @Test func draggingOneOfSeveralSlotsMovesOnlyIt() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Book the ryokan"))
        let today = TestClock.calendar.startOfDay(for: TestClock.mockupNow)
        let first = try #require(phone.store.setPlacement(for: task, start: today.addingTimeInterval(15 * 3600),
                                                         end: today.addingTimeInterval(15.5 * 3600), isPinned: true))
        let second = try #require(phone.store.setPlacement(for: task, start: today.addingTimeInterval(19 * 3600),
                                                          end: today.addingTimeInterval(20 * 3600), isPinned: true))
        let start = today.addingTimeInterval(21 * 3600)
        #expect(phone.env.actions.place(task, at: start, placementID: second.id))
        let slots = phone.store.placements(taskID: task.id)
        #expect(slots.count == 2)
        #expect(slots.first { $0.id == first.id }?.start == today.addingTimeInterval(15 * 3600))
        #expect(slots.first { $0.id == second.id }.map { ($0.start, $0.end) } ?? (.distantPast, .distantPast)
            == (start, start.addingTimeInterval(3600)))
        phone.env.tray.performAction()
        #expect(phone.store.placements(taskID: task.id).first { $0.id == second.id }?.start == today.addingTimeInterval(19 * 3600))
    }

    /// Dropping a task with no slot gives it one; Undo takes it away.
    @Test func droppingAnUnplacedTaskPlansIt() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Book the ryokan"))
        #expect(phone.store.placements(taskID: task.id).isEmpty)
        let start = TestClock.mockupNow.addingTimeInterval(4 * 3600 + 20 * 60)
        #expect(phone.env.actions.place(task, at: start))
        #expect(phone.store.placements(taskID: task.id).map(\.start) == [start])
        phone.env.tray.performAction()
        #expect(phone.store.placements(taskID: task.id).isEmpty)
    }

    /// The slot follows the estimate: the same start, that long after.
    @Test func theSlotFollowsTheEstimate() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Update the design role scorecard"))
        let before = try #require(phone.store.placements(taskID: task.id).first)
        let start = before.start
        phone.env.actions.setEstimate(45, for: task)
        #expect(task.schedulingEstimateMinutes == 45)
        let after = try #require(phone.store.placements(taskID: task.id).first)
        #expect(after.start == start)
        #expect(after.end == start.addingTimeInterval(45 * 60))
    }

    /// Already done on a repeating Inbox task rolls it on and moves triage to
    /// the next card, as the Mac's does.
    @Test func triageMovesOnFromARepeat() throws {
        let phone = try TestPhone(seeded: true)
        let gift = try #require(phone.task("Gift ideas for Mika’s birthday"))
        gift.dueDate = phone.env.settings.calendar.startOfDay(for: phone.env.now)
        gift.recurrence = .weekly
        phone.store.save()
        let session = phone.env.triage
        session.begin()
        phone.env.actions.complete([gift])
        session.keep(gift.id)
        let queue = try library(phone).inboxQueue(triage: session, closing: phone.env.actions.closing, now: phone.env.now)
        #expect(queue.first?.displayTitle == "Return the library books")
        #expect(session.reviewed(queue: queue) == 1)
    }

    @Test func newWeekStartFollowsTheChosenDayOrRegion() throws {
        let phone = try TestPhone()
        let settings = phone.env.settings
        for day in AppSettings.weekStartOptions {
            settings.firstWeekday = day
            let calendar = settings.calendar
            let first = try #require(PlanningPeriod.week.interval(now: phone.env.now, offset: 0, calendar: calendar))
            #expect(calendar.component(.weekday, from: first.start) == (day == 0 ? Calendar.current.firstWeekday : day))
            #expect(!AppSettings.weekStartName(day).isEmpty)
        }
    }

    @Test func trashFindsItemsByOriginalLocationWithoutChangingTheBranch() {
        let metadata = TrashMetadata(deletedAt: TestClock.mockupNow, listTitle: "Café", parentTitle: "Garden", labels: [])
        let item = TrashEntry(id: UUID(), title: "Water plants", isList: false, metadata: metadata, blockCount: 3, subtaskCount: 2)
        let other = TrashEntry(id: UUID(), title: "Home", isList: true, metadata: nil, blockCount: 1)
        let trash = [item, other]
        let matches = TrashEntry.matching("PLANTS cafe", in: trash)
        #expect(matches.map(\.id) == [item.id] && matches.first?.subtaskCount == 2)
        #expect(TrashEntry.matching("Garden", in: trash).map(\.id) == [item.id])
        #expect(TrashEntry.matching(" home ", in: trash).map(\.id) == [other.id])
        #expect(TrashEntry.matching("  ", in: trash).count == 2)
        #expect(TrashEntry.matching("gone", in: trash).isEmpty)
    }

    @Test func trashSaysHowLongAgo() {
        let now = TestClock.mockupNow
        #expect(TrashScreen.ago(now.addingTimeInterval(-3 * 3600), now: now) == "3h ago")
        #expect(TrashScreen.ago(now.addingTimeInterval(-86_400), now: now) == "yesterday")
        #expect(TrashScreen.ago(now.addingTimeInterval(-3 * 86_400), now: now) == "3 days ago")
    }
}
