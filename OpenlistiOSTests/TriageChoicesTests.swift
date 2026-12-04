//
//  TriageChoicesTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftUI
import Testing
@testable import OpenlistiOS

/// How a triage card sets out its choices, and how full each day ahead is.
@MainActor
struct TriageChoicesTests {
    /// Chips on a phone, rows whose names wrap at the accessibility sizes,
    /// and the lists beside the days on a card wide enough, unless the text
    /// is that large.
    @Test func theChoicesFollowTheirCardsWidthAndTheTextSize() {
        #expect(TriageChoiceArrangement(width: 340, dynamicTypeSize: .large) == .chips)
        #expect(TriageChoiceArrangement(width: 340, dynamicTypeSize: .accessibility3) == .rows)
        #expect(TriageChoiceArrangement(width: 688, dynamicTypeSize: .large) == .columns)
        #expect(TriageChoiceArrangement(width: 688, dynamicTypeSize: .accessibility1) == .rows)
        // Before the card is measured.
        #expect(TriageChoiceArrangement(width: 0, dynamicTypeSize: .large) == .chips)
    }

    /// A day's dots count its open tasks due from today on: not what's
    /// done, late or undated.
    @Test func aDaysLoadCountsItsOpenTasksFromToday() throws {
        let calendar = TestClock.calendar
        let now = TestClock.mockupNow
        let today = calendar.startOfDay(for: now)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        func task(_ due: Date?, done: Bool = false) -> Block {
            let block = Block(kind: .task, text: "Task")
            block.dueDate = due
            block.isCompleted = done
            return block
        }
        let tasks = [
            task(today.addingTimeInterval(9 * 3600)),
            task(today.addingTimeInterval(18 * 3600)),
            task(tomorrow),
            task(tomorrow, done: true),
            task(yesterday),
            task(nil),
        ]
        let load = TriageDayGrid.load(of: tasks, now: now, calendar: calendar)
        #expect(load == [today: 2, tomorrow: 1])
    }
}
