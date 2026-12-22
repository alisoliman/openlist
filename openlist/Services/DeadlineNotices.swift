//
//  DeadlineNotices.swift
//  openlist
//
//  Deadlines' morning notices (`DeadlineNotice`) kept in step with the OS,
//  as `ReminderRecovery` keeps reminders: one pass at a time, each newer
//  request superseding the last. A notice's moment is kept as set only once
//  notifications are allowed and the OS has taken it, so turning them on
//  later still brings the next morning's notice, and one the OS never took
//  is planned again.
//

import Foundation

/// What deadline notices need from the OS, apart so checks can stand in for it.
@MainActor
protocol DeadlineNoticeClient {
    func isAuthorized() async -> Bool
    /// The deadline notices the OS holds, pending.
    func pending() async -> [DeadlineNotice]
    /// The identifiers of the deadline notices in Notification Center.
    func delivered() async -> [String]
    func add(_ notice: DeadlineNotice) async throws
    func removePending(_ identifiers: [String])
    func removeDelivered(_ identifiers: [String])
}

@MainActor
final class DeadlineNotices {
    /// None in a review session, which never touches the OS.
    private let client: (any DeadlineNoticeClient)?
    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: () -> Calendar
    private var subjects: [DeadlineNotice.Subject] = []
    /// Whether `subjects` came from the library: before its first read, an
    /// empty list isn't the truth, and nothing is set or taken back.
    private var hasSnapshot = false
    private var revision = 0
    private var task: Task<Void, Never>?
    /// Passes asked for and not yet finished.
    private var passesInFlight = 0

    /// Where the moments notices were set for are kept, so a deadline gets
    /// one notice and not one each morning.
    static let scheduleKey = "notifications.deadlineNotices"

    init(client: (any DeadlineNoticeClient)?, defaults: UserDefaults, now: @escaping () -> Date = Date.init,
         calendar: @escaping () -> Calendar = { .current }) {
        self.client = client
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
    }

    /// The moments kept, by deadline.
    var scheduled: [String: Date] {
        (defaults.dictionary(forKey: Self.scheduleKey) as? [String: Double] ?? [:])
            .mapValues { Date(timeIntervalSinceReferenceDate: $0) }
    }

    /// Sets the notices of `subjects`, the open tasks with a deadline in a
    /// list in use, in place of the last ones.
    func reconcile(_ subjects: [DeadlineNotice.Subject]) {
        self.subjects = subjects
        hasSnapshot = true
        refresh()
    }

    /// Whether a pass is under way or waiting.
    var isBusy: Bool { passesInFlight > 0 }

    /// Another pass over the same deadlines: as notifications are allowed,
    /// say, or the app comes forward.
    func refresh() {
        guard client != nil else { return }
        revision &+= 1
        let revision = revision, previous = task
        passesInFlight += 1
        task = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            defer { passesInFlight -= 1 }
            guard revision == self.revision else { return }
            await pass(revision)
        }
    }

    /// Returns once every pass asked for so far has finished with the OS.
    func waitUntilIdle() async {
        while let current = task {
            await current.value
            if task == current { task = nil }
        }
    }

    /// A library restore: what's in flight is superseded, and no moment of
    /// the old library is kept. The caller takes the OS's requests away.
    func resetForLibraryRestore() {
        revision &+= 1
        subjects = []
        // The restored library has none yet: what it reads next is the truth.
        hasSnapshot = true
        defaults.removeObject(forKey: Self.scheduleKey)
    }

    private func pass(_ revision: Int) async {
        guard hasSnapshot, let client, await client.isAuthorized(), revision == self.revision else { return }
        let saved = scheduled
        let plan = DeadlineNotice.plan(subjects, scheduled: saved, now: now(), calendar: calendar())
        let pending = await client.pending()
        let delivered = await client.delivered()
        guard revision == self.revision else { return }
        let changes = DeadlineNotice.changes(desired: plan.notices, pending: pending)
        client.removePending(changes.remove)
        // A delivered notice whose task is done, gone or without its deadline goes too.
        let open = Set(subjects.map(\.id))
        client.removeDelivered(delivered.filter { identifier in
            UUID(uuidString: String(identifier.dropFirst(DeadlineNotice.prefix.count))).map { !open.contains($0) } ?? true
        })
        var kept = plan.scheduled
        for notice in changes.add {
            guard revision == self.revision else { return }
            do {
                try await client.add(notice)
            } catch {
                // Not taken: planned again next time.
                kept[notice.key] = nil
            }
            // Superseded while the OS took it, by a newer pass or a library
            // restore that has taken the old notices away: this one goes
            // too, before the next pass, which waits for this one, runs.
            guard revision == self.revision else { return client.removePending([notice.identifier]) }
        }
        guard revision == self.revision else { return }
        defaults.set(kept.mapValues(\.timeIntervalSinceReferenceDate), forKey: Self.scheduleKey)
    }
}
