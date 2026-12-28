//
//  TaskDetailSheets.swift
//  OpenlistiOS
//

import SwiftUI

extension PhoneEnvironment {
    /// When something the Store dated happened, on the app's clock. The Store
    /// dates history by the system clock as it's written; a review session's
    /// clock is pinned to the fixture's moment and runs on from there, so a
    /// change made in the session, later than the app's now by the system
    /// clock, moves onto the app's clock, beside the history the fixture
    /// dated on it. Outside a review session the clocks are the same one.
    func appDate(_ stamped: Date) -> Date {
        let now = self.now
        guard clock.isPinned, stamped > now else { return stamped }
        return stamped.addingTimeInterval(now.timeIntervalSince(Date.now))
    }
}

/// A task's saved history as a timeline, newest first: a node on a rule per
/// change, its glyph saying what kind, the days set apart, and its creation
/// at the end, so the page reads as the task's life rather than a log. As
/// the Mac's details card lists it, pushed from the task's page, with all
/// activity a step on. On a wide page, its bar and column keep to a
/// reading width, centred, so each change's time stays near its words.
struct TaskHistoryScreen: View {
    let taskID: UUID
    @Environment(PhoneEnvironment.self) private var env
    @State private var events: [ActivityEvent] = []
    @State private var limit = 50
    /// Why the history couldn't be read, in place of saying nothing changed.
    @State private var loadError: String?

    var body: some View {
        let navigator = env.navigator
        let now = env.now
        let route = PhoneRoute.taskHistory(taskID)
        OLScreen(identifier: route.screenIdentifier) {
            OLTopBar { OLBackButton(env.backTitle(for: route)) { navigator.pop() } }
                .modifier(HistoryColumn())
        } content: {
            page(now: now).modifier(HistoryColumn())
        }
        .onAppear(perform: load)
    }

    @ViewBuilder private func page(now: Date) -> some View {
        let navigator = env.navigator
        VStack(alignment: .leading, spacing: 0) {
            if let task = env.store.block(id: taskID), task.isTask {
                OLHeader("History", sub: task.displayTitle)
                if let loadError {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(loadError).font(OLFont.note).foregroundStyle(OL.muted)
                        Button("Try again", action: load).buttonStyle(.olLink())
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, OLMetrics.headerGap)
                } else {
                    timeline(task, now: now)
                        .padding(.top, OLMetrics.headerGap)
                    if events.count >= limit {
                        Button("Show older") {
                            limit += 50
                            load()
                        }
                        .buttonStyle(.olLink())
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    }
                }
                OLLinkRow("All activity", topSpacing: 12) { navigator.open(.activity) }
                    .accessibilityIdentifier("history.activity")
            } else {
                OLEmptyState(symbol: "questionmark", tint: OL.muted, title: "This task is gone",
                             message: "It was moved to Trash or deleted on another device.")
                    .padding(.top, 80)
            }
        }
    }

    /// The changes by day, newest first, and Created last once the whole
    /// history is in, unless a saved event already says it.
    private func timeline(_ task: Block, now: Date) -> some View {
        let calendar = env.settings.calendar
        let author = task.source?.agentName
        var nodes = events.map { HistoryNode(event: $0, date: env.appDate($0.timestamp), author: author) }
        if events.count < limit, !events.contains(where: { $0.kind == .created }) {
            nodes.append(HistoryNode(created: env.appDate(task.createdAt), author: author))
        }
        let days = Dictionary(grouping: nodes) { calendar.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
        let last = nodes.last?.id
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.key) { index, day in
                OLModuleLabel(dayTitle(day.key, now: now, calendar: calendar))
                    .padding(.top, index == 0 ? 0 : 12)
                    .padding(.bottom, 2)
                ForEach(Array(day.value.enumerated()), id: \.element.id) { position, node in
                    OLTimelineNode(symbol: node.symbol, tint: node.tint, text: node.text, detail: node.detail,
                                   time: CompactText.clock(node.date, calendar: calendar),
                                   isFirst: position == 0, isLast: position == day.value.count - 1 || node.id == last)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .olCard()
    }

    /// "Today", "Yesterday", "Mon 21 Sep".
    private func dayTitle(_ day: Date, now: Date, calendar: Calendar) -> String {
        switch CompactText.dayOffset(from: now, to: day, calendar: calendar) {
        case 0: "Today"
        case -1: "Yesterday"
        default: day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    private func load() {
        do {
            events = try env.store.taskActivity(for: taskID, limit: limit)
            loadError = nil
        } catch {
            loadError = "Couldn’t read this task’s history."
        }
    }
}

/// History's reading width: 640 pt, centred in a wider page.
private struct HistoryColumn: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}

/// One change on a task's timeline: the kind as a glyph and a few words,
/// the task's own name left out (the page is about it), and the detail the
/// change saved.
private struct HistoryNode: Identifiable {
    let id: String
    let date: Date
    let symbol: String
    let tint: Color
    let text: String
    var detail: String?

    /// `date`: when it happened on the app's clock (`PhoneEnvironment.appDate`).
    init(event: ActivityEvent, date: Date, author: String?) {
        id = event.id.uuidString
        self.date = date
        detail = event.recordedDetail
        switch event.kind {
        case .created: (symbol, tint, text) = ("plus", OL.muted, author.map { "Added by \($0)" } ?? "Created")
        case .completed: (symbol, tint, text) = ("checkmark", OL.successText, "Completed")
        case .reopened: (symbol, tint, text) = ("arrow.uturn.backward", OL.muted, "Reopened")
        case .scheduled: (symbol, tint, text) = ("calendar", OL.accentText, "Scheduled")
        case .unscheduled: (symbol, tint, text) = ("calendar.badge.minus", OL.muted, "Date cleared")
        case .moved: (symbol, tint, text) = ("arrow.right", OL.muted, "Moved")
        case .deleted: (symbol, tint, text) = ("trash", OL.muted, "Moved to Trash")
        case .labeled: (symbol, tint, text) = ("number", OL.muted, "Labels changed")
        case .starred: (symbol, tint, text) = ("flag.fill", OL.ink, "Flagged")
        case .listCreated: (symbol, tint, text) = ("folder", OL.muted, "List created")
        case .listDeleted: (symbol, tint, text) = ("folder.badge.minus", OL.muted, "List moved to Trash")
        case .noteAdded: (symbol, tint, text) = ("text.alignleft", OL.muted, "Note added")
        case .renamed: (symbol, tint, text) = ("pencil", OL.muted, "Renamed")
        case .completionUndone: (symbol, tint, text) = ("arrow.uturn.backward", OL.muted, "Completion undone")
        case .restored: (symbol, tint, text) = ("arrow.uturn.left", OL.muted, "Restored")
        }
    }

    /// The task's creation, when no saved event says it.
    init(created: Date, author: String?) {
        id = "created"
        date = created
        symbol = "plus"
        tint = OL.muted
        text = author.map { "Added by \($0)" } ?? "Created"
    }
}

/// Plan at a time: the day and time a task's slot starts, as dropping it on
/// the timeline sets, for anyone not dragging. It runs for the task's
/// estimate.
struct PlanAtSheet: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var start = Date.now

    private var calendar: Calendar { env.settings.calendar }

    var body: some View {
        let now = env.now
        VStack(alignment: .leading, spacing: 8) {
            OLSheetHeader(confirmTitle: "Plan", cancel: { dismiss() }) {
                if env.actions.place(task, at: max(start, env.now)) { dismiss() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(task.displayTitle)
                        .font(.title3.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    CalendarMonthPicker(selection: start, calendar: calendar, now: now, earliest: now) { day in
                        start = CalendarMonthGrid.date(day, atMinute: CalendarMonthGrid.minute(of: start, calendar: calendar),
                                                       notBefore: env.now, calendar: calendar)
                    }
                    Divider()
                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Start time").font(.headline)
                            Text("\(CompactText.estimate(env.actions.planMinutes(for: task))) estimate")
                                .font(OLFont.meta)
                                .foregroundStyle(OL.muted)
                        }
                        if !type.isAccessibilitySize { Spacer(minLength: 4) }
                        DateSheetClock(time: $start, earliest: now)
                    }
                }
                .padding(.vertical, 8)
                .foregroundStyle(OL.ink)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, OLMetrics.gutter)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .presentationDetents([.large])
        .olSheet(grabber: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Plan at a time")
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { start = Self.nextQuarterHour(after: env.now, calendar: calendar) }
    }

    /// The quarter hour after `now`: 10:40 starts at 10:45, 10:45 at 11:00.
    static func nextQuarterHour(after now: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let minute = calendar.date(from: parts) ?? now
        return calendar.date(byAdding: .minute, value: 15 - (parts.minute ?? 0) % 15, to: minute) ?? now
    }
}
