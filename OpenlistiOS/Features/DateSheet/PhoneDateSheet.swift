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
    /// What to do once the sheet has gone, run by whoever presented it (the
    /// morning walk, from its sheet's dismissal, after it has walked on);
    /// nil runs the sheet's own as it disappears.
    var followUp: DateSheetFollowUp?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.olStyle) private var style
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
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
                    // Another task swapped in (the morning walk's next
                    // step), or the sheet asked for again on its deadline:
                    // its own panel, the Deadline row and the box as they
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
    /// The sheet has gone.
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
    @State private var height: CGFloat = 560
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
    /// Opens with the Deadline row on, as a task page's deadline asks.
    var startsOnDeadline = false
    /// Capture replaces its field with this panel. Its way back shares the
    /// title row so the hit target never covers the first line of the title.
    var backToTask: (() -> Void)?
    let apply: (Change) -> Void

    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var typed = ""
    @FocusState private var typing: Bool
    /// The layout when something was pressed, the typed one or the days,
    /// held while the sheet closes: the keyboard going mustn't spread the
    /// days back out under a sheet on its way down.
    @State private var heldCompact: Bool?
    /// The Deadline row on (`OneClickDate`'s Deadline mode), once it's been
    /// tapped; until then, as the sheet opened. While it's on, the tiles,
    /// the two weeks and a typed day pick the deadline.
    @State private var showsDeadline: Bool?
    /// The tile or day just pressed, drawn in ink as the sheet closes.
    @State private var pressed: String?
    /// A press's beat before it acts, cancelled if the sheet goes first.
    @State private var dwell = PressDwell()

    private var picksDeadline: Bool { showsDeadline ?? startsOnDeadline }

    /// Whether a tile or day keyed `key` is drawn in ink: the one just
    /// pressed, or else the chosen one. × pressed leaves the choice lit:
    /// it takes the deadline off, not the day.
    private func lights(_ key: String, chosen: Bool) -> Bool {
        guard let pressed, pressed != Self.clearKey else { return chosen }
        return pressed == key
    }

    private static let clearKey = "clearDeadline"

    /// Typing's layout: the box and what it read over the keyboard, the
    /// days put away.
    private var compact: Bool { heldCompact ?? typing }

    /// A busy day's dots (`#B4B6BB`), a step under the open ring's grey.
    static let busyDot = OLColorPair(light: 0xB4B6BB, dark: 0x56585E, increasedLight: 0x8E9096, increasedDark: 0x7A7D84)

    var body: some View {
        main
        .padding(.horizontal, 24)
        .padding(.top, backToTask == nil ? 28 : 18)
        // The sheet adds the home indicator's room under this.
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The Deadline row on or off changes the sheet in place: snappy.
        .animation(style.fading(OLStyle.snappy), value: picksDeadline)
        .animation(style.fading(OLStyle.smooth), value: compact)
        .olHaptic(.selection, trigger: picksDeadline)
        .olHaptic(.selection, trigger: pressed) { _, new in new != nil }
        // Gone mid-beat (a swipe down, a link): the press doesn't act.
        .onDisappear { dwell.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Change date")
        .accessibilityIdentifier("dateSheet")
    }

    // MARK: The main page

    private var main: some View {
        let parsed = typed.trimmingCharacters(in: .whitespaces).isEmpty ? nil
            : DateParser.parseWhen(typed, reference: now, calendar: calendar)
        return VStack(alignment: .leading, spacing: 24) {
            // At the accessibility sizes, typing, the title steps aside
            // too, so the box stays over the keyboard.
            let showsTitle = !(compact && dynamicTypeSize.isAccessibilitySize)
            if let backToTask {
                HStack(alignment: .top, spacing: 4) {
                    Button(action: backToTask) {
                        Image(systemName: "chevron.backward")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OL.mutedStrong)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .olShapeButton(.circle, inset: 2)
                    .accessibilityLabel("Back to the task")
                    .accessibilityIdentifier("capture.backToTask")
                    if showsTitle { header }
                }
                .padding(.leading, -12)
            } else if showsTitle {
                header
            }
            // Typing, the keyboard takes the days' room: the box and what
            // it understood stay over it.
            if !compact {
                tiles
                grid
            }
            VStack(alignment: .leading, spacing: 10) {
                // Typing a deadline, its row stays, on, over the box.
                if !compact || picksDeadline { deadlineRow }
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
        // While the Deadline row is on: the deadline's day, and only a day
        // can be one, so Tonight and Someday step back.
        let deadlines = picksDeadline
        let offset = deadlines ? deadline.map { TaskWhen.dayOffset(from: now, to: $0, calendar: calendar) }
            : when?.dayOffset(now: now, calendar: calendar)
        let evening = !deadlines && when?.isEvening == true
        let short = { (day: Date) in TaskWhen.shortDay(day, offset: 2, now: now, calendar: calendar) }
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            tile("Today", short(today), on: offset == 0 && !evening) {
                apply(deadlines ? .deadline(today) : .when(.today(now: now, calendar: calendar), keepsTime: true))
            }
            tile("Tonight", "After \(Tonight.hour):00", on: offset == 0 && evening, disabled: deadlines) {
                apply(.when(.tonight(now: now, calendar: calendar), keepsTime: false))
            }
            tile("Tomorrow", short(tomorrow), on: offset == 1 && !evening) {
                apply(deadlines ? .deadline(tomorrow) : .when(.tomorrow(now: now, calendar: calendar), keepsTime: true))
            }
            tile("Someday", "No rush", on: !deadlines && when?.isSomeday == true, disabled: deadlines) {
                apply(.when(.someday, keepsTime: false))
            }
        }
    }

    /// A quick day: 60 pt on a well, or in ink when it's the task's; faint
    /// and still when the Deadline row has it step back.
    private func tile(_ name: String, _ sub: String, on: Bool, disabled: Bool = false,
                      action: @escaping @MainActor () -> Void) -> some View {
        let lit = lights(name, chosen: on)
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
            .contentShape([.interaction, .hoverEffect], RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        // Stepped back, `OLPressStyle` draws it faint.
        .buttonStyle(OLPressStyle())
        .disabled(disabled)
        .accessibilityLabel("\(name), \(sub)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("dateSheet.\(name.lowercased())")
    }

    // MARK: Two weeks

    @ScaledMetric(relativeTo: .caption) private var dayWidth: CGFloat = 44

    private var grid: some View {
        let today = calendar.startOfDay(for: now)
        let days = (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let chosen: Int? = {
            if picksDeadline { return deadline.map { TaskWhen.dayOffset(from: now, to: $0, calendar: calendar) } }
            guard let when, let offset = when.dayOffset(now: now, calendar: calendar) else { return nil }
            return offset == 0 && when.isEvening ? nil : offset
        }()
        let large = dynamicTypeSize.isAccessibilitySize
        let columns = large ? [GridItem(.adaptive(minimum: max(44, dayWidth)), spacing: 8)]
            : Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 7)
        return VStack(spacing: 0) {
            if !large {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(days.prefix(7), id: \.self) { day in
                        Text(day.formatted(Date.FormatStyle(calendar: calendar).weekday(.narrow)))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(OL.muted)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.bottom, 6)
            }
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
        let lit = lights(key, chosen: on)
        let dots = BusyDays.dots(for: count)
        let large = dynamicTypeSize.isAccessibilitySize
        let name = day.formatted(Date.FormatStyle(calendar: calendar).weekday(.wide).day().month(.wide))
        return Button {
            // The deadline's day while its row is on; a tap on the chosen
            // day picks it again.
            press(key) {
                apply(picksDeadline ? .deadline(calendar.startOfDay(for: day)) : .when(.day(day, calendar: calendar), keepsTime: true))
            }
        } label: {
            VStack(spacing: 4) {
                if large {
                    Text(day.formatted(Date.FormatStyle(calendar: calendar).weekday(.abbreviated)))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(lit ? OL.onAccent : OL.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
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
            .padding(.vertical, large ? 10 : 0)
            .frame(maxWidth: large ? .infinity : 52, minHeight: 52)
            .background { if lit { Capsule(style: .continuous).fill(OL.accent) } }
            .contentShape(.hoverEffect, Capsule(style: .continuous))
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(count > 0 ? "\(name), \(count) scheduled" : name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("dateSheet.day.\(offset)")
    }

    // MARK: Deadline

    /// The Deadline row (`OneClickDate`): tapped, it's on, outlined in ink
    /// with "Pick a day", and the tiles, the two weeks and a typed day pick
    /// the deadline; tapped again, it's off. Off, it shows the deadline, in
    /// red, with × to take it off, or "None". At the
    /// accessibility sizes its words stack, in a rounded rectangle.
    private var deadlineRow: some View {
        let picking = picksDeadline
        let value = picking ? "Pick a day" : deadline.map { TaskDeadline.label($0, now: now, calendar: calendar) } ?? "None"
        let large = dynamicTypeSize.isAccessibilitySize
        let valueText = Text(value)
            .foregroundStyle(!picking && deadline != nil ? OL.danger : OL.muted)
            .contentTransition(.opacity)
        return HStack(spacing: 4) {
            Button {
                showsDeadline = !picking
            } label: {
                HStack(alignment: large ? .firstTextBaseline : .center, spacing: 12) {
                    if large {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Deadline").foregroundStyle(OL.ink)
                            valueText
                        }
                        Spacer(minLength: 0)
                    } else {
                        Text("Deadline").foregroundStyle(OL.ink)
                        Spacer(minLength: 8)
                        valueText
                    }
                    if !picking, deadline == nil {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(OL.muted)
                    }
                }
                .padding(.vertical, large ? 12 : 0)
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel("Deadline, \(value)")
            .accessibilityHint(picking ? "Back to the day it’s planned for" : "Picks the day it’s due by")
            .accessibilityAddTraits(picking ? .isSelected : [])
            .accessibilityIdentifier("dateSheet.deadline")
            if !picking, deadline != nil {
                Button {
                    press(Self.clearKey) { apply(.deadline(nil)) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(OL.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                        .contentShape(.hoverEffect, .circle)
                }
                .buttonStyle(OLPressStyle())
                .padding(.trailing, -10)
                .accessibilityLabel("Clear the deadline")
                .accessibilityIdentifier("dateSheet.clearDeadline")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .overlay {
            let edge = picking ? OL.ink : OL.Tint.wellStrong.color
            let width: CGFloat = picking ? 1.5 : 1
            Group {
                if large {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(edge, lineWidth: width)
                } else {
                    Capsule(style: .continuous).strokeBorder(edge, lineWidth: width)
                }
            }
            .allowsHitTesting(false)
        }
    }

    /// What a typed `parsed` sets while the Deadline row is on: its day, or
    /// ("none") no deadline. A deadline is a whole day, so a time ("fri
    /// 3pm", a bare "3pm"), an evening ("tonight") or Someday isn't one,
    /// and the box says so rather than dropping what was typed.
    func deadlineChange(_ parsed: TaskWhen) -> Change? {
        if parsed == .unscheduled { return .deadline(nil) }
        guard let day = parsed.date, !parsed.includesTime, !parsed.isEvening else { return nil }
        return .deadline(calendar.startOfDay(for: day))
    }

    /// What a typed `parsed` sets: the planned day, or the deadline while its
    /// row is on.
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
        case (false, false): "Not a day yet: try “fri 3pm” or “14 dec”"
        case (true, true): "“fri”, “next week”, “14 dec”, “none”"
        case (true, false): parsed == nil ? "Not a day yet: try “fri” or “14 dec”"
            : "A deadline is a whole day: try “fri” or “14 dec”"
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
            if let repeatTask {
                DateSheetRepeatMenu(task: repeatTask, when: when, now: now, calendar: calendar)
                DateSheetReminderMenu(task: repeatTask, when: when, now: now, calendar: calendar)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .background(OL.sunken, in: Capsule(style: .continuous))
        .contentShape(Capsule(style: .continuous))
        .onTapGesture { typing = true }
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
                .foregroundStyle(rule == nil ? OL.muted : OL.ink)
                .frame(width: 44, height: 44)
                .contentShape([.interaction, .hoverEffect], .circle)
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
    /// The day the sheet shows, which the reminders are offered around.
    let when: TaskWhen?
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
                .foregroundStyle(reminder == nil ? OL.muted : OL.ink)
                .frame(width: 44, height: 44)
                .contentShape([.interaction, .hoverEffect], .circle)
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
        let due = when?.date
        let day = calendar.startOfDay(for: due ?? calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        func morning(_ offset: Int) -> Date? {
            calendar.date(byAdding: .day, value: offset, to: day)
                .flatMap { calendar.date(bySettingHour: MorningNotice.hour, minute: 0, second: 0, of: $0) }
        }
        if when?.includesTime == true, let due {
            options.append(("At \(TaskWhen.clock(due, calendar: calendar))", due))
            options.append(("15 minutes before", due.addingTimeInterval(-15 * 60)))
        }
        if let morning = morning(0) {
            options.append((due == nil ? "Tomorrow at 09:00" : "That day at 09:00", morning))
        }
        if due != nil, let before = morning(-1) { options.append(("The day before at 09:00", before)) }
        return options.filter { $0.1 > now }.map { (title: $0.0, date: $0.1) }
    }
}
