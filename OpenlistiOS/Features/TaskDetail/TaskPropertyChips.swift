//
//  TaskPropertyChips.swift
//  OpenlistiOS
//

import SwiftUI

/// A task's properties as `PhoneTask` draws them: chips in wells, wrapping.
/// Its day first, on a stronger well (it opens the date sheet); its
/// deadline, red however far off (the date sheet, its Deadline row on); its list with its ring (a menu of
/// the lists to move it to); a chip per label; where it came from as a link
/// ("Linear · APP-142"), which opens the page it came from; Flagged with
/// the red flag; its repeat, reminder and estimate once set; and + to add
/// what it hasn't got: a deadline, a repeat, a reminder, a label, an
/// estimate.
struct TaskPropertyChips: View {
    let task: Block
    let now: Date
    let open: (TaskDetailPage.DetailSheet) -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let labels = env.store.labels(for: task)
        let day = Self.dateLabel(for: task, now: now, calendar: env.settings.calendar)
        let reminder = Self.reminderLabel(for: task, now: now, calendar: env.settings.calendar)
        OLFlowLayout(lineSpacing: typeSize.isAccessibilitySize ? 8 : 0) {
            dateChip(day)
            if let deadline = task.deadline { deadlineChip(deadline) }
            listChip
            ForEach(labels) { label in
                Button { open(.labels) } label: {
                    OLWellChip(label.name, symbol: "tag")
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Label, #\(label.name)")
                .accessibilityIdentifier("detail.labels")
            }
            if let source = task.inlineSource { sourceChip(source) }
            if task.isFlagged { flagChip }
            if let rule = task.recurrence {
                Button { open(.repeats(.repeats)) } label: {
                    OLWellChip(rule.displayText, symbol: "arrow.2.squarepath")
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Repeat, \(rule.displayText)")
            }
            if let reminder {
                Button { open(.repeats(.remind)) } label: {
                    OLWellChip(reminder, symbol: "bell")
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Reminder, \(reminder)")
            }
            if task.schedulingEstimateMinutes > 0 { estimateChip }
            addMenu(hasLabels: !labels.isEmpty, hasReminder: reminder != nil)
        }
        .animation(style.fading(OLStyle.snappy), value: chipKey(day: day, reminder: reminder))
    }

    /// What the chips show, so one coming or going animates the rest.
    private func chipKey(day: String?, reminder: String?) -> [String] {
        [day ?? "", "\(task.deadline?.timeIntervalSince1970 ?? 0)",
         task.listID?.uuidString ?? "", "\(task.labelIDs)", "\(task.isFlagged)", "\(task.recurrence?.displayText ?? "")",
         reminder ?? "", "\(task.schedulingEstimateMinutes)"]
    }

    static func reminderLabel(for task: Block, now: Date, calendar: Calendar) -> String? {
        if !task.isCompleted, let due = task.when.automaticReminder(after: now),
           task.reminderAt == nil || task.reminderAt == due { return "At the time" }
        return task.reminderAt.map { CompactText.captureWhen($0, includesTime: true, now: now, calendar: calendar) }
    }

    // MARK: Day

    /// "Today", "Tomorrow", "Fri 11 · 15:00", "Tonight", "Someday"; a task
    /// picked for today without a day of its own reads Today too.
    static func dateLabel(for task: Block, now: Date, calendar: Calendar) -> String? {
        if task.dueDate == nil, !task.isSomeday, task.isPlanned(on: now, calendar: calendar) { return "Today" }
        guard task.dueDate != nil || task.isSomeday else { return nil }
        return task.when.label(now: now, calendar: calendar)
    }

    private func dateChip(_ label: String?) -> some View {
        Button { open(.date) } label: {
            OLWellChip(label ?? "Date", strong: label != nil, tint: label == nil ? OL.muted : nil) {
                OLChipSymbol(name: task.isEvening ? "moon" : task.isSomeday ? "archivebox" : "calendar",
                             tint: label == nil ? OL.muted : nil)
            }
            .rollingValue(label ?? "Date")
        }
        .buttonStyle(OLPressStyle())
        // A done task has no day to change, nor a deadline, as on the Mac.
        .disabled(task.isCompleted)
        .contextMenu { clearDayButton(label) }
        .accessibilityActions { clearDayButton(label) }
        .accessibilityLabel("Date, \(label ?? "None")\(task.dueDate == nil && label == "Today" ? ", picked without a date" : "")")
        .accessibilityHint("Changes the day it’s planned for")
        .accessibilityIdentifier("detail.when")
    }

    /// Also covers Someday and a Today pick without a date of its own.
    @ViewBuilder private func clearDayButton(_ label: String?) -> some View {
        if !task.isCompleted, label != nil {
            Button("Clear date", systemImage: "calendar.badge.minus") {
                Self.clearDate(task, actions: env.actions)
            }
        }
    }

    /// No day, and not Someday, with Undo: the date chip's Clear date.
    static func clearDate(_ task: Block, actions: PhoneActions) {
        actions.setWhen([task], to: .unscheduled)
    }

    private func deadlineChip(_ deadline: Date) -> some View {
        let label = TaskDeadline.label(deadline, now: now, calendar: env.settings.calendar)
        return Button { open(.deadline) } label: {
            OLWellChip(label, tint: OL.danger) { EmptyView() }
                .rollingValue(label)
        }
        .buttonStyle(OLPressStyle())
        .disabled(task.isCompleted)
        .contextMenu { clearDeadlineButton }
        .accessibilityActions { clearDeadlineButton }
        .accessibilityLabel("Deadline, \(label)")
        .accessibilityIdentifier("detail.deadline")
    }

    @ViewBuilder private var clearDeadlineButton: some View {
        if !task.isCompleted, task.deadline != nil {
            Button("Clear deadline", systemImage: "calendar.badge.minus") {
                env.actions.setDeadline([task], to: nil)
            }
        }
    }

    // MARK: List

    private var listChip: some View {
        let list = library.list(task.listID)
        let name = list?.displayTitle ?? "Inbox"
        return Menu {
            ForEach(library.lists) { destination in
                Button {
                    env.actions.move([task], to: destination)
                } label: {
                    if destination.isSystemInbox {
                        Label(destination.displayTitle, systemImage: "tray")
                    } else {
                        Label(destination.displayTitle,
                              systemImage: OLListSymbol(icon: destination.icon)?.systemName ?? "circle")
                    }
                }
                .disabled(destination.id == task.listID)
            }
        } label: {
            OLWellChip(name) {
                if let list, !list.isSystemInbox {
                    OLListRowMark(list: list, size: 15)
                } else {
                    OLChipSymbol(name: "tray")
                }
            }
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("List, \(name)")
        .accessibilityHint("Moves the task to another list.")
        .accessibilityIdentifier("detail.list")
    }

    // MARK: Source and flag

    @ViewBuilder private func sourceChip(_ source: TaskSource) -> some View {
        let chip = OLWellChip(source.label, symbol: "link")
        if let url = source.url {
            Button { openURL(url) } label: { chip }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("From \(source.label)")
                .accessibilityHint("Opens where it came from")
                .accessibilityAddTraits(.isLink)
        } else {
            chip
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("From \(source.label)")
        }
    }

    private var flagChip: some View {
        Button { open(.labels) } label: {
            OLWellChip("Flagged") {
                OLChipSymbol(name: "flag.fill")
            }
        }
        .buttonStyle(OLPressStyle())
        .transition(style.reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
        .accessibilityLabel("Flagged")
        .accessibilityHint("Opens the flag and labels")
        .accessibilityIdentifier("detail.flag")
    }

    // MARK: Estimate

    private static let estimates = [5, 15, 30, 45, 60, 90, 120]

    private var estimateChip: some View {
        Menu { estimateChoices } label: {
            OLWellChip(OLEstimateSlider.label(task.schedulingEstimateMinutes), symbol: "timer")
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Estimate, \(OLEstimateSlider.spoken(task.schedulingEstimateMinutes))")
        .accessibilityIdentifier("detail.estimate")
    }

    @ViewBuilder private var estimateChoices: some View {
        ForEach(Self.estimates, id: \.self) { minutes in
            Button(OLEstimateSlider.label(minutes)) { env.actions.setEstimate(minutes, for: task) }
        }
    }

    // MARK: Add

    /// + : what the task hasn't got yet.
    private func addMenu(hasLabels: Bool, hasReminder: Bool) -> some View {
        Menu {
            if task.deadline == nil, !task.isCompleted {
                Button("Deadline", systemImage: "calendar.badge.exclamationmark") { open(.deadline) }
            }
            if task.recurrence == nil {
                Button("Repeat", systemImage: "arrow.2.squarepath") { open(.repeats(.repeats)) }
            }
            if !hasReminder {
                Button("Reminder", systemImage: "bell") { open(.repeats(.remind)) }
            }
            Button(hasLabels ? "Another label" : "Label", systemImage: "tag") { open(.labels) }
            if !task.isFlagged {
                Button("Flag", systemImage: "flag") { env.actions.setFlagged(true, for: [task]) }
            }
            if task.schedulingEstimateMinutes == 0 {
                Menu("Estimate", systemImage: "timer") { estimateChoices }
            }
        } label: {
            OLWellChip("Add", symbol: "plus", tint: OL.mutedStrong)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Add a property")
        .accessibilityIdentifier("detail.add")
    }
}
