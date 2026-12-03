//
//  TriageTallyTests.swift
//  OpenlistiOSTests
//

import Foundation
import Testing
@testable import OpenlistiOS

/// The finished pass's tally: what each decision took, read as `reviewed`
/// is, so a card Undo brought back isn't counted.
@MainActor
struct TriageTallyTests {
    @Test func theTallyCountsEachCardByItsLastDecision() {
        let session = TriageSession()
        let filed = UUID(), dated = UUID(), done = UUID(), rolled = UUID(), trashed = UUID(), later = UUID()
        let snoozed = UUID(), undone = UUID()
        session.begin()
        session.finish(filed)
        session.schedule(dated, due: .now)
        session.finish(done, as: .done)
        session.rollOn(rolled, from: .now)
        session.finish(trashed, as: .trashed)
        session.keep(later)
        session.finish(snoozed, as: .snoozed)
        session.finish(undone, as: .trashed)
        // Undo put `undone` back on the queue: not reviewed, not counted.
        let tally = session.tally(queued: [undone])
        #expect(tally.map(\.decision) == [.filed, .dated, .done, .snoozed, .later, .trashed])
        #expect(tally.map(\.count) == [1, 1, 2, 1, 1, 1])
        #expect(tally.map(\.count).reduce(0, +) == 7)
        // Decided again, it counts once, as what it was last.
        session.keep(undone)
        #expect(session.tally(queued: []).first { $0.decision == .later }?.count == 2)
        #expect(session.tally(queued: []).first { $0.decision == .trashed }?.count == 1)
    }

    @Test func triageStartingOverClearsTheTally() {
        let session = TriageSession()
        session.finish(UUID(), as: .done)
        session.begin()
        #expect(session.tally(queued: []).isEmpty)
    }

    @Test func theInboxSaysHowLongItsTasksHaveWaitedByDay() throws {
        let phone = try TestPhone(seeded: true)
        let queue = ["Send Jun the photos from Nara", "Call the dentist back about the crown", "Gift ideas for Mika’s birthday"]
            .compactMap { phone.task($0) }
        let ages = InboxScreen.ages(of: queue, now: phone.env.now, calendar: phone.env.settings.calendar)
        #expect(ages.map(\.title) == ["today", "yesterday", "earlier"])
        #expect(ages.map(\.count) == [1, 1, 1])
    }
}
