import SwiftUI

/// The two calendar views share their controls and the week in view.
/// Keep them in OLScreen's header so a pinch moves just the contents.
struct CalendarHeading: View {
    let agenda: CalendarAgenda
    let day: Date
    let now: Date
    let mode: CalendarDisplay
    var canSelect = false
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.showsWorkspaceToolbar) private var workspace
    @Environment(\.olStyle) private var style

    private var calendar: Calendar { env.settings.calendar }
    private var isToday: Bool { calendar.isDate(day, inSameDayAs: now) }
    private var navigator: PhoneNavigator { env.navigator }
    private var showsDays: Bool { mode == .agenda }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OLPageHeading {
                title
            } actions: {
                CalendarViewSwitch(selection: mode, compact: !workspace || type.isAccessibilitySize) { view in
                    if view == .agenda { navigator.showCalendarDays() }
                    else { navigator.openTimeline(on: navigator.timelineDay) }
                }
                if !workspace {
                    OLRoundButton("plus", label: "New task for \(CompactText.day(day, now: now, calendar: calendar))",
                                  identifier: "calendar.new") {
                        navigator.open(.capture(navigator.captureRequest))
                    }
                }
            }
            if type.isAccessibilitySize {
                // One date, one pair of arrows. At the largest text
                // sizes a full week and a second stepper would displace
                // the entire first event below the fold.
                HStack(spacing: 4) {
                    month
                    Spacer(minLength: 0)
                    arrows
                        .fixedSize()
                }
                .padding(.leading, OLMetrics.contentInset)
                if !isToday {
                    backToToday
                        .padding(.leading, OLMetrics.contentInset - 8)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        month.fixedSize()
                        Spacer(minLength: 0)
                        navigation.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        month
                        navigation
                    }
                }
                .padding(.leading, OLMetrics.contentInset)
                ViewThatFits(in: .horizontal) {
                    OLWeekScale(days: agenda.dates, selection: selection, today: now, load: agenda.load,
                                calendar: calendar, showsAgenda: showsDays)
                        .frame(minWidth: OLWeekScale.minimumWidth)
                    stepper
                }
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(OL.line).frame(height: 1).padding(.horizontal, OLMetrics.contentInset)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var title: some View {
        OLPageTitle("Calendar")
            .accessibilityAction(named: "Search") { navigator.openSearch() }
            .accessibilityActions {
                if canSelect {
                    Button("Select tasks") { env.selection.begin(in: PhoneRoute.calendar.screenIdentifier) }
                }
            }
    }

    @ViewBuilder private var month: some View {
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        let compact = type.isAccessibilitySize
        let date = compact && !showsDays ? format.weekday(.abbreviated).day().month(.abbreviated)
            : format.month(compact ? .abbreviated : .wide)
        let words = day.formatted(calendar.isDate(day, equalTo: now, toGranularity: .year) ? date : date.year())
        let title = Text(words)
            .font(compact ? OLFont.meta.weight(.medium) : OLFont.groupHeader)
            .multilineTextAlignment(.leading)
            .foregroundStyle(OL.ink)
            .rollingValue(words)
            .accessibilityLabel(day.formatted(date.year()))
        let start = CalendarMonthGrid.start(of: now, calendar: calendar)
        let target = CalendarMonthGrid.start(of: day, calendar: calendar)
        if target >= start {
            Button {
                let offset = calendar.dateComponents([.month], from: start, to: target).month ?? 0
                navigator.openUpcoming(.month, offset: offset)
            } label: {
                HStack(spacing: 5) {
                    title
                    Image(systemName: "chevron.forward").font(OLFont.weekday)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(OL.muted)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityHint("Shows this month’s tasks in Upcoming")
            .accessibilityIdentifier("calendar.month")
        } else {
            title.frame(minHeight: 44)
        }
    }

    private var navigation: some View {
        HStack(spacing: 2) {
            if !isToday { backToToday }
            arrows
        }
        .animation(style.fading(OLStyle.press), value: isToday)
    }

    private var backToToday: some View {
        Button("Today") { navigator.selectDay(now, now: now, calendar: calendar) }
            .font(OLFont.chip)
            .foregroundStyle(OL.mutedStrong)
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
            .buttonStyle(OLPressStyle())
            .accessibilityLabel("Back to today")
            .accessibilityIdentifier("timeline.returnToToday")
            .transition(.opacity)
    }

    private var arrows: some View {
        HStack(spacing: 2) {
            step(-1)
            step(1)
        }
    }

    private func step(_ direction: Int) -> some View {
        let back = direction < 0
        let byDay = type.isAccessibilitySize && !showsDays
        let label = byDay ? (back ? "Previous day" : "Next day") : (back ? "Previous week" : "Next week")
        let prefix = byDay ? "timeline" : "calendar"
        let unit = byDay ? "Day" : "Week"
        return OLIconButton(back ? "chevron.backward" : "chevron.forward", label: label, kind: .bare,
                            iconSize: 13, tint: OL.mutedStrong) {
            if let date = calendar.date(byAdding: .day, value: (byDay ? 1 : 7) * direction, to: day) {
                navigator.selectDay(date, now: now, calendar: calendar)
            }
        }
        .accessibilityIdentifier("\(prefix).\(back ? "previous" : "next")\(unit)")
    }

    private var selection: Binding<Date> {
        Binding(get: { day }, set: { date in
            navigator.selectDay(date, now: now, calendar: calendar)
            if showsDays { navigator.openTimeline(on: navigator.timelineDay) }
        })
    }

    private var stepper: some View {
        OLDayStepper(selection: selection, today: now, calendar: calendar, identifierPrefix: "timeline",
                     showsReturn: false)
    }
}
