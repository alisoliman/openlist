//
//  TaskPropertyChips.swift
//  OpenlistiOS
//

import SwiftUI

/// A task's properties as `PhoneTask` draws them: chips in wells, wrapping.
/// Its day first, on a stronger well (it opens the date sheet); its
/// deadline, red once it's today or past (the date sheet, its Deadline row on); its list with its ring (a menu of
/// the lists to move it to); a chip per label; where it came from as a link
/// ("Linear · OPS-142"), which opens the page it came from; Flagged with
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
    /// + grows with the chips' words.
    @ScaledMetric(relativeTo: .subheadline) private var plusSize: CGFloat = 17

    var body: some View {
        let labels = env.store.labels(for: task)
        OLFlowLayout {
            dateChip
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
            if let source = task.source { sourceChip(source) }
            if task.isFlagged { flagChip }
            if let rule = task.recurrence {
                Button { open(.repeats(.repeats)) } label: {
                    OLWellChip(rule.displayText, symbol: "arrow.2.squarepath")
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Repeat, \(rule.displayText)")
                .accessibilityIdentifier("detail.repeat")
            }
            if let reminder = task.reminderAt {
                Button { open(.repeats(.remind)) } label: {
                    OLWellChip(CompactText.captureWhen(reminder, includesTime: true, now: now, calendar: env.settings.calendar),
                               symbol: "bell")
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Reminder, \(CompactText.captureWhen(reminder, includesTime: true, now: now, calendar: env.settings.calendar))")
                .accessibilityIdentifier("detail.reminder")
            }
            if task.schedulingEstimateMinutes > 0 { estimateChip }
            addMenu(hasLabels: !labels.isEmpty)
        }
        .animation(style.fading(OLStyle.snappy), value: chipKey)
    }

    /// What the chips show, so one coming or going animates the rest.
    private var chipKey: [String] {
        [task.when.label(now: now, calendar: env.settings.calendar), "\(task.deadline?.timeIntervalSince1970 ?? 0)",
         task.listID?.uuidString ?? "", "\(task.labelIDs)", "\(task.isFlagged)", "\(task.recurrence?.displayText ?? "")",
         "\(task.reminderAt?.timeIntervalSince1970 ?? 0)", "\(task.schedulingEstimateMinutes)"]
    }

    // MARK: Day

    /// "Today", "Tomorrow", "Fri 11 · 15:00", "Tonight", "Someday"; a task
    /// picked for today without a day of its own reads Today too.
    static func dateLabel(for task: Block, now: Date, calendar: Calendar) -> String? {
        if task.dueDate == nil, !task.isSomeday, task.isPlanned(on: now, calendar: calendar) { return "Today" }
        guard task.dueDate != nil || task.isSomeday else { return nil }
        return task.when.label(now: now, calendar: calendar)
    }

    private var dateChip: some View {
        let label = Self.dateLabel(for: task, now: now, calendar: env.settings.calendar)
        return Button { open(.date) } label: {
            OLWellChip(label ?? "Date", strong: label != nil, tint: label == nil ? OL.muted : nil) {
                OLChipSymbol(name: task.isEvening ? "moon" : task.isSomeday ? "archivebox" : "calendar",
                             tint: label == nil ? OL.muted : nil)
            }
            .contentTransition(.numericText())
        }
        .buttonStyle(OLPressStyle())
        // A done task has no day to change, nor a deadline, as on the Mac.
        .disabled(task.isCompleted)
        // No × for it on the canvas: VoiceOver's actions, or "none" typed in
        // the date sheet, take the day off.
        .accessibilityActions {
            // Whatever the chip shows: a day, Someday, or Today picked
            // without a date of its own.
            if !task.isCompleted, label != nil {
                Button("Clear date") { Self.clearDate(task, actions: env.actions) }
            }
        }
        .accessibilityLabel("Date, \(label ?? "None")\(task.dueDate == nil && label == "Today" ? ", picked without a date" : "")")
        .accessibilityHint("Changes the day it’s planned for")
        .accessibilityIdentifier("detail.when")
    }

    /// No day, and not Someday, with Undo: the date chip's Clear date.
    static func clearDate(_ task: Block, actions: PhoneActions) {
        actions.setWhen([task], to: .unscheduled)
    }

    private func deadlineChip(_ deadline: Date) -> some View {
        let urgent = TaskDeadline.isUrgent(deadline, now: now, calendar: env.settings.calendar)
        let label = TaskDeadline.label(deadline, now: now, calendar: env.settings.calendar)
        return Button { open(.deadline) } label: {
            OLWellChip(label, symbol: "flag", tint: urgent ? OL.danger : nil, symbolTint: urgent ? OL.danger : OL.muted)
        }
        .buttonStyle(OLPressStyle())
        .disabled(task.isCompleted)
        .accessibilityLabel("Deadline, \(label)")
        .accessibilityIdentifier("detail.deadline")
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
                    let figures = library.figures(for: list, now: now, calendar: env.settings.calendar)
                    OLListMark(list: list, progress: figures.total > 0 ? Double(figures.total - figures.open) / Double(figures.total) : 0,
                               size: 15)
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
                .accessibilityIdentifier("detail.source")
        } else {
            chip
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("From \(source.label)")
                .accessibilityIdentifier("detail.source")
        }
    }

    private var flagChip: some View {
        Button { open(.labels) } label: {
            OLWellChip("Flagged") {
                OLChipSymbol(name: "flag", tint: OL.danger)
                    .symbolEffect(.bounce, value: task.isFlagged)
            }
        }
        .buttonStyle(OLPressStyle())
        .transition(style.reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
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
    private func addMenu(hasLabels: Bool) -> some View {
        Menu {
            if task.deadline == nil, !task.isCompleted {
                Button("Deadline", systemImage: "flag") { open(.deadline) }
            }
            if task.recurrence == nil {
                Button("Repeat", systemImage: "arrow.2.squarepath") { open(.repeats(.repeats)) }
            }
            if task.reminderAt == nil {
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
            Image(systemName: "plus")
                .font(.system(size: plusSize, weight: .medium))
                .foregroundStyle(OL.muted)
                .frame(minWidth: 36, minHeight: 36)
                .contentShape(.circle)
                .contentShape(.hoverEffect, .circle)
                .padding(4)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .padding(-4)
        .accessibilityLabel("Add a property")
        .accessibilityIdentifier("detail.add")
    }
}
