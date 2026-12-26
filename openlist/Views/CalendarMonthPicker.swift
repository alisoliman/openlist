import SwiftUI

/// The scheduling editors own their browsing state. Keep task counts out
/// of reminders and rules, and honor the earliest day a caller allows.
struct CalendarMonthPicker: View {
    let selection: Date?
    let calendar: Calendar
    var earliest: Date?
    let onSelect: (Date) -> Void

    @State private var displayedMonth: Date?

    var body: some View {
        TaskDateCalendar(calendar: calendar, now: .now, month: displayedMonth ?? selection ?? .now,
                         selection: selection, deadline: nil, earliest: earliest, isTaskDate: false,
                         browse: { displayedMonth = $0 }, pick: onSelect)
            .onChange(of: selection) { _, _ in displayedMonth = nil }
            .accessibilityHint("Use arrow keys to move between dates, then Space to choose.")
            .environment(\.calendar, calendar)
    }
}

/// A date as a value pill that opens a month, as its chevron shows: under its
/// row in a popover with no room to keep one open, or in a popover of its own.
struct NXDatePill: View {
    let label: String
    let date: Date
    let isOpen: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            NXValuePill(text: NXFormat.dayLabel(date), isExpanded: isOpen, hovering: hovering)
        }
        .buttonStyle(NXBareButtonStyle())
        .onHover { hovering = $0 }
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityValue(date.formatted(date: .complete, time: .omitted))
        .accessibilityHint(isOpen ? "Hides the month" : "Shows a month to pick another day")
    }
}

/// A time of day as a value pill, like the hours editor's: every quarter
/// hour, and Custom… for any minute typed as HH:MM.
struct NXTimePill: View {
    let label: String
    /// Minutes after midnight.
    let minute: Int
    let onSelect: (Int) -> Void

    var body: some View {
        NXPopUpPill(value: NXHours.clock(minute), label: label, monospacedDigits: true,
                    custom: NXCustomValue(label: label, placeholder: "HH:MM", initial: NXHours.clock(minute),
                                          width: 58, monospaced: true) { text in
                        guard let typed = NXHours.minute(from: text), typed < 1440 else { return false }
                        onSelect(typed)
                        return true
                    },
                    entries: nxPresets(Array(stride(from: 0, to: 1440, by: 15)), including: minute).map { option in
                        .choice(NXHours.clock(option), isSelected: option == minute) { onSelect(option) }
                    })
    }
}
