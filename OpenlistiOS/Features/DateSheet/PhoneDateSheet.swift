//
//  PhoneDateSheet.swift
//  OpenlistiOS
//

import SwiftUI

/// The date sheet (`PhoneSwipeDate`), the iPhone's form of the Mac's date
/// panel: the task and when it is now; Today, Tonight, Tomorrow and Someday;
/// two weeks of days with the dots of what's on each; the Deadline; and a
/// box that reads a typed day or time. One tap sets it and closes, and the
/// toast says where it went, with Undo. The repeat and reminder buttons
/// change the task's own.
struct PhoneDateSheet: View {
    let request: DateSheetRequest
    /// Over the title: where a walk through several is ("2 of 3"), as the
    /// morning card's One by one has it.
    var eyebrow: String?
    /// True from a tap until its change is made on the page, once the sheet
    /// has gone: the morning walk holds its next step until then.
    var settling: Binding<Bool>?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.olStyle) private var style
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var followUp = DateSheetFollowUp()
    /// A repeating task's day picked: `PhoneRepeatMove`'s question, asked
    /// in the sheet's place rather than after it has gone.
    @State private var asking: RepeatMoveRequest?

    var body: some View {
        let now = env.now
        let calendar = env.settings.calendar
        let tasks = request.ids.compactMap { env.store.block(id: $0) }.filter { $0.isTask && !$0.isCompleted }
        let first = tasks.first
        let labels = Set(tasks.map { $0.when.label(now: now, calendar: calendar) })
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
                          current: labels.count == 1 ? labels.first ?? "No date" : "Different days",
                          when: labels.count == 1 ? first?.when : nil,
                          deadline: tasks.count == 1 ? first?.deadline : nil,
                          busy: Self.busy(env: env, meetings: meetings, now: now, calendar: calendar),
                          now: now, calendar: calendar,
                          repeatTask: tasks.count == 1 ? first : nil,
                          eyebrow: eyebrow,
                          startsOnDeadline: request.picksDeadline,
                          apply: { change in apply(change, to: tasks) })
                    .transition(style.reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
        }
        .animation(style.fading(OLStyle.smooth), value: asking)
            .olDateSheet()
            // Its tasks done or deleted meanwhile (another device, a
            // widget): nothing left to date.
            .onChange(of: tasks.isEmpty, initial: true) { _, empty in if empty { dismiss() } }
            .onDisappear { followUp.run() }
    }

    /// What's on each of the next two weeks: open tasks planned for it and
    /// its meetings (`Store.busyCounts`), for the date sheet and Capture's
    /// date panel alike.
    static func busy(env: PhoneEnvironment, meetings: WidgetSnapshotSources.MeetingCache,
                     now: Date, calendar: Calendar) -> [Int] {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 14, to: start) ?? start.addingTimeInterval(14 * 86_400)
        let events = meetings.busyTimes(in: DateInterval(start: start, end: end), from: env.calendar.externalCalendars)
            .filter { !$0.isAllDayHold }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        return env.store.busyCounts(events: events, from: now, days: 14, calendar: calendar)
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
    /// came from, and lets a walk waiting on it go on.
    private func close(_ change: @escaping () -> Void) {
        let selection = request.fromSelection ? env.selection : nil
        let settling = settling
        settling?.wrappedValue = true
        followUp.set {
            change()
            selection?.end()
            settling?.wrappedValue = false
        }
        dismiss()
    }
}

/// What a date sheet does once it has gone: set by a pick, run once as the
/// sheet disappears, so what it brings up next (a repeat's question, the
/// morning walk's next step) never presents over a sheet still leaving.
@MainActor
final class DateSheetFollowUp {
    private var action: (() -> Void)?

    func set(_ action: @escaping () -> Void) { self.action = action }

    func run() {
        let action = action
        self.action = nil
        action?()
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
    @State private var height: CGFloat = 560
    /// The page's toast already up as the sheet opened: the page's own, so
    /// it stays under the sheet rather than over its field.
    @State private var earlier: TrayMessage.ID?
    @State private var opened = false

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
                if opened, env.tray.message.map({ $0.id != earlier }) ?? true {
                    TrayHost(announces: true).padding(.bottom, 8)
                }
            }
            .onAppear {
                earlier = env.tray.message?.id
                opened = true
            }
            .presentationDetents([.height(height)])
            .presentationCornerRadius(38)
            .presentationBackground(OL.card)
            .presentationDragIndicator(.visible)
    }
}

/// The date sheet's content, which Capture shows in its own sheet too: it
/// says what was picked through `apply`, and its owner makes the change.
struct DatePanel: View {
    enum Change: Equatable {
        /// A day (keeping a timed task's time), Tonight, Someday or none.
        case when(TaskWhen, keepsTime: Bool)
        /// A deadline's day, or none.
        case deadline(Date?)
    }

    let title: String
    /// When it is now, in a row's words: "Today", "Fri 11 · 15:00".
    let current: String
    /// What the tiles and days show as chosen; nil for none or a mix.
    let when: TaskWhen?
    let deadline: Date?
    /// The next 14 days' counts, today first.
    let busy: [Int]
    let now: Date
    let calendar: Calendar
    /// The one task whose repeat and reminder the buttons change; nil
    /// leaves them off (several tasks, or a capture).
    var repeatTask: Block?
    /// Over the title, quieter: where a walk is ("2 of 3").
    var eyebrow: String?
    /// Opens on the Deadline's page, as a task page's deadline asks.
    var startsOnDeadline = false
    let apply: (Change) -> Void

    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var typed = ""
    @FocusState private var typing: Bool
    /// The layout when something was pressed, the typed one or the days,
    /// held while the sheet closes: the keyboard going mustn't spread the
    /// days back out under a sheet on its way down.
    @State private var heldCompact: Bool?
    /// The Deadline's page, once the row or Back has said; until then, as
    /// the sheet opened.
    @State private var showsDeadline: Bool?
    /// The tile or day just pressed, drawn in ink as the sheet closes.
    @State private var pressed: String?
    /// The day on the Deadline's page, once one is turned to.
    @State private var turnedDeadlineDay: Date?

    private var picksDeadline: Bool { showsDeadline ?? startsOnDeadline }

    /// Typing's layout: the box and what it read over the keyboard, the
    /// days put away.
    private var compact: Bool { heldCompact ?? typing }

    /// The deadline's month opens on its day, or a week from today.
    private var deadlineDay: Date {
        turnedDeadlineDay ?? deadline
            ?? calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: now)) ?? now
    }

    /// A busy day's dots (`#B4B6BB`), a step under the open ring's grey.
    static let busyDot = OLColorPair(light: 0xB4B6BB, dark: 0x56585E, increasedLight: 0x8E9096, increasedDark: 0x7A7D84)

    var body: some View {
        Group {
            if picksDeadline {
                deadlinePage.transition(style.reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            } else {
                main.transition(style.reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        // The sheet adds the home indicator's room under this.
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(style.fading(OLStyle.smooth), value: picksDeadline)
        .animation(style.fading(OLStyle.smooth), value: compact)
        .olHaptic(.selection, trigger: pressed) { _, new in new != nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Change date")
        .accessibilityIdentifier("dateSheet")
    }

    // MARK: The main page

    private var main: some View {
        let parsed = typed.trimmingCharacters(in: .whitespaces).isEmpty ? nil
            : DateParser.parseWhen(typed, reference: now, calendar: calendar)
        return VStack(alignment: .leading, spacing: 24) {
            header
            // Typing, the keyboard takes the days' room: the box and what
            // it understood stay over it.
            if !compact {
                tiles
                grid
            }
            VStack(alignment: .leading, spacing: 10) {
                if !compact { deadlineRow }
                if compact { understood(parsed) }
                field(parsed)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let eyebrow {
                Text(eyebrow)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(OL.muted)
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("dateSheet.step")
            }
            Text(title)
                .font(.title3.weight(.bold))
                .tracking(-0.3)
                .lineLimit(3)
                .foregroundStyle(OL.ink)
                .accessibilityAddTraits(.isHeader)
            Text(current)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(OL.ink)
                .contentTransition(.opacity)
                .accessibilityIdentifier("dateSheet.current")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Tiles

    private var tiles: some View {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let offset = when?.dayOffset(now: now, calendar: calendar)
        let evening = when?.isEvening == true
        let short = { (day: Date) in TaskWhen.shortDay(day, offset: 2, now: now, calendar: calendar) }
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            tile("Today", short(today), on: offset == 0 && !evening) {
                apply(.when(.today(now: now, calendar: calendar), keepsTime: true))
            }
            tile("Tonight", "After \(Tonight.hour):00", on: offset == 0 && evening) {
                apply(.when(.tonight(now: now, calendar: calendar), keepsTime: false))
            }
            tile("Tomorrow", short(tomorrow), on: offset == 1 && !evening) {
                apply(.when(.tomorrow(now: now, calendar: calendar), keepsTime: true))
            }
            tile("Someday", "No rush", on: when?.isSomeday == true) {
                apply(.when(.someday, keepsTime: false))
            }
        }
    }

    /// A quick day: 60 pt on a well, or in ink when it's the task's.
    private func tile(_ name: String, _ sub: String, on: Bool, action: @escaping () -> Void) -> some View {
        let lit = pressed.map { $0 == name } ?? on
        return Button {
            press(name, then: action)
        } label: {
            VStack(spacing: 2) {
                Text(name).font(.footnote.weight(.semibold)).lineLimit(1)
                Text(sub).font(.caption).foregroundStyle(lit ? OL.onAccent.opacity(0.75) : OL.muted).lineLimit(1)
            }
            .minimumScaleFactor(0.8)
            .foregroundStyle(lit ? OL.onAccent : OL.ink)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(lit ? OL.accent : OL.sunken, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("\(name), \(sub)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("dateSheet.\(name.lowercased())")
    }

    // MARK: Two weeks

    private var grid: some View {
        let today = calendar.startOfDay(for: now)
        let days = (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let chosen: Int? = {
            guard let when, let offset = when.dayOffset(now: now, calendar: calendar) else { return nil }
            return offset == 0 && when.isEvening ? nil : offset
        }()
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 7)
        return VStack(spacing: 0) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(days.prefix(7), id: \.self) { day in
                    Text(day.formatted(Date.FormatStyle(calendar: calendar).weekday(.narrow)))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(OL.lineStrong)
                        .accessibilityHidden(true)
                }
            }
            .padding(.bottom, 6)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.offset) { offset, day in
                    dayButton(day, offset: offset, count: busy.indices.contains(offset) ? busy[offset] : 0,
                              on: chosen == offset)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Next two weeks")
        }
    }

    private func dayButton(_ day: Date, offset: Int, count: Int, on: Bool) -> some View {
        let key = "day\(offset)"
        let lit = pressed.map { $0 == key } ?? on
        let dots = BusyDays.dots(for: count)
        let name = day.formatted(Date.FormatStyle(calendar: calendar).day().month(.wide))
        return Button {
            press(key) { apply(.when(.day(day, calendar: calendar), keepsTime: true)) }
        } label: {
            VStack(spacing: 4) {
                Text(day.formatted(Date.FormatStyle(calendar: calendar).day()))
                    .font(.body.weight(lit ? .semibold : .regular).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                HStack(spacing: 2) {
                    ForEach(0..<dots, id: \.self) { _ in
                        Circle().fill(lit ? OL.onAccent : Self.busyDot.color).frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .foregroundStyle(lit ? OL.onAccent : OL.ink)
            .frame(maxWidth: 52, minHeight: 52)
            .background { if lit { Capsule(style: .continuous).fill(OL.accent) } }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(count > 0 ? "\(name), \(count) \(count == 1 ? "task" : "tasks")" : name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("dateSheet.day.\(offset)")
    }

    // MARK: Deadline

    private var deadlineRow: some View {
        let urgent = deadline.map { TaskDeadline.isUrgent($0, now: now, calendar: calendar) } ?? false
        let value = deadline.map { TaskDeadline.label($0, now: now, calendar: calendar) } ?? "None"
        return Button {
            turnedDeadlineDay = nil
            showsDeadline = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: deadline == nil ? "flag" : "flag.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(OL.danger)
                    .frame(width: 20)
                Text("Deadline").foregroundStyle(OL.ink)
                Spacer(minLength: 8)
                Text(value).foregroundStyle(urgent ? OL.danger : OL.muted)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.lineStrong)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .overlay { Capsule(style: .continuous).strokeBorder(OL.Tint.wellStrong.color, lineWidth: 1) }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Deadline, \(value)")
        .accessibilityHint("Picks the day it’s due by")
        .accessibilityIdentifier("dateSheet.deadline")
    }

    /// A day tapped, in the month on show or one paged to with ‹ ›: any
    /// other day than the month and year wheel would give. The wheel moves
    /// the month or year and keeps the day, or the month's last day when it
    /// has fewer (31 January to 28 February).
    static func isDayTap(from old: Date, to new: Date, calendar: Calendar) -> Bool {
        let a = calendar.dateComponents([.year, .month, .day], from: old)
        let b = calendar.dateComponents([.year, .month, .day], from: new)
        guard a.year != b.year || a.month != b.month else { return a.day != b.day }
        let days = calendar.range(of: .day, in: .month, for: new)?.count ?? 31
        return b.day != min(a.day ?? 1, days)
    }

    /// The deadline's day picker: a month, Set, and No deadline when it has one.
    private var deadlinePage: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Button { showsDeadline = false } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(OL.ink)
                        .frame(width: 44, height: 44)
                        .background(OL.sunken, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(OLPressStyle())
                .accessibilityLabel("Back")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Deadline").font(.title3.weight(.bold)).tracking(-0.3).foregroundStyle(OL.ink)
                    Text(title).font(.footnote).foregroundStyle(OL.muted).lineLimit(1)
                }
            }
            DatePicker("Deadline", selection: Binding(get: { deadlineDay }, set: { day in
                let tapped = Self.isDayTap(from: deadlineDay, to: day, calendar: calendar)
                turnedDeadlineDay = day
                // A day tapped sets it; turning the month or year doesn't.
                if tapped { press("deadline") { apply(.deadline(calendar.startOfDay(for: day))) } }
            }), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(OL.accent)
                .accessibilityIdentifier("dateSheet.deadlineDay")
            HStack(spacing: 16) {
                if deadline != nil {
                    Button("No deadline") { press("deadline") { apply(.deadline(nil)) } }
                        .buttonStyle(.olLink())
                        .accessibilityIdentifier("dateSheet.clearDeadline")
                }
                Spacer(minLength: 0)
                // The day already chosen, which a tap wouldn't change.
                Button("Set") { press("deadline") { apply(.deadline(calendar.startOfDay(for: deadlineDay))) } }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(OL.onAccent)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .background(OL.accent, in: Capsule(style: .continuous))
                    .buttonStyle(OLPressStyle())
                    .accessibilityLabel("Set deadline")
                    .accessibilityIdentifier("dateSheet.setDeadline")
            }
        }
    }

    // MARK: Typing

    /// What the box read, to set with a tap or Return, cross-fading as the
    /// words change; or how to say it, while it reads nothing.
    @ViewBuilder private func understood(_ parsed: TaskWhen?) -> some View {
        if let parsed {
            Button { press("typed") { apply(.when(parsed, keepsTime: false)) } } label: {
                HStack {
                    Text(parsed.description(now: now, calendar: calendar))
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
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel("Set to \(parsed.description(now: now, calendar: calendar))")
            .accessibilityIdentifier("dateSheet.understood")
            .animation(style.fading(OLStyle.press), value: parsed)
        } else {
            Text(typed.isEmpty ? "“fri 3pm”, “next week”, “tonight”, “someday”" : "Not a day yet: try “fri 3pm” or “14 dec”")
                .font(.footnote)
                .foregroundStyle(OL.muted)
                .padding(.horizontal, 18)
                .frame(minHeight: 44, alignment: .leading)
                .contentTransition(.opacity)
        }
    }

    private func field(_ parsed: TaskWhen?) -> some View {
        HStack(spacing: 6) {
            TextField("Type a date or time", text: $typed,
                      prompt: Text("Type a date or time").foregroundStyle(OL.muted))
                .font(.callout)
                .foregroundStyle(OL.ink)
                .focused($typing)
                .submitLabel(.done)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit {
                    if let parsed { press("typed") { apply(.when(parsed, keepsTime: false)) } }
                }
                .accessibilityIdentifier("dateSheet.field")
            if let repeatTask {
                DateSheetRepeatMenu(task: repeatTask, now: now, calendar: calendar)
                DateSheetReminderMenu(task: repeatTask, now: now, calendar: calendar)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .background(OL.sunken, in: Capsule(style: .continuous))
        .contentShape(Capsule(style: .continuous))
        .onTapGesture { typing = true }
    }

    /// Lights what was pressed and closes through `action` a beat later, so
    /// the tick is seen.
    private func press(_ key: String, then action: @escaping () -> Void) {
        guard pressed == nil else { return }
        // Return may end the typing before its submit arrives: a typed day
        // keeps the typed layout either way.
        heldCompact = typing || key == "typed"
        withAnimation(style.fading(OLStyle.press)) { pressed = key }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(style.reduceMotion ? 60 : 140))
            action()
        }
    }
}

/// The repeat button: the task's repeat, from the common ones, until the
/// repeat sheet.
private struct DateSheetRepeatMenu: View {
    let task: Block
    let now: Date
    let calendar: Calendar
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let day = task.dueDate ?? now
        let weekday = calendar.component(.weekday, from: day)
        let rule = task.recurrence
        Menu {
            Picker("Repeat", selection: Binding(get: { Self.choice(rule) }, set: { choice in
                env.actions.setRecurrence(Self.rule(choice, weekday: weekday), for: task)
            })) {
                Text("Never").tag(Choice.never)
                Text("Every day").tag(Choice.daily)
                Text("Weekdays").tag(Choice.weekdays)
                Text("Every \(Recurrence.weekdayName(weekday))").tag(Choice.weekly)
                Text("Every month on the \(calendar.component(.day, from: day).formatted(.number))").tag(Choice.monthly)
                Text("Every year").tag(Choice.yearly)
                if Self.choice(rule) == .other, let rule { Text(rule.displayText).tag(Choice.other) }
            }
        } label: {
            Image(systemName: "repeat")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(rule == nil ? OL.lineStrong : OL.ink)
                .frame(width: 40, height: 40)
                .contentShape(.circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Repeat")
        .accessibilityValue(rule?.displayText ?? "Never")
        .accessibilityIdentifier("dateSheet.repeat")
    }

    enum Choice: Hashable { case never, daily, weekdays, weekly, monthly, yearly, other }

    static func choice(_ rule: Recurrence?) -> Choice {
        guard let rule else { return .never }
        guard rule.interval == 1 else { return .other }
        switch rule.frequency {
        case .daily: return .daily
        case .weekly:
            if rule.weekdays == [2, 3, 4, 5, 6] { return .weekdays }
            return rule.weekdays.count <= 1 ? .weekly : .other
        case .monthly: return .monthly
        case .yearly: return .yearly
        }
    }

    static func rule(_ choice: Choice, weekday: Int) -> Recurrence? {
        switch choice {
        case .never: nil
        case .daily: .daily
        case .weekdays: .weekdaysOnly
        case .weekly: Recurrence(frequency: .weekly, interval: 1, weekdays: [weekday])
        case .monthly: .monthly
        case .yearly: .yearly
        case .other: nil
        }
    }
}

/// The reminder button: none, at the task's time, or a morning's.
private struct DateSheetReminderMenu: View {
    let task: Block
    let now: Date
    let calendar: Calendar
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let reminder = task.reminderAt
        Menu {
            Button("None", systemImage: reminder == nil ? "checkmark" : "") { env.actions.setReminder(nil, for: task) }
            ForEach(options, id: \.title) { option in
                Button(option.title, systemImage: reminder == option.date ? "checkmark" : "") {
                    env.actions.setReminder(option.date, for: task)
                }
            }
        } label: {
            Image(systemName: reminder == nil ? "bell" : "bell.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(reminder == nil ? OL.lineStrong : OL.ink)
                .frame(width: 40, height: 40)
                .contentShape(.circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Reminder")
        .accessibilityValue(reminder.map { CompactText.captureWhen($0, includesTime: true, now: now, calendar: calendar) } ?? "None")
        .accessibilityIdentifier("dateSheet.reminder")
    }

    /// At the task's time, 15 minutes before it, its day at 09:00, the day
    /// before at 09:00, or with no day, tomorrow at 09:00; only times to come.
    private var options: [(title: String, date: Date)] {
        var options: [(String, Date)] = []
        let day = calendar.startOfDay(for: task.dueDate ?? calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        func morning(_ offset: Int) -> Date? {
            calendar.date(byAdding: .day, value: offset, to: day)
                .flatMap { calendar.date(bySettingHour: 9, minute: 0, second: 0, of: $0) }
        }
        if task.includesTime, let due = task.dueDate {
            options.append(("At \(TaskWhen.clock(due, calendar: calendar))", due))
            options.append(("15 minutes before", due.addingTimeInterval(-15 * 60)))
        }
        if let morning = morning(0) {
            options.append((task.dueDate == nil ? "Tomorrow at 09:00" : "That day at 09:00", morning))
        }
        if task.dueDate != nil, let before = morning(-1) { options.append(("The day before at 09:00", before)) }
        return options.filter { $0.1 > now }.map { (title: $0.0, date: $0.1) }
    }
}
