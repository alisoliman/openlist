import SwiftUI

/// The two paths are peers: a relative day on the left, any month on the
/// right. Both take one click. A time can be staged with a different day.
struct NXDatePanel: View {
    static let width: CGFloat = 444
    @Environment(AppEnvironment.self) private var env
    let request: NXDatePanelRequest
    let compact: Bool
    let availableHeight: CGFloat
    @State private var typed = ""
    @FocusState private var fieldFocused: Bool
    @State private var caretAfterSeed = false
    @State private var window = NXWindowBox()

    private var workbench: Workbench { env.workbench }
    private var calendar: Calendar { env.settings.calendar }
    private var deadline: Bool { request.picksDeadline }

    var body: some View {
        VStack(spacing: 0) {
            if let section = request.schedule, let id = request.ids.first, let task = env.store.block(id: id) {
                TaskSchedulePicker(block: task, section: section, panelHeight: availableHeight)
            } else {
                dateEditor
            }
        }
        .background { background }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(request.schedule?.rawValue ?? (request.ids.count > 1 ? "Change dates for \(request.ids.count) tasks" : "Change date"))
        .accessibilityAddTraits(.isModal)
        .onAppear { if !request.byKey { fieldFocused = true } }
        .onChange(of: workbench.datePanelSeed, initial: true) { _, seed in
            guard let seed, request.timeDraft == nil, request.schedule == nil else { return }
            typed += seed.text
            if fieldFocused {
                if !placeCaret() { DispatchQueue.main.async { placeCaret() } }
            } else {
                caretAfterSeed = true
            }
            fieldFocused = true
        }
        .onChange(of: fieldFocused) { _, focused in
            guard focused, caretAfterSeed else { return }
            caretAfterSeed = false
            if !placeCaret() { DispatchQueue.main.async { placeCaret() } }
        }
        .background { NXWindowReader(box: window) }
    }

    @ViewBuilder private var dateEditor: some View {
        let now = Date.now
        let current = workbench.datePanelCurrent(request)
        let selected = deadline ? current.deadline : request.timeDraft ?? current.day
        let keyboardDay = workbench.datePanelHighlight.map { NXFormat.day(offset: $0, now: now) }
        let phrase = NXDatePhrase(typed, request: request, now: now, calendar: calendar)
        let previewDay = fieldFocused ? phrase?.when.date : nil
        let highlight = previewDay ?? keyboardDay
        let month = highlight ?? request.month ?? request.timeDraft ?? current.referenceDay(deadline: deadline) ?? now
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                NXSegmented(options: [(false, "When"), (true, "Deadline")], selection: deadline,
                            unselected: NX.textSecondary) { pickDeadline in
                    guard pickDeadline != deadline else { return }
                    typed = ""
                    fieldFocused = false
                    workbench.toggleDatePanelDeadline()
                }
                .fixedSize()
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Date to change")
                if let time = request.timeDraft {
                    Spacer(minLength: 0)
                    timeField(time)
                } else {
                    field(phrase)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 54)
            NXHairline(NX.border)
            HStack(spacing: 0) {
                shortcuts(current, now: now)
                    .padding(compact ? 6 : 8)
                    .frame(width: compact ? 114 : 149)
                Rectangle().fill(NX.border).frame(width: 1)
                TaskDateCalendar(calendar: calendar, now: now, month: month, selection: selected, deadline: deadline ? nil : current.deadline,
                                 highlight: highlight, browse: browse) { day in
                    // Clicking the day a phrase previews accepts the whole
                    // phrase, including its time, just like pressing Return.
                    if let phrase, let previewDay, calendar.isDate(day, inSameDayAs: previewDay) {
                        apply(phrase)
                    } else {
                        workbench.pickDatePanelDate(day)
                    }
                }
                .id(deadline)
                .padding(.horizontal, compact ? 6 : 10)
                .padding(.top, 6)
                .padding(.bottom, 10)
            }
            .fixedSize(horizontal: false, vertical: true)
            NXHairline(NX.border)
            footer(current, phrase: phrase, now: now, highlight: keyboardDay)
                .padding(.horizontal, 10)
                .frame(height: 48)
        }
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return ZStack {
            shape.fill(.regularMaterial)
            shape.fill(NX.panel)
            shape.strokeBorder(NX.panelRim, lineWidth: 1)
        }
        .compositingGroup()
        .shadow(color: NX.edgeShadow, radius: 1, y: 1)
        .shadow(color: NX.panelShadow, radius: 24, y: 18)
    }

    private func browse(_ month: Date) {
        fieldFocused = false
        workbench.browseDatePanel(month)
    }

    // MARK: Relative days

    private func shortcuts(_ current: TaskDateSelection, now: Date) -> some View {
        let today = calendar.startOfDay(for: now)
        let tomorrow = NXFormat.day(offset: 1, now: now)
        let nextWeek = TaskWhen.nextWeekDay(from: now, calendar: calendar)
        let editingTime = request.timeDraft != nil
        let selection = request.timeDraft.map {
            TaskDateSelection(when: .day($0, calendar: calendar), deadline: nil, calendar: calendar)
        } ?? current
        return VStack(spacing: 2) {
            quickDay("Today", "sun.max", today, selection)
            if !deadline && !editingTime {
                let tonight = TaskWhen.tonight(now: now, calendar: calendar)
                shortcut("Tonight", "moon", selected: current.selects(tonight, deadline: false, calendar: calendar)) {
                    workbench.applyDatePanel(tonight)
                }
            }
            quickDay("Tomorrow", "sunrise", tomorrow, selection)
            if let weekend = DateParser.parse("this weekend", reference: now, calendar: calendar).date,
               calendar.startOfDay(for: weekend) > tomorrow {
                quickDay("This Weekend", "sofa", weekend, selection)
            }
            quickDay("Next Week", "calendar.badge.plus", nextWeek, selection)
            if !deadline && !editingTime {
                shortcut("Someday", "infinity", selected: current.when?.isSomeday == true) {
                    workbench.applyDatePanel(.someday)
                }
            }
            Spacer(minLength: 4)
            if let draft = request.timeDraft, let when = current.when, when.includesTime,
               current.day == calendar.startOfDay(for: draft) {
                shortcut("Remove Time", "xmark.circle", quiet: true) {
                    workbench.applyDatePanel(when.withoutTime(calendar: calendar))
                }
            } else if !editingTime && current.canClear(deadline: deadline) {
                shortcut(deadline ? "Clear Deadline" : "Clear Date", "xmark.circle", quiet: true) {
                    workbench.clearDatePanel()
                }
            }
        }
    }

    private func quickDay(_ name: String, _ symbol: String, _ date: Date, _ selection: TaskDateSelection) -> some View {
        let selected = selection.selects(.day(date, calendar: calendar), deadline: deadline, calendar: calendar)
        return shortcut(name, symbol, selected: selected) { workbench.pickDatePanelDate(date) }
            .help(date.formatted(date: .complete, time: .omitted))
            .accessibilityValue(date.formatted(date: .complete, time: .omitted))
    }

    private func shortcut(_ name: String, _ symbol: String, selected: Bool = false, quiet: Bool = false,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if !compact {
                    Image(systemName: symbol)
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(selected ? NX.ink : NX.textSecondary)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                }
                Text(name)
                    .font(.system(size: NXType.body, weight: selected ? .semibold : .regular))
                    .foregroundStyle(quiet ? NX.textSecondary : NX.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 6 : 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 32)
            .background(selected ? NX.well : .clear, in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(NXPressable(.well(9)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Type a day or time

    private func field(_ phrase: NXDatePhrase?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "pencil")
                .font(.system(size: NXType.body, weight: .medium))
                .foregroundStyle(NX.textSecondary)
                .accessibilityHidden(true)
            TextField(deadline ? "Type a day, e.g. Friday" : "Type a date or time", text: $typed)
                .textFieldStyle(.plain)
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.ink)
                .focused($fieldFocused)
                .onSubmit { if let phrase { apply(phrase) } }
                .accessibilityLabel(deadline ? "Type a deadline" : "Type a date or time")
            if !typed.isEmpty {
                Button("Clear Input", systemImage: "xmark.circle.fill") {
                    typed = ""
                    fieldFocused = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(NXIconButtonStyle(size: 24))
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 32)
        .background(NX.well, in: .rect(cornerRadius: 9))
        .contentShape(.rect)
        .onTapGesture { fieldFocused = true }
    }

    /// The field editor selects the first keystroke on focus. Put the caret
    /// after it, without introducing a second item on the window's Undo stack.
    @discardableResult
    private func placeCaret() -> Bool {
        guard let editor = window.window?.firstResponder as? NSTextView, editor.isFieldEditor, editor.string == typed
        else { return false }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        return true
    }

    private func apply(_ phrase: NXDatePhrase) {
        if phrase.when == .unscheduled {
            workbench.clearDatePanel()
        } else {
            workbench.applyDatePanel(phrase.when, recurrence: phrase.recurrence)
        }
    }

    @ViewBuilder private func preview(_ phrase: NXDatePhrase?, now: Date) -> some View {
        if let phrase {
            let text = phrase.label(deadline: deadline, now: now, calendar: calendar)
            Button { apply(phrase) } label: {
                HStack {
                    Image(systemName: "arrow.turn.down.right").accessibilityHidden(true)
                    Text(text).lineLimit(1).monospacedDigit()
                    Spacer(minLength: 4)
                    Image(systemName: "return").accessibilityHidden(true)
                }
                .font(.system(size: NXType.body, weight: .semibold))
                .foregroundStyle(NX.ink)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(NX.well, in: .rect(cornerRadius: 9))
                .contentShape(.rect)
            }
            .buttonStyle(NXPressable(.dim))
            .help("Set \(text)  ↩")
        } else {
            Text(deadline ? "Enter a day without a time, like “Friday”." : "Try “Fri 3pm”, “next week” or “14 Dec”.")
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
        }
    }

    // MARK: Time, repeat and reminder

    private func timeField(_ time: Date) -> some View {
        DatePicker("Time", selection: Binding(get: { time }, set: { workbench.editDatePanelTime($0) }),
                   displayedComponents: .hourAndMinute)
            .datePickerStyle(.stepperField)
            .fixedSize()
            .accessibilityIdentifier("datePanel.clock")
    }

    @ViewBuilder private func footer(_ current: TaskDateSelection, phrase: NXDatePhrase?, now: Date, highlight: Date?) -> some View {
        if let time = request.timeDraft {
            let date = highlight.map { NXFormat.day($0, at: time) } ?? time
            HStack {
                Button("Cancel") { workbench.editDatePanelTime(nil) }
                    .buttonStyle(NXPanelButtonStyle(kind: .secondary, size: .small))
                Spacer(minLength: 4)
                Button("Set \(current.timed(date, calendar: calendar).label(now: now, calendar: calendar))") {
                    workbench.applyDatePanelHighlight()
                }
                .monospacedDigit()
                .buttonStyle(NXPanelButtonStyle(kind: .primary, size: .small))
                .accessibilityIdentifier("datePanel.setTime")
            }
        } else if !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            preview(phrase, now: now)
        } else if deadline {
            HStack {
                Image(systemName: "calendar.badge.exclamationmark")
                Text(current.mixedDeadlines ? "Different deadlines" : current.deadline.map {
                    TaskDeadline.label($0, now: now, calendar: calendar)
                } ?? "No deadline")
                Spacer(minLength: 0)
                if current.when?.hasDay == true {
                    Text("Planned \(current.label(now: now, calendar: calendar))")
                        .foregroundStyle(NX.textSecondary)
                }
            }
            .lineLimit(1)
            .font(.system(size: NXType.body, weight: .medium))
            .foregroundStyle(current.deadline == nil ? NX.textSecondary : NX.deadline)
            .padding(.horizontal, 8)
        } else {
            HStack(spacing: 4) {
                let clock = current.when.flatMap { $0.includesTime ? $0.date : nil }.map { TaskWhen.clock($0, calendar: calendar) }
                tool(clock ?? "Add Time", symbol: "clock", on: clock != nil) {
                    fieldFocused = false
                    workbench.editDatePanelTime(current.initialTime(on: highlight, now: now, calendar: calendar))
                }
                .accessibilityLabel(clock.map { "Change time, \($0)" } ?? "Add time")
                .accessibilityIdentifier("datePanel.time")
                Spacer(minLength: 0)
                if request.ids.count == 1, let id = request.ids.first, let task = env.store.block(id: id) {
                    tool("Repeat", symbol: "repeat", on: task.recurrence != nil) { edit(.repeatRule) }
                        .help(task.recurrence?.displayText ?? "Repeat")
                    let reminder = NXDetailsChips.reminderText(for: task)
                    tool("Reminder", symbol: reminder == nil ? "bell" : "bell.fill", on: reminder != nil) { edit(.reminder) }
                        .help(reminder ?? "Reminder")
                } else if request.ids.count > 1 {
                    Text("\(request.ids.count) tasks · \(current.label(now: now, calendar: calendar))")
                        .font(.system(size: NXType.callout))
                        .foregroundStyle(NX.textSecondary)
                        .padding(.trailing, 8)
                }
            }
        }
    }

    private func edit(_ section: TaskSchedulePicker.Section) {
        fieldFocused = false
        workbench.editDatePanelSchedule(section)
    }

    private func tool(_ title: String, symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: NXType.callout, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(on ? NX.ink : NX.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(on ? NX.well : .clear, in: .rect(cornerRadius: 9))
                .contentShape(.rect)
        }
        .buttonStyle(NXPressable(.well(9)))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
