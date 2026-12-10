//
//  RepeatMoveSheet.swift
//  OpenlistiOS
//

import SwiftUI

/// A repeating task's current occurrence moved to another day, waiting for
/// `PhoneRepeatMove`'s answer.
struct RepeatMoveRequest: Identifiable, Hashable {
    let taskID: UUID
    let title: String
    /// The day it was due, and the day it's going to.
    let from: Date
    let to: Date
    /// Where it goes: `to` with the task's own clock, a time given with the
    /// day, or the evening.
    let target: TaskWhen
    /// "Repeats every Monday".
    let rule: String
    /// "Repeat on Thursdays from now on", or nil when only "Just this time"
    /// makes sense (a daily rule, or a weekly one on several days).
    let fromNowOnTitle: String?
    var id: String { "\(taskID)-\(to.timeIntervalSinceReferenceDate)" }

    /// The question for moving `task` to `day`, or nil when there's nothing
    /// to ask: it doesn't repeat, has no day yet, or stays on its day. With
    /// `includesTime`, `day` is a moment (true) or only a day (false); nil
    /// keeps the task's own clock, as `PhoneActions.schedule` does.
    init?(task: Block, to day: Date, includesTime: Bool? = nil, calendar: Calendar) {
        let target: TaskWhen = switch includesTime {
        case nil: task.when.moved(to: day, calendar: calendar)
        case true?: .day(day, hour: calendar.component(.hour, from: day), minute: calendar.component(.minute, from: day),
                         calendar: calendar)
        case false?: .day(day, calendar: calendar)
        }
        self.init(task: task, to: target, calendar: calendar)
    }

    /// The question for moving `task` to `target` (Tonight, say).
    init?(task: Block, to target: TaskWhen, calendar: Calendar) {
        guard task.isTask, !task.isCompleted, task.trashID == nil, let rule = task.recurrence, let due = task.dueDate,
              let day = target.date, !calendar.isDate(due, inSameDayAs: day) else { return nil }
        taskID = task.id
        title = task.displayTitle
        from = due
        to = day
        self.target = target
        self.rule = "Repeats \(rule.displayText.prefix(1).lowercased() + rule.displayText.dropFirst())"
        fromNowOnTitle = rule.moveFromNowOnTitle(from: due, to: day, calendar: calendar)
    }

    /// "Thursday", or "Thursday 12 March" past the coming week; "tonight"
    /// for this evening.
    func dayName(now: Date, calendar: Calendar) -> String {
        let offset = TaskWhen.dayOffset(from: now, to: to, calendar: calendar)
        switch offset {
        case 0: return target.isEvening ? "tonight" : "today"
        case 1...6:
            return calendar.weekdaySymbols[calendar.component(.weekday, from: to) - 1]
        default:
            return TaskWhen.longDay(to, offset: offset, now: now, calendar: calendar)
        }
    }
}

/// Moving a repeating task (`PhoneRepeatMove`) in its own sheet, asked
/// after a menu or the select bar moved it: what it repeats on, the
/// question, and three answers (`RepeatMoveQuestion`). Either move is one
/// step with Undo in the tray.
struct RepeatMoveSheet: View {
    let request: RepeatMoveRequest
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OLFittedSheet {
            RepeatMoveQuestion(request: request) { fromNowOn in
                if let fromNowOn { RepeatMoveQuestion.move(request, fromNowOn: fromNowOn, env: env) }
                dismiss()
            }
        }
    }
}

/// `PhoneRepeatMove`'s question: what the task repeats on, "Move “X” to
/// Thursday?", and Just this time (the series stays on its days), Repeat on
/// <day> from now on, or Cancel. Its own sheet asks it, and the date sheet
/// asks it in its own place, so nothing shows through between the two.
struct RepeatMoveQuestion: View {
    let request: RepeatMoveRequest
    /// Just this time (false), from now on (true), or Cancel (nil).
    let answer: (_ fromNowOn: Bool?) -> Void
    @Environment(PhoneEnvironment.self) private var env
    /// Answered: the other buttons don't answer again before it's gone.
    @State private var answered = false

    var body: some View {
        let calendar = env.settings.calendar
        let day = request.dayName(now: env.now, calendar: calendar)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.2.squarepath")
                    .font(.system(size: 13, weight: .semibold))
                Text(request.rule)
            }
            .font(OLFont.meta)
            .foregroundStyle(OL.muted)
            .padding(.top, 30)
            .accessibilityElement(children: .combine)
            Text("Move “\(request.title)” to \(day)?")
                .font(.title2.weight(.bold))
                .tracking(-0.3)
                .foregroundStyle(OL.ink)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 10) {
                Button("Just this time") { give(false) }
                    .buttonStyle(.olPill(.ink, height: 54, block: true, font: .callout.weight(.semibold)))
                    .accessibilityIdentifier("repeatMove.once")
                if let title = request.fromNowOnTitle {
                    Button(title) { give(true) }
                        .buttonStyle(.olPill(.well, height: 54, block: true, font: .callout.weight(.semibold)))
                        .accessibilityIdentifier("repeatMove.fromNowOn")
                }
                Button("Cancel") { give(nil) }
                    .font(.subheadline)
                    .foregroundStyle(OL.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                    .buttonStyle(OLPressStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("repeatMove.cancel")
            }
            .padding(.top, 22)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Move a repeating task")
        .accessibilityIdentifier("sheet.repeatMove")
        // Another question in the same place takes its own answer.
        .onChange(of: request.id) { answered = false }
    }

    private func give(_ fromNowOn: Bool?) {
        guard !answered else { return }
        answered = true
        answer(fromNowOn)
    }

    /// Moves the occurrence as answered, as one step with Undo: "Moved “X”
    /// to Thursday, just this time", or "“X” repeats every Thursday now".
    static func move(_ request: RepeatMoveRequest, fromNowOn: Bool, env: PhoneEnvironment) {
        guard let task = env.store.block(id: request.taskID) else { return }
        let calendar = env.settings.calendar
        let day = request.dayName(now: env.now, calendar: calendar)
        let moved = fromNowOn ? task.recurrence?.movingSchedule(from: request.from, to: request.to, calendar: calendar) : nil
        let text = moved.map { "“\(task.displayTitle)” repeats \($0.displayText.prefix(1).lowercased() + $0.displayText.dropFirst()) now" }
            ?? "Moved “\(task.displayTitle)” to \(day), just this time"
        let store = env.store
        let now = env.now
        env.actions.perform(text, icon: "arrow.2.squarepath", tone: .accent) { changes in
            store.moveOccurrence(task, to: request.target, fromNowOn: fromNowOn, now: now, calendar: calendar,
                                 undoManager: changes)
        }
    }
}

/// Presents `PhoneActions.pendingRepeatMove` from the place on show: the
/// root, or the Settings sheet or a cover when one is up.
struct RepeatMovePresenter: ViewModifier {
    let isActive: Bool
    @Environment(PhoneEnvironment.self) private var env

    func body(content: Content) -> some View {
        let actions = env.actions
        content.sheet(item: Binding(get: { isActive ? actions.pendingRepeatMove : nil },
                                    set: { if isActive { actions.pendingRepeatMove = $0 } })) { request in
            RepeatMoveSheet(request: request)
                .environment(env)
        }
    }
}
