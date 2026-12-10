//
//  TodayEventsTests.swift
//  OpenlistiOSTests
//

import Foundation
import Testing
@testable import OpenlistiOS

/// How Today folds a busy day's events (`TodayEvents`).
struct TodayEventsTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// `count` hour-long events, `over` of them already finished at `now`.
    private func day(_ count: Int, over: Int) -> [(id: String, end: Date)] {
        (0..<count).map { index in
            let hoursFromNow = Double(index - over + 1)
            return (id: "e\(index)", end: now.addingTimeInterval(hoursFromNow * 3600))
        }
    }

    @Test func aLightDayShowsEveryEventEvenThoseOver() {
        let fold = TodayEvents.fold(day(4, over: 2), now: now, isOpen: false)
        #expect(fold.shown == ["e0", "e1", "e2", "e3"])
        #expect(!fold.folds)
    }

    @Test func aBusyDayShowsTheNextThreeAndHoldsBackTheRest() {
        let fold = TodayEvents.fold(day(11, over: 3), now: now, isOpen: false)
        #expect(fold.shown == ["e3", "e4", "e5"])
        #expect(fold.later == 5)
        #expect(fold.earlier == 3)
        #expect(TodayEvents.summary(fold) == "5 more · 3 earlier")
    }

    @Test func oneLineMoreThanFitsShowsRatherThanFolding() {
        let fold = TodayEvents.fold(day(7, over: 3), now: now, isOpen: false)
        #expect(fold.shown == ["e3", "e4", "e5", "e6"])
        #expect(fold.later == 0)
        #expect(TodayEvents.summary(fold) == "3 earlier")
    }

    @Test func aDayAllOverFoldsToHowManyThereWere() {
        let fold = TodayEvents.fold(day(6, over: 6), now: now, isOpen: false)
        #expect(fold.shown.isEmpty)
        #expect(TodayEvents.summary(fold) == "6 earlier")
    }

    @Test func openedTheWholeDayShowsInOrder() {
        let events = day(11, over: 3)
        let fold = TodayEvents.fold(events, now: now, isOpen: true)
        #expect(fold.shown == events.map(\.id))
        #expect(!fold.folds)
    }

    /// An event ending as the page ticks leaves the folded lines for "earlier".
    @Test func anEventEndingMovesUnderTheFold() {
        let events = day(8, over: 0)
        let before = TodayEvents.fold(events, now: now, isOpen: false)
        let after = TodayEvents.fold(events, now: now.addingTimeInterval(3600), isOpen: false)
        #expect(before.shown.first == "e0")
        #expect(after.shown.first == "e1")
        #expect(after.earlier == 1)
    }
}
