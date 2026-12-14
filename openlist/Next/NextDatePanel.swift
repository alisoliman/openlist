//
//  NextDatePanel.swift
//  openlist
//
//  The 2030 date panel (artboards Main and OneClickDate): a task's date
//  chip, or D on the focused row, opens a small panel anchored to it. Type
//  ("fri 3pm") and it shows what it understood; or one click on Today,
//  Tonight, Tomorrow, Someday or a day of the next two weeks sets it and
//  closes, and the toast offers Undo. 1–7 pick the next days, ⌫ clears and
//  Esc closes.
//

import SwiftUI

/// The date panel, open.
struct NXDatePanelRequest: Equatable {
    /// The tasks it moves: the row's, or every selected row's.
    var ids: [UUID]
    /// What it hangs from (`NXDatePanelAnchor`), which reports its frame.
    var anchor: String
    /// Opened by D: 1–7 pick days and a letter starts typing, until the
    /// type box is clicked. Opened by a click, the type box has the keyboard.
    var byKey: Bool
    /// A row anchors its top, as the design's panel overlaps the row's foot;
    /// a chip anchors below itself.
    var hangsFromRow: Bool
    /// Its Deadline row is on: a day tapped or typed sets the deadline, not
    /// when the task is planned.
    var picksDeadline = false
    /// For the new-task row's task, not yet added (`ids` is empty): what's
    /// picked goes into its draft.
    var forNewTask = false
}

/// The names anchors report their frames under.
enum NXDatePanelAnchor {
    static func row(_ id: UUID) -> String { "row:\(id)" }
    static func chip(_ id: UUID) -> String { "chip:\(id)" }
    /// The select bar's Date, which the panel rises from, centred over it.
    static let selectBar = "select-bar"
}

/// A character typed while the panel's type box didn't have the keyboard.
struct NXDatePanelSeed: Equatable {
    let id = UUID()
    let text: String
}

extension Workbench {
    /// Opens the date panel on `ids`, hanging from `anchor`.
    /// `deadline` opens it with its Deadline row on, as Task ▸ Deadline… asks.
    func openDatePanel(_ ids: [UUID], anchor: String, byKey: Bool = false, hangsFromRow: Bool = true, deadline: Bool = false) {
        // A done task has no date to change, and no deadline.
        let ids = tasks(ids).filter(Self.isSchedulable).map(\.id)
        guard !ids.isEmpty else { return }
        NXDocumentEditing.end()
        datePanelAnchor = nil
        datePanelSeed = nil
        datePanelHighlight = nil
        // It grows from its anchor once that has reported where it is.
        datePanel = NXDatePanelRequest(ids: ids, anchor: anchor, byKey: byKey, hangsFromRow: hangsFromRow, picksDeadline: deadline)
    }

    /// The select bar's Date: the panel on the selected rows, rising from
    /// the bar, centred over the button.
    func openSelectBarDatePanel(_ ids: [UUID]) {
        openDatePanel(ids, anchor: NXDatePanelAnchor.selectBar, hangsFromRow: false)
    }

    /// Closes it, shrinking back into what opened it.
    func closeDatePanel() {
        guard datePanel != nil else { return }
        withAnimation(NXMotion.panel(style)) { datePanel = nil }
        datePanelSeed = nil
        datePanelHighlight = nil
    }

    /// The arrows: the highlight slides a day (←→) or a week (↑↓), from the
    /// day it's on, or at first from the task's day or today: → from Today
    /// lands on Tomorrow.
    func moveDatePanelHighlight(by step: Int) {
        guard let request = datePanel else { return }
        // From the day the panel is choosing: the deadline while its row is on.
        let current = datePanelCurrent(request)
        let day = request.picksDeadline ? current.deadline : current.when.date
        let start = datePanelHighlight ?? day.map { NXFormat.dayOffset($0) }.flatMap { (0...13).contains($0) ? $0 : nil } ?? 0
        let next = min(13, max(0, start + step))
        withAnimation(NXMotion.state(style)) { datePanelHighlight = next }
    }

    /// What the panel's tasks are planned for and due by: its first task's,
    /// or for the new-task row's task, what its draft says.
    func datePanelCurrent(_ request: NXDatePanelRequest) -> (when: TaskWhen, deadline: Date?) {
        if request.forNewTask {
            let draft = newTaskDraft
            let snapshot = draft.snapshot(draft.captureParse())
            return (TaskWhen(date: snapshot.date, includesTime: snapshot.includesTime, isEvening: snapshot.isEvening,
                             isSomeday: snapshot.isSomeday), draft.deadline)
        }
        let task = request.ids.first.flatMap { store.block(id: $0) }
        return (task?.when ?? .unscheduled, task?.deadline)
    }

    /// Return with nothing typed: the highlighted day.
    func applyDatePanelHighlight() {
        guard let day = datePanelHighlight else { return }
        applyDatePanel(.day(NXFormat.day(offset: day)), keepsTime: true)
    }

    /// Moves the panel's tasks, or sets their deadline while its Deadline
    /// row is on, and closes it, the toast saying where to. A day tapped or
    /// picked keeps each timed task's time (`keepsTime`); a typed one is
    /// exactly what was typed.
    func applyDatePanel(_ when: TaskWhen, keepsTime: Bool = false) {
        guard let request = datePanel else { return }
        // A deadline is a day: Someday or no date sets none, and the panel stays.
        if request.picksDeadline, when.date == nil { return }
        closeDatePanel()
        if request.forNewTask {
            applyNewTaskDate(when, deadline: request.picksDeadline)
            return
        }
        // On the next turn, apart from the panel's closing transaction, so
        // the toast's own animated arrival isn't folded into it and lost.
        DispatchQueue.main.async { [weak self] in
            if request.picksDeadline {
                guard let day = when.date else { return }
                self?.setDeadline(request.ids, to: day)
            } else {
                self?.setWhen(request.ids, to: when, keepsTime: keepsTime)
            }
        }
    }

    /// ⌫: no date, or no deadline while the Deadline row is on.
    func clearDatePanel() {
        guard let request = datePanel else { return }
        if request.forNewTask, request.picksDeadline {
            closeDatePanel()
            newTaskDraft.deadline = nil
            newTaskDraft.focusRequest += 1
        } else if request.picksDeadline {
            closeDatePanel()
            DispatchQueue.main.async { [weak self] in self?.setDeadline(request.ids, to: nil) }
        } else {
            applyDatePanel(.unscheduled)
        }
    }

    /// The Deadline row's ×: no deadline, and the panel closes.
    func applyDeadlineClear() {
        guard datePanel != nil else { return }
        datePanel?.picksDeadline = true
        clearDatePanel()
    }

    /// The Deadline row: the days pick the deadline until it's tapped again.
    func toggleDatePanelDeadline() {
        guard datePanel != nil else { return }
        withAnimation(NXMotion.state(style)) {
            datePanel?.picksDeadline.toggle()
            datePanelHighlight = nil
        }
    }

    /// 1–7: the next seven days, from today, as the grid's first row. The
    /// highlight slides there, then the day is set.
    func pickDatePanelDay(_ number: Int) {
        guard (1...7).contains(number), let request = datePanel else { return }
        withAnimation(NXMotion.state(style)) { datePanelHighlight = number - 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + (style.slides ? 0.18 : 0.05)) { [weak self] in
            guard let self, self.datePanel == request else { return }
            self.applyDatePanel(.day(NXFormat.day(offset: number - 1)), keepsTime: true)
        }
    }
}

/// The panel, laid over the main pane where its anchor is. It grows from
/// its anchor on a spring once the anchor has said where it is, and shrinks
/// back into it as it closes. A click anywhere else in the pane closes it,
/// as a popover's does.
struct NXDatePanelLayer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// The task whose own window this layer is in, which shows only the
    /// panels that window's chips open; nil for the main window's, which
    /// shows only its own.
    var taskWindowID: UUID?
    @State private var panelHeight: CGFloat = 372
    /// No anchor reported in time: the panel opens centred instead.
    @State private var anchorless = false

    var body: some View {
        let workbench = env.workbench
        let request = workbench.datePanel.flatMap { NXDatePanelAnchor.shows($0.anchor, inTaskWindowOf: taskWindowID) ? $0 : nil }
        GeometryReader { geo in
            let pane = geo.frame(in: .global)
            let shown = request != nil && (workbench.datePanelAnchor != nil || anchorless)
            ZStack(alignment: .topLeading) {
                if request != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { workbench.closeDatePanel() }
                        .accessibilityHidden(true)
                }
                if shown, let request {
                    let place = placement(of: workbench.datePanelAnchor, in: pane, request: request)
                    // The transition scales the panel's frame before its
                    // offset, so its anchor is the chip's point in that frame.
                    let origin = CGPoint(x: place.offset.width + place.growth.x * NXDatePanel.width,
                                         y: place.offset.height + place.growth.y * panelHeight)
                    let anchor = UnitPoint(x: origin.x / NXDatePanel.width, y: origin.y / max(1, panelHeight))
                    NXDatePanel(request: request)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { panelHeight = $0 }
                        .offset(place.offset)
                        .transition(NXMotion.transition(.scale(scale: NXMotion.panelGrowth, anchor: anchor)
                                                            .combined(with: .opacity), style))
                }
            }
            .animation(NXMotion.panel(style), value: shown)
        }
        .task(id: request?.anchor) {
            anchorless = false
            guard request != nil else { return }
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled, workbench.datePanelAnchor == nil { anchorless = true }
        }
    }

    /// Right-aligned to the anchor, below it (over a row's foot, as the
    /// design's), or above it where the pane has no room below; and the
    /// point of the panel nearest the chip, which it grows from.
    private func placement(of anchor: CGRect?, in pane: CGRect, request: NXDatePanelRequest)
        -> (offset: CGSize, growth: UnitPoint) {
        let width = NXDatePanel.width, margin: CGFloat = 12
        guard let anchor else {
            return (CGSize(width: max(margin, (pane.width - width) / 2), height: 90), .top)
        }
        let local = anchor.offsetBy(dx: -pane.minX, dy: -pane.minY)
        // A row's panel ends where the row does; a details chip's starts
        // where the chip does, into the card it's in.
        let fromStart = NXDatePanelAnchor.isInDetails(request.anchor)
        let centred = request.anchor == NXDatePanelAnchor.selectBar
        let x = min(max(margin, centred ? local.midX - width / 2 : fromStart ? local.minX : local.maxX - width),
                    pane.width - width - margin)
        // Over a row's last 6pt, as the design's, or 6pt clear of a chip.
        let below = request.hangsFromRow ? local.maxY - 6 : local.maxY + 6
        let above = request.hangsFromRow ? local.minY - panelHeight + 6 : local.minY - panelHeight - 6
        let fitsBelow = below + panelHeight <= pane.height - margin || above < margin
        let y = max(margin, fitsBelow ? below : above)
        // The chip sits at the row's trailing end, its middle about 60pt in.
        let chipX = request.hangsFromRow ? local.maxX - 60 : local.midX
        let growth = UnitPoint(x: min(1, max(0, (chipX - x) / width)), y: fitsBelow ? 0 : 1)
        return (CGSize(width: x, height: y), growth)
    }
}

/// The panel itself: 348pt of near-opaque white, radius 20.
private struct NXDatePanel: View {
    static let width: CGFloat = 348
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let request: NXDatePanelRequest
    @State private var typed = ""
    @FocusState private var fieldFocused: Bool
    /// A key seeded the type box, whose caret goes after it once it has the keyboard.
    @State private var caretAfterSeed = false
    /// The window the panel is in, whose field editor is the type box's.
    @State private var window = NXWindowBox()
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var repeatOpen = false
    @State private var reminderOpen = false
    @Namespace private var highlight

    var body: some View {
        let now = Date.now
        let task = request.ids.first.flatMap { env.store.block(id: $0) }
        let parsed = DateParser.parseWhen(typed, reference: now)
        VStack(alignment: .leading, spacing: 10) {
            field
            // While the Deadline row is on, only a day can be one, or none.
            if let parsed, !request.picksDeadline || parsed.hasDay || parsed == .unscheduled {
                // The understood line cross-fades as you type.
                preview(parsed, now: now).padding(.top, -4)
                    .transition(.opacity)
            }
            let current = env.workbench.datePanelCurrent(request)
            tiles(when: current.when, deadline: current.deadline, now: now)
            grid(when: current.when, deadline: current.deadline, now: now)
            deadline(now: now)
            footer(task: task)
        }
        .padding(12)
        .frame(width: Self.width)
        .animation(NXMotion.fade, value: parsed.map { $0.description(now: now) })
        .background { background }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Change date")
        .accessibilityAddTraits(.isModal)
        .onAppear { if !request.byKey { DispatchQueue.main.async { fieldFocused = true } } }
        .onChange(of: env.workbench.datePanelSeed) { _, seed in
            guard let seed else { return }
            typed += seed.text
            // Focusing the box selects what's in it, and the next key would
            // type over the seed: the caret goes after it once the box has
            // the keyboard. (A selection binding would put the box's own step
            // on the window's undo stack, ahead of the toast's.)
            if fieldFocused {
                // Its field editor takes the new text on the next turn.
                if !placeCaret() { DispatchQueue.main.async { placeCaret() } }
            } else {
                caretAfterSeed = true
            }
            fieldFocused = true
        }
        .onChange(of: fieldFocused) { _, focused in
            guard focused, caretAfterSeed else { return }
            caretAfterSeed = false
            // Now, or once the field editor has taken over on the next turn.
            if !placeCaret() { DispatchQueue.main.async { placeCaret() } }
        }
        .background { NXWindowReader(box: window) }
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return ZStack {
            shape.fill(.regularMaterial)
            shape.fill(NX.panel)
            shape.strokeBorder(NX.panelRim, lineWidth: 1)
        }
        .compositingGroup()
        .shadow(color: NX.edgeShadow, radius: 1, y: 1)
        .shadow(color: NX.panelShadow, radius: 30, y: 24)
    }

    // MARK: Type box

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil")
                .font(.system(size: NXGlyph.chip, weight: .medium))
                .foregroundStyle(NX.textSecondary)
                .frame(width: 15)
                .accessibilityHidden(true)
            TextField("fri 3pm, next week, tonight…", text: $typed)
                .textFieldStyle(.plain)
                .font(.system(size: NXType.subhead))
                .foregroundStyle(NX.ink)
                .focused($fieldFocused)
                .onSubmit(applyTyped)
                .accessibilityLabel("Type a date or time")
        }
        .frame(height: 40)
        .padding(.horizontal, 12)
        .background(NX.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { fieldFocused = true }
    }

    private func preview(_ when: TaskWhen, now: Date) -> some View {
        Button(action: applyTyped) {
            HStack {
                Text(request.picksDeadline ? (when.date.map { TaskDeadline.label($0, now: now) } ?? "No deadline")
                                           : when.description(now: now))
                    .font(.system(size: NXType.body, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Spacer(minLength: 8)
                Text("↵").font(.system(size: NXType.callout)).opacity(0.8)
            }
            .foregroundStyle(NX.ink)
            .frame(height: 32)
            .padding(.horizontal, 12)
            .background(NX.ink(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressable(.dim))
        .help("Set (↩)")
        .accessibilityLabel(request.picksDeadline
                            ? when.date.map { "Set the deadline: \(TaskDeadline.label($0, now: now))" } ?? "No deadline"
                            : "Set to \(when.description(now: now))")
    }

    /// The caret after the type box's text: the panel's window's field
    /// editor, while it holds what's typed, so no other field's moves.
    @discardableResult
    private func placeCaret() -> Bool {
        guard let editor = window.window?.firstResponder as? NSTextView, editor.isFieldEditor, editor.string == typed
        else { return false }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        return true
    }

    private func applyTyped() {
        guard let when = DateParser.parseWhen(typed, reference: .now) else { return }
        if request.picksDeadline {
            // "none" or "clear" takes the deadline off, as ⌫ does.
            if when == .unscheduled { return env.workbench.clearDatePanel() }
            guard when.hasDay else { return }
        }
        env.workbench.applyDatePanel(when)
    }

    // MARK: Quick days

    private func tiles(when: TaskWhen, deadline: Date?, now: Date) -> some View {
        let today = NXFormat.day(offset: 0, now: now), tomorrow = NXFormat.day(offset: 1, now: now)
        // What the tiles show as chosen: the task's when, or its deadline's day
        // while the Deadline row is on.
        let deadlines = request.picksDeadline
        let offset = deadlines ? deadline.map { NXFormat.dayOffset($0, now: now) } : when.dayOffset(now: now)
        let evening = !deadlines && when.isEvening
        let short = { (day: Date) in TaskWhen.shortDay(day, offset: 2, now: now, calendar: .current) }
        return HStack(spacing: 6) {
            tile("Today", short(today), on: offset == 0 && !evening) {
                env.workbench.applyDatePanel(.today(now: now), keepsTime: true)
            }
            tile("Tonight", "After \(Tonight.hour):00", on: offset == 0 && evening, disabled: deadlines) {
                env.workbench.applyDatePanel(.tonight(now: now))
            }
            tile("Tomorrow", short(tomorrow), on: offset == 1 && !evening) {
                env.workbench.applyDatePanel(.tomorrow(now: now), keepsTime: true)
            }
            tile("Someday", "No rush", on: !deadlines && when.isSomeday, disabled: deadlines) {
                env.workbench.applyDatePanel(.someday)
            }
        }
    }

    private func tile(_ name: String, _ sub: String, on: Bool, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(name).font(.system(size: NXType.callout, weight: .semibold)).lineLimit(1)
                Text(sub).font(.system(size: NXType.micro)).opacity(0.65).lineLimit(1)
            }
            .foregroundStyle(on ? NX.onPrimary : NX.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(on ? NX.ink : NX.well, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressable(on ? .lift : .dim))
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel("\(name), \(sub)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Two weeks

    private func grid(when: TaskWhen, deadline: Date?, now: Date) -> some View {
        let days = (0..<14).map { NXFormat.day(offset: $0, now: now) }
        let end = NXFormat.day(offset: 14, now: now)
        // The store's busy days: open tasks planned for each, and its meetings.
        let events = meetings.busyTimes(in: DateInterval(start: days[0], end: end), from: env.calendar.externalCalendars)
            .filter { !$0.isAllDayHold }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        let busy = env.store.busyCounts(events: events, from: now, days: 14).map(BusyDays.dots(for:))
        let chosen: Int? = {
            if request.picksDeadline { return deadline.map { NXFormat.dayOffset($0, now: now) } }
            guard let offset = when.dayOffset(now: now) else { return nil }
            return offset == 0 && when.isEvening ? nil : offset
        }()
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: 7)
        return VStack(spacing: 0) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    Text(days[index].formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: NXType.caption, weight: .medium))
                        .foregroundStyle(NX.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.bottom, 3)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(0..<14, id: \.self) { offset in
                    dayButton(days[offset], offset: offset, busy: busy[offset], on: chosen == offset)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Next two weeks")
        }
    }

    private func dayButton(_ day: Date, offset: Int, busy: Int, on: Bool) -> some View {
        let highlighted = env.workbench.datePanelHighlight == offset
        return Button { env.workbench.applyDatePanel(.day(day), keepsTime: true) } label: {
            VStack(spacing: 3) {
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: NXType.subhead, weight: on || offset == 0 ? .bold : .medium))
                    .monospacedDigit()
                HStack(spacing: 2) {
                    ForEach(0..<busy, id: \.self) { _ in
                        Circle().fill(on ? NX.onPrimary : NX.busyDot).frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .foregroundStyle(on ? NX.onPrimary : NX.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background(on ? NX.ink : .clear, in: Capsule())
            // The keyboard's day: a well that slides from day to day, or with
            // Reduce Motion fades out of one and into the next in place.
            .background {
                if highlighted {
                    if style.slides {
                        Capsule().fill(NX.ink(0.1)).matchedGeometryEffect(id: "nx.date.highlight", in: highlight)
                    } else {
                        Capsule().fill(NX.ink(0.1)).transition(.opacity)
                    }
                }
            }
            .overlay {
                if highlighted && on { Capsule().strokeBorder(NX.onPrimary.opacity(0.5), lineWidth: 2).padding(2) }
            }
            .contentShape(Capsule())
        }
        // The chosen day, an ink capsule, lifts; the others take a well.
        .buttonStyle(NXPressable(on ? .lift : .well(21)))
        .help(offset < 7 ? "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))) (\(offset + 1))" : "")
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                            + (busy > 0 ? ", \(busy == 3 ? "3 or more" : "\(busy)") \(busy == 1 ? "thing" : "things") on" : ""))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Deadline, repeat and reminder

    /// The deadline, apart from the day you plan to do it: the only red.
    /// Tapped, it's on, in the ink, and the days and typed dates pick the
    /// deadline; tapped again, or with ×, it's off.
    private func deadline(now: Date) -> some View {
        let picking = request.picksDeadline
        let day = env.workbench.datePanelCurrent(request).deadline
        let value = picking ? "Pick a day" : day.map { TaskDeadline.label($0, now: now) } ?? "None"
        return HStack(spacing: 4) {
            Button { env.workbench.toggleDatePanelDeadline() } label: {
                HStack(spacing: 10) {
                    Image(systemName: day == nil ? "flag" : "flag.fill")
                        .font(.system(size: NXGlyph.chip, weight: .medium))
                        .foregroundStyle(NX.deadline)
                        .frame(width: 15)
                    Text("Deadline").foregroundStyle(NX.ink)
                    Spacer()
                    Text(value)
                        .foregroundStyle(picking || day == nil ? NX.textSecondary : NX.deadline)
                        .contentTransition(NXMotion.number(style))
                }
                .font(.system(size: NXType.body))
                .frame(height: 36)
                .padding(.horizontal, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable(.dim))
            .help(picking ? "Pick the deadline's day, or tap to keep planning the task" : "Deadline")
            .accessibilityLabel("Deadline, \(value)")
            .accessibilityAddTraits(picking ? .isSelected : [])
            if day != nil, !picking {
                Button { env.workbench.applyDeadlineClear() } label: {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.chip, weight: .semibold))
                }
                .buttonStyle(NXIconButtonStyle(size: 28, radius: 8))
                .help("Clear the deadline")
                .accessibilityLabel("Clear the deadline")
                .padding(.trailing, 4)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(picking ? NX.ink : NX.ink(0.1), lineWidth: picking ? 1.5 : 1)
                .allowsHitTesting(false)
        }
        .animation(NXMotion.state(style), value: picking)
    }

    private func footer(task: Block?) -> some View {
        HStack(spacing: 2) {
            Button { repeatOpen = true } label: {
                Image(systemName: "repeat").font(.system(size: NXGlyph.row))
            }
            .buttonStyle(NXIconButtonStyle(size: 34))
            // One task's repeat and reminder; several selected have none to show.
            .disabled(request.ids.count != 1)
            .help("Repeat")
            .accessibilityLabel("Repeat")
            .popover(isPresented: $repeatOpen, arrowEdge: .bottom) {
                if let task { TaskSchedulePicker(block: task, initialSection: .repeatRule).environment(env) }
            }
            Button { reminderOpen = true } label: {
                Image(systemName: "bell").font(.system(size: NXGlyph.row))
            }
            .buttonStyle(NXIconButtonStyle(size: 34))
            .disabled(request.ids.count != 1)
            .help("Reminder")
            .accessibilityLabel("Reminder")
            .popover(isPresented: $reminderOpen, arrowEdge: .bottom) {
                if let task { TaskSchedulePicker(block: task, initialSection: .reminder).environment(env) }
            }
            Spacer(minLength: 6)
            Text("Type “3pm” for a time · esc")
                .font(.system(size: NXType.caption))
                .foregroundStyle(NX.textSecondary)
                .padding(.trailing, 6)
        }
        .padding(.top, 6)
        .overlay(alignment: .top) { NXHairline(NX.ink(0.07)) }
        .padding(.horizontal, -4)
        .padding(.bottom, -4)
    }
}

extension NX {
    /// The date panel's shadow, `0 24px 60px rgba(30,30,60,.2)`.
    static let panelShadow = dynamicAlpha(light: (0x1E1E3C, 0.2), dark: (0x000000, 0.6))
}

/// Holds a view's window, weakly, for what its SwiftUI needs of AppKit.
final class NXWindowBox {
    weak var window: NSWindow?
}

/// Reports the window it's drawn in into `box`.
struct NXWindowReader: NSViewRepresentable {
    let box: NXWindowBox

    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.box = box
        return view
    }

    func updateNSView(_ nsView: Reader, context: Context) {
        nsView.box = box
        box.window = nsView.window
    }

    final class Reader: NSView {
        var box: NXWindowBox?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            box?.window = window
        }
    }
}
