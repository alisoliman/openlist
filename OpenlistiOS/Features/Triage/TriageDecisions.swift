//
//  TriageDecisions.swift
//  OpenlistiOS
//

import SwiftUI

/// What's changed on Filing's card before File: a list, a day, or both.
struct TriageDraft: Equatable {
    var listID: UUID?
    /// The day picked in the date sheet, over the card's suggestion: a day,
    /// at a time, Tonight or Someday.
    var when: TaskWhen?

    /// Reminders are saved immediately, relative to the day the card showed
    /// at the time. Keep each pick in case Undo brings an earlier one back.
    var reminderDays: [Date: TaskWhen] = [:]

    var isEmpty: Bool { listID == nil && when == nil && reminderDays.isEmpty }

    /// Undo may bring a filed card back. Its reminder was already saved.
    mutating func changeCard(from old: UUID?, to new: UUID?, reminders: inout [UUID: [Date: TaskWhen]]) {
        if let old { reminders[old] = reminderDays.isEmpty ? nil : reminderDays }
        self = TriageDraft(reminderDays: new.flatMap { reminders[$0] } ?? [:])
    }
}

/// What each decision on a Filing card does. Each is one step with Undo in
/// the tray, and each is kept on its pass (`TriageSession`), so the count
/// of what's been reviewed agrees.
@MainActor
struct TriageDecider {
    let env: PhoneEnvironment
    let mode: TriageMode

    private var session: TriageSession { env.triage(for: mode) }

    /// Hidden until `day`, when it comes back to Filing by itself; the
    /// tray's Undo brings it back now.
    /// Returns whether it was snoozed; false when it couldn't be (a failed
    /// save), and the card stays.
    @discardableResult
    func snooze(_ task: Block, until day: Date) -> Bool {
        guard env.actions.snooze([task], until: day) else { return false }
        env.haptics.play(.selection)
        session.finish(task.id)
        return true
    }

    /// Move the card and its subtasks together. Only a saved move advances
    /// the pass. Undo restores the branch and its place in the queue.
    @discardableResult
    func trash(_ task: Block) -> Bool {
        guard env.actions.trash([task]) else { return false }
        env.haptics.play(.warning)
        session.finish(task.id)
        return true
    }

    /// Files an Inbox card as `draft` picks it: moved to its list, dated (or
    /// its day taken off, "none" typed), or both, as one step. Moved, it
    /// leaves the Inbox; only dated, it waits there aside.
    /// Returns whether the card was dealt with; false when filing it failed
    /// (a failed save among them), and the card stays.
    @discardableResult
    func file(_ task: Block, as draft: TriageDraft) -> Bool {
        let list = draft.listID.flatMap { env.store.list(id: $0) }
        let moves = list.map { $0.id != task.listID } ?? false
        let dates = draft.when.map { PhoneActions.changesDay($0, of: task) } ?? false
        // The Inbox picked for an Inbox task, with no day: nothing to file,
        // so it's set aside for another pass.
        guard moves || dates else {
            env.triage.keep(task.id)
            return true
        }
        guard env.actions.file(task, to: list, when: dates ? draft.when : nil, reminderDays: draft.reminderDays) else { return false }
        if moves {
            env.triage.finish(task.id)
        } else if let due = env.store.block(id: task.id)?.dueDate ?? draft.when?.date {
            env.triage.schedule(task.id, due: due)
        } else {
            env.triage.keep(task.id)
        }
        return true
    }

    /// Gives a No date card its day, or Someday, as one step: it leaves the
    /// pass, and the tray's Undo brings it back.
    /// Returns whether it was dated; false when it couldn't be, and the card
    /// stays.
    @discardableResult
    func date(_ task: Block, as when: TaskWhen, reminderDays: [Date: TaskWhen] = [:]) -> Bool {
        guard when.hasDay || when.isSomeday, env.actions.file(task, to: nil, when: when, reminderDays: reminderDays) else { return false }
        env.haptics.play(.selection)
        env.undatedTriage.finish(task.id)
        return true
    }
}

/// Filing's pickers for the card on show (`PhoneInbox`'s "Tap to change"):
/// its day in the date sheet, and its list. On the page rather than on the
/// card, which moves as cards are dealt. What a picker gives lands on the
/// card it was opened on, once the picker has gone, never on the next.
struct TriageSheets: ViewModifier {
    let card: Block?
    @Binding var draft: TriageDraft
    @Binding var picksDate: Bool
    @Binding var picksList: Bool
    /// The day the card shows (changed, suggested, or said in its words),
    /// which the date sheet opens on.
    let shownWhen: TaskWhen?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// The card on show, so a day picked for one never lands on the next.
    @State private var shownCard: UUID?

    func body(content: Content) -> some View {
        content
            .onChange(of: card?.id, initial: true) { _, id in shownCard = id }
            .sheet(isPresented: $picksDate) {
                if let card {
                    let id = card.id
                    FilingDateSheet(card: card, shown: shownWhen, reminderPicked: { date in
                        guard shownCard == id, let shownWhen, shownWhen.hasDay else { return }
                        draft.reminderDays[date] = shownWhen == card.when ? nil : shownWhen
                    }) { when in
                        guard shownCard == id else { return }
                        draft.when = when
                    }
                }
            }
            .sheet(isPresented: $picksList) {
                if let card {
                    let id = card.id
                    let pick: (TaskList) -> Void = { list in
                        guard shownCard == id else { return }
                        draft.listID = list.id
                    }
                    if library.destinations.isEmpty {
                        NewListSheet(lists: library.lists, created: pick)
                    } else {
                        ListPickerSheet(title: "Move to", excluding: Set([card.listID].compactMap(\.self)),
                                        suggested: library.suggestedDestination(for: card), pick: pick)
                    }
                }
            }
    }
}

/// The shared calendar stages the planned day on the Filing card until
/// File is tapped. Picking a different day keeps a timed card's time.
/// The deadline, repeat and reminder are the task's own, so they change it
/// at once, with Undo, as from any row.
struct FilingDateSheet: View {
    let card: Block
    let shown: TaskWhen?
    let reminderPicked: (Date) -> Void
    let pick: (TaskWhen) -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var followUp = DateSheetFollowUp()

    var body: some View {
        let now = env.now
        let calendar = env.settings.calendar
        DatePanel(title: card.displayTitle,
                  selection: TaskDateSelection(when: shown ?? .unscheduled, deadline: card.deadline, calendar: calendar),
                  now: now, calendar: calendar, repeatTask: card, reminderPicked: reminderPicked) { change in
            let actions = env.actions
            // As a row's date does: the chip changes once the sheet has gone;
            // nothing, if it has gone already.
            let kept = switch change {
            case let .when(picked, keepsTime):
                followUp.set { [when = Self.resolve(picked, keepsTime: keepsTime, over: shown, calendar: calendar)] in pick(when) }
            case let .deadline(day):
                followUp.set { actions.setDeadline([card], to: day) }
            }
            if kept { dismiss() }
        }
        .olDateSheet()
        .onDisappear { followUp.run() }
    }

    /// `picked`, or with `keepsTime` (a tile or day tapped) the same day at
    /// the time `shown` has.
    static func resolve(_ picked: TaskWhen, keepsTime: Bool, over shown: TaskWhen?, calendar: Calendar) -> TaskWhen {
        guard keepsTime, let shown, shown.includesTime, let day = picked.date, !picked.isEvening else { return picked }
        return shown.moved(to: day, calendar: calendar)
    }
}
