//
//  TaskDetailSheets.swift
//  OpenlistiOS
//

import SwiftUI

/// Task detail's Labels: every label to tick on or off, and a new one by name.
/// Each tick is one step with Undo in the tray. A name typed and not yet
/// added is added as the sheet goes, however it goes.
struct LabelPickerSheet: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var naming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Labels").font(OLFont.linkStrong)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.olLink(strong: true))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 14)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(library.labels.enumerated()), id: \.element.id) { index, label in
                        let isOn = task.labelIDs.contains(label.id)
                        Button { toggle(label, isOn: isOn) } label: {
                            OLSettingsRow(label.name, dot: label.accent.color, separator: index == 0 ? .none : .inset(16)) {
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(isOn ? OL.accentRing : OL.lineStrong)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(OLRowPressStyle())
                        .accessibilityLabel("#\(label.name)")
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "plus").foregroundStyle(OL.muted)
                        TextField("New label", text: $name)
                            .font(OLFont.rowTitle)
                            .textInputAutocapitalization(.never)
                            // A label is a name, not a word to correct.
                            .autocorrectionDisabled()
                            .focused($naming)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 44)
                            .olFieldBorder(focused: naming)
                            .submitLabel(.done)
                            .onSubmit {
                                addNew()
                                naming = true
                            }
                            .accessibilityIdentifier("labels.new")
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                    .onTapGesture { naming = true }
                    .overlay(alignment: .top) { OLSeparatorLine(separator: library.labels.isEmpty ? .none : .inset(16)) }
                }
                .olCard()
                .padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, OLMetrics.gutter)
        .presentationDetents([.medium, .large])
        .olSheet()
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { dismiss() }
        .onDisappear(perform: addNew)
    }

    private func toggle(_ label: TaskLabel, isOn: Bool) {
        let text = isOn ? "Removed #\(label.name) · “\(task.displayTitle)”" : "Added #\(label.name) · “\(task.displayTitle)”"
        env.actions.edit([task], text, icon: "number") { env.store.toggleLabel(id: label.id, on: $0) }
    }

    private func addNew() {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !typed.isEmpty, let label = env.store.findOrCreateLabel(named: typed) else { return }
        name = ""
        if !task.labelIDs.contains(label.id) { toggle(label, isOn: false) }
    }
}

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
/// the Mac's inspector lists it, pushed from the task's page, with all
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
                // Everything else that happened, day by day.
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
        var nodes = events.map { HistoryNode(event: $0, date: env.appDate($0.timestamp)) }
        if events.count < limit, !events.contains(where: { $0.kind == .created }) {
            nodes.append(HistoryNode(created: env.appDate(task.createdAt)))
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
    init(event: ActivityEvent, date: Date) {
        id = event.id.uuidString
        self.date = date
        detail = event.recordedDetail
        switch event.kind {
        case .created: (symbol, tint, text) = ("plus", OL.muted, "Created")
        case .completed: (symbol, tint, text) = ("checkmark", OL.successText, "Completed")
        case .reopened: (symbol, tint, text) = ("arrow.uturn.backward", OL.muted, "Reopened")
        case .scheduled: (symbol, tint, text) = ("calendar", OL.accentText, "Scheduled")
        case .unscheduled: (symbol, tint, text) = ("calendar.badge.minus", OL.muted, "Date cleared")
        case .moved: (symbol, tint, text) = ("arrow.right", OL.muted, "Moved")
        case .deleted: (symbol, tint, text) = ("trash", OL.muted, "Moved to Trash")
        case .labeled: (symbol, tint, text) = ("number", OL.muted, "Labels changed")
        case .starred: (symbol, tint, text) = ("star.fill", OL.starText, "Starred")
        case .listCreated: (symbol, tint, text) = ("folder", OL.muted, "List created")
        case .listDeleted: (symbol, tint, text) = ("folder.badge.minus", OL.muted, "List moved to Trash")
        case .noteAdded: (symbol, tint, text) = ("text.alignleft", OL.muted, "Note added")
        case .renamed: (symbol, tint, text) = ("pencil", OL.muted, "Renamed")
        case .completionUndone: (symbol, tint, text) = ("arrow.uturn.backward", OL.muted, "Completion undone")
        case .restored: (symbol, tint, text) = ("arrow.uturn.left", OL.muted, "Restored")
        }
    }

    /// The task's creation, when no saved event says it.
    init(created: Date) {
        id = "created"
        date = created
        symbol = "plus"
        tint = OL.muted
        text = "Created"
    }
}

/// Plan at a time: the day and time a task's slot starts, as dropping it on
/// the timeline sets, for anyone not dragging. It runs for the task's
/// estimate.
struct PlanAtSheet: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OLSheetHeader(confirmTitle: "Plan", cancel: { dismiss() }) {
                if env.actions.place(task, at: start) { dismiss() }
            }
            Text("Plan at a time").font(OLFont.groupHeader).foregroundStyle(OL.muted).padding(.top, 6)
            DatePicker("Starts", selection: $start, in: env.now..., displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.graphical)
                // Its month, arrows and chosen day are words and marks on
                // the page: the ring's honey, which holds its contrast in dark.
                .tint(OL.accentRing)
                .padding(.top, 6)
                .accessibilityIdentifier("planAt.start")
            Text("For \(CompactText.estimate(env.actions.planMinutes(for: task))), its estimate.")
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .padding(.horizontal, 4)
        }
        .padding(.horizontal, OLMetrics.gutter)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .presentationDetents([.large])
        .olSheet(grabber: false)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { start = Self.nextQuarterHour(after: env.now, calendar: env.settings.calendar) }
    }

    /// The quarter hour after `now`: 10:40 starts at 10:45, 10:45 at 11:00.
    static func nextQuarterHour(after now: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let minute = calendar.date(from: parts) ?? now
        return calendar.date(byAdding: .minute, value: 15 - (parts.minute ?? 0) % 15, to: minute) ?? now
    }
}
