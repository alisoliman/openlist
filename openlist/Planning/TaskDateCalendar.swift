import SwiftUI

/// The scheduling editors own their browsing state. Keep task counts out
/// of these editors and honor the bounds each one supplies.
struct CalendarMonthPicker: View {
    let selection: Date?
    let calendar: Calendar
    var now: Date = .now
    var earliest: Date?
    var latest: Date?
    var interval: ClosedRange<Date>?
    let onSelect: (Date) -> Void

    @State private var displayedMonth: Date?

    var body: some View {
        TaskDateCalendar(calendar: calendar, now: now, month: displayedMonth ?? selection ?? now,
                         selection: selection, deadline: nil, earliest: earliest, latest: latest, interval: interval,
                         isTaskDate: false,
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
    /// Optional inclusive days for editors that collect a range in one visit.
    var interval: ClosedRange<Date>?
    /// Only the task picker has day shortcuts and workload dots.
    var isTaskDate = true
    let browse: (Date) -> Void
    let pick: (Date) -> Void

    @State private var choosingMonth = false
    /// One step for each browse, even when jumping back several years.
    @State private var page: CGFloat = 0
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var busy: [Date: Int] = [:]
    @Environment(\.interactionAnimation) private var motion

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
            ZStack(alignment: .top) {
                if choosingMonth {
                    months.transition(.opacity)
                } else {
                    days.transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.16), value: choosingMonth)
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
        #else
        .olHaptic(.selection, trigger: start)
        #endif
        .onChange(of: highlight) { _, day in if day != nil { choosingMonth = false } }
    }

    // MARK: Browsing

    private func turn(to date: Date) {
        let next = CalendarMonthGrid.start(of: date, calendar: calendar)
        if next != start { page += next > start ? 1 : -1 }
        browse(date)
    }

    private var header: some View {
        let title = start.formatted(choosingMonth ? dateStyle.year() : dateStyle.month(.wide).year())
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Button {
                choosingMonth.toggle()
            } label: {
                HStack(spacing: 6) {
                    ViewThatFits(in: .horizontal) {
                        Text(title).fixedSize(horizontal: true, vertical: false)
                        Text(start.formatted(choosingMonth ? dateStyle.year() : dateStyle.month(.abbreviated).year()))
                            .lineLimit(large ? 2 : 1)
                    }
                    .font(headingFont)
                    .contentTransition(.opacity)
                    .animation(motion, value: title)
                    DisclosureChevron(expanded: choosingMonth, pointsDownWhenClosed: true)
                        .font(weekdayFont.bold())
                        .foregroundStyle(muted)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                returnButton
                navigationButton(-1)
                navigationButton(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: large ? .infinity : nil, alignment: .trailing)
        }
        #if os(macOS)
        .buttonStyle(NXPressable(.well(8)))
        #else
        .buttonStyle(OLPressStyle())
        #endif
    }

    /// Browsing is reversible in one step. Return to the selected date, or
    /// today if nothing is selected, without setting or clearing any value.
    @ViewBuilder private var returnButton: some View {
        let home = CalendarMonthGrid.clampedDay(selection ?? now, earliest: earliest, latest: latest, calendar: calendar)
        if !calendar.isDate(home, equalTo: start, toGranularity: .month) {
            let label = "Return to " + home.formatted(dateStyle.month(.wide).year())
            Button {
                choosingMonth = false
                turn(to: home)
            } label: {
                navigationGlyph("arrow.uturn.backward")
            }
            .help(label)
            .accessibilityLabel(label)
            .accessibilityHint("Shows the month without changing the date")
            .accessibilityIdentifier("dateSheet.return")
            .transition(.opacity)
        }
    }

    private func navigationButton(_ step: Int) -> some View {
        let name = choosingMonth ? (step < 0 ? "Previous year" : "Next year") : (step < 0 ? "Previous month" : "Next month")
        let target = CalendarMonthGrid.browse(from: start, by: step, years: choosingMonth,
                                              earliest: earliest, latest: latest, calendar: calendar)
        return Button {
            if let target { turn(to: target) }
        } label: {
            navigationGlyph(step < 0 ? "chevron.backward" : "chevron.forward")
        }
        .disabled(target == nil)
        .opacity(target == nil ? 0.35 : 1)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityIdentifier(step < 0 ? "dateSheet.previous" : "dateSheet.next")
    }

    private func navigationGlyph(_ name: String) -> some View {
        Image(systemName: name)
            .font(numberFont.weight(.semibold))
            .frame(width: min(cellHeight, 60), height: min(cellHeight, 72))
            .contentShape(.rect)
            #if os(iOS)
            .contentShape(.hoverEffect, .circle)
            #endif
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
                    turn(to: date)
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
        .animation(CalendarPageTurn.animation) { $0.modifier(CalendarPageTurn(page)) }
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
            .animation(CalendarPageTurn.animation) { $0.modifier(CalendarPageTurn(page)) }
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
        let first = interval.map { calendar.isDate(day, inSameDayAs: $0.lowerBound) } == true
        let last = interval.map { calendar.isDate(day, inSameDayAs: $0.upperBound) } == true
        let within = interval?.contains(day) == true
        let chosen = first || last || selection.map { calendar.isDate($0, inSameDayAs: day) } == true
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
                if within {
                    ink.opacity(0.09)
                        .frame(height: cellHeight - 2)
                        .clipShape(.rect(topLeadingRadius: first ? cellHeight / 2 : 0,
                                         bottomLeadingRadius: first ? cellHeight / 2 : 0,
                                         bottomTrailingRadius: last ? cellHeight / 2 : 0,
                                         topTrailingRadius: last ? cellHeight / 2 : 0))
                }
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
        .accessibilityAddTraits(chosen || within ? .isSelected : [])
        .accessibilityIdentifier("dateSheet.day.\(offset)")
    }

    #if os(macOS)
    private func moveFocus(from day: Date, by amount: Int) -> KeyPress.Result {
        guard let date = CalendarMonthGrid.day(day, movedBy: amount, earliest: earliest, latest: latest, calendar: calendar)
        else { return .ignored }
        if !calendar.isDate(date, equalTo: start, toGranularity: .month) {
            turn(to: CalendarMonthGrid.start(of: date, calendar: calendar))
        }
        focusedDay = date
        return .handled
    }
    #endif
}

/// Keep one live grid so a fast second turn or an arrow key always acts on
/// the dates on screen. Only the grid surface moves, leaving headings,
/// weekdays and keyboard focus in place.
struct CalendarPageTurn: ViewModifier, Animatable {
    static let animation = Animation.easeOut(duration: 0.18)
    @Environment(\.reducesInteractionMotion) private var reduced
    @Environment(\.layoutDirection) private var direction
    private let target: CGFloat
    var animatableData: CGFloat

    init(_ page: CGFloat) {
        target = page
        animatableData = page
    }

    /// Rapid key repeats can put the presentation more than a page behind.
    /// Limit travel to a fraction of a cell so the dates stay readable.
    var remaining: CGFloat { min(1, max(-1, target - animatableData)) }

    func body(content: Content) -> some View {
        content
            .offset(x: reduced ? 0 : remaining * (direction == .rightToLeft ? -8 : 8))
            .opacity(1 - 0.55 * abs(remaining))
    }
}
