//
//  RenderCase.swift
//  Widget render harness
//

import SwiftUI
import WidgetKit

/// One widget picture to draw, in every mode.
///
/// Widget files list theirs under `#if RENDER_<KIND>`, so the harness only
/// ever compiles the kinds it was asked for.
struct RenderCase {
    /// The file name prefix: "today", "upnext", "quickadd", "list", "agenda",
    /// "summary", "activity", "live".
    let kind: String
    let family: WidgetFamily
    /// An extra state ("closing", "ticked", "working"), or `nil`.
    var state: String?
    var entry: SnapshotEntry
    /// Drawn at this size instead of the family's (the Live Activity's).
    let size: CGSize?
    let draw: (SnapshotEntry, WidgetFamily, WidgetStyle) -> AnyView

    init<V: View>(
        _ kind: String,
        _ family: WidgetFamily,
        state: String? = nil,
        entry: SnapshotEntry = .artboard(),
        size: CGSize? = nil,
        @ViewBuilder view: @escaping (SnapshotEntry, WidgetFamily, WidgetStyle) -> V
    ) {
        self.kind = kind
        self.family = family
        self.state = state
        self.entry = entry
        self.size = size
        draw = { AnyView(view($0, $1, $2)) }
    }

    /// The same entry in several families.
    static func families<V: View>(
        _ kind: String,
        _ families: [WidgetFamily],
        state: String? = nil,
        entry: SnapshotEntry = .artboard(),
        @ViewBuilder view: @escaping (SnapshotEntry, WidgetFamily, WidgetStyle) -> V
    ) -> [RenderCase] {
        families.map { RenderCase(kind, $0, state: state, entry: entry, view: view) }
    }

    /// The same widget drawing `entry` instead, named for `state`.
    func drawing(_ entry: SnapshotEntry, state: String) -> RenderCase {
        var copy = self
        copy.entry = entry
        copy.state = state
        return copy
    }

    /// "today-medium-closing", before the mode is appended. At the measured
    /// size the size gains a "-real" suffix, "today-medium-real-closing".
    func name(canvas: RenderCanvas) -> String {
        let size = if self.size != nil { "card" } else {
            switch family {
            case .systemSmall: "small"
            case .systemMedium: "medium"
            case .systemLarge: "large"
            default: "xl"
            }
        }
        return [kind, canvas == .measured ? size + "-real" : size, state].compactMap(\.self).joined(separator: "-")
    }
}

/// The sizes every case is drawn at.
enum RenderCanvas: CaseIterable {
    /// The artboard's, for comparing with it.
    case design
    /// The smaller ones macOS actually gives widgets.
    case measured

    func size(for family: WidgetFamily) -> CGSize {
        switch self {
        case .design: WidgetMetrics.size(for: family)
        case .measured: WidgetMetrics.measuredSize(for: family)
        }
    }
}

extension SnapshotEntry {
    /// The artboard's day at its 11:20, or at `hours` that day.
    ///
    /// `ticked` names tasks the app has since completed, as the next timeline
    /// entry after a tick draws them; `clear` empties the day.
    static func artboard(work: WidgetSnapshot.Work.State? = nil, pending: [WidgetCommand] = [], ticked: [String] = [],
                         clear: Bool = false, list: ListSelection? = nil, at hours: Double? = nil) -> SnapshotEntry {
        let calendar = RenderCalendar.current
        var now = WidgetSnapshot.canvasNow(calendar: calendar)
        if let hours { now = calendar.startOfDay(for: now).addingTimeInterval(hours * 3600) }
        var snapshot = WidgetSnapshot.canvas(now: now, work: work, calendar: calendar)
        for title in ticked { snapshot.complete(title, at: now) }
        if clear {
            for title in snapshot.todayPlan.map(\.title) { snapshot.complete(title, at: now) }
            snapshot.agenda.removeAll { $0.kind == .task }
            snapshot.inboxItems = []
            snapshot.inboxCount = 0
        }
        return SnapshotEntry(date: now, snapshot: snapshot, pending: pending, list: list, calendar: calendar)
    }

    /// The snapshot a running app wrote, `OPENLIST_RENDER_SNAPSHOT` (its
    /// widget-snapshot.json), at `OPENLIST_RENDER_NOW` (ISO 8601 or seconds
    /// since 1970; now if unset): what its widgets draw at that moment, to
    /// set beside the app. Nil when no snapshot is named.
    static var app: SnapshotEntry? {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["OPENLIST_RENDER_SNAPSHOT"] else { return nil }
        guard let data = FileManager.default.contents(atPath: path), let snapshot = try? WidgetSnapshotStore.decode(data) else {
            FileHandle.standardError.write(Data("Couldn't read a widget snapshot at \(path)\n".utf8))
            exit(2)
        }
        let moment = environment["OPENLIST_RENDER_NOW"].flatMap { value in
            Double(value).map(Date.init(timeIntervalSince1970:)) ?? ISO8601DateFormatter().date(from: value)
        } ?? .now
        return SnapshotEntry(date: moment, snapshot: snapshot, calendar: RenderCalendar.current)
    }

    static var placeholder: SnapshotEntry {
        let calendar = RenderCalendar.current
        return SnapshotEntry(date: WidgetSnapshot.canvasNow(calendar: calendar), snapshot: WidgetSnapshot(), isPlaceholder: true,
                             calendar: calendar)
    }
}

extension WidgetSnapshot {
    /// What the app publishes once it has completed `title`.
    mutating func complete(_ title: String, at now: Date) {
        guard let item = todayPlan.first(where: { $0.title == title })
            ?? lists.flatMap(\.openItems).first(where: { $0.title == title }) else { return }
        todayPlan.removeAll { $0.id == item.id }
        if todayItems.contains(where: { $0.id == item.id }) {
            todayItems.removeAll { $0.id == item.id }
            dueTodayCount = max(0, dueTodayCount - 1)
            if !dueToday.isEmpty { dueToday.removeFirst() }
        }
        completedTodayCount += 1
        for index in lists.indices where lists[index].openItems.contains(where: { $0.id == item.id }) {
            var done = item
            done.isCompleted = true
            done.completedAt = now
            lists[index].openItems.removeAll { $0.id == item.id }
            lists[index].doneItems.insert(done, at: 0)
            lists[index].openCount -= 1
            lists[index].doneCount += 1
        }
        for index in agenda.indices where agenda[index].taskID == item.id { agenda[index].isCompleted = true }
        if let last = activity.days.indices.last { activity.days[last].count += 1 }
    }
}

extension WidgetCommand {
    /// A tick on the artboard day's task called `title`, a moment before its
    /// "now" and still waiting for the app.
    static func ticking(_ title: String) -> WidgetCommand {
        let calendar = RenderCalendar.current
        let now = WidgetSnapshot.canvasNow(calendar: calendar)
        let snapshot = WidgetSnapshot.canvas(now: now, calendar: calendar)
        let item = (snapshot.todayPlan + snapshot.lists.flatMap(\.openItems)).first { $0.title == title }
        return WidgetCommand(action: .complete, taskID: item?.id, occurrenceID: item?.occurrenceID, issuedAt: now.addingTimeInterval(-2))
    }
}

/// English names, whatever this Mac's language, so renders compare cleanly
/// with the artboard.
enum RenderCalendar {
    static var current: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }
}
