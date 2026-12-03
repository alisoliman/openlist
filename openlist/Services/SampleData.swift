//
//  SampleData.swift
//  openlist
//

import Foundation
import SwiftData

/// Seeds a small set of lists into an empty debug review-session library (see
/// `AppEnvironment.bootstrap`), so screenshots and QA open with something to
/// look at rather than an empty canvas.
enum SampleData {
    @MainActor
    static func seed(into store: Store) {
        guard let inbox = store.inboxList() else { return }
        let section = store.defaultSection()
        let calendar = Calendar.current
        let now = Date.now
        let today = calendar.startOfDay(for: now)
        var completions: [(task: Block, at: Date)] = []

        store.withoutLogging {
            // Two unfiled captures waiting in the Inbox, oldest first: the
            // card files a real one, with a list its words point to.
            let ryokan = appendTask(store, to: DocumentContext(listID: inbox.id), "Ask the ryokan about late check-in")
            ryokan.createdAt = now.addingTimeInterval(-2 * 3_600)
            let renew = appendTask(store, to: DocumentContext(listID: inbox.id), "Renew gym membership")
            renew.createdAt = now.addingTimeInterval(-25 * 60)
            renew.dueDate = calendar.date(byAdding: .day, value: 3, to: today)

            // Today
            let personal = store.createList(title: "Personal", icon: "🌱", accent: .green, in: section)
            let personalDoc = DocumentContext(listID: personal.id)
            appendHeading(store, to: personalDoc, "This week", kind: .heading2)

            let groceries = appendTask(store, to: personalDoc, "Do the weekly shop")
            groceries.dueDate = today
            groceries.recurrence = .weekly
            let milk = store.insertChild(kind: .task, text: "Oat milk", of: groceries)
            milk.sortIndex = 0
            let bread = store.insertChild(kind: .task, text: "Sourdough", of: groceries)
            bread.sortIndex = 1_024
            completions.append((bread, now))

            let call = appendTask(store, to: personalDoc, "Call Mum")
            call.dueDate = calendar.date(byAdding: .hour, value: 3, to: now)
            call.includesTime = true
            call.isStarred = true

            let bills = appendTask(store, to: personalDoc, "Pay the electricity bill")
            bills.dueDate = calendar.date(byAdding: .day, value: -1, to: today)
            bills.recurrence = .monthly
            bills.note = "Meter reading goes on the portal before the 5th."

            let boiler = appendTask(store, to: personalDoc, "Book the boiler service")
            completions.append((boiler, max(today, now.addingTimeInterval(-2 * 3_600))))

            // A project-shaped list showing off nesting and block variety,
            // for a trip that's still ahead whenever the session opens.
            let trip = store.createList(title: "Japan trip", icon: "⛩️", accent: .orange, in: section)
            let tripDoc = DocumentContext(listID: trip.id)
            let month = calendar.date(byAdding: .month, value: 2, to: today) ?? today
            trip.summary = "Two weeks in \(month.formatted(.dateTime.month(.wide))): Tokyo, Hakone, Kyoto."

            appendHeading(store, to: tripDoc, "Before we go", kind: .heading2)
            let flights = appendTask(store, to: tripDoc, "Book flights to Tokyo")
            completions.append((flights, now.addingTimeInterval(-23 * 86_400)))
            let passport = appendTask(store, to: tripDoc, "Check passport expiry")
            completions.append((passport, now.addingTimeInterval(-2 * 86_400)))

            let booking = appendTask(store, to: tripDoc, "Book the Hakone ryokan")
            booking.dueDate = calendar.date(byAdding: .day, value: 5, to: today)
            store.insertChild(kind: .task, text: "Compare two nights vs three", of: booking).sortIndex = 0
            store.insertChild(kind: .task, text: "Check the onsen has private baths", of: booking).sortIndex = 1_024

            appendTask(store, to: tripDoc, "Order yen")
            appendHeading(store, to: tripDoc, "Packing", kind: .heading2)
            appendBullet(store, to: tripDoc, "Universal adapter")
            appendBullet(store, to: tripDoc, "Comfortable walking shoes")
            appendBullet(store, to: tripDoc, "Portable battery")

            // A reading list demonstrating plain documents.
            let reading = store.createList(title: "Reading", icon: "📚", accent: .amber, in: section)
            let readingDoc = DocumentContext(listID: reading.id)
            let klara = appendTask(store, to: readingDoc, "Finish Klara and the Sun")
            completions.append((klara, now.addingTimeInterval(-11 * 86_400)))
            appendTask(store, to: readingDoc, "Finish The Overstory")
            appendTask(store, to: readingDoc, "Start Piranesi")
            appendParagraph(store, to: readingDoc, "Anything by Le Guin next.")
        }
        store.save()

        // The tasks shown done are completed as a person completes them, so
        // Activity counts and lists what Today, Tasks and the lists show
        // done, each on its own day. Only completions are recorded: making
        // the sample isn't history.
        for (task, at) in completions.sorted(by: { $0.at < $1.at }) {
            store.complete(task, now: at)
            store.save()
        }
        backdateCompletionEvents(in: store)
    }

    /// A completion's Changes entry is stamped when it's saved; the sample's
    /// earlier completions take their own moment, as they would have.
    @MainActor
    private static func backdateCompletionEvents(in store: Store) {
        let completed = (try? store.context.fetch(FetchDescriptor<ActivityEvent>(predicate: #Predicate { $0.kindRaw == "completed" }))) ?? []
        for event in completed {
            if let at = event.change?.completedAt, at < event.timestamp { event.timestamp = at }
        }
        store.save()
    }

    /// A review session's calendar, in place of the Mac's own: a morning
    /// standup, a meeting under way when the session opens and one later on,
    /// so Today and the Calendar show meetings whatever the hour it's opened.
    /// Times are on the quarter hour, as real meetings are; a late opening
    /// puts the last past midnight, into tomorrow.
    static func meetings(now: Date, calendar: Calendar = .current) -> [FixedBusyTime] {
        let today = calendar.startOfDay(for: now)
        let quarter: TimeInterval = 15 * 60
        let start = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / quarter).rounded(.down) * quarter)
        var meetings: [FixedBusyTime] = []
        if let standup = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: today) {
            meetings.append(FixedBusyTime(id: "sample-standup", title: "Team standup", start: standup,
                                          end: standup.addingTimeInterval(quarter), location: "Video call", calendarTitle: "Work"))
        }
        let review = start.addingTimeInterval(-2 * quarter)
        meetings.append(FixedBusyTime(id: "sample-design-review", title: "Design review", start: review,
                                      end: review.addingTimeInterval(4 * quarter), location: "Studio, 3rd floor",
                                      calendarTitle: "Work"))
        let catchUp = start.addingTimeInterval(5 * quarter)
        meetings.append(FixedBusyTime(id: "sample-catch-up", title: "Catch-up with Maya", start: catchUp,
                                      end: catchUp.addingTimeInterval(2 * quarter), calendarTitle: "Personal"))
        // Only what's left of today and tomorrow, not yesterday's evening.
        return meetings.filter { $0.end > today }
    }

    /// A long day for a review session (`OpenlistReviewMeetings` = "long"):
    /// the meetings above and more from early morning to late evening, so
    /// Today's hours run longer than the window.
    static func longDayMeetings(now: Date, calendar: Calendar = .current) -> [FixedBusyTime] {
        let today = calendar.startOfDay(for: now)
        let day: [(id: String, title: String, hour: Int, minute: Int, minutes: Int, location: String?)] = [
            ("early-run", "Run", 6, 30, 45, nil),
            ("planning", "Weekly planning", 8, 0, 30, "Video call"),
            ("one-on-one", "1:1 with Sam", 10, 15, 30, nil),
            ("lunch", "Lunch with Priya", 12, 30, 60, "Café Lumen"),
            ("customer", "Customer call", 14, 0, 45, "Video call"),
            ("sprint", "Sprint review", 16, 0, 60, "Studio, 3rd floor"),
            ("pickup", "School pickup", 17, 30, 30, nil),
            ("dinner", "Dinner with Alex", 19, 30, 90, "Osteria"),
            ("late-sync", "Late sync with the US team", 22, 0, 45, "Video call"),
        ]
        let more = day.compactMap { item -> FixedBusyTime? in
            guard let start = calendar.date(bySettingHour: item.hour, minute: item.minute, second: 0, of: today) else { return nil }
            return FixedBusyTime(id: "sample-long-\(item.id)", title: item.title, start: start,
                                 end: start.addingTimeInterval(TimeInterval(item.minutes * 60)), location: item.location,
                                 calendarTitle: "Work")
        }
        return meetings(now: now, calendar: calendar) + more
    }

    // MARK: - Builders

    @MainActor
    @discardableResult
    private static func appendTask(_ store: Store, to document: DocumentContext, _ text: String) -> Block {
        store.appendBlock(kind: .task, text: text, to: document)
    }

    @MainActor
    @discardableResult
    private static func appendHeading(_ store: Store, to document: DocumentContext, _ text: String, kind: BlockKind) -> Block {
        store.appendBlock(kind: kind, text: text, to: document)
    }

    @MainActor
    @discardableResult
    private static func appendParagraph(_ store: Store, to document: DocumentContext, _ text: String) -> Block {
        store.appendBlock(kind: .paragraph, text: text, to: document)
    }

    @MainActor
    @discardableResult
    private static func appendBullet(_ store: Store, to document: DocumentContext, _ text: String) -> Block {
        store.appendBlock(kind: .bullet, text: text, to: document)
    }
}
