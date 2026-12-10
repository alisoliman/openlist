//
//  TriageSession.swift
//  OpenlistiOS
//

import Foundation
import Observation

/// One pass through the Inbox, one card at a time, as the Mac's triage card
/// keeps it: the cards dealt with since triage opened, and those set aside
/// (skipped, or scheduled and left in the Inbox) until the app next launches.
/// No date's pass through the lists' undated tasks is kept the same way; a
/// card it dates leaves that queue on its own.
///
/// What a card's step did is read back from the tasks rather than counted:
/// taken back by the tray's Undo, a card is on the queue again and no longer
/// reviewed. A card dated from triage stays aside only while it has the date
/// it was given, and a repeat marked done only once it has rolled on, so
/// Undo brings either back.
@Observable
@MainActor
final class TriageSession {
    /// What a card's step decided, for the finished pass's tally.
    enum Decision: CaseIterable, Hashable {
        /// Moved to a list, with or without a day.
        case filed
        /// Given a day and left where it was.
        case dated
        /// Already done.
        case done
        /// Away until a day.
        case snoozed
        /// Skipped: left where it was, for another pass.
        case later
        /// Sent to Trash.
        case trashed

        /// The tile's name: "Filed", "In Trash".
        var title: String {
            switch self {
            case .filed: "Filed"
            case .dated: "Dated"
            case .done: "Done"
            case .snoozed: "Snoozed"
            case .later: "Skipped"
            case .trashed: "In Trash"
            }
        }

        /// The tally's word after its count: "1 filed", "2 in Trash".
        var phrase: String {
            self == .trashed ? "in Trash" : title.lowercased()
        }

        var symbol: String {
            switch self {
            case .filed: "folder"
            case .dated: "calendar"
            case .done: "checkmark"
            case .snoozed: "moon.zzz"
            case .later: "arrow.uturn.forward"
            case .trashed: "trash"
            }
        }
    }

    /// Skipped, left where they were.
    private(set) var later: Set<UUID> = []
    /// Given a day from the card, which leaves them in the Inbox: the date
    /// each was given.
    private(set) var scheduled: [UUID: Date] = [:]
    /// Repeats marked done, which roll on in the Inbox: the date each had.
    private(set) var rolled: [UUID: Date] = [:]
    /// Filed, done or deleted from the card, or dated from No date's.
    private(set) var finished: Set<UUID> = []
    /// What triage has dealt with since it opened.
    private var dealt: Set<UUID> = []
    /// What each card dealt with was last decided as.
    private var decisions: [UUID: Decision] = [:]

    /// Triage opening: the count starts over; what was set aside stays aside.
    func begin() {
        dealt = []
        decisions = [:]
    }

    /// A card filed, done or deleted, or dated from No date's.
    func finish(_ id: UUID, as decision: Decision = .filed) {
        finished.insert(id)
        deal(id, as: decision)
    }

    /// A card set aside for later: left in the Inbox, or without a date. A
    /// repeat marked done that hasn't a date to roll on from is kept too.
    func keep(_ id: UUID, as decision: Decision = .later) {
        later.insert(id)
        deal(id, as: decision)
    }

    /// A card given a day, which stays in the Inbox, due `date`.
    func schedule(_ id: UUID, due date: Date) {
        scheduled[id] = date
        deal(id, as: .dated)
    }

    /// A repeating card marked done, due `date` until it rolls on.
    func rollOn(_ id: UUID, from date: Date) {
        rolled[id] = date
        deal(id, as: .done)
    }

    /// Cards whose step was taken back (File all's Undo): no longer dealt
    /// with, while every other card this pass dealt with stays counted.
    func undeal(_ ids: some Sequence<UUID>) {
        for id in ids {
            finished.remove(id)
            dealt.remove(id)
            decisions[id] = nil
        }
    }

    private func deal(_ id: UUID, as decision: Decision) {
        dealt.insert(id)
        decisions[id] = decision
    }

    /// The tasks off the queue: kept for later, still due the day triage gave
    /// them, or rolled on from the date they had.
    func kept(dueDate: (UUID) -> Date?) -> Set<UUID> {
        later
            .union(scheduled.filter { dueDate($0.key) == $0.value }.keys)
            .union(rolled.filter { entry in dueDate(entry.key).map { $0 != entry.value } ?? false }.keys)
    }

    /// Cards dealt with since triage opened that haven't come back to `queue`.
    func reviewed(queue: [Block]) -> Int {
        dealt.subtracting(queue.lazy.map(\.id)).count
    }

    /// How many of `reviewed(queue:)` each decision took, in `Decision`'s
    /// order, leaving out those none did. A card Undo put back on `queue`
    /// isn't counted, and one decided again counts as its last decision.
    func tally(queue: [Block]) -> [(decision: Decision, count: Int)] {
        tally(queued: Set(queue.lazy.map(\.id)))
    }

    /// `tally(queue:)` by the queue's IDs.
    func tally(queued: Set<UUID>) -> [(decision: Decision, count: Int)] {
        let counted = dealt.subtracting(queued)
        var counts: [Decision: Int] = [:]
        for id in counted { counts[decisions[id] ?? .filed, default: 0] += 1 }
        return Decision.allCases.compactMap { decision in counts[decision].map { (decision, $0) } }
    }

    /// Every kept task back on the queue.
    func reviewKept() {
        later = []
        scheduled = [:]
        rolled = [:]
    }
}

extension NextLibrary {
    /// The Inbox's queue as this triage pass leaves it, without what's
    /// snoozed past `now`'s day.
    func inboxQueue(triage: TriageSession, closing: Set<UUID>, now: Date) -> [Block] {
        inboxQueue(kept: kept(by: triage), closing: closing, now: now)
    }

    /// The lists' undated tasks as No date's pass leaves them, in the lists'
    /// order; `blocks` are the documents' non-trashed blocks.
    func undatedQueue(blocks: [Block], triage: TriageSession, closing: Set<UUID>, now: Date) -> [Block] {
        undatedQueue(blocks: blocks, kept: kept(by: triage), closing: closing, now: now)
    }

    /// How many cards No date's pass has left.
    func undatedCount(triage: TriageSession, closing: Set<UUID>, now: Date) -> Int {
        undatedCount(kept: kept(by: triage), closing: closing, now: now)
    }

    /// What `triage` keeps off its queue. The tasks' dates are looked up in
    /// one dictionary, made only once a dated card asks, not by searching
    /// every task for each card.
    func kept(by triage: TriageSession) -> Set<UUID> {
        var dueDates: [UUID: Date]?
        return triage.kept { id in
            let dates = dueDates ?? Dictionary(tasks.compactMap { task in task.dueDate.map { (task.id, $0) } },
                                               uniquingKeysWith: { first, _ in first })
            dueDates = dates
            return dates[id]
        }
    }
}

extension PhoneEnvironment {
    /// The pass dealing `mode`'s cards.
    func triage(for mode: TriageMode) -> TriageSession {
        switch mode {
        case .inbox: triage
        case .undated: undatedTriage
        }
    }
}
