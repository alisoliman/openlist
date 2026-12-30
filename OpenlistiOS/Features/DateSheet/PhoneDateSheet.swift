//
//  PhoneDateSheet.swift
//  OpenlistiOS
//

import SwiftUI

/// A task or selection's date sheet. The calendar is also used by Capture
/// and Filing. Only an explicit choice goes back to the presenting page.
struct PhoneDateSheet: View {
    let request: DateSheetRequest
    /// Over the title: where a walk through several is ("2 of 3"), as the
    /// morning card's One by one has it.
    var eyebrow: String?
    /// True from a tap until its change is made on the page, once the sheet
    /// has gone: the morning walk holds its next step until then.
    var settling: Binding<Bool>?
    /// What to do once the sheet has gone, run by whoever presented it (the
    /// morning walk, from its sheet's dismissal, after it has walked on);
    /// nil runs the sheet's own as it disappears.
    var followUp: DateSheetFollowUp?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.olStyle) private var style
    @State private var ownFollowUp = DateSheetFollowUp()

    private var pending: DateSheetFollowUp { followUp ?? ownFollowUp }
    /// A repeating task's day picked: `PhoneRepeatMove`'s question, asked
    /// in the sheet's place rather than after it has gone.
    @State private var asking: RepeatMoveRequest?

    var body: some View {
        let now = env.now
        let calendar = env.settings.calendar
        let tasks = request.ids.compactMap { env.store.block(id: $0) }.filter { $0.isTask && !$0.isCompleted }
        let first = tasks.first
        Group {
            if let asking {
                RepeatMoveQuestion(request: asking) { fromNowOn in
                    guard let fromNowOn else { return dismiss() }
                    let env = env
                    close { RepeatMoveQuestion.move(asking, fromNowOn: fromNowOn, env: env) }
                }
                .transition(style.reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            } else {
                DatePanel(title: tasks.count == 1 ? first?.displayTitle ?? "Task" : "\(tasks.count) tasks",
                          selection: TaskDateSelection(tasks: tasks, calendar: calendar),
                          now: now, calendar: calendar,
                          repeatTask: tasks.count == 1 ? first : nil,
                          eyebrow: eyebrow,
                          startsOnDeadline: request.picksDeadline,
                          apply: { change in apply(change, to: tasks) })
                    // Another task swapped in (the morning walk's next
                    // step), or the sheet asked for again on its deadline:
                    // its own panel, the date tabs and the box as they
                    // open, nothing carried over. Keyed by what it's for,
                    // not the request, which its presenters make anew as
                    // they redraw.
                    .id(DatePanelKey(ids: request.ids, picksDeadline: request.picksDeadline))
                    .transition(style.reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
        }
        .animation(style.fading(OLStyle.smooth), value: asking)
            .olDateSheet()
            // Its tasks done or deleted meanwhile (another device, a
            // widget): nothing left to date.
            .onChange(of: tasks.isEmpty, initial: true) { _, empty in if empty { dismiss() } }
            .onDisappear {
                // Gone: a pick still dwelling can't close it now, and what
                // was picked is made (or, presented, made by the presenter).
                if let followUp { followUp.markGone() } else { ownFollowUp.run() }
            }
    }

    /// One repeating task moved to another day asks how first, in the
    /// sheet. Anything else closes it, then once the sheet has gone makes the
    /// change on the page underneath, where its row's label rolls or the row
    /// moves, and the toast rises with Undo.
    private func apply(_ change: DatePanel.Change, to tasks: [Block]) {
        if case let .when(when, keepsTime) = change, tasks.count == 1,
           let question = Self.question(moving: tasks[0], to: when, keepsTime: keepsTime, calendar: env.settings.calendar) {
            asking = question
            return
        }
        let actions = env.actions
        close {
            switch change {
            case let .when(when, keepsTime): actions.setWhen(tasks, to: when, keepsTime: keepsTime)
            case let .deadline(day): actions.setDeadline(tasks, to: day)
            }
        }
    }

    /// The question moving `task` to `when` asks, as `PhoneActions.setWhen`
    /// would: a repeating task's occurrence going to another day or evening.
    static func question(moving task: Block, to when: TaskWhen, keepsTime: Bool, calendar: Calendar) -> RepeatMoveRequest? {
        guard let day = when.date else { return nil }
        let target = keepsTime && !when.includesTime && !when.isEvening ? task.when.moved(to: day, calendar: calendar) : when
        return RepeatMoveRequest(task: task, to: target, calendar: calendar)
    }

    /// Closes, and once the sheet has gone runs `change`, ends a selection it
    /// came from, and lets a walk waiting on it go on. Nothing, once the
    /// sheet has already gone.
    private func close(_ change: @escaping () -> Void) {
        guard !pending.isGone else { return }
        let selection = request.fromSelection ? env.selection : nil
        let settling = settling
        settling?.wrappedValue = true
        pending.set {
            change()
            selection?.end()
            settling?.wrappedValue = false
        }
        dismiss()
    }
}

/// What a date sheet's panel is for: its tasks, and whether it opened on
/// the deadline. A new one starts the panel afresh.
private struct DatePanelKey: Hashable {
    let ids: [UUID]
    let picksDeadline: Bool
}

/// What a date sheet does once it has gone: set by a pick, run once as the
/// sheet disappears, so what it brings up next (a repeat's question, the
/// morning walk's next step) never presents over a sheet still leaving.
/// Once the sheet has gone, nothing more is set.
@MainActor
final class DateSheetFollowUp {
    private var action: (() -> Void)?
    private(set) var isGone = false

    /// What to do once the sheet has gone; false, keeping nothing, once it has.
    @discardableResult
    func set(_ action: @escaping () -> Void) -> Bool {
        guard !isGone else { return false }
        self.action = action
        return true
    }

    /// The sheet has gone, and its presenter will run what was set.
    func markGone() { isGone = true }

    func run() {
        isGone = true
        let action = action
        self.action = nil
        action?()
    }
}

/// A press's beat before it acts, so the tick is seen: cancelled if the
/// sheet goes in the meantime (a swipe down, a link, its task gone), so
/// nothing acts on a sheet that isn't there.
@MainActor
final class PressDwell {
    private var task: Task<Void, Never>?

    func start(after delay: Duration, _ action: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

extension View {
    /// The date sheet's presentation: floating over the dimmed page, 38 pt
    /// corners and its grabber, as tall as what it holds.
    func olDateSheet() -> some View {
        modifier(DateSheetPresentation())
    }
}

private struct DateSheetPresentation: ViewModifier {
    @Environment(PhoneEnvironment.self) private var env
    @State private var height = DatePanel.initialHeight
    /// The page's toast already up as the sheet opened: the page's own, so
    /// it stays under the sheet rather than over its field.
    @State private var earlier: TrayMessage.ID?
    @State private var opened = false
    /// This sheet, to the navigator's count of page date sheets.
    @State private var sheetID = UUID()

    func body(content: Content) -> some View {
        // As tall as what it holds; past the screen's room (the largest
        // text sizes), it scrolls.
        ScrollView {
            content.onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        }
            .scrollBounceBehavior(.basedOnSize)
            // Its repeat and reminder change the task with the sheet still
            // up: their toast and Undo show on it, not behind it.
            .overlay(alignment: .bottom) {
                // Always there, so a toast that takes the page's one's place
                // rises in as any does.
                TrayHost(announces: true, ignoring: opened ? earlier : env.tray.message?.id).padding(.bottom, 8)
            }
            .onAppear {
                earlier = env.tray.message?.id
                opened = true
                env.navigator.pageDateSheet(sheetID, up: true)
            }
            .onDisappear { env.navigator.pageDateSheet(sheetID, up: false) }
            .presentationDetents([.height(height)])
            .presentationCornerRadius(38)
            .presentationBackground(OL.card)
            .presentationDragIndicator(.visible)
    }
}

/// The same time field sits beside both scheduling calendars. Keep the
/// locale's hour cycle and the system's minute and keyboard input.
struct DateSheetClock: View {
    @Binding var time: Date
    var earliest: Date?

    var body: some View {
        DatePicker("Time", selection: $time, in: (earliest ?? .distantPast)..., displayedComponents: .hourAndMinute)
            .labelsHidden()
            .datePickerStyle(.compact)
            .tint(OL.ink)
            .accessibilityIdentifier("dateSheet.clock")
    }
}

/// The date sheet's content, which Capture shows in its own sheet too: it
/// says what was picked through `apply`, and its owner makes the change.
struct DatePanel: View {
    /// Reserve room for the month on the first frame, before measuring it.
    static let initialHeight: CGFloat = 640

    enum Change: Equatable {
        /// A day (keeping a timed task's time), Tonight, Someday or none.
        case when(TaskWhen, keepsTime: Bool)
        /// A deadline's day, or none.
        case deadline(Date?)
    }

    let title: String
    let selection: TaskDateSelection
    let now: Date
    let calendar: Calendar
    var repeatTask: Block?
    var reminderPicked: ((Date) -> Void)?
    var eyebrow: String?
    var startsOnDeadline = false
    var back: (() -> Void)?
    let apply: (Change) -> Void

    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var typed = ""
    @FocusState private var typing: Bool
    @State private var heldCompact: Bool?
    @State private var showsDeadline: Bool?
    @Namespace private var modeIndicator
    @State private var month: Date?
    @State private var timeDraft: Date?
    @State private var pressed: String?
    @State private var pressedDay: Date?
    @State private var dwell = PressDwell()

    private var picksDeadline: Bool { showsDeadline ?? startsOnDeadline }
    private var compact: Bool { heldCompact ?? typing }
    private var large: Bool { dynamicTypeSize.isAccessibilitySize }
    private var selectedDay: Date? { pressedDay ?? (picksDeadline ? selection.deadline : timeDraft ?? selection.day) }

    var body: some View {
        let parsed = DateParser.parseWhen(typed, reference: now, calendar: calendar)
        VStack(alignment: .leading, spacing: 10) {
            if !(compact && large) { header }
            modes
            if !compact {
                if let timeDraft {
                    clock(timeDraft)
                } else {
                    shortcuts
                }
                let focusDay = timeDraft ?? selection.referenceDay(deadline: picksDeadline) ?? now
                TaskDateCalendar(calendar: calendar, now: now, month: month ?? focusDay,
                                 selection: selectedDay, deadline: picksDeadline ? nil : selection.deadline,
                                 browse: { month = $0 }, pick: pick)
                    .id(picksDeadline)
                actions
            } else {
                understood(parsed)
            }
            if timeDraft == nil { field(parsed) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(style.fading(OLStyle.snappy), value: picksDeadline)
        .animation(style.animation(OLStyle.smooth), value: compact)
        .olHaptic(.selection, trigger: picksDeadline)
        .olHaptic(.selection, trigger: pressed) { _, new in new != nil }
        .allowsHitTesting(pressed == nil)
        .onDisappear { dwell.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Change date")
        .accessibilityIdentifier("dateSheet")
    }

    private var header: some View {
        HStack(spacing: 4) {
            if let back {
                Button(action: back) {
                    Label("Back to the task", systemImage: "chevron.down")
                        .labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .olShapeButton(.circle, inset: 2)
                .foregroundStyle(OL.muted)
                .accessibilityIdentifier("capture.backToTask")
            }
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow {
                    Text(eyebrow)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(OL.muted)
                        .contentTransition(style.reduceMotion ? .opacity : .numericText())
                        .accessibilityIdentifier("dateSheet.step")
                }
                Text(title)
                    .font(.title3.bold())
                    .tracking(-0.3)
                    .lineLimit(large ? 3 : 2)
                    .foregroundStyle(OL.ink)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: Planned day and deadline

    private var modes: some View {
        let layout = large ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        let deadline = selection.mixedDeadlines ? "Different deadlines" : selection.deadline.map {
            TaskDeadline.label($0, now: now, calendar: calendar)
        } ?? "None"
        return layout {
            mode("When", value: selection.label(now: now, calendar: calendar), deadline: false)
            mode("Deadline", value: deadline, deadline: true)
        }
        .padding(4)
        .background(OL.sunken, in: .rect(cornerRadius: 18))
    }

    private func mode(_ name: String, value: String, deadline: Bool) -> some View {
        let on = deadline == picksDeadline
        return Button {
            guard !on else { return }
            month = nil
            typed = ""
            timeDraft = nil
            showsDeadline = deadline
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.caption.weight(.medium)).foregroundStyle(OL.muted)
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(deadline && selection.deadline != nil ? OL.danger : OL.ink)
                    .lineLimit(large ? nil : 2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(OL.card)
                        .shadow(color: OL.ink.opacity(0.08), radius: 2, y: 1)
                        .selectionIndicator("dateMode", in: modeIndicator)
                }
            }
            .contentShape(.rect)
            .contentShape(.hoverEffect, .rect(cornerRadius: 14))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(name)
        .accessibilityValue(value)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(deadline ? "dateSheet.deadline" : "dateSheet.when")
    }

    // MARK: One-tap choices

    private var shortcuts: some View {
        let columns = large ? 1 : dynamicTypeSize > .large ? 2 : picksDeadline ? 3 : 4
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
            shortcut("Today", "sun.max", "today", .today(now: now, calendar: calendar))
            if !picksDeadline {
                shortcut("Tonight", "moon", "tonight", .tonight(now: now, calendar: calendar))
            }
            shortcut("Tomorrow", "sunrise", "tomorrow", .tomorrow(now: now, calendar: calendar))
            if picksDeadline {
                shortcut("Next week", "calendar.badge.plus", "nextWeek", .nextWeek(now: now, calendar: calendar))
            } else {
                shortcut("Someday", "infinity", "someday", .someday)
            }
        }
    }

    private func shortcut(_ name: String, _ symbol: String, _ key: String, _ when: TaskWhen) -> some View {
        let layout = large ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 4))
        let lit = pressed == key || (pressed == nil && selection.selects(when, deadline: picksDeadline, calendar: calendar))
        return Button {
            let change: Change = picksDeadline ? .deadline(when.date) : .when(when, keepsTime: when.isDeadlineDay)
            press(key) { apply(change) }
        } label: {
            layout {
                Image(systemName: symbol).font(.subheadline.weight(.medium))
                Text(name).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundStyle(lit ? OL.onAccent : OL.ink)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(lit ? OL.ink : OL.sunken, in: .rect(cornerRadius: 15))
            .contentShape(.rect)
            .contentShape(.hoverEffect, .rect(cornerRadius: 15))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(name)
        .accessibilityAddTraits(lit ? .isSelected : [])
        .accessibilityIdentifier("dateSheet.\(key)")
    }

    private func pick(_ day: Date) {
        if let timeDraft {
            self.timeDraft = CalendarMonthGrid.date(day, atMinute: CalendarMonthGrid.minute(of: timeDraft, calendar: calendar),
                                                  calendar: calendar)
            month = nil
        } else {
            let change: Change = picksDeadline ? .deadline(day) : .when(.day(day, calendar: calendar), keepsTime: true)
            pressedDay = day
            press("day") { apply(change) }
        }
    }

    // MARK: Time

    private func clock(_ draft: Date) -> some View {
        let layout = large ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            DateSheetClock(time: Binding(get: { draft }, set: { timeDraft = $0 }))
            Spacer(minLength: 4)
            if let when = selection.when, when.includesTime, selection.day == calendar.startOfDay(for: draft) {
                Button("Remove time") {
                    let change = Change.when(when.withoutTime(calendar: calendar), keepsTime: false)
                    press("removeTime") { apply(change) }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("dateSheet.removeTime")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(OL.ink)
        .padding(.horizontal, 4)
        .frame(minHeight: 52)
    }

    @ViewBuilder private var actions: some View {
        let layout = large ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if let timeDraft {
                let target = selection.timed(timeDraft, calendar: calendar)
                Button("Cancel") {
                    self.timeDraft = nil
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("dateSheet.cancelTime")
                Spacer(minLength: 0)
                Button {
                    press("setTime") { apply(.when(target, keepsTime: false)) }
                } label: {
                    Text("Set \(target.label(now: now, calendar: calendar))")
                        .foregroundStyle(OL.onAccent)
                        .monospacedDigit()
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(OL.ink, in: Capsule())
                        .contentShape(.hoverEffect, Capsule())
                }
                .accessibilityIdentifier("dateSheet.setTime")
            } else {
                if !picksDeadline {
                    let clock = selection.when.flatMap { $0.includesTime ? $0.date : nil }.map { TaskWhen.clock($0, calendar: calendar) }
                    Button {
                        timeDraft = selection.initialTime(now: now, calendar: calendar)
                    } label: {
                        Label(clock ?? "Add time", systemImage: "clock")
                            .monospacedDigit()
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                            .contentShape(.hoverEffect, Capsule())
                    }
                    .accessibilityIdentifier("dateSheet.time")
                }
                Spacer(minLength: 0)
                if selection.canClear(deadline: picksDeadline) {
                    Button {
                        let change: Change = picksDeadline ? .deadline(nil) : .when(.unscheduled, keepsTime: false)
                        press("clear") { apply(change) }
                    } label: {
                        Label(picksDeadline ? "Clear deadline" : "Clear date", systemImage: "xmark.circle")
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                            .contentShape(.hoverEffect, Capsule())
                    }
                    .foregroundStyle(OL.muted)
                    .accessibilityIdentifier(picksDeadline ? "dateSheet.clearDeadline" : "dateSheet.clearDate")
                }
            }
        }
        .padding(.horizontal, 6)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(OL.ink)
        .buttonStyle(OLPressStyle())
    }

    /// What a typed `parsed` sets in Deadline mode: its day, or
    /// ("none") no deadline. A deadline is a whole day, so a time ("fri
    /// 3pm", a bare "3pm"), an evening ("tonight") or Someday isn't one,
    /// and the box says so rather than dropping what was typed.
    func deadlineChange(_ parsed: TaskWhen) -> Change? {
        if parsed == .unscheduled { return .deadline(nil) }
        guard parsed.isDeadlineDay, let day = parsed.date else { return nil }
        return .deadline(calendar.startOfDay(for: day))
    }

    /// The typed value applies only to the active tab.
    private func typedChange(_ parsed: TaskWhen) -> Change? {
        picksDeadline ? deadlineChange(parsed) : .when(parsed, keepsTime: false)
    }

    // MARK: Typing

    /// What the box read, to set with a tap or Return, cross-fading as the
    /// words change; or how to say it, while it reads nothing.
    @ViewBuilder private func understood(_ parsed: TaskWhen?) -> some View {
        if let parsed, let change = typedChange(parsed) {
            let words = Self.words(change, now: now, calendar: calendar)
            Button { press("typed") { apply(change) } } label: {
                HStack {
                    Text(words)
                        .font(.subheadline.weight(.semibold))
                        .contentTransition(.opacity)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: "return")
                        .font(.system(size: 13, weight: .semibold))
                        .opacity(0.7)
                }
                .foregroundStyle(OL.ink)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(OL.Tint.wellStrong.color, in: Capsule(style: .continuous))
                .contentShape([.interaction, .hoverEffect], Capsule(style: .continuous))
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel(picksDeadline ? "Set the deadline: \(words)" : "Set to \(words)")
            .accessibilityIdentifier("dateSheet.understood")
            .animation(style.fading(OLStyle.press), value: parsed)
        } else {
            Text(Self.hint(typed: typed, parsed: parsed, deadline: picksDeadline))
                .font(.footnote)
                .foregroundStyle(OL.muted)
                .padding(.horizontal, 18)
                .frame(minHeight: 44, alignment: .leading)
                .contentTransition(.opacity)
        }
    }

    /// What the box says while it reads nothing to set: what to type, or
    /// that what's typed isn't a day (or, for a deadline, isn't a whole day).
    static func hint(typed: String, parsed: TaskWhen?, deadline: Bool) -> String {
        switch (deadline, typed.trimmingCharacters(in: .whitespaces).isEmpty) {
        case (false, true): "“fri 3pm”, “next week”, “tonight”, “someday”, “none”"
        case (false, false): "Try “Fri 3pm” or “14 Dec”."
        case (true, true): "“fri”, “next week”, “14 dec”, “none”"
        case (true, false): parsed == nil ? "Try “Fri” or “14 Dec”."
            : "A deadline is a whole day. Try “Fri” or “14 Dec”."
        }
    }

    private func field(_ parsed: TaskWhen?) -> some View {
        let prompt = picksDeadline ? "Type a deadline" : "Type a date or time"
        return HStack(spacing: 6) {
            TextField(prompt, text: $typed, prompt: Text(prompt).foregroundStyle(OL.muted))
                .font(.callout)
                .foregroundStyle(OL.ink)
                .focused($typing)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit {
                    if let parsed, let change = typedChange(parsed) { press("typed") { apply(change) } }
                }
                .accessibilityIdentifier("dateSheet.field")
            if typing {
                Button {
                    typed = ""
                    typing = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(OL.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                        .contentShape(.hoverEffect, .circle)
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Back to calendar")
                .accessibilityIdentifier("dateSheet.back")
            } else if let repeatTask, !picksDeadline {
                DateSheetRepeatMenu(task: repeatTask, when: selection.when, now: now, calendar: calendar)
                DateSheetReminderMenu(task: repeatTask, when: selection.when, now: now, calendar: calendar, picked: reminderPicked)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .background(OL.sunken, in: Capsule(style: .continuous))
        .contentShape(Capsule(style: .continuous))
    }

    /// What `change` says in the understood line: "Friday 11 December, 15:00",
    /// or a deadline's "Due Fri", "No deadline".
    static func words(_ change: Change, now: Date, calendar: Calendar) -> String {
        switch change {
        case let .when(when, _): when.description(now: now, calendar: calendar)
        case let .deadline(day): day.map { TaskDeadline.label($0, now: now, calendar: calendar) } ?? "No deadline"
        }
    }

    /// Lights what was pressed and closes through `action` a beat later, so
    /// the tick is seen.
    private func press(_ key: String, then action: @escaping @MainActor () -> Void) {
        guard pressed == nil else { return }
        // Return may end the typing before its submit arrives: a typed day
        // keeps the typed layout either way.
        heldCompact = typing || key == "typed"
        withAnimation(style.fading(OLStyle.press)) { pressed = key }
        dwell.start(after: .milliseconds(style.reduceMotion ? 60 : 140), action)
    }
}

/// The repeat button: the task's repeat, from the common ones, until the
/// repeat sheet.
private struct DateSheetRepeatMenu: View {
    typealias Choice = RepeatRemindSheet.Kind
    let task: Block
    /// The day the sheet shows: the task's own, or the one Filing's card
    /// files it on.
    let when: TaskWhen?
    let now: Date
    let calendar: Calendar
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let day = when?.date ?? now
        let weekday = calendar.component(.weekday, from: day)
        let rule = task.recurrence
        let selected = RepeatRemindSheet.quickChoice(for: rule, day: day, calendar: calendar)
        Menu {
            Picker("Repeat", selection: Binding(get: { selected }, set: { choice in
                guard let choice, choice != selected else { return }
                let updated = RepeatRemindSheet.rule(for: choice, replacing: rule, due: day, now: now, calendar: calendar)
                env.actions.setRecurrence(updated, for: task)
            })) {
                Text("Never").tag(Optional(Choice.never))
                Text("Every day").tag(Optional(Choice.daily))
                Text("Weekdays").tag(Optional(Choice.weekdays))
                Text("Every \(Recurrence.weekdayName(weekday))").tag(Optional(Choice.weekly))
                Text("Every month on the \(calendar.component(.day, from: day).formatted(.number))").tag(Optional(Choice.monthly))
                Text("Every year").tag(Optional(Choice.yearly))
                if selected == nil, let rule { Text(rule.displayText).tag(nil as Choice?) }
            }
        } label: {
            Image(systemName: "repeat")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(rule == nil ? OL.muted : OL.ink)
                .frame(width: 44, height: 44)
                .contentShape([.interaction, .hoverEffect], .circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Repeat")
        .accessibilityValue(rule?.displayText ?? "Never")
        .accessibilityIdentifier("dateSheet.repeat")
    }
}

/// The reminder button: none, at the task's time, or a morning's.
private struct DateSheetReminderMenu: View {
    let task: Block
    /// The day the sheet shows, which the reminders are offered around.
    let when: TaskWhen?
    let now: Date
    let calendar: Calendar
    let picked: ((Date) -> Void)?
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let automatic = when?.automaticReminder(after: now)
        let reminder = task.reminderAt ?? automatic
        let standard = automatic.map { "At \(TaskWhen.clock($0, calendar: calendar))" } ?? "None"
        Menu {
            Button(standard, systemImage: reminder == automatic ? "checkmark" : "") {
                env.actions.setReminder(nil, for: task, shown: when)
            }
            ForEach(options, id: \.title) { option in
                Button(option.title, systemImage: reminder == option.date ? "checkmark" : "") {
                    guard option.date > env.now else { return }
                    if env.actions.setReminder(option.date, for: task) {
                        picked?(option.date)
                    }
                }
            }
        } label: {
            Image(systemName: reminder == nil ? "bell" : "bell.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(reminder == nil ? OL.muted : OL.ink)
                .frame(width: 44, height: 44)
                .contentShape([.interaction, .hoverEffect], .circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Reminder")
        .accessibilityValue(reminder.map { CompactText.captureWhen($0, includesTime: true, now: now, calendar: calendar) } ?? "None")
        .accessibilityIdentifier("dateSheet.reminder")
    }

    /// Custom choices beyond the default. A morning can already be the
    /// task's time or 15 minutes before it.
    private var options: [(title: String, date: Date)] {
        var options: [(title: String, date: Date)] = []
        let due = when?.date
        let day = calendar.startOfDay(for: due ?? calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        func morning(_ offset: Int) -> Date? {
            calendar.date(byAdding: .day, value: offset, to: day)
                .flatMap { calendar.date(bySettingHour: MorningNotice.hour, minute: 0, second: 0, of: $0) }
        }
        if when?.includesTime == true, let due {
            options.append(("15 minutes before", due.addingTimeInterval(-15 * 60)))
        }
        if let morning = morning(0) {
            options.append((due == nil ? "Tomorrow at 09:00" : "That day at 09:00", morning))
        }
        if due != nil, let before = morning(-1) { options.append(("The day before at 09:00", before)) }
        var seen = Set<Date>()
        if let automatic = when?.automaticReminder(after: now) { seen.insert(automatic) }
        return options.filter { $0.date > now && seen.insert($0.date).inserted }
    }
}
