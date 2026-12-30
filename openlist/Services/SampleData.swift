//
//  SampleData.swift
//  openlist
//

import Foundation
import SwiftData

/// The library a debug review session opens on (see
/// `AppEnvironment.bootstrap`): the iPhone and iPad fixture's library
/// (`OpenlistiOS/Fixtures/PhoneFixture.swift`), list for list and task for
/// task, so the Mac's screenshots show the same person's Wednesday as the
/// phone's. Only what the phone has no place for is the Mac's own: list
/// summaries, and a list's headings, bullets and paragraphs.
///
/// Every date is relative to `now`, which a capture pins with
/// `OpenlistFixtureNow` (2026-09-23T10:40:00 gives the mockups' moment). History
/// that the Store dates at the moment it's written (completions, trash, work)
/// is written through the Store and then moved back to when it happened.
enum SampleData {
    /// Completions per day over the 12 weeks before today, Monday first, as
    /// the phone's Activity heatmap has them. Today's two are the sample's
    /// own tasks; the rest are history of tasks since erased. Sums to 81
    /// with today's.
    static let heatmap: [Int] = [
        0, 1, 0, 2, 1, 0, 0, 1, 0, 3, 1, 0, 2, 0, 0, 2, 1, 0, 4, 1, 0, 1, 1, 0, 2, 0, 0, 1,
        0, 3, 2, 1, 0, 1, 0, 2, 0, 1, 0, 5, 1, 0, 0, 1, 2, 0, 1, 0, 3, 1, 0, 0, 2, 1, 4, 0,
        0, 2, 1, 3, 0, 1, 0, 1, 0, 2, 1, 0, 0, 2, 0, 1, 3, 0, 1, 2, 1, 1, 2, 2,
    ]

    /// The phone's weeks start on Monday (Settings: "Week starts on Monday"),
    /// which the session's settings take as the sample is seeded.
    static let firstWeekday = 2

    /// Seeds the library and returns the work it leaves under way, Draft Q3
    /// OKRs, when the Store knows this device (`calendarDeviceID`).
    @MainActor
    @discardableResult
    static func seed(into store: Store, now: Date = .now, calendar: Calendar = .current) -> WorkSession? {
        guard let inbox = store.inboxList() else { return nil }
        // On the minute, as the phone's mockups are. A pinned clock opens every
        // launch at that minute, so what the sample dates from it reads the
        // same at each one: "1 day ago", not "23 h ago" a second early.
        let now = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
        func at(_ hour: Int, _ minute: Int = 0, dayOffset: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(dayOffset))!
        }
        let section = store.defaultSection()
        var lists: [TaskList] = []
        var tasks: [String: Block] = [:]

        store.withoutLogging {
            let travel = store.findOrCreateLabel(named: "travel")
            travel?.accent = .teal
            let focus = store.findOrCreateLabel(named: "focus")
            focus?.accent = .violet
            let food = store.findOrCreateLabel(named: "food")
            food?.accent = .amber

            let kyoto = store.createList(title: "Weekend in Kyoto", icon: "🗻", accent: .violet, in: section)
            let home = store.createList(title: "Home", icon: "🏡", accent: .green, in: section)
            let reading = store.createList(title: "Reading", icon: "📚", accent: .teal, in: section)
            let q3 = store.createList(title: "Q3 planning", icon: "💼", accent: .blue, in: section)
            let hiring = store.createList(title: "Hiring loop", icon: "🎯", accent: .pink, in: section)
            lists = [kyoto, home, reading, q3, hiring]

            @MainActor @discardableResult
            func task(_ title: String, in list: TaskList, due: Date? = nil, timed: Bool = false,
                      labels: [TaskLabel?] = [], starred: Bool = false, estimate: Int = 0,
                      created: Date? = nil) -> Block {
                let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
                block.dueDate = due
                block.includesTime = timed
                block.labelIDs = labels.compactMap { $0?.id }
                block.isStarred = starred
                block.schedulingEstimateMinutes = estimate
                if let created { block.createdAt = created }
                tasks[title] = block
                return block
            }
            @MainActor @discardableResult
            func subtask(_ title: String, of parent: Block, due: Date? = nil, timed: Bool = false) -> Block {
                let block = store.insertChild(kind: .task, text: title, of: parent, at: .last)
                block.dueDate = due
                block.includesTime = timed
                tasks[title] = block
                return block
            }
            @MainActor
            func append(_ kind: BlockKind, _ text: String, to list: TaskList) {
                _ = store.appendBlock(kind: kind, text: text, to: DocumentContext(listID: list.id))
            }

            // Inbox: six captures, newest first, 2 hours to 4 days old, each
            // with where it came from, as the Inbox says it.
            for (title, hours, source) in [("Send Jun the photos from Nara", 2, TaskSource.shareSheet()),
                                           ("Cancel the gym trial before it renews", 5, .voice),
                                           ("Call the dentist back about the crown", 24, .quickCapture),
                                           ("Look into a standing desk for the study", 48, .shareSheet()),
                                           ("Return the library books", 72, .voice),
                                           ("Gift ideas for Mika’s birthday", 96, .quickCapture)] {
                task(title, in: inbox, created: now.addingTimeInterval(-Double(hours) * 3600)).source = source
            }
            // The Mac's own: a note in the Inbox, which its page shows under the captures.
            append(.paragraph, "Gift ideas for Mika: a pocket sketchbook, seeds for the planters.", to: inbox)

            // Weekend in Kyoto: 7 open, "1 done".
            kyoto.summary = "Two nights in a ryokan, the Nishiki market and as many temples as we can walk to."
            task("Renew passports", in: kyoto, due: day(3), labels: [travel])
            let ryokan = task("Book the ryokan", in: kyoto, labels: [travel], starred: true)
            subtask("Compare Gion vs Arashiyama", of: ryokan)
            subtask("Email Kasuga about the tatami room", of: ryokan)
            subtask("Pay the ryokan deposit", of: ryokan, due: at(18), timed: true)
            // What the ryokan's card shows: its day, a deadline and a note.
            ryokan.dueDate = day(1)
            ryokan.deadline = day(5)
            ryokan.note = "Ask for a room with a garden view. They hold it for a week."
            task("Reserve the Nishiki market tour", in: kyoto, due: day(-2), labels: [travel, food])
            let planters = task("Ask Mika to water the planters", in: kyoto, due: day(0))
            var everyWednesday = Recurrence.weekly
            everyWednesday.weekdays = [calendar.component(.weekday, from: today)]
            planters.recurrence = everyWednesday
            task("Pick up JR passes at Kyoto Station", in: kyoto, due: day(4), labels: [travel])
            task("Reply to Kasuga about the tatami room", in: kyoto, labels: [travel])
            task("Old packing list draft", in: kyoto)
            // The Mac's own: the list as a document, with what to pack under the tasks.
            append(.heading2, "Packing", to: kyoto)
            append(.bullet, "Comfortable walking shoes", to: kyoto)
            append(.bullet, "Yen for the market stalls", to: kyoto)
            append(.bullet, "Portable battery", to: kyoto)

            // Home: 3 open.
            task("Fix the dripping bathroom tap", in: home, due: day(-1))
            task("Order new water filters", in: home, due: at(16, 30), timed: true, estimate: 10)
            task("Book the boiler service", in: home, due: day(9))
            task("Try the new ramen place", in: home)
            // Done long ago (below): a capture about the dentist or a desk
            // is suggested Home.
            task("Book the dentist checkup", in: home)
            task("Pay the dentist", in: home)
            task("Assemble the standing desk", in: home)

            // Reading: 2 open.
            task("Finish The Overstory", in: reading, starred: true)
            task("Start Piranesi", in: reading)
            // Done long ago, as the Home ones below: what the Inbox's
            // suggestions read, so a capture about the library points here.
            task("Return the overdue library book", in: reading)
            append(.paragraph, "Anything by Le Guin next.", to: reading)

            // Q3 planning: 4 open.
            q3.summary = "Board update on \(day(2).formatted(.dateTime.weekday(.wide).day().month(.wide))). Three objectives, no more."
            let okrs = task("Draft Q3 OKRs", in: q3, labels: [focus], estimate: 90)
            okrs.note = "Keep it to three objectives. Pull last quarter’s numbers from the board deck."
            okrs.priority = .high
            okrs.selectedForDay = today
            task("Close out Q2 retro actions", in: q3, due: day(-3))
            task("Prep board update slides", in: q3, due: day(2), labels: [focus])
            task("Share the OKR draft with leads", in: q3)
            task("Standup notes", in: q3, due: day(0), estimate: 30)
            task("Prep board update slides (duplicate)", in: q3)

            // Hiring loop: 4 open, one set aside for Someday.
            hiring.summary = "Senior product designer. Panel interviews the week of \(day(5).formatted(.dateTime.day().month(.wide)))."
            task("Write interview feedback for Priya", in: hiring, due: at(11, 30), timed: true, estimate: 20, created: day(-1))
            task("Update the design role scorecard", in: hiring, due: at(13), timed: true, estimate: 30)
            task("Schedule the panel for Tomás", in: hiring, due: day(5))
            task("Write the interviewers' onboarding guide", in: hiring).somedayChosen = true
        }
        store.save()

        // Today's plan: pinned slots, as the phone's timeline draws them.
        if let okrs = tasks["Draft Q3 OKRs"] {
            store.setPlacement(for: okrs, start: now.addingTimeInterval(-40 * 60),
                               end: now.addingTimeInterval(50 * 60), isPinned: true)
        }
        for (title, start, minutes) in [("Write interview feedback for Priya", at(11, 30), 20),
                                        ("Update the design role scorecard", at(13), 30),
                                        ("Order new water filters", at(16, 30), 10)] {
            if let task = tasks[title] {
                store.setPlacement(for: task, start: start, end: start.addingTimeInterval(Double(minutes) * 60), isPinned: true)
            }
        }

        // Done: yesterday's subtask, and today's two ("2 done today").
        // Done five months ago, before the activity's twelve weeks, so they
        // count only as what the Inbox suggests from.
        for title in ["Return the overdue library book", "Book the dentist checkup", "Pay the dentist", "Assemble the standing desk"] {
            complete(tasks[title], at: at(10, 0, dayOffset: -150), in: store)
        }
        complete(tasks["Compare Gion vs Arashiyama"], at: at(19, 10, dayOffset: -1), in: store)
        complete(tasks["Reply to Kasuga about the tatami room"], at: at(8, 28), in: store)
        complete(tasks["Standup notes"], at: at(9, 46), in: store,
                 planned: CompletionCalendarInterval(start: at(9, 15), end: at(9, 45)))

        // Trash: three, one of them from Home.
        trash(tasks["Try the new ramen place"], at: now.addingTimeInterval(-3 * 86400), in: store)
        trash(tasks["Old packing list draft"], at: now.addingTimeInterval(-86400), in: store)
        trash(tasks["Prep board update slides (duplicate)"], at: now.addingTimeInterval(-3 * 3600), in: store)

        insertHistory(into: store, lists: lists, now: now, calendar: calendar)

        // Work under way: Draft Q3 OKRs since 10:00, 50 minutes left of its 90.
        if let deviceID = store.calendarDeviceID, let okrs = tasks["Draft Q3 OKRs"],
           let session = store.startWorkSession(for: okrs, deviceID: deviceID, now: now.addingTimeInterval(-40 * 60)) {
            session.plannedIntervals = [CompletionCalendarInterval(start: now.addingTimeInterval(-40 * 60),
                                                                  end: now.addingTimeInterval(50 * 60))]
            session.lastHeartbeatAt = now
            store.save()
            return session
        }
        return nil
    }

    /// Completes `task` through the Store, then dates its history `date`.
    @MainActor
    private static func complete(_ task: Block?, at date: Date, in store: Store,
                                 planned: CompletionCalendarInterval? = nil) {
        guard let task else { return }
        let id = task.id
        store.toggleCompletion(task, now: date)
        for event in events(for: id, in: store) where event.kind == .completed {
            event.timestamp = date
        }
        if let planned {
            for record in store.completionRecords(taskID: id) { record.plannedIntervals = [planned] }
        }
        store.save()
    }

    /// Moves `task` to Trash through the Store, then dates the entry `date`.
    @MainActor
    private static func trash(_ task: Block?, at date: Date, in store: Store) {
        guard let task, store.trashBlocks([task]) else { return }
        if let data = task.trashMetadataData, var metadata = try? JSONDecoder().decode(TrashMetadata.self, from: data) {
            metadata.deletedAt = date
            task.trashMetadataData = try? JSONEncoder().encode(metadata)
        }
        for event in events(for: task.id, in: store) where event.kind == .deleted {
            event.timestamp = date
        }
        store.save()
    }

    @MainActor
    private static func events(for taskID: UUID, in store: Store) -> [ActivityEvent] {
        (try? store.context.fetch(FetchDescriptor<ActivityEvent>(predicate: #Predicate { $0.blockID == taskID }))) ?? []
    }

    /// The heatmap's earlier completions: saved history of tasks done and since
    /// erased, which Activity counts as the Store's own completions are counted.
    @MainActor
    private static func insertHistory(into store: Store, lists: [TaskList], now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let weekday = (calendar.component(.weekday, from: today) + 5) % 7
        guard let weekStart = calendar.date(byAdding: .day, value: -weekday, to: today),
              let first = calendar.date(byAdding: .day, value: -7 * 11, to: weekStart) else { return }
        let titles = ["Water the herbs", "Send the invoice", "Book a haircut", "Answer Lena", "Tidy the desk",
                      "Read two chapters", "Pay the phone bill", "Plan the week", "Back up the laptop",
                      "Review the budget", "Call Grandma", "Clean the fridge", "Sort the receipts"]
        var index = 0
        for (offset, count) in heatmap.enumerated() {
            guard let date = calendar.date(byAdding: .day, value: offset, to: first), date < today else { continue }
            // Yesterday's subtask is one of its two, done through the Store.
            let fixtureDone = calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: -1, to: today)!) ? 1 : 0
            for slot in 0..<max(0, count - fixtureDone) {
                let list = lists[index % lists.count]
                let at = calendar.date(bySettingHour: 9 + (slot * 3 + index) % 10, minute: (index * 17) % 60,
                                       second: 0, of: date)!
                let event = ActivityEvent(kind: .completed, title: titles[index % titles.count], blockID: UUID(),
                                          listID: list.id, listTitle: list.displayTitle, listIcon: list.icon)
                event.timestamp = at
                event.change = TaskActivityChange(completionID: UUID(), completedAt: at,
                                                  completedOccurrenceID: UUID(), completionWasRecurring: false)
                store.context.insert(event)
                index += 1
            }
        }
        store.save()
    }

    /// A review session's calendar, in place of the Mac's own: the phone
    /// fixture's day, the morning's team standup, 09:30–09:45, and Design
    /// sync, 14:00–15:00.
    static func meetings(now: Date, calendar: Calendar = .current) -> [FixedBusyTime] {
        let today = calendar.startOfDay(for: now)
        guard let standup = calendar.date(bySettingHour: 9, minute: 30, second: 0, of: today),
              let sync = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: today) else { return [] }
        return [
            FixedBusyTime(id: "sample-team-standup", title: "Team standup", start: standup,
                          end: standup.addingTimeInterval(15 * 60), location: "Video call", calendarTitle: "Work",
                          colorHex: workCalendarHex),
            FixedBusyTime(id: "sample-design-sync", title: "Design sync", start: sync, end: sync.addingTimeInterval(3600),
                          location: "Studio, 3rd floor", calendarTitle: "Work", colorHex: workCalendarHex),
        ]
    }

    /// A week of meetings for a review session (`OpenlistReviewMeetings` =
    /// "week"), as MacCalendar draws them: today's two, and through the
    /// week from Monday a community sync, a 1:1, coffee and busy time a
    /// shared calendar shows only as busy, which the Calendar stripes. The
    /// morning standup is left out, as Standup notes has that slot.
    static func weekMeetings(now: Date, calendar: Calendar = .current) -> [FixedBusyTime] {
        var week = calendar
        week.firstWeekday = firstWeekday
        guard let monday = week.dateInterval(of: .weekOfYear, for: now)?.start else { return meetings(now: now, calendar: calendar) }
        let items: [(id: String, title: String, day: Int, hour: Int, minute: Int, minutes: Int, busy: Bool)] = [
            ("community", "Product guild sync", 1, 10, 0, 60, false),
            ("busy-morning", "Busy", 4, 9, 0, 180, true),
            ("one-on-one", "1:1", 3, 10, 30, 60, false),
            ("coffee", "Coffee with Robin", 5, 10, 30, 60, false),
            ("busy-noon", "Busy", 5, 12, 0, 60, true),
        ]
        let more = items.compactMap { item -> FixedBusyTime? in
            guard let day = calendar.date(byAdding: .day, value: item.day, to: monday),
                  let start = calendar.date(bySettingHour: item.hour, minute: item.minute, second: 0, of: day) else { return nil }
            return FixedBusyTime(id: "sample-week-\(item.id)", title: item.title, start: start,
                                 end: start.addingTimeInterval(TimeInterval(item.minutes * 60)),
                                 calendarTitle: item.busy ? "Shared" : "Work", colorHex: item.busy ? nil : workCalendarHex,
                                 isBusyOnly: item.busy)
        }
        return meetings(now: now, calendar: calendar).filter { $0.id != "sample-team-standup" } + more
    }

    /// The week above with overlapping appointments on Thursday and
    /// today, for Calendar and Today's "+N" (`OpenlistReviewMeetings` = "crowded").
    static func crowdedWeekMeetings(now: Date, calendar: Calendar = .current) -> [FixedBusyTime] {
        var week = calendar
        week.firstWeekday = firstWeekday
        guard let monday = week.dateInterval(of: .weekOfYear, for: now)?.start,
              let thursday = calendar.date(byAdding: .day, value: 3, to: monday),
              let start = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: thursday) else { return weekMeetings(now: now, calendar: calendar) }
        let crowd = [("design-review", "Design review", 60), ("vendor", "Vendor call", 30), ("hiring", "Hiring sync", 45)].map { id, title, minutes in
            FixedBusyTime(id: "sample-crowd-\(id)", title: title, start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)),
                          calendarTitle: "Work", colorHex: workCalendarHex)
        }
        // A schedule rail is narrower than Day. Exercise its overflow
        // beside Design sync even when the fixture opens on Wednesday.
        var events = weekMeetings(now: now, calendar: calendar) + crowd
        if !calendar.isDate(now, inSameDayAs: thursday),
           let time = calendar.date(bySettingHour: 14, minute: 10, second: 0, of: now) {
            for (index, title) in ["Office hours", "Review notes", "Check in"].enumerated() {
                events.append(FixedBusyTime(id: "sample-overlap-\(index)", title: title, start: time,
                                            end: time.addingTimeInterval(20 * 60), calendarTitle: "Work", colorHex: workCalendarHex))
            }
        }
        return events
    }

    /// The review calendar's colour, the artboards' orange.
    static let workCalendarHex: UInt32 = 0xF07A3A

    /// A long day for a review session (`OpenlistReviewMeetings` = "long"):
    /// the meetings above and more from early morning to late evening, so
    /// Today's hours run longer than the window.
    static func longDayMeetings(now: Date, calendar: Calendar = .current) -> [FixedBusyTime] {
        let today = calendar.startOfDay(for: now)
        let day: [(id: String, title: String, hour: Int, minute: Int, minutes: Int, location: String?)] = [
            ("early-run", "Run", 6, 30, 45, nil),
            ("planning", "Weekly planning", 8, 0, 30, "Video call"),
            ("one-on-one", "1:1 with Sam", 10, 15, 30, nil),
            ("lunch", "Lunch with Jun", 12, 30, 60, "Café Lumen"),
            ("customer", "Customer call", 15, 15, 45, "Video call"),
            ("sprint", "Sprint review", 16, 0, 60, "Studio, 3rd floor"),
            ("pickup", "School pickup", 17, 30, 30, nil),
            ("dinner", "Dinner with Mika", 19, 30, 90, "Osteria"),
            ("late-sync", "Late sync with the US team", 22, 0, 45, "Video call"),
        ]
        let more = day.compactMap { item -> FixedBusyTime? in
            guard let start = calendar.date(bySettingHour: item.hour, minute: item.minute, second: 0, of: today) else { return nil }
            return FixedBusyTime(id: "sample-long-\(item.id)", title: item.title, start: start,
                                 end: start.addingTimeInterval(TimeInterval(item.minutes * 60)), location: item.location,
                                 calendarTitle: "Work", colorHex: workCalendarHex)
        }
        return meetings(now: now, calendar: calendar) + more
    }
}
