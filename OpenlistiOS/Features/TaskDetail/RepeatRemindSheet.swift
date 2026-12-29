//
//  RepeatRemindSheet.swift
//  OpenlistiOS
//

import SwiftUI

extension TaskWhen {
    /// With no custom reminder the store uses the task's own time.
    func automaticReminder(after now: Date) -> Date? {
        guard includesTime, let date, date > now else { return nil }
        return date
    }
}

/// Repeat and remind (`PhoneRepeat`): Repeat and Remind as two segments.
/// Repeat: Never, Every day, Weekdays, Every week (on the days picked below)
/// or Every month (on its day), the picked one on a well with a ✓; the
/// weekdays as dots, the picked ones in ink; whether the next one counts
/// from the schedule or from when it's done; and when it comes next, with
/// Pause. Remind: when to be reminded, from the task's day. Each change is
/// one step with Undo in the tray.
struct RepeatRemindSheet: View {
    enum Part: Hashable { case repeats, remind }

    let task: Block
    @State var part: Part = .repeats
    /// The weekday dots are open: from Every week, they stay while its days
    /// are picked, even through the moment Mon–Fri reads as Weekdays.
    @State private var editsDays = false
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        OLFittedSheet {
            VStack(alignment: .leading, spacing: 0) {
                OLSheetTitle("Repeat and remind")
                    .padding(.top, 28)
                OLSegments([(Part.repeats, "Repeat"), (.remind, "Remind")], selection: $part, identifier: "repeat.part")
                    .padding(.top, 14)
                Group {
                    switch part {
                    case .repeats: repeats
                    case .remind: remind
                    }
                }
                .transition(.opacity)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .animation(style.fading(OLStyle.snappy), value: part)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Repeat and reminder")
        .accessibilityIdentifier("sheet.repeat")
        .accessibilityAction(.escape) { dismiss() }
    }

    // MARK: Repeat

    private var calendar: Calendar { env.settings.calendar }

    /// The rule's kind, as the choices name it.
    enum Kind: Hashable { case never, daily, weekdays, weekly, monthly, yearly }

    static func kind(of rule: Recurrence?) -> Kind {
        guard let rule else { return .never }
        switch rule.frequency {
        case .daily: return .daily
        case .weekly: return rule.weekdays == [2, 3, 4, 5, 6] && rule.interval == 1 ? .weekdays : .weekly
        case .monthly: return .monthly
        case .yearly: return .yearly
        }
    }

    /// The choices: Never, Every day, Weekdays, Every week, Every month, and
    /// Every year only for a task that already repeats yearly (from the Mac,
    /// or typed), which the canvas has no row for.
    static func choices(for rule: Recurrence?, due: Date?, now: Date, calendar: Calendar) -> [OLChoiceList<Kind>.Choice] {
        let day = due ?? now
        var choices: [OLChoiceList<Kind>.Choice] = [
            .init(value: .never, title: "Never"),
            .init(value: .daily, title: "Every day"),
            .init(value: .weekdays, title: "Weekdays"),
            .init(value: .weekly, title: "Every week", detail: "on chosen days"),
            .init(value: .monthly, title: "Every month",
                  detail: "on the \((rule?.dayOfMonth ?? calendar.component(.day, from: day)).ordinalString)"),
        ]
        if kind(of: rule) == .yearly {
            let anniversary = rule?.scheduledDate?.intended ?? rule?.scheduledDate?.date ?? day
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = calendar.locale ?? .current
            formatter.setLocalizedDateFormatFromTemplate("dMMMM")
            choices.append(.init(value: .yearly, title: "Every year", detail: "on \(formatter.string(from: anniversary))"))
        }
        return choices
    }

    /// The date sheet names a specific weekday and month day. A moved
    /// occurrence may no longer match either of those shortcuts.
    static func quickChoice(for rule: Recurrence?, day: Date, calendar: Calendar) -> Kind? {
        guard let rule else { return .never }
        guard rule.interval == 1 else { return nil }
        let kind = Self.kind(of: rule)
        if kind == .weekly, !rule.weekdays.isEmpty, rule.weekdays != [calendar.component(.weekday, from: day)] { return nil }
        if kind == .monthly, let saved = rule.dayOfMonth, saved != calendar.component(.day, from: day) { return nil }
        return kind
    }

    /// Both menus start a weekly or monthly rule on the day they show,
    /// which in Filing can differ from the task's saved day.
    static func rule(for kind: Kind, replacing current: Recurrence?, due: Date?, now: Date, calendar: Calendar) -> Recurrence? {
        let day = due ?? now
        let rule: Recurrence
        switch kind {
        case .never: return nil
        case .daily: rule = .daily
        case .weekdays: rule = .weekdaysOnly
        case .weekly: rule = Recurrence(frequency: .weekly, weekdays: [calendar.component(.weekday, from: day)])
        case .monthly: rule = Recurrence.monthly.anchored(to: day, calendar: calendar)
        case .yearly: rule = .yearly
        }
        return current?.replacingCadence(with: rule) ?? rule
    }

    /// `current` (or Every week) on `days`, keeping where its next one
    /// counts from and its pause.
    static func weekly(on days: Set<Int>, replacing current: Recurrence?) -> Recurrence {
        var rule = Recurrence(frequency: .weekly, weekdays: days)
        if let current, current.frequency == .weekly { rule.interval = current.interval }
        return current?.replacingCadence(with: rule) ?? rule
    }

    private var repeats: some View {
        let kind = Self.kind(of: task.recurrence)
        return VStack(alignment: .leading, spacing: 0) { repeatChoices }
            .animation(style.fading(OLStyle.snappy), value: Self.showsDays(kind: kind, editing: editsDays))
            .onAppear { if kind == .weekly { editsDays = true } }
    }

    @ViewBuilder private var repeatChoices: some View {
        let rule = task.recurrence
        let kind = Self.kind(of: rule)
        OLChoiceList(choices: Self.choices(for: rule, due: task.dueDate, now: env.now, calendar: calendar),
                     selection: kind, pick: { set(kind: $0) }, identifier: "repeat.choice")
        .padding(.top, 12)
        // The days only for Every week, whose days they pick (`PhoneRepeat`),
        // kept while they're being picked.
        if Self.showsDays(kind: kind, editing: editsDays) {
            weekdayDots(rule: rule, kind: kind)
                .padding(.top, 10)
                .transition(.opacity)
        }
        if let rule {
            OLSheetLabel("Next one counts from")
                .padding(.top, 16)
            OLSegments([(Recurrence.Anchor.dueDate, "The schedule"), (.completionDate, "When I finish")],
                       selection: Binding(get: { rule.anchor }, set: { anchor in
                           var updated = rule
                           updated.anchor = anchor
                           save(updated, "Counts from \(anchor == .dueDate ? "the schedule" : "when it’s done")")
                       }), identifier: "repeat.anchor")
                .padding(.top, 8)
            next(rule: rule)
                .padding(.top, 12)
        }
    }

    /// The week's days in the user's order. Use whole names at larger sizes so
    /// the two Ts and the two Ss remain distinguishable.
    private func weekdayDots(rule: Recurrence?, kind: Kind) -> some View {
        let days = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        let on = Self.repeatingDays(rule, due: task.dueDate, calendar: calendar)
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(OLFlowLayout()) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(days, id: \.self) { weekday in
                let isOn = on.contains(weekday)
                Button { toggle(weekday, on: on, kind: kind) } label: {
                    Text(large ? calendar.weekdaySymbols[weekday - 1] : calendar.shortStandaloneWeekdaySymbols[weekday - 1])
                        .font(OLFont.meta.weight(.semibold))
                        .foregroundStyle(isOn ? OL.onAccent : OL.ink)
                        .lineLimit(large ? nil : 1)
                        .minimumScaleFactor(large ? 1 : 0.72)
                        .padding(.horizontal, large ? 14 : 2)
                        .padding(.vertical, large ? 6 : 0)
                        .frame(width: large ? nil : 36)
                        .frame(minHeight: large ? 44 : 36)
                        .background(isOn ? OL.accent : OL.sunken, in: .capsule)
                        .contentShape(.hoverEffect, .capsule)
                        .frame(maxWidth: large ? nil : .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel(calendar.weekdaySymbols[weekday - 1])
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("repeat.weekday.\(weekday)")
            }
        }
        .animation(style.fading(OLStyle.snappy), value: on)
        .olHaptic(.selection, trigger: on)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Repeats on")
    }

    /// The weekdays a rule repeats on: its own, a weekly rule with none the
    /// due day's, none for other kinds.
    static func repeatingDays(_ rule: Recurrence?, due: Date?, calendar: Calendar) -> Set<Int> {
        guard let rule, rule.frequency == .weekly else { return [] }
        if rule.weekdays.isEmpty, let due { return [calendar.component(.weekday, from: due)] }
        return rule.weekdays
    }

    /// "Next: Monday 7 December. You can tick it off early.", rolling to the
    /// new day as the rule changes, beside Pause (Resume once paused).
    private func next(rule: Recurrence) -> some View {
        let sentence = Self.nextSentence(task: task, rule: rule, now: env.now, calendar: calendar)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            sentence
                .font(.subheadline)
                .foregroundStyle(OL.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(Self.nextKey(task: task, rule: rule))
                .transition(style.reduceMotion ? .opacity
                    : .asymmetric(insertion: .push(from: .bottom), removal: .push(from: .bottom)))
                .accessibilityIdentifier("repeat.next")
            Button(rule.isPaused ? "Resume" : "Pause") { setPaused(!rule.isPaused) }
                .buttonStyle(.olPill(.well, height: 44, font: OLFont.meta.weight(.semibold)))
                .accessibilityIdentifier("repeat.pause")
        }
        .clipped()
        .animation(style.fading(OLStyle.snappy), value: Self.nextKey(task: task, rule: rule))
    }

    private static func nextKey(task: Block, rule: Recurrence) -> String {
        "\(rule.jsonData?.hashValue ?? 0)-\(task.dueDate?.timeIntervalSinceReferenceDate ?? 0)"
    }

    /// When the next one is: the task's own day while that's still to come
    /// (and it can be ticked off before it), else the rule's next day.
    static func nextSentence(task: Block, rule: Recurrence, now: Date, calendar: Calendar) -> Text {
        if rule.isPaused { return Text("Paused. No new one comes after this until you resume.") }
        let today = calendar.startOfDay(for: now)
        let next: Date? = if let due = task.dueDate, calendar.startOfDay(for: due) >= today {
            due
        } else {
            // As in Store.toggleCompletion, the region's week boundaries
            // determine the cadence. The displayed week start is a preference.
            RecurrenceEngine.nextDate(rule: rule, dueDate: task.dueDate, completedAt: now)
        }
        guard let next else { return Text("It doesn’t come again.") }
        let offset = TaskWhen.dayOffset(from: now, to: next, calendar: calendar)
        let day = Text(TaskWhen.longDay(next, offset: offset, now: now, calendar: calendar))
            .foregroundStyle(OL.ink).fontWeight(.semibold)
        if offset <= 0 { return Text("Next: \(day).") }
        return Text("Next: \(day). You can tick it off early.")
    }

    // MARK: Changes

    /// Whether the weekday dots show: for Every week, and for Weekdays while
    /// they're being picked (Mon–Fri on the way to Mon–Sat).
    static func showsDays(kind: Kind, editing: Bool) -> Bool {
        kind == .weekly || (kind == .weekdays && editing)
    }

    private func set(kind: Kind) {
        editsDays = kind == .weekly
        let current = task.recurrence
        // The choice on show again changes nothing, unless it's every few
        // days, weeks or months, which it brings back to every one.
        if kind == Self.kind(of: current) {
            guard var rule = current, rule.interval > 1 else { return }
            rule.interval = 1
            rule.scheduledDate = nil
            save(rule)
        } else {
            save(Self.rule(for: kind, replacing: current, due: task.dueDate, now: env.now, calendar: calendar))
        }
    }

    private func toggle(_ weekday: Int, on: Set<Int>, kind: Kind) {
        var days = kind == .weekly || kind == .weekdays ? on : []
        if days.contains(weekday) { days.remove(weekday) } else { days.insert(weekday) }
        // The last day off ends weekly repeats at the due day's, not none.
        guard !days.isEmpty else { return }
        save(Self.weekly(on: days, replacing: task.recurrence))
    }

    private func save(_ rule: Recurrence?, _ message: String? = nil) {
        let summary = message ?? rule.map(RecurrenceWording.summary)
        let text = summary.map { "\($0) · “\(task.displayTitle)”" } ?? "Stopped repeating “\(task.displayTitle)”"
        _ = withAnimation(style.fading(OLStyle.snappy)) {
            env.actions.edit([task], text, icon: "arrow.2.squarepath") {
                env.store.setRecurrence(rule, for: $0)
            }
        }
    }

    private func setPaused(_ paused: Bool) {
        let store = env.store
        let task = task
        _ = withAnimation(style.fading(OLStyle.snappy)) {
            env.actions.perform(paused ? "Paused “\(task.displayTitle)”" : "Resumed “\(task.displayTitle)”",
                                icon: paused ? "pause" : "arrow.2.squarepath", tone: .accent) { changes in
                store.setRepeatPaused(paused, for: task, undoManager: changes)
            }
        }
    }

    // MARK: Remind

    /// A reminder's choices, from the task's day: on the day or the day
    /// before for a day, at or before the time for a timed one.
    struct Reminder: Hashable {
        let title: String
        let date: Date?
    }

    static func reminders(for task: Block, now: Date, calendar: Calendar) -> [Reminder] {
        let automatic = task.when.automaticReminder(after: now)
        var choices = [Reminder(title: automatic == nil ? "None" : "At the time", date: nil)]
        guard let due = task.dueDate else { return choices }
        func at(_ hour: Int, daysBefore: Int) -> Date? {
            let day = calendar.date(byAdding: .day, value: -daysBefore, to: calendar.startOfDay(for: due)) ?? due
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
        }
        if task.includesTime {
            choices.append(Reminder(title: "15 minutes before", date: due.addingTimeInterval(-15 * 60)))
            choices.append(Reminder(title: "1 hour before", date: due.addingTimeInterval(-3600)))
            choices.append(Reminder(title: "The day before", date: calendar.date(byAdding: .day, value: -1, to: due)))
        } else {
            choices.append(Reminder(title: "On the day, 09:00", date: at(9, daysBefore: 0)))
            choices.append(Reminder(title: task.isEvening ? "That evening, 18:00" : "On the day, 18:00",
                                    date: at(18, daysBefore: 0)))
            choices.append(Reminder(title: "The day before, 18:00", date: at(18, daysBefore: 1)))
        }
        return choices.filter { $0.date.map { $0 > now } ?? true }
    }

    @ViewBuilder private var remind: some View {
        let choices = Self.reminders(for: task, now: env.now, calendar: calendar)
        let automatic = task.when.automaticReminder(after: env.now)
        let current = task.reminderAt == automatic ? nil : task.reminderAt
        if task.dueDate == nil {
            Text("Give it a day first, and choose when to be reminded of it.")
                .font(.subheadline)
                .foregroundStyle(OL.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
                .padding(.horizontal, 4)
        }
        let selection = choices.first { $0.date == current } ?? Reminder(
            title: current.map { CompactText.captureWhen($0, includesTime: true, now: env.now, calendar: calendar) } ?? "None",
            date: current)
        let list = choices.contains(selection) ? choices : choices + [selection]
        OLChoiceList(choices: list.map { .init(value: $0, title: $0.title) },
                     selection: selection,
                     pick: { setReminder($0) }, identifier: "remind.choice")
            .padding(.top, 12)
    }

    private func setReminder(_ choice: Reminder) {
        guard choice.date.map({ $0 > env.now }) ?? true else { return }
        env.actions.setReminder(choice.date, for: task)
    }
}
