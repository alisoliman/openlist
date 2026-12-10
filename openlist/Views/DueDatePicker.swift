//
//  DueDatePicker.swift
//  openlist
//

import SwiftData
import SwiftUI

/// The Schedule popover's Due tab: quick presets plus a calendar and optional
/// time. Each change goes through the workbench, as the inspector's due pills
/// do: one Undo step, with its tray.
struct DueDatePicker: View {
    let block: Block

    @Environment(AppEnvironment.self) private var env

    @State private var selectedDate: Date = .now
    @State private var includesTime = false
    @State private var timeValue: Date = .now
    @State private var typedPhrase = ""
    /// The phrase's place among what the popover's Done and a click away set.
    @State private var phraseID = UUID()
    /// A due time typed as Custom…, set with the phrase.
    @State private var typedTime: NXPendingCustomValue?

    private var calendar: Calendar { env.settings.calendar }

    var body: some View {
        // SwiftUI may update this child after a saved deletion, before its
        // parent removes it. Never read persisted fields on that old model.
        if block.modelContext != nil, !block.isDeleted { liveContent }
    }

    private var liveContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            typeToSchedule

            VStack(alignment: .leading, spacing: 8) {
                NXCapsTitle(text: "Quick picks")
                presets
            }

            CalendarMonthPicker(selection: block.dueDate, calendar: calendar) { date in
                typedPhrase = ""
                selectedDate = date
                apply()
            }

            NXHairline(NX.border)

            HStack(spacing: 8) {
                // The switch speaks for the row; its words toggle it too.
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.ink(0.55))
                    Text("Include a time")
                        .font(.system(size: NXType.body, weight: .semibold))
                        .foregroundStyle(NX.ink)
                    Spacer(minLength: 6)
                }
                .contentShape(Rectangle())
                .onTapGesture { includesTimeBinding.wrappedValue.toggle() }
                .accessibilityHidden(true)
                if includesTime {
                    NXTimePill(label: "Due time", minute: CalendarMonthGrid.minute(of: timeValue, calendar: calendar)) { minute in
                        timeBinding.wrappedValue = CalendarMonthGrid.date(timeValue, atMinute: minute, calendar: calendar)
                    }
                }
                Toggle("Include a time", isOn: includesTimeBinding)
                    .toggleStyle(NXSwitchToggleStyle())
                    .labelsHidden()
            }
        }
        .onAppear(perform: load)
        // Its evening and its time too: Tonight and a time change the
        // pills and the switch as a new day does.
        .onChange(of: block.when) { _, _ in load() }
        .onPreferenceChange(NXPendingCustomValueKey.self) { typedTime = $0 }
        // A phrase typed and not yet set is set by Done and by a click away,
        // as Return sets it, with a time typed as Custom… after it. Done
        // beeps on one that isn't a date.
        .transformPreference(NXPendingCustomValueKey.self) { pending in
            guard !typedPhrase.isEmpty else { return }
            pending = NXPendingCustomValue(id: phraseID) { commitPhrase() && (typedTime?.commit() ?? true) }
        }
    }

    // MARK: - Natural language entry

    private var typeToSchedule: some View {
        VStack(alignment: .leading, spacing: 6) {
            NXPanelField(icon: "text.cursor") {
                TextField("Try “next friday at 9am”", text: $typedPhrase)
                    .onSubmit(applyTypedPhrase)
            }

            if !typedPhrase.isEmpty {
                let parsed = DateParser.parse(typedPhrase)
                if parsed.date != nil, let when = parsed.when,
                   let words = NXFormat.typedWhen(when, repeat: parsed.recurrence?.displayText) {
                    // A chip in capture's chips' words and grey, that wraps
                    // when a long phrase outgrows the popover.
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: NXType.micro, weight: .semibold))
                            .accessibilityHidden(true)
                        // "Tonight" as the date panel says it, not today's date.
                        Text(words)
                            .font(.system(size: NXType.caption, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(NX.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(NX.ink(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                } else {
                    Text("Not recognised yet")
                        .font(.system(size: NXType.caption, weight: .medium))
                        .foregroundStyle(NX.textQuaternary)
                }
            }
        }
    }

    private func applyTypedPhrase() {
        if !commitPhrase() { NSSound.beep() }
    }

    /// Sets the typed phrase's date, as one change, and clears the field;
    /// false, changing nothing, while it isn't a date.
    private func commitPhrase() -> Bool {
        guard !typedPhrase.isEmpty else { return true }
        guard Self.commit(typedPhrase, to: block.id, workbench: env.workbench) else { return false }
        typedPhrase = ""
        load()
        return true
    }

    /// A typed phrase's when, as the date panel sets it (`setWhen`): its
    /// day, its time, the evening "tonight" names, and a repeat it brings,
    /// in one Undo step. False, changing nothing, while it names no day or
    /// the task's date can't be changed (a done task's). One that names the
    /// when the task already has is set: there's nothing to change.
    @discardableResult
    static func commit(_ phrase: String, to id: UUID, workbench: Workbench) -> Bool {
        let parsed = DateParser.parse(phrase)
        guard parsed.date != nil, let when = parsed.when,
              let task = workbench.store.block(id: id), Workbench.isSchedulable(task) else { return false }
        workbench.setWhen([id], to: when, recurrence: parsed.recurrence)
        return true
    }

    // MARK: - Presets

    private var presets: some View {
        NXFlow(spacing: 4) {
            // As the inspector's pills: a timed task keeps its time.
            presetPill("Today", symbol: "sun.max", detail: shortWeekday(0), day: day(0), isOn: isDue(day(0)) && !isTonight) {
                env.workbench.schedule([block.id], offset: 0)
            }
            // Always offered, as the date panel's Tile: tonight is this
            // evening's, whatever the hour.
            presetPill("Tonight", symbol: "moon", detail: "After \(Tonight.hour):00", day: day(0),
                       isOn: isDue(day(0)) && isTonight) {
                env.workbench.scheduleTonight([block.id])
            }
            presetPill("Tomorrow", symbol: "sun.horizon", detail: shortWeekday(1), day: day(1)) {
                env.workbench.schedule([block.id], offset: 1)
            }
            presetPill("This weekend", symbol: "beach.umbrella", detail: weekendDetail, day: weekendDate) {
                if let date = weekendDate {
                    env.workbench.schedule([block.id], offset: NXFormat.dayOffset(date))
                }
            }
            presetPill("Next week", symbol: "calendar", detail: shortWeekday(NXFormat.nextWeekOffset()),
                       day: day(NXFormat.nextWeekOffset())) {
                env.workbench.schedule([block.id], offset: NXFormat.nextWeekOffset())
            }
            // The Due row's None, as the design clears a date: a grey pill,
            // not the red it keeps for deleting things, on while there's none.
            let none = block.dueDate == nil
            NXInspectorPill(isOn: none) {
                typedPhrase = ""
                env.workbench.schedule([block.id], offset: nil)
                load()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark").font(.system(size: NXType.caption, weight: .medium))
                    Text("None")
                }
            }
            .accessibilityLabel(none ? "No due date" : "Clear due date")
            .accessibilityAddTraits(none ? .isSelected : [])
        }
    }

    private func presetPill(_ title: String, symbol: String, detail: String, day: Date?, isOn: Bool? = nil,
                            action: @escaping () -> Void) -> some View {
        let isOn = isOn ?? isDue(day)
        return NXInspectorPill(isOn: isOn) {
            // A day picked another way replaces the phrase typed for one.
            typedPhrase = ""
            action()
            load()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: NXType.caption, weight: .medium))
                Text(title)
            }
        }
        .accessibilityValue(detail)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Whether the task is due on `day`'s day.
    private func isDue(_ day: Date?) -> Bool {
        day.flatMap { day in block.dueDate.map { calendar.isDate($0, inSameDayAs: day) } } ?? false
    }

    /// Tonight's: an evening task, as Today's Tonight takes it, not any
    /// task timed after 18:00.
    private var isTonight: Bool { block.isEvening }

    private func day(_ offset: Int) -> Date? {
        calendar.date(byAdding: .day, value: offset, to: .now)
    }

    private func shortWeekday(_ offset: Int) -> String {
        guard let date = calendar.date(byAdding: .day, value: offset, to: .now) else { return "" }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }

    private var weekendDetail: String {
        guard let date = weekendDate else { return "" }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    private var weekendDate: Date? {
        DateParser.parse("this weekend").date
    }

    // MARK: - State sync

    private func load() {
        selectedDate = block.dueDate ?? calendar.startOfDay(for: .now)
        includesTime = block.includesTime
        // A date without a time starts its time at 9:00, not at midnight.
        timeValue = block.includesTime ? (block.dueDate ?? .now) : CalendarMonthGrid.date(.now, atMinute: 9 * 60, calendar: calendar)
    }

    // Hydration writes only the state above. Bindings persist actual control
    // edits, so opening or dismissing this popover can never assign a date.
    private var includesTimeBinding: Binding<Bool> {
        Binding(get: { includesTime }, set: { includesTime = $0; apply() })
    }

    private var timeBinding: Binding<Date> {
        Binding(get: { timeValue }, set: { timeValue = $0; apply() })
    }

    private func apply() {
        var result = calendar.startOfDay(for: selectedDate)
        if includesTime {
            let time = calendar.dateComponents([.hour, .minute], from: timeValue)
            result = calendar.date(bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: result) ?? result
        }
        env.workbench.setDue(block.id, date: result, includesTime: includesTime)
    }
}
