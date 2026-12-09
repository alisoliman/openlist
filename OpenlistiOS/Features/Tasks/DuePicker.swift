//
//  DuePicker.swift
//  OpenlistiOS
//

import SwiftUI

/// The quick days a task can be moved to: Triage's When chips and the date
/// picker's shortcuts.
enum PhoneDay: CaseIterable, Identifiable {
    case today, tomorrow, weekend, nextWeek

    var id: Self { self }

    var title: String {
        switch self {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .weekend: "This weekend"
        case .nextWeek: "Next week"
        }
    }

    /// The day it names from `now`: the weekend is the coming Saturday, or
    /// today on a weekend; next week its first day.
    func date(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        func add(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }
        switch self {
        case .today: return today
        case .tomorrow: return add(1)
        case .weekend:
            let weekday = calendar.component(.weekday, from: today)
            return weekday == 1 || weekday == 7 ? today : add(7 - weekday)
        case .nextWeek:
            let week = OLWeekStrip.week(containing: today, calendar: calendar)
            return week.first.flatMap { calendar.date(byAdding: .day, value: 7, to: $0) } ?? add(7)
        }
    }
}

/// A due date, when the chips don't have it: the month, a time if it has one,
/// and Clear. Set hands back the date and whether it has a time.
struct DuePickerSheet: View {
    let title: String
    let date: Date?
    let includesTime: Bool
    let now: Date
    let clears: Bool
    /// Tonight, as the model plans it (`Block.isEvening`); without it the
    /// chip picks today at the evening's hour.
    var onTonight: (() -> Void)?
    let onSet: (_ date: Date?, _ includesTime: Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    init(title: String = "Due date", date: Date?, includesTime: Bool, now: Date, clears: Bool = true,
         onTonight: (() -> Void)? = nil, onSet: @escaping (_ date: Date?, _ includesTime: Bool) -> Void) {
        self.title = title
        self.date = date
        self.includesTime = includesTime
        self.now = now
        self.clears = clears
        self.onTonight = onTonight
        self.onSet = onSet
    }

    var body: some View {
        DuePickerForm(title: title, date: date, includesTime: includesTime, now: now, clears: clears,
                      close: { dismiss() }, onTonight: onTonight, onSet: onSet)
            .padding(.bottom, 16)
            .presentationDetents([.large])
            .olSheet(grabber: false)
    }
}

/// The due date picker itself, in its sheet or in place of a sheet's own
/// content (Capture's), so a sheet never opens over another. `close` puts it
/// away after Cancel, Set or Clear.
struct DuePickerForm: View {
    let title: String
    let close: () -> Void
    /// Tonight, as the model plans it; nil picks today at the evening's hour.
    var onTonight: (() -> Void)?
    let onSet: (_ date: Date?, _ includesTime: Bool) -> Void
    @Environment(\.appClock) private var clock
    @Environment(\.calendar) private var calendar
    @State private var date: Date
    @State private var includesTime: Bool
    /// Clear is offered: the task has a date and the caller can take nil.
    private let clears: Bool

    init(title: String = "Due date", date: Date?, includesTime: Bool, now: Date, clears: Bool = true,
         close: @escaping () -> Void, onTonight: (() -> Void)? = nil,
         onSet: @escaping (_ date: Date?, _ includesTime: Bool) -> Void) {
        self.title = title
        self.close = close
        self.onTonight = onTonight
        self.onSet = onSet
        self.clears = clears && date != nil
        _date = State(initialValue: date ?? now)
        _includesTime = State(initialValue: date != nil && includesTime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OLSheetHeader(confirmTitle: "Set", cancel: close) {
                onSet(includesTime ? date : calendar.startOfDay(for: date), includesTime)
                close()
            }
            Text(title).font(OLFont.groupHeader).foregroundStyle(OL.muted).padding(.top, 6)
            OLFlowLayout {
                ForEach(PhoneDay.allCases) { day in
                    OLChipButton(OLChip(day.title, small: true)) { pick(day.date(now: clock.now, calendar: calendar)) }
                    // Tonight is the evening itself (`TaskWhen.tonight`), offered as
                    // late as the row's menus offer it; without that, an evening time.
                    if day == .today, onTonight != nil || Tonight.time(now: clock.now, calendar: calendar) != nil {
                        OLChipButton(OLChip("Tonight", small: true)) {
                            if let onTonight {
                                onTonight()
                                close()
                            } else if let tonight = Tonight.time(now: clock.now, calendar: calendar) {
                                date = tonight
                                includesTime = true
                            }
                        }
                    }
                }
            }
            .padding(.top, 10)
            DatePicker("Day", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                // Its month, arrows and chosen day are words and marks on
                // the page: the ring's honey, which holds its contrast in dark.
                .tint(OL.accentRing)
                .padding(.top, 6)
                .accessibilityIdentifier("duePicker.day")
            VStack(spacing: 0) {
                OLSettingsRow("At a time") {
                    Toggle("At a time", isOn: $includesTime).labelsHidden().olToggle()
                        .accessibilityIdentifier("duePicker.includesTime")
                }
                if includesTime {
                    OLSettingsRow("Time", separator: .inset(16)) {
                        DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute).labelsHidden()
                            .accessibilityIdentifier("duePicker.time")
                    }
                }
            }
            .olCard()
            if clears {
                Button("Clear date") {
                    onSet(nil, false)
                    close()
                }
                .buttonStyle(.olLink())
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, OLMetrics.gutter)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
    }

    private func pick(_ day: Date) {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        date = calendar.date(bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: day) ?? day
    }
}

/// A row's date as a button: it opens the date sheet (`PhoneSwipeDate`),
/// as swiping the row right does. Its label rolls when the date changes.
struct PhoneDueButton: View {
    /// How the button draws the date: the trailing words of an `OLTaskRow`,
    /// or the value of an `OLTaskChipRow`.
    enum Style { case text, chip }

    let task: Block
    /// The row's date as it reads, which the button draws in its place.
    let trailing: OLTrailing
    var style: Style = .text
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var olStyle

    var body: some View {
        Button {
            guard env.navigator.lift == nil else { return }
            env.navigator.openDateSheet([task.id])
        } label: {
            switch style {
            case .text:
                // The date at the top of a 44 pt target, at least as wide, as the
                // row asks of its control: it reaches down, clear of the title.
                value
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44, alignment: .top)
                    .contentShape(.rect)
            case .chip:
                // The row's value in the middle of the target the row centres
                // on it (`OLTaskRowMetrics.dueTarget`), filling it: the target
                // is what VoiceOver and a finger find.
                value
                    .frame(minWidth: OLTaskRowMetrics.dueTarget, minHeight: OLTaskRowMetrics.dueTarget)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                    .contentShape(.hoverEffect, .capsule)
            }
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel(trailing.symbol == "flag" ? "Deadline" : "Date")
        .accessibilityValue(trailing.accessibilityLabel ?? trailing.text ?? "")
        .accessibilityHint("Changes when \(task.displayTitle) is planned")
        .accessibilityIdentifier("task.due.\(task.displayTitle)")
    }

    /// The value, its words rolling to a new date.
    private var value: some View {
        OLTrailingView(trailing)
            .contentTransition(.numericText())
            .animation(olStyle.fading(OLStyle.snappy), value: trailing)
    }
}
