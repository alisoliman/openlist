//
//  OLActivityParts.swift
//  OpenlistiOS
//
//  Session A's parts for Activity (docs/design/ios-taste/A.md), kept apart
//  from the foundation's files so they can be promoted later: the twelve
//  weeks' completions as the Mac's heatmap, whose days also pick a day.
//

import SwiftUI

/// The twelve weeks as the Mac's heatmap draws them (`NXHeatmapCard`): a
/// column a week, its days down it, each day shaded by how many were done
/// (`ActivityBand`, `OL.heat`) with the count written in it, months along
/// the top and every other weekday down the side, and the legend's bands
/// named under it ("Less 0 1 2–3 4–6 7+ More"). The picked day has an ink
/// ring, today an accent one, a day still to come only its outline. A tap
/// picks a day; to VoiceOver each day is a button of its own ("Tuesday 22
/// September, 5 done").
///
/// The grid keeps its size at every text size, as a chart's marks do: its
/// labels grow to extra large, and a long press shows a day large (Large
/// Content Viewer). The day picked is told in full below it, at any size.
struct OLActivityHeatmap: View {
    let heatmap: ActivityHeatmap
    let selection: Date
    let today: Date
    /// A day's side: fixed, or nil to share the width out, up to `maxCell`.
    var cell: CGFloat?
    let pick: (Date) -> Void
    @State private var width: CGFloat = 0
    @Environment(\.olStyle) private var style

    static let gap: CGFloat = 4
    /// The Mac's 30 pt day.
    static let maxCell: CGFloat = 30
    /// The weekday names' column.
    static let labelWidth: CGFloat = 30

    /// Its width with days of `cell`: the weekdays, then twelve columns.
    static func width(cell: CGFloat, weeks: Int = 12) -> CGFloat {
        labelWidth + CGFloat(weeks) * (cell + gap)
    }

    private var weeks: Int { Int((Double(heatmap.days.count) / 7).rounded(.up)) }

    private var side: CGFloat {
        if let cell { return cell }
        let share = (width - Self.labelWidth - CGFloat(weeks) * Self.gap) / CGFloat(max(1, weeks))
        return max(12, min(Self.maxCell, share.rounded(.down)))
    }

    var body: some View {
        let side = side
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Self.gap) {
                ForEach(0..<weeks, id: \.self) { week in
                    Text(monthLabel(week: week))
                        .fixedSize()
                        .frame(width: side, alignment: .leading)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(OL.muted)
            .padding(.leading, Self.labelWidth + Self.gap)
            .padding(.bottom, 6)
            .accessibilityHidden(true)
            HStack(alignment: .top, spacing: Self.gap) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    ForEach(0..<7, id: \.self) { row in
                        Text(row.isMultiple(of: 2) ? weekdaySymbol(row) : "")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(OL.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: Self.labelWidth, height: side, alignment: .leading)
                    }
                }
                .accessibilityHidden(true)
                ForEach(0..<weeks, id: \.self) { week in
                    VStack(spacing: Self.gap) {
                        ForEach(0..<7, id: \.self) { row in
                            let index = week * 7 + row
                            if index < heatmap.days.count {
                                day(heatmap.days[index], side: side)
                            } else {
                                upcoming(row, side: side)
                            }
                        }
                    }
                }
            }
            legend
                .padding(.top, 14)
                .padding(.leading, Self.labelWidth + Self.gap)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: cell == nil ? .infinity : nil, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .olFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Completions by day")
    }

    private func day(_ day: ActivityHeatmapDay, side: CGFloat) -> some View {
        let calendar = heatmap.calendar
        let isToday = calendar.isDate(day.id, inSameDayAs: today)
        let isPicked = calendar.isDate(day.id, inSameDayAs: selection)
        let level = ActivityBand.level(day.count)
        let shape = RoundedRectangle(cornerRadius: min(7, side * 0.24), style: .continuous)
        let label = "\(OLFormat.eyebrowDate(day.id, calendar: calendar))\(isToday ? ", Today" : ""), \(day.count) done"
        return Text(day.count > 0 ? "\(day.count)" : "")
            .font(.system(size: min(11, side * 0.5), weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Self.words(level))
            .frame(width: side, height: side)
            .background(OL.heat(level), in: shape)
            .overlay {
                // Apart by more than colour: the picked day's ring is the
                // heavier, out in the gap.
                if isPicked {
                    shape.inset(by: -2).strokeBorder(OL.ink, lineWidth: 2)
                } else if isToday {
                    shape.inset(by: -1.5).strokeBorder(OL.accentRing, lineWidth: 1.5)
                }
            }
            .animation(style.animation(.easeOut(duration: 0.15)), value: isPicked)
            // The gaps around it pick it too.
            .contentShape(Rectangle().inset(by: -Self.gap / 2))
            .onTapGesture { pick(day.id) }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { pick(day.id) }
            .accessibilityShowsLargeContentViewer {
                Text("\(day.id.formatted(.dateTime.weekday(.abbreviated).day())) · \(day.count) done")
            }
    }

    /// A day of this week still to come: its outline, "Friday, upcoming".
    private func upcoming(_ row: Int, side: CGFloat) -> some View {
        let calendar = heatmap.calendar
        let date = calendar.date(byAdding: .day, value: (weeks - 1) * 7 + row, to: heatmap.start)
        let shape = RoundedRectangle(cornerRadius: min(7, side * 0.24), style: .continuous)
        return shape.strokeBorder(OL.line, lineWidth: 1)
            .frame(width: side, height: side)
            .accessibilityElement()
            .accessibilityLabel(date.map { "\($0.formatted(.dateTime.weekday(.wide))), upcoming" } ?? "Upcoming")
    }

    /// The bands as the Mac names them, each in its own shade.
    private var legend: some View {
        HStack(spacing: 5) {
            Text("Less")
            ForEach([(0, "0"), (1, "1"), (2, "2–3"), (3, "4–6"), (4, "7+")], id: \.0) { level, label in
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Self.words(level))
                    .padding(.horizontal, 4)
                    .frame(minWidth: 22, minHeight: 17)
                    .background(OL.heat(level), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            Text("More")
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(OL.muted)
        .fixedSize()
        // Each day says its own count.
        .accessibilityHidden(true)
    }

    /// A count's words on its band, each 4.5:1 or more on the band over a
    /// dashboard's card (light 6.5–12.4, dark 4.6–10.2, Increase Contrast
    /// 5.0–12.9): the ink on the lighter bands, and on the two strongest,
    /// which are mostly honey, white where the honey is dark (light mode's
    /// fill) and the page's near-black where it's light (dark mode's).
    static func words(_ level: Int) -> Color {
        switch level {
        case 4...: strongWords
        case 3: middleWords
        default: OL.ink
        }
    }

    private static let strongWords = OLColorPair(light: 0xFFFFFF, dark: 0x141413).color
    private static let middleWords = OLColorPair(light: 0x1A1A1A, dark: 0x141413).color

    private func weekdaySymbol(_ row: Int) -> String {
        let calendar = heatmap.calendar
        return calendar.shortWeekdaySymbols[(calendar.firstWeekday - 1 + row) % 7]
    }

    /// A month's name over the first week of the range and each week a new
    /// month starts in, as the Mac's: the first week's gives way to a month
    /// that starts the week after, whose name it would run into.
    private func monthLabel(week: Int) -> String {
        let calendar = heatmap.calendar
        guard let start = calendar.date(byAdding: .day, value: week * 7, to: heatmap.start),
              let end = calendar.date(byAdding: .day, value: 6, to: start) else { return "" }
        guard week == 0 ? !startsMonth(week: 1) : startsMonth(week: week) else { return "" }
        let month = calendar.component(.day, from: end) < 7 ? end : start
        return month.formatted(.dateTime.month(.abbreviated))
    }

    /// Whether a month starts in the week: on its first day, or a day after.
    private func startsMonth(week: Int) -> Bool {
        let calendar = heatmap.calendar
        guard let start = calendar.date(byAdding: .day, value: week * 7, to: heatmap.start),
              let end = calendar.date(byAdding: .day, value: 6, to: start) else { return false }
        return calendar.component(.month, from: start) != calendar.component(.month, from: end)
            || calendar.component(.day, from: start) == 1
    }
}
