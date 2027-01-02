import SwiftUI

enum CalendarDisplay: String, CaseIterable {
    case agenda = "Agenda"
    #if os(macOS)
    case week = "Week"
    #endif
    case day = "Day"

    var symbol: String {
        switch self {
        case .agenda: "list.bullet"
        #if os(macOS)
        case .week: "calendar"
        #endif
        case .day: "clock"
        }
    }
}

/// Keep view choice separate from date navigation. On a small screen
/// the two glyphs keep the same hit area as their labels.
struct CalendarViewSwitch: View {
    let selection: CalendarDisplay
    var compact = false
    let choose: (CalendarDisplay) -> Void
    @Environment(\.interactionAnimation) private var motion

    #if os(macOS)
    @Namespace private var piece
    private let ink = NX.ink, secondary = NX.textSecondary, paper = NX.surface, well = NX.well
    private let font = Font.system(size: NXType.body)
    private let height: CGFloat = 32
    #else
    @Environment(\.olZoomDepth) private var zoom
    @Environment(\.reducesInteractionMotion) private var reduced
    private let ink = OL.ink, secondary = OL.muted, paper = OL.raised, well = OL.sunken
    private let font = OLFont.meta
    private let height: CGFloat = 36
    #endif

    var body: some View {
        HStack(spacing: 0) {
            ForEach(CalendarDisplay.allCases, id: \.self) { mode in
                let selected = mode == selection
                Button {
                    if !selected { choose(mode) }
                } label: {
                    Group {
                        if compact {
                            Image(systemName: mode.symbol)
                                .imageScale(.medium)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        } else {
                            Text(mode.rawValue)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                        }
                    }
                    .font(font.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? ink : secondary)
                    .frame(minWidth: compact ? 44 : 52, minHeight: height - 6)
                    #if os(macOS)
                    .background {
                        if selected { Capsule().fill(paper).selectionIndicator("mode", in: piece) }
                    }
                    #else
                    .anchorPreference(key: CalendarSegments.self, value: .bounds) { [mode: $0] }
                    .frame(minHeight: 44)
                    #endif
                    .contentShape(.rect)
                }
                #if os(macOS)
                .buttonStyle(NXPressable(.dim))
                .help("Show \(mode.rawValue.lowercased())")
                #else
                .buttonStyle(OLPressStyle())
                #endif
                .accessibilityLabel(mode.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(mode == .agenda ? "timeline.days" : "calendar.\(mode.rawValue.lowercased())View")
            }
        }
        #if os(iOS)
        .backgroundPreferenceValue(CalendarSegments.self) { segments in
            GeometryReader { proxy in
                if let agenda = segments[.agenda], let day = segments[.day] {
                    indicator(from: proxy[agenda], to: proxy[day])
                }
            }
            .allowsHitTesting(false)
        }
        #endif
        .padding(.horizontal, 3)
        .frame(minHeight: height)
        .background { Capsule().fill(well).frame(height: height) }
        .animation(motion, value: selection)
        .fixedSize()
    }

    #if os(iOS)
    /// Both pages own a header during a pinch. They draw the thumb at
    /// the same position, including when the front page changes halfway.
    private func indicator(from agenda: CGRect, to day: CGRect) -> some View {
        let settled: CGFloat = selection == .day ? 1 : 0
        let travel = zoom.map { selection == .day ? $0.share : 1 - $0.share }
        let progress = reduced ? settled : travel.map { CGFloat($0) } ?? settled
        return Capsule().fill(paper)
            .frame(width: agenda.width + progress * (day.width - agenda.width), height: height - 6)
            .position(x: agenda.midX + progress * (day.midX - agenda.midX), y: agenda.midY)
    }
    #endif
}

/// Connect selected dates at the centre of each endpoint, behind the number.
/// Leading and trailing halves follow the calendar's layout direction.
struct CalendarRangeBand: View {
    let ink: Color
    let first: Bool
    let last: Bool

    var body: some View {
        HStack(spacing: 0) {
            first ? Color.clear : ink
            last ? Color.clear : ink
        }
        .opacity(0.09)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#if os(iOS)
private struct CalendarSegments: PreferenceKey {
    static var defaultValue: [CalendarDisplay: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [CalendarDisplay: Anchor<CGRect>], nextValue: () -> [CalendarDisplay: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The week and the date picker share a small selection circle. The
/// number stays on the same baseline with or without marks below it.
struct OLCalendarDate: View {
    let number: String
    let selected: Bool
    let today: Bool
    let count: Int
    var foreground = OL.ink
    var deadline = false
    var highlighted = false
    var rangeBand: CalendarRangeBand?
    var namespace: Namespace.ID?
    @ScaledMetric(relativeTo: .callout) private var diameter: CGFloat = 30

    var body: some View {
        VStack(spacing: 3) {
            Text(number)
                .font(.callout.weight(selected || today ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(selected ? OL.onAccent : deadline ? OL.danger : foreground)
                .lineLimit(1)
                .frame(maxWidth: diameter)
                .frame(height: diameter)
                .background {
                    if selected {
                        if let namespace {
                            Circle().fill(OL.ink).selectionIndicator("date", in: namespace)
                        } else {
                            Circle().fill(OL.ink)
                        }
                    } else if today {
                        Circle().strokeBorder(OL.lineStrong, lineWidth: 1)
                    }
                }
                .overlay {
                    if highlighted {
                        Circle().strokeBorder(selected ? OL.onAccent : OL.ink, lineWidth: 2)
                            .padding(selected ? 2 : 0)
                    }
                }
                .frame(maxWidth: rangeBand == nil ? nil : .infinity)
                .background { rangeBand }
            HStack(spacing: 2) {
                if deadline {
                    Capsule().fill(OL.danger).frame(width: 12, height: 3)
                } else {
                    ForEach(0..<BusyDays.dots(for: count), id: \.self) { _ in
                        Circle().fill(selected ? OL.ink : OL.lineStrong).frame(width: 3, height: 3)
                    }
                }
            }
            .frame(height: 3)
            .accessibilityHidden(true)
        }
    }
}
#else
/// The selected number is ink, today keeps a thin ring when another date is picked.
struct CalendarDayMark: View {
    let day: Date
    let calendar: Calendar
    let today: Date
    let selected: Bool
    let count: Int
    let namespace: Namespace.ID
    private let ink = NX.ink, secondary = NX.textSecondary, paper = NX.onPrimary
    private let label = Font.system(size: NXType.callout, weight: .medium)
    private let number = Font.system(size: NXType.dayNumber)
    private let diameter: CGFloat = 32

    var body: some View {
        let date = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let past = !isToday && day < today
        VStack(spacing: 3) {
            ViewThatFits(in: .horizontal) {
                Text(day.formatted(date.weekday(.abbreviated))).fixedSize()
                Text(day.formatted(date.weekday(.narrow)))
            }
            .font(label)
            .foregroundStyle(selected ? ink : secondary)
            Text(day.formatted(date.day()))
                .font(number.weight(selected || isToday ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(selected ? paper : past ? secondary : ink)
                .frame(width: diameter, height: diameter)
                .background {
                    if selected {
                        Circle().fill(ink).selectionIndicator("date", in: namespace)
                    } else if isToday {
                        Circle().strokeBorder(secondary, lineWidth: 1)
                    }
                }
            HStack(spacing: 3) {
                ForEach(0..<BusyDays.dots(for: count), id: \.self) { _ in
                    Circle().fill(selected ? ink : secondary).frame(width: 3, height: 3)
                }
            }
            .frame(height: 3)
            .accessibilityHidden(true)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 3)
        .contentShape(.rect)
    }
}
#endif

/// The 135° stripes of busy time: `width` wide and `step` apart measured
/// across them, as the design's repeating gradient runs.
nonisolated struct CalendarBusyHatch: Shape {
    let width: CGFloat = 5
    let step: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Measured along the rows, the stripes are √2 times wider and further apart.
        let along = step * 2.squareRoot()
        let wide = width * 2.squareRoot()
        var x = -rect.height
        while x < rect.width {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            path.addLine(to: CGPoint(x: x + rect.height + wide, y: rect.minY))
            path.addLine(to: CGPoint(x: x + wide, y: rect.maxY))
            path.closeSubpath()
            x += along
        }
        return path
    }
}
