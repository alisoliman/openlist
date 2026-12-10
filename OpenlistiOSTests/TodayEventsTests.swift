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

    /// `count` hour-long events back to back: `over` of them finished at
    /// `now`, the next one on now (it starts at `now`), the rest to come.
    private func day(_ count: Int, over: Int) -> [TodayEvents.Span] {
        (0..<count).map { index in
            let start = now.addingTimeInterval(Double(index - over) * 3600)
            return TodayEvents.Span(id: "e\(index)", start: start, end: start.addingTimeInterval(3600))
        }
    }

    /// Hour-long events all to come, the first an hour from `now`.
    private func ahead(_ count: Int) -> [TodayEvents.Span] {
        (0..<count).map { index in
            let start = now.addingTimeInterval(Double(index + 1) * 3600)
            return TodayEvents.Span(id: "a\(index)", start: start, end: start.addingTimeInterval(3600))
        }
    }

    @Test func aLightDayShowsEveryEventEvenThoseOver() {
        let fold = TodayEvents.fold(day(4, over: 2), now: now, isOpen: false)
        #expect(fold.shown == ["e0", "e1", "e2", "e3"])
        #expect(!fold.folds)
    }

    @Test func aBusyDayShowsWhatsOnNowAndTheNextThree() {
        let fold = TodayEvents.fold(day(11, over: 3), now: now, isOpen: false)
        #expect(fold.shown == ["e3", "e4", "e5", "e6"])
        #expect(fold.later == 4)
        #expect(fold.earlier == 3)
        #expect(TodayEvents.summary(fold) == "4 more · 3 earlier")
    }

    @Test func withNothingOnNowTheNextThreeShow() {
        let fold = TodayEvents.fold(ahead(8), now: now, isOpen: false)
        #expect(fold.shown == ["a0", "a1", "a2"])
        #expect(fold.later == 5)
        #expect(TodayEvents.summary(fold) == "5 more")
    }

    /// The summary would take the one line it held back, so it shows.
    @Test func aSingleLineIsNeverFoldedAway() {
        let onNowAndFour = TodayEvents.fold(day(5, over: 0), now: now, isOpen: false)
        #expect(onNowAndFour.shown == ["e0", "e1", "e2", "e3", "e4"])
        #expect(!onNowAndFour.folds)
        let oneOver = TodayEvents.fold(day(5, over: 1), now: now, isOpen: false)
        #expect(oneOver.shown == ["e0", "e1", "e2", "e3", "e4"])
        #expect(!oneOver.folds)
    }

    @Test func whatsOverFoldsAwayOnceThereIsMoreThanOne() {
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
        let events = day(9, over: 0)
        let before = TodayEvents.fold(events, now: now, isOpen: false)
        let after = TodayEvents.fold(events, now: now.addingTimeInterval(3600), isOpen: false)
        #expect(before.shown == ["e0", "e1", "e2", "e3"])
        #expect(after.shown == ["e1", "e2", "e3", "e4"])
        #expect(after.earlier == 1)
        #expect(after.later == 4)
    }
}
