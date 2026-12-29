import SwiftUI

/// The scheduling editors own their browsing state. Keep task counts out
/// of these editors and honor the bounds each one supplies.
struct CalendarMonthPicker: View {
    let selection: Date?
    let calendar: Calendar
    var now: Date = .now
    var earliest: Date?
    var latest: Date?
    let onSelect: (Date) -> Void

    @State private var displayedMonth: Date?

    var body: some View {
        TaskDateCalendar(calendar: calendar, now: now, month: displayedMonth ?? selection ?? now,
                         selection: selection, deadline: nil, earliest: earliest, latest: latest, isTaskDate: false,
                         browse: { displayedMonth = $0 }, pick: onSelect)
            .onChange(of: selection) { _, _ in displayedMonth = nil }
            #if os(macOS)
            .accessibilityHint("Use arrow keys to move between dates, then Space to choose.")
            #endif
            .environment(\.calendar, calendar)
    }
}

/// The month and year controls shared by task dates and scheduling editors.
/// Browsing, keyboard focus and the saved day are three separate things.
struct TaskDateCalendar: View {
    let calendar: Calendar
    let now: Date
    let month: Date
    let selection: Date?
    /// While planning, keep the hard deadline visible as a short rule.
    let deadline: Date?
    var highlight: Date?
    var earliest: Date?
    var latest: Date?
    /// Only the task picker has day shortcuts and workload dots.
    var isTaskDate = true
    let browse: (Date) -> Void
    let pick: (Date) -> Void

    @State private var choosingMonth = false
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var busy: [Date: Int] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if os(macOS)
    @FocusState private var focusedDay: Date?
    @Environment(AppEnvironment.self) private var env
    private let ink = NX.ink, muted = NX.textSecondary, paper = NX.onPrimary
    private let faint = NX.textTertiary, dot = NX.busyDot, due = NX.deadline
    private let numberFont = Font.system(size: NXType.body)
    private let headingFont = Font.system(size: NXType.subhead, weight: .semibold)
    private let weekdayFont = Font.system(size: NXType.caption, weight: .medium)
    private let cellHeight: CGFloat = 32
    private let large = false
    #else
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var typeSize
    private let ink = OL.ink, muted = OL.muted, paper = OL.onAccent
    private let faint = OL.muted.opacity(0.7), dot = OL.muted.opacity(0.65), due = OL.danger
    private let numberFont = Font.body
    private let headingFont = Font.headline
    private let weekdayFont = Font.caption.weight(.medium)
    @ScaledMetric(relativeTo: .body) private var scaledHeight: CGFloat = 44
    private var cellHeight: CGFloat { max(44, scaledHeight) }
    private var large: Bool { typeSize.isAccessibilitySize }
    #endif

    private var start: Date { CalendarMonthGrid.start(of: month, calendar: calendar) }
    private var dateStyle: Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    }

    var body: some View {
        VStack(spacing: 4) {
            header
            if choosingMonth {
                months
            } else {
                days
            }
        }
        .foregroundStyle(ink)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Calendar")
        #if os(macOS)
        .onAppear {
            if !isTaskDate, let selection {
                focusedDay = calendar.startOfDay(for: selection)
            }
        }
        #endif
        .onChange(of: highlight) { _, day in if day != nil { choosingMonth = false } }
    }

    // MARK: Browsing

    private var header: some View {
        let title = start.formatted(choosingMonth ? dateStyle.year() : dateStyle.month(.wide).year())
        return HStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: reduceMotion ? 0.1 : 0.16)) { choosingMonth.toggle() }
            } label: {
                HStack(spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        Text(title).fixedSize(horizontal: true, vertical: false)
                        Text(start.formatted(choosingMonth ? dateStyle.year() : dateStyle.month(.abbreviated).year()))
                            .lineLimit(large ? 2 : 1)
                    }
                    .font(headingFont)
                    Image(systemName: choosingMonth ? "chevron.up" : "chevron.down")
                        .font(weekdayFont.bold())
                        .foregroundStyle(muted)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: cellHeight)
                .contentShape(.rect)
                #if os(iOS)
                .contentShape(.hoverEffect, Capsule())
                #endif
            }
            .accessibilityLabel(title)
            .accessibilityHint(choosingMonth ? "Show days" : "Choose a month and year")
            .accessibilityIdentifier("dateSheet.month")
            Spacer(minLength: 0)
            navigationButton(-1)
            navigationButton(1)
        }
        #if os(macOS)
        .buttonStyle(NXPressable(.well(8)))
        #else
        .buttonStyle(OLPressStyle())
        #endif
    }

    private func navigationButton(_ step: Int) -> some View {
        let name = choosingMonth ? (step < 0 ? "Previous year" : "Next year") : (step < 0 ? "Previous month" : "Next month")
        let target = CalendarMonthGrid.browse(from: start, by: step, years: choosingMonth,
                                              earliest: earliest, latest: latest, calendar: calendar)
        return Button {
            if let target { browse(target) }
        } label: {
            Image(systemName: step < 0 ? "chevron.backward" : "chevron.forward")
                .font(numberFont.weight(.semibold))
                .frame(width: min(cellHeight, 60), height: min(cellHeight, 72))
                .contentShape(.rect)
                #if os(iOS)
                .contentShape(.hoverEffect, .circle)
                #endif
        }
        .disabled(target == nil)
        .opacity(target == nil ? 0.35 : 1)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityIdentifier(step < 0 ? "dateSheet.previous" : "dateSheet.next")
    }

    private var months: some View {
        let values = CalendarMonthGrid.months(in: start, calendar: calendar)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: large ? 2 : 3)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(values, id: \.self) { date in
                let current = calendar.isDate(date, equalTo: selection ?? now, toGranularity: .month)
                let unavailable = !CalendarMonthGrid.allows(date, unit: .month, earliest: earliest, latest: latest, calendar: calendar)
                Button {
                    choosingMonth = false
                    browse(date)
                } label: {
                    Text(date.formatted(dateStyle.month(.abbreviated)))
                        .font(numberFont.weight(.medium))
                        .foregroundStyle(current ? paper : ink)
                        .frame(maxWidth: .infinity, minHeight: cellHeight * 1.4)
                        .background(current ? ink : .clear, in: .rect(cornerRadius: 10))
                        .contentShape(.rect)
                        #if os(iOS)
                        .contentShape(.hoverEffect, .rect(cornerRadius: 10))
                        #endif
                }
                .disabled(unavailable)
                .opacity(unavailable ? 0.35 : 1)
                .accessibilityLabel(date.formatted(dateStyle.month(.wide).year()))
                .accessibilityAddTraits(current ? .isSelected : [])
                .accessibilityIdentifier("dateSheet.month.\(calendar.component(.month, from: date))")
            }
        }
        #if os(macOS)
        .buttonStyle(NXPressable(.well(10)))
        #else
        .buttonStyle(OLPressStyle())
        #endif
        .frame(minHeight: cellHeight * 6 + 20)
        .frame(maxHeight: .infinity)
    }

    // MARK: Days

    private var days: some View {
        let values = CalendarMonthGrid.days(in: start, calendar: calendar)
        // At accessibility sizes the dates are a chronological list of
        // weekday/day pairs. No adjacent-month padding is needed.
        let visible = large ? values.filter { calendar.isDate($0, equalTo: start, toGranularity: .month) } : values
        let columns = large ? [GridItem(.adaptive(minimum: 134))]
            : Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 7)
        return VStack(spacing: 4) {
            if !large {
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { index in
                        let weekday = (calendar.firstWeekday - 1 + index) % 7
                        Text(calendar.veryShortStandaloneWeekdaySymbols[weekday])
                            .font(weekdayFont)
                            .foregroundStyle(muted)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
            }
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(visible, id: \.self) { day in
                    dayButton(day)
                }
            }
        }
        // Neither every keystroke nor every pointer move should fetch the
        // library. The interval includes the adjacent months' visible days.
        .task(id: [start.timeIntervalSinceReferenceDate, Double(calendar.firstWeekday),
                   isTaskDate ? Double(env.calendar.externalCalendars.revision) : -1]) {
            if isTaskDate { loadBusyDays(values) }
        }
    }

    private func loadBusyDays(_ days: [Date]) {
        guard let first = days.first, let last = days.last, let end = calendar.date(byAdding: .day, value: 1, to: last) else { return }
        let interval = DateInterval(start: first, end: end)
        let events = meetings.busyTimes(in: interval, from: env.calendar.externalCalendars)
            .filter { !$0.isAllDayHold }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        let counts = env.store.busyCounts(events: events, from: first, days: days.count, calendar: calendar)
        busy = Dictionary(uniqueKeysWithValues: zip(days, counts))
    }

    private func dayButton(_ day: Date) -> some View {
        let offset = TaskWhen.dayOffset(from: now, to: day, calendar: calendar)
        let chosen = selection.map { calendar.isDate($0, inSameDayAs: day) } == true
        #if os(macOS)
        let cursor = highlight ?? (isTaskDate ? nil : focusedDay)
        #else
        let cursor = highlight
        #endif
        let focused = cursor.map { calendar.isDate($0, inSameDayAs: day) } == true
        let isDue = deadline.map { calendar.isDate($0, inSameDayAs: day) } == true
        let inMonth = calendar.isDate(day, equalTo: start, toGranularity: .month)
        let unavailable = !CalendarMonthGrid.allows(day, earliest: earliest, latest: latest, calendar: calendar)
        let adjacent = earliest != nil || latest != nil ? muted : faint
        let count = busy[day] ?? 0
        let date = day.formatted(dateStyle.weekday(.wide).day().month(.wide).year())
        let info = count == 0 ? "" : ", \(count) \(count == 1 ? "item" : "items") planned"
        let name = (offset == 0 ? "Today, " : "") + date + (isDue ? ", deadline" : "") + info
        return Button { pick(day) } label: {
            VStack(spacing: 1) {
                if large {
                    Text(day.formatted(dateStyle.weekday(.abbreviated)))
                        .font(weekdayFont)
                }
                Text(day.formatted(dateStyle.day()))
                    .font(numberFont.weight(chosen || offset == 0 ? .bold : .regular))
                    .monospacedDigit()
                HStack(spacing: 2) {
                    if isDue {
                        Capsule().fill(chosen ? paper : due).frame(width: 12, height: 3)
                    } else {
                        ForEach(0..<BusyDays.dots(for: count), id: \.self) { _ in
                            Circle().fill(chosen ? paper : dot).frame(width: 3, height: 3)
                        }
                    }
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }
            .padding(.top, 3)
            .foregroundStyle(chosen ? paper : isDue ? due : inMonth || offset == 0 ? ink : adjacent)
            .frame(maxWidth: .infinity, minHeight: cellHeight)
            .background {
                let shape = RoundedRectangle(cornerRadius: large ? 16 : cellHeight / 2)
                shape.fill(chosen ? ink : .clear)
                    .overlay {
                        if focused || (offset == 0 && !chosen) {
                            shape.strokeBorder(chosen ? paper : focused ? ink : muted, lineWidth: focused ? 2 : 1)
                                .padding(chosen ? 2 : 0)
                        }
                    }
                    .frame(maxWidth: large ? .infinity : cellHeight - 2, maxHeight: large ? .infinity : cellHeight - 2)
                    .padding(large ? 3 : 0)
            }
            .contentShape(.rect)
            #if os(iOS)
            .contentShape(.hoverEffect, .rect(cornerRadius: large ? 16 : cellHeight / 2))
            #endif
        }
        #if os(macOS)
        .buttonStyle(NXPressable(chosen ? .lift : .well(16)))
        .help(name + (isTaskDate && (0...6).contains(offset) ? " (\(offset + 1))" : ""))
        .focused($focusedDay, equals: day)
        .onKeyPress(.leftArrow) { moveFocus(from: day, by: -1) }
        .onKeyPress(.rightArrow) { moveFocus(from: day, by: 1) }
        .onKeyPress(.upArrow) { moveFocus(from: day, by: -7) }
        .onKeyPress(.downArrow) { moveFocus(from: day, by: 7) }
        #else
        .buttonStyle(OLPressStyle())
        #endif
        .disabled(unavailable)
        .opacity(unavailable ? 0.35 : 1)
        .accessibilityLabel(name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("dateSheet.day.\(offset)")
    }

    #if os(macOS)
    private func moveFocus(from day: Date, by amount: Int) -> KeyPress.Result {
        guard let date = CalendarMonthGrid.day(day, movedBy: amount, earliest: earliest, latest: latest, calendar: calendar)
        else { return .ignored }
        if !calendar.isDate(date, equalTo: start, toGranularity: .month) {
            browse(CalendarMonthGrid.start(of: date, calendar: calendar))
        }
        focusedDay = date
        return .handled
    }
    #endif
}
