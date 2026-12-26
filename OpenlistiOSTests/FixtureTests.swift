//
//  FixtureTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// The review fixture is the library the mockups show.
@MainActor
struct FixtureTests {
    /// The Mac's review sample (`SampleData`) is this library: the same
    /// lists, glyphs and colours, so both apps' captures show one library.
    /// No list wears the amber, which reads as the app's own honey.
    @Test func macSampleHasTheFixturesListsInTheirColours() throws {
        let phone = try TestPhone(seeded: true)
        let mac = try TestLibrary()
        SampleData.seed(into: mac.store, now: TestClock.mockupNow)
        func lists(_ store: Store) -> [String] {
            store.allLists().filter { !$0.isSystemInbox }.map { "\($0.icon) \($0.title) \($0.accent.rawValue)" }
        }
        #expect(lists(phone.store) == ["🗻 Weekend in Kyoto violet", "🏡 Home green", "📚 Reading teal",
                                       "💼 Q3 planning blue", "🎯 Hiring loop pink"])
        #expect(lists(mac.store) == lists(phone.store))
        func labels(_ store: Store) -> [String] { store.allLabels().map { "\($0.name) \($0.accent.rawValue)" }.sorted() }
        #expect(labels(mac.store) == labels(phone.store))
    }

    @Test func inboxHoldsSixCapturesAgedAsTheMockup() throws {
        let phone = try TestPhone(seeded: true)
        let inbox = try #require(phone.store.inboxList())
        let tasks = phone.store.blocks(inList: inbox.id).filter(\.isTask)
        #expect(tasks.count == 6)
        #expect(tasks.map { CompactText.age(of: $0.createdAt, now: TestClock.mockupNow) } == ["2h", "5h", "1d", "2d", "3d", "4d"])
    }

    /// "2 of 11 done": 9 open, 3 of them late, and two done today; the two
    /// flagged alone aren't Today's.
    @Test func todayHasTheMockupsTasks() throws {
        let phone = try TestPhone(seeded: true)
        let tasks = try phone.container.mainContext.fetch(FetchDescriptor<Block>()).filter { phone.store.block(id: $0.id) != nil }
        let agenda = TodayAgenda(tasks: tasks.filter(\.isTask), now: TestClock.mockupNow, order: .schedule)
        #expect(agenda.progress.done == 2)
        #expect(agenda.progress.total == 11)
        #expect(agenda.overdue.map(\.text) == ["Close out Q2 retro actions", "Reserve the Nishiki market tour",
                                               "Fix the dripping bathroom tap"])
        #expect(Set(agenda.starred.map(\.text)) == ["Book the ryokan", "Finish The Overstory"])
        #expect(Set(agenda.doneToday.map(\.text)) == ["Standup notes", "Reply to Kasuga about the tatami room"])
        #expect(agenda.planned.map(\.text) == ["Draft Q3 OKRs"])
    }

    @Test func draftQ3OKRsIsUnderWayWithFiftyMinutesLeft() throws {
        let phone = try TestPhone(seeded: true)
        let session = try #require(phone.store.workSessions().first { $0.endedAt == nil })
        #expect(session.title == "Draft Q3 OKRs")
        #expect(session.startedAt == TestClock.mockupNow.addingTimeInterval(-40 * 60))
        let task = try #require(phone.task("Draft Q3 OKRs"))
        #expect(task.schedulingEstimateMinutes == 90)
        #expect(task.priority == .high)
        let placement = try #require(phone.store.placements(taskID: task.id).first)
        #expect(placement.end.timeIntervalSince(TestClock.mockupNow) == 50 * 60)
    }

    /// Every task is made on the fixture's clock, not the system's, and
    /// Priya's feedback has the history its History page shows: captured to
    /// the Inbox on Monday, filed and given its time on Tuesday.
    @Test func historyIsDatedOnTheFixturesClock() throws {
        let phone = try TestPhone(seeded: true)
        let tasks = try phone.container.mainContext.fetch(FetchDescriptor<Block>()).filter(\.isTask)
        #expect(!tasks.isEmpty)
        #expect(tasks.allSatisfy { $0.createdAt <= TestClock.mockupNow })
        let priya = try #require(phone.task("Write interview feedback for Priya"))
        let events = try phone.store.taskActivity(for: priya.id, limit: 10)
        #expect(events.map(\.kind) == [.scheduled, .moved, .created])
        #expect(events.allSatisfy { $0.timestamp < TestClock.mockupNow })
        #expect(events.first { $0.kind == .moved }?.change?.after?.listTitle == "Hiring loop")
        #expect(events.first { $0.kind == .created }?.timestamp == priya.createdAt)
    }

    /// "6-day streak · 81 done in 12 weeks".
    @Test func activityHistoryMatchesTheHeatmap() throws {
        let phone = try TestPhone(seeded: true)
        let heatmap = try phone.store.activityHeatmap(now: TestClock.mockupNow, calendar: TestClock.calendar)
        #expect(heatmap.total == 81)
        #expect(heatmap.streak == 6)
        #expect(heatmap.days.count == 7 * 11 + 3)
    }
}
