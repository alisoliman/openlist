//
//  OLActivityParts.swift
//  OpenlistiOS
//
//  Session A's parts for Activity (docs/design/ios-taste/A.md), kept apart
//  from the foundation's files so they can be promoted later: the days'
//  completions as bars, which also pick a day.
//

import Charts
import SwiftUI

/// Completions per day as bars (Swift Charts; Health's metric chart): one
/// bar a day in the accent's ring tone, an empty day a stub, the daily
/// average as a dashed rule with its value, months along the bottom. The
/// picked day's bar is ink with a pin rising over it to its date and count,
/// so it reads apart by shape as well as colour. A tap picks the day nearest
/// it; to VoiceOver each day is a button of its own ("Tuesday 22 September,
/// 5 done").
struct OLDailyBars: View {
    struct Day: Identifiable, Equatable {
        let id: Date
        let count: Int
    }

    let days: [Day]
    let selection: Date
    let today: Date
    var calendar: Calendar = .current
    let pick: (Date) -> Void
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 140

    var body: some View {
        let high = Double(max(days.map(\.count).max() ?? 0, 1))
        let total = days.reduce(0) { $0 + $1.count }
        let average = Double(total) / Double(max(1, days.count))
        let picked = days.first { calendar.isDate($0.id, inSameDayAs: selection) }
        VStack(alignment: .leading, spacing: 10) {
            chart(high: high, average: average, picked: picked)
            if average > 0 { averageKey(average) }
        }
    }

    private func chart(high: Double, average: Double, picked: Day?) -> some View {
        Chart {
            ForEach(days) { day in
                let isPicked = picked?.id == day.id
                BarMark(x: .value("Day", day.id, unit: .day),
                        y: .value("Done", day.count == 0 ? high * 0.03 : Double(day.count)), width: .ratio(0.72))
                    .foregroundStyle(isPicked ? OL.ink : day.count == 0 ? OL.lineStrong.opacity(0.5) : OL.accentRing)
                    .clipShape(.capsule)
            }
            if average > 0 {
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(OL.muted)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            if let picked {
                RuleMark(x: .value("Day", noon(picked.id)), yStart: .value("Done", Double(picked.count)),
                         yEnd: .value("Top", high * 1.18))
                    .foregroundStyle(OL.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(picked.id.formatted(.dateTime.weekday(.abbreviated).day())) · \(picked.count)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(OL.ink)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(OL.sunken, in: .capsule)
                    }
            }
        }
        // The marks' own elements give way to a button for each day, below.
        .accessibilityHidden(true)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: false)
                    .font(.caption2)
                    .foregroundStyle(OL.muted)
            }
        }
        .chartYAxis(.hidden)
        .chartYScale(domain: 0...(high * 1.4))
        .chartLegend(.hidden)
        .frame(height: min(height, 260))
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame.map({ geometry[$0] }) {
                    let column = plot.width / CGFloat(max(1, days.count))
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(.clear).contentShape(.rect)
                        // Each day's column as its own VoiceOver button,
                        // where a tap on it lands.
                        ForEach(days) { day in
                            if let x = proxy.position(forX: noon(day.id)) {
                                Color.clear
                                    .frame(width: max(1, column), height: plot.height)
                                    .position(x: plot.minX + x, y: plot.midY)
                                    .accessibilityElement()
                                    .accessibilityLabel(label(day))
                                    .accessibilityAddTraits(picked?.id == day.id ? [.isButton, .isSelected] : .isButton)
                                    .accessibilityAction { pick(day.id) }
                            }
                        }
                    }
                    .onTapGesture { location in
                        if let date: Date = proxy.value(atX: location.x - plot.minX) { choose(date) }
                    }
                }
            }
        }
        .olFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Completions by day")
    }

    /// What the dashed rule is, under the chart rather than over its bars:
    /// "1 a day on average".
    private func averageKey(_ average: Double) -> some View {
        HStack(spacing: 6) {
            Canvas { context, size in
                var line = Path()
                line.move(to: CGPoint(x: 0, y: size.height / 2))
                line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(line, with: .color(OL.muted), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .frame(width: 18, height: 6)
            .accessibilityHidden(true)
            Text("\(average.formatted(.number.precision(.fractionLength(0...1)))) a day on average")
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
        }
    }

    private func noon(_ day: Date) -> Date { day.addingTimeInterval(12 * 3600) }

    private func label(_ day: Day) -> String {
        let isToday = calendar.isDate(day.id, inSameDayAs: today)
        return "\(OLFormat.eyebrowDate(day.id, calendar: calendar))\(isToday ? ", Today" : ""), \(day.count) done"
    }

    /// The day under a tap, if it's one of the chart's.
    private func choose(_ date: Date) {
        let day = calendar.startOfDay(for: date)
        if let match = days.first(where: { calendar.isDate($0.id, inSameDayAs: day) }) { pick(match.id) }
    }
}
