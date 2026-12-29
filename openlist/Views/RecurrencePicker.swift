import SwiftData
import SwiftUI

extension Recurrence {
    static let quickPicks: [Recurrence] = [.daily, .weekdaysOnly, .weekly, .monthly, .yearly]

    /// Only the cadence matters. "Every week" can carry its starting weekday.
    func matchesQuickPick(_ option: Recurrence, day: Date, calendar: Calendar = .current) -> Bool {
        guard frequency == option.frequency, interval == option.interval else { return false }
        if frequency != .weekly || weekdays == option.weekdays { return true }
        return option.weekdays.isEmpty && weekdays == [calendar.component(.weekday, from: day)]
    }
}

/// Repeat-rule editor. Each change goes through the workbench: one Undo
/// step, with its tray.
struct RecurrencePicker: View {
    let block: Block

    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    @State private var picksEndDay = false

    var body: some View {
        // SwiftUI may update this child after a saved deletion, before its
        // parent removes it. Never read persisted fields on that old model.
        if block.modelContext != nil, !block.isDeleted { liveContent }
    }

    private var liveContent: some View {
        let current = block.recurrence
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                // The switch speaks for the row; its words toggle it too.
                HStack(spacing: 8) {
                    Image(systemName: "repeat")
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.ink(0.55))
                    Text("Repeat this task")
                        .font(.system(size: NXType.body, weight: .semibold))
                        .foregroundStyle(NX.ink)
                    Spacer(minLength: 6)
                }
                .contentShape(Rectangle())
                .onTapGesture { enabledBinding.wrappedValue.toggle() }
                .accessibilityHidden(true)
                Toggle("Repeat this task", isOn: enabledBinding)
                    .toggleStyle(NXSwitchToggleStyle())
                    .labelsHidden()
            }

            section("Quick picks") {
                NXFlow(spacing: 4) {
                    ForEach(Recurrence.quickPicks, id: \.self) { preset in
                        let selected = current?.matchesQuickPick(preset, day: block.dueDate ?? .now) == true
                        pill(preset.displayText, isOn: selected) {
                            guard !selected else { return }
                            env.workbench.setRecurrence(block.id, current?.replacingCadence(with: preset) ?? preset)
                        }
                    }
                }
            }

            if let rule = current {
                section("Every") { frequencyPicker(rule) }
                if rule.frequency == .weekly {
                    section("On") { weekdayPicker(rule) }
                }
                section("Ends") { endCondition(rule) }

                section("Count from") {
                    NXFlow(spacing: 4) {
                        ForEach(Recurrence.Anchor.allCases, id: \.self) { option in
                            pill(option.title, isOn: rule.anchor == option) { edit { $0.anchor = option } }
                        }
                    }
                }

                let dates = Self.nextOccurrences(block)
                if !dates.isEmpty {
                    section("Next occurrences") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(dates, id: \.self) { date in
                                Text(NXFormat.dayLabel(date))
                                    .font(.system(size: NXType.callout))
                                    .foregroundStyle(NX.textSecondary)
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: current) { picksEndDay = false }
    }

    static func nextOccurrences(_ block: Block) -> [Date] {
        guard let rule = block.recurrence, let due = block.dueDate, !block.isCompleted else { return [] }
        return RecurrenceEngine.upcoming(rule: rule, from: due)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NXCapsTitle(text: title)
            content()
        }
    }

    /// The system stepper with its value beside it: one adjustable control
    /// to VoiceOver, and arrow keys step it once it has focus.
    private func stepper<Value: View>(_ label: String, value: Binding<Int>, in range: ClosedRange<Int>, spoken: String,
                                      @ViewBuilder text: () -> Value) -> some View {
        Stepper(value: value, in: range) {
            text()
                .font(.system(size: NXType.callout, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(NX.ink)
                .contentTransition(NXMotion.number(style))
                .fixedSize()
        }
        .controlSize(.small)
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue(spoken)
    }

    private func pill(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        NXPickerPill(isOn: isOn, action: action) { Text(title) }
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func frequencyPicker(_ rule: Recurrence) -> some View {
        let interval = rule.interval
        let value = Binding(get: { block.recurrence?.interval ?? interval }, set: { newValue in
            edit {
                $0.interval = newValue
                $0.scheduledDate = nil
            }
        })
        return NXFlow(spacing: 4, alignment: .center) {
            stepper("Repeat interval", value: value, in: 1...52,
                    spoken: "\(interval) \(interval == 1 ? rule.frequency.singular : rule.frequency.plural)") {
                Text("\(interval)")
            }
            .padding(.trailing, 4)
            ForEach(Recurrence.Frequency.allCases, id: \.self) { option in
                pill(interval == 1 ? option.singular : option.plural, isOn: rule.frequency == option) {
                    guard rule.frequency != option else { return }
                    edit { $0 = $0.replacingCadence(with: Recurrence(frequency: option, interval: $0.interval)) }
                }
            }
        }
    }

    private func endCondition(_ rule: Recurrence) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NXFlow(spacing: 4) {
                pill("Never", isOn: !picksEndDay && rule.endDate == nil && rule.occurrenceLimit == nil) {
                    picksEndDay = false
                    edit {
                        $0.endDate = nil
                        $0.occurrenceLimit = nil
                    }
                }
                pill("On date", isOn: picksEndDay || rule.endDate != nil) {
                    // Leave the old end in force until a day is actually picked.
                    withAnimation(style.ease(180)) { picksEndDay.toggle() }
                }
                pill("After", isOn: !picksEndDay && rule.occurrenceLimit != nil) {
                    picksEndDay = false
                    guard rule.occurrenceLimit == nil else { return }
                    edit {
                        $0.endDate = nil
                        $0.occurrenceLimit = $0.completedOccurrences + 10
                    }
                }
            }

            if let endDate = rule.endDate {
                NXDatePill(label: "Repeat end date", date: endDate, isOpen: picksEndDay) {
                    withAnimation(style.ease(180)) { picksEndDay.toggle() }
                }
            }
            if picksEndDay {
                CalendarMonthPicker(selection: rule.endDate, calendar: env.settings.calendar) { day in
                    edit {
                        $0.endDate = Recurrence.endDate(onDay: day, calendar: env.settings.calendar)
                        $0.occurrenceLimit = nil
                    }
                    withAnimation(style.ease(180)) { picksEndDay = false }
                }
                .transition(.opacity)
            } else if let limit = rule.occurrenceLimit {
                let value = Binding(get: { block.recurrence?.occurrenceLimit ?? limit }, set: { newValue in
                    edit { $0.occurrenceLimit = newValue }
                })
                let count = limit == 1 ? "1 time" : "\(limit) times"
                let first = rule.completedOccurrences + 1
                HStack {
                    stepper("Occurrences", value: value, in: first...max(first + 364, limit), spoken: count) {
                        Text(count)
                    }
                    if rule.completedOccurrences > 0 {
                        Text("\(rule.completedOccurrences) completed")
                            .font(.system(size: NXType.callout))
                            .foregroundStyle(NX.textSecondary)
                    }
                }
            }
        }
    }

    /// A plain weekly rule starts on the due day, even before its first edit.
    private func weekdayPicker(_ rule: Recurrence) -> some View {
        let weekdays = block.dueDate.map {
            rule.keepingSchedule(of: $0, calendar: env.settings.calendar).weekdays
        } ?? rule.weekdays
        return HStack(spacing: 4) {
            ForEach(NXHours.weekdays(env.settings.calendar), id: \.self) { day in
                NXPickerPill(isOn: weekdays.contains(day)) {
                    var days = weekdays
                    if days.contains(day) { days.remove(day) } else { days.insert(day) }
                    guard !days.isEmpty else { return }
                    edit {
                        $0.weekdays = days
                        $0.scheduledDate = nil
                    }
                } label: {
                    Text(Recurrence.shortWeekdayName(day).prefix(2))
                        .frame(maxWidth: .infinity)
                }
                .accessibilityLabel(Recurrence.shortWeekdayName(day))
                .accessibilityValue(weekdays.contains(day) ? "Selected" : "Not selected")
            }
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(get: { block.recurrence != nil }, set: { enabled in
            env.workbench.setRecurrence(block.id, enabled ? .weekly : nil)
        })
    }

    /// Read the latest rule for each edit, including changes made by Undo.
    private func edit(_ update: (inout Recurrence) -> Void) {
        guard var rule = block.recurrence else { return }
        update(&rule)
        env.workbench.setRecurrence(block.id, rule)
    }
}
