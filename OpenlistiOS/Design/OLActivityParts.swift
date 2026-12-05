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
/// column a week, its days down it, each day that saw a task done filled by
/// how many (`ActivityBand`, `OL.heat`), months along the top and every
/// other weekday down the side, and the bands named under it, each swatch
/// with its count beside it ("0 1 2–3 4–6 7+"). No day writes its count:
/// a number in every cell reads as a table. A day with nothing done is an
/// outline, so the first fill is the first task; a day still to come this
/// week isn't drawn. The picked day has an ink ring, today an ink dot. A
/// tap picks a day, whose count the page says below; to VoiceOver each day
/// is a button of its own ("Tuesday 22 September, 5 done"), and a long
/// press at the accessibility sizes shows it large (Large Content Viewer).
///
/// At the accessibility text sizes it draws the last six weeks with days
/// twice the size, and its labels grow with the text; below them its labels
/// stop at extra large.
struct OLActivityHeatmap: View {
    let heatmap: ActivityHeatmap
    let selection: Date
    let today: Date
    /// A day's side: fixed, or nil to share the width out, up to `maxCell`.
    var cell: CGFloat?
    let pick: (Date) -> Void
    @State private var width: CGFloat = 0
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var swatch: CGFloat = 12

    static let gap: CGFloat = 4
    /// The Mac's 30 pt day.
    static let maxCell: CGFloat = 30
    /// A day at the accessibility sizes, six weeks across.
    static let largeCell: CGFloat = 48
    /// The weeks drawn at the accessibility sizes.
    static let largeWeeks = 6

    private var isLarge: Bool { typeSize.isAccessibilitySize }

    /// The weekday names' column.
    private var labelWidth: CGFloat { isLarge ? 54 : 30 }

    /// The weeks in the history.
    private var weeks: Int { Int((Double(heatmap.days.count) / 7).rounded(.up)) }

    /// The first week drawn: the last six at the accessibility sizes.
    private var firstWeek: Int { isLarge ? max(0, weeks - Self.largeWeeks) : 0 }

    private var side: CGFloat {
        let shown = weeks - firstWeek
        let share = (width - labelWidth - CGFloat(shown) * Self.gap) / CGFloat(max(1, shown))
        if isLarge { return max(12, min(Self.largeCell, share.rounded(.down))) }
        if let cell { return cell }
        return max(12, min(Self.maxCell, share.rounded(.down)))
    }

    var body: some View {
        let side = side
        let shown = Array(firstWeek..<weeks)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Self.gap) {
                ForEach(shown, id: \.self) { week in
                    Text(monthLabel(week: week))
                        .fixedSize()
                        .frame(width: side, alignment: .leading)
                }
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(OL.muted)
            .padding(.leading, labelWidth + Self.gap)
            .padding(.bottom, 6)
            .accessibilityHidden(true)
            HStack(alignment: .top, spacing: Self.gap) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    ForEach(0..<7, id: \.self) { row in
                        Text(row.isMultiple(of: 2) ? weekdaySymbol(row) : "")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(OL.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: labelWidth, height: side, alignment: .leading)
                    }
                }
                .accessibilityHidden(true)
                ForEach(shown, id: \.self) { week in
                    VStack(spacing: Self.gap) {
                        ForEach(0..<7, id: \.self) { row in
                            let index = week * 7 + row
                            if index < heatmap.days.count {
                                day(heatmap.days[index], side: side)
                            } else {
                                // A day to come: nothing yet, as nothing's drawn.
                                Color.clear
                                    .frame(width: side, height: side)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
            legend
                .frame(maxWidth: CGFloat(shown.count) * (side + Self.gap), alignment: .leading)
                .padding(.top, 14)
                .padding(.leading, labelWidth + Self.gap)
        }
        .dynamicTypeSize(...(isLarge ? DynamicTypeSize.accessibility2 : .xLarge))
        .frame(maxWidth: cell == nil || isLarge ? .infinity : nil, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .olFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Completions by day")
    }

    /// Today's dot: a quarter of the day, 5 to 10 pt.
    private static func dot(_ side: CGFloat) -> CGFloat { min(10, max(5, (side * 0.25).rounded())) }

    private func shape(side: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: min(7, side * 0.24), style: .continuous)
    }

    private func day(_ day: ActivityHeatmapDay, side: CGFloat) -> some View {
        let calendar = heatmap.calendar
        let isToday = calendar.isDate(day.id, inSameDayAs: today)
        let isPicked = calendar.isDate(day.id, inSameDayAs: selection)
        let shape = shape(side: side)
        let label = "\(OLFormat.eyebrowDate(day.id, calendar: calendar))\(isToday ? ", Today" : ""), \(day.count) done"
        return Self.band(ActivityBand.level(day.count), shape: shape)
            .frame(width: side, height: side)
            .overlay {
                // Apart by shape, both being ink: the picked day a ring out
                // in the gap, today a dot in the middle of its day, in the
                // page's colour where its fill is dark enough to hide ink.
                // Picked today wears both.
                if isPicked {
                    shape.inset(by: -2).strokeBorder(OL.ink, lineWidth: 2)
                }
                if isToday {
                    Circle()
                        .fill(ActivityBand.level(day.count) >= 3 ? OL.onAccent : OL.ink)
                        .frame(width: Self.dot(side), height: Self.dot(side))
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

    /// A band as a day draws it: nothing done an outline in the hairline,
    /// each band after it filled in its shade.
    @ViewBuilder static func band(_ level: Int, shape: RoundedRectangle) -> some View {
        if level > 0 {
            shape.fill(OL.heat(level))
        } else {
            shape.strokeBorder(OL.line, lineWidth: 1)
        }
    }

    /// The bands, as the Mac names them: each a day's swatch with its counts
    /// beside it, wrapping where the grid is narrow.
    private var legend: some View {
        OLFlowLayout(spacing: 12, lineSpacing: 6) {
            ForEach([(0, "0"), (1, "1"), (2, "2–3"), (3, "4–6"), (4, "7+")], id: \.0) { level, label in
                HStack(spacing: 5) {
                    Self.band(level, shape: RoundedRectangle(cornerRadius: min(4, swatch * 0.3), style: .continuous))
                        .frame(width: swatch, height: swatch)
                    Text(label)
                        .monospacedDigit()
                        .fixedSize()
                }
            }
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(OL.muted)
        // Each day says its own count.
        .accessibilityHidden(true)
    }

    private func weekdaySymbol(_ row: Int) -> String {
        let calendar = heatmap.calendar
        return calendar.shortWeekdaySymbols[(calendar.firstWeekday - 1 + row) % 7]
    }

    /// A month's name over the first week drawn and each week a new month
    /// starts in, as the Mac's: the first week's gives way to a month that
    /// starts the week after, whose name it would run into.
    private func monthLabel(week: Int) -> String {
        let calendar = heatmap.calendar
        guard let start = calendar.date(byAdding: .day, value: week * 7, to: heatmap.start),
              let end = calendar.date(byAdding: .day, value: 6, to: start) else { return "" }
        guard week == firstWeek ? !startsMonth(week: week + 1) : startsMonth(week: week) else { return "" }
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
