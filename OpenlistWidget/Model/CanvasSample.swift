//
//  CanvasSample.swift
//  OpenlistWidget
//

import Foundation

extension WidgetSnapshot {
    /// The `Widgets` artboard's day placed around `now`: Coffee Habits with
    /// Manar at 10:30, the excellence proposal planned for 14:00–15:30, four
    /// more open tasks and Tonight's packing, five done, Side projects half
    /// done and a six-day streak. The widget gallery, placeholders and the
    /// render harness draw it; the checks keep the older `sample` mockup.
    nonisolated static func canvas(now: Date = .now, work: Work.State? = nil, calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        func at(_ hours: Double) -> Date {
            calendar.date(byAdding: .minute, value: Int((hours * 60).rounded()), to: today) ?? today
        }
        func id(_ value: Int) -> UUID { UUID(uuidString: String(format: "0E2D0000-0000-4000-8000-%012X", value))! }

        struct ListRow { var key: Int; var name: String; var hex: UInt32 }
        let inbox = ListRow(key: 0, name: "Inbox", hex: ListAccent.inboxHex)
        let office = ListRow(key: 1, name: "Work", hex: ListAccent.graphite.hex)
        let travel = ListRow(key: 2, name: "Lisbon", hex: ListAccent.blue.hex)
        let side = ListRow(key: 3, name: "Side projects", hex: ListAccent.green.hex)
        let home = ListRow(key: 4, name: "Home", hex: ListAccent.orange.hex)
        let lists = [inbox, office, travel, side, home]

        var index = 0
        func task(_ title: String, _ list: ListRow, due: Date? = nil, timed: Bool = false, done: Bool = false,
                  deadline: Date? = nil, evening: Bool = false, flagged: Bool = false) -> Item {
            index += 1
            return Item(id: id(0x200 + index), occurrenceID: id(0x400 + index), title: title, listID: id(0x100 + list.key),
                        listName: list.name, listIcon: "", accentHex: list.hex, dueDate: due, includesTime: timed,
                        isCompleted: done, completedAt: done ? at(8 + Double(index) * 0.25) : nil, isStarred: flagged,
                        hasRepeat: false, priority: 0, createdAt: today.addingTimeInterval(-Double(index) * 86_400),
                        deadline: deadline, isEvening: evening)
        }

        let proposal = task("Excellence proposal", office, due: today, flagged: true)
        let flights = task("Book Lisbon flights", travel, due: today, deadline: today)
        let manar = task("Reply to Manar", office, due: today)
        let notes = task("Ship OpenRay notes", side, due: today)
        let zigbee = task("Pair Zigbee sensor", home, due: today)
        let pack = task("Pack for Lisbon", travel, due: today, evening: true)
        let open = [proposal, flights, manar, notes, zigbee, pack]
        let done = [task("Standup notes", office, due: today, done: true), task("Renew passport photos", travel, due: today, done: true),
                    task("Order filters", home, due: today, done: true), task("Changelog", side, due: today, done: true),
                    task("Water the plants", home, due: today, done: true)]
        let sideOpen = [task("Release notes", side), task("Demo GIF", side), task("Ring icons", side)]
        let sideDone = [task("Landing page copy", side, done: true), task("Pick a licence", side, done: true),
                        task("App icon", side, done: true), task("Readme", side, done: true)]

        var snapshot = WidgetSnapshot()
        snapshot.generatedAt = now
        snapshot.libraryID = id(0x1)
        snapshot.appearance = "system"
        snapshot.firstWeekday = 2
        snapshot.todayItems = open
        snapshot.dueTodayCount = open.count
        snapshot.dueToday = open.map { Due(date: $0.dueDate ?? today, includesTime: false) }
        snapshot.completedTodayCount = done.count
        snapshot.todayPlan = open
        snapshot.inboxItems = [("Send Jun the photos", 2.0), ("Gym trial renews", 5), ("Dentist about the crown", 24)].enumerated().map {
            InboxItem(id: id(0x300 + $0.offset), title: $0.element.0, createdAt: now.addingTimeInterval(-$0.element.1 * 3600))
        }
        snapshot.inboxCount = snapshot.inboxItems.count
        snapshot.totalOpenCount = open.count + sideOpen.count + snapshot.inboxCount
        snapshot.lists = lists.map { list in
            let rows = list.key == side.key ? sideOpen + [notes] : open.filter { $0.listID == id(0x100 + list.key) }
            let doneRows = list.key == side.key ? sideDone : done.filter { $0.listID == id(0x100 + list.key) }
            return ListSummary(id: id(0x100 + list.key), title: list.name, path: list.name, icon: "", accentHex: list.hex,
                               isInbox: list.key == inbox.key, openCount: rows.count, doneCount: doneRows.count,
                               openItems: rows, doneItems: doneRows)
        }

        snapshot.weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start
        snapshot.agenda = [
            AgendaEvent(id: "coffee", kind: .meeting, title: "Coffee Habits with Manar", start: at(10.5), end: at(11),
                        accentHex: ListAccent.orange.hex),
            AgendaEvent(id: "block-proposal", kind: .task, title: proposal.title, start: at(14), end: at(15.5),
                        taskID: proposal.id, occurrenceID: proposal.occurrenceID, listName: office.name,
                        accentHex: office.hex, isActive: work == .working),
            AgendaEvent(id: "zigbee", kind: .meeting, title: "Pair Zigbee sensor", start: at(18), end: at(18.25),
                        accentHex: ListAccent.green.hex),
        ]
        if let work {
            // Eight minutes into Focus's second round: 18:42 left of it.
            let recorded = 25 * 60 + 6 * 60 + 18.0
            snapshot.work = Work(state: work, taskID: proposal.id, occurrenceID: proposal.occurrenceID, title: proposal.title,
                                 listName: "Work", listIcon: "", accentHex: ListAccent.graphite.hex,
                                 segmentStartedAt: work == .working ? now.addingTimeInterval(-6 * 60 - 18) : nil,
                                 priorSeconds: work == .working ? 25 * 60 : recorded, estimateMinutes: 90,
                                 blockStart: nil, blockEnd: nil)
        }

        // The artboard's 30 days, oldest first, five to a column, ending today.
        let levels = [4, 2, 2, 4, 0, 3, 1, 0, 1, 0, 2, 3, 1, 3, 4, 0, 4, 1, 0, 1, 3, 2, 1, 0, 1, 1, 1, 4, 4, 3]
        let counts = [0, 1, 2, 5, 8]
        var activity = Activity()
        activity.days = levels.enumerated().compactMap { offset, level in
            calendar.date(byAdding: .day, value: offset - (levels.count - 1), to: today).map { ActivityDay(date: $0, count: counts[level]) }
        }
        activity.streak = 6
        activity.today = counts[levels.last ?? 0]
        activity.monthName = WidgetFormat.monthName(now, calendar: calendar)
        snapshot.activity = activity
        return snapshot
    }

    /// 11:20 on Saturday 5 December 2026: between the coffee and the
    /// proposal, as the artboard's agenda draws its now line.
    nonisolated static func canvasNow(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 11, minute: 20)) ?? .now
    }
}

extension SnapshotEntry {
    /// An entry over the artboard's day, for the gallery and placeholders.
    nonisolated static func canvas(now: Date = .now, work: WidgetSnapshot.Work.State? = nil, pending: [WidgetCommand] = [],
                                   list: ListSelection? = nil, calendar: Calendar = .current) -> SnapshotEntry {
        SnapshotEntry(date: now, snapshot: .canvas(now: now, work: work, calendar: calendar), pending: pending, list: list,
                      calendar: calendar)
    }
}

extension WidgetSnapshot {
    /// The artboard day's lists by key: 0 Inbox, 1 Work, 2 Lisbon, 3 Side
    /// projects, 4 Home.
    nonisolated static func canvasListID(_ key: Int) -> UUID {
        UUID(uuidString: String(format: "0E2D0000-0000-4000-8000-%012X", 0x100 + key))!
    }
}
