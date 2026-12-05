//
//  OLWorkParts.swift
//  OpenlistiOS
//

import SwiftUI

// Working's and the Work tab's parts (session D of the ios-taste pass),
// kept here until they're promoted beside the foundation's components.

// MARK: - Day strip

/// A day's waking hours as a bar, each span of recorded work filled in flat
/// where it fell and now as a hairline (Calendar's lesson: time as space, so
/// empty bar is time not worked). A chart, not a control: square-cut
/// segments on a barely rounded bar, nothing round to read as a knob. The
/// first and last hours under its ends. VoiceOver reads it through the
/// figure beside it; the strip is decorative.
struct OLDayStrip: View {
    struct Span: Hashable {
        let start: Date
        let end: Date
    }

    let spans: [Span]
    /// The bar's first and last moments, on the hour.
    let from: Date
    let to: Date
    let now: Date
    var tint: Color = OL.accentRing
    var calendar: Calendar = .current
    /// Thick enough to read a session's span at a glance, not a sliver.
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 12

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = { (date: Date) -> CGFloat in position(date, width: width) }
                let bar = RoundedRectangle(cornerRadius: 3, style: .continuous)
                ZStack(alignment: .leading) {
                    bar.fill(OL.sunken)
                    ForEach(spans, id: \.self) { span in
                        let start = x(span.start)
                        Rectangle()
                            .fill(tint)
                            .frame(width: max(2, x(span.end) - start))
                            .offset(x: min(start, width - 2))
                    }
                }
                .frame(height: height)
                .clipShape(bar)
                .overlay(alignment: .leading) {
                    // Now: a hairline a little past the bar's edges.
                    Rectangle()
                        .fill(OL.ink)
                        .frame(width: 1, height: height + 6)
                        .offset(x: min(max(0, x(now) - 0.5), width - 1))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: height + 6)
            HStack {
                Text(CompactText.clock(from, calendar: calendar))
                Spacer()
                Text(CompactText.clock(to, calendar: calendar))
            }
            .font(OLFont.monoHour)
            .foregroundStyle(OL.muted)
        }
        .accessibilityHidden(true)
    }

    /// Where `date` falls along a bar `width` wide.
    private func position(_ date: Date, width: CGFloat) -> CGFloat {
        let length = max(1, to.timeIntervalSince(from))
        return width * CGFloat(min(1, max(0, date.timeIntervalSince(from) / length)))
    }

    /// The bar for a day: from the earlier of 07:00 and the first work's
    /// hour, to the later of 21:00 and the hour after the last work or now.
    static func bounds(for spans: [Span], now: Date, calendar: Calendar) -> (from: Date, to: Date) {
        let day = calendar.startOfDay(for: now)
        func hour(_ value: Int) -> Date { calendar.date(byAdding: .hour, value: value, to: day) ?? day }
        let first = spans.map(\.start).min().map { calendar.component(.hour, from: $0) } ?? 7
        let lastDate = max(spans.map(\.end).max() ?? now, now)
        let last = calendar.isDate(lastDate, inSameDayAs: day) ? calendar.component(.hour, from: lastDate) + 1 : 24
        return (hour(min(7, first)), hour(min(24, max(21, last))))
    }
}

// MARK: - Day column

/// The day strip grown into a column, where a wide iPad's Work has the
/// height: the hours from 07:00 to 21:00 down the grid Today's timeline
/// draws, the work recorded as flat segments down a rail beside the hours,
/// and the day's planned slots beside the rail as the timeline's blocks
/// (`OLTimelineBlock`), done, under way and to come, with the now-line across
/// both. The hours share out the height it's given. A slot opens its task, or
/// Working for the work under way; the rail is VoiceOver's through the
/// minutes worked over it.
struct OLDayColumn: View {
    /// The day's planned slots, as the timeline reads them.
    let items: [OLTimelineItem]
    let spans: [OLDayStrip.Span]
    /// The first and last hours drawn.
    let hours: ClosedRange<Int>
    let day: Date
    let now: Date
    var tint: Color = OL.accentRing
    var calendar: Calendar = .current
    var open: (OLTimelineItem) -> Void = { _ in }

    /// The hours' column, as the timeline's.
    @ScaledMetric(relativeTo: .caption2) private var scaledGutter: CGFloat = 52
    private var gutter: CGFloat { min(scaledGutter, 104) }
    /// Where the column is scrolled, where it can't hold the whole day.
    @State private var position = ScrollPosition(y: 0)
    /// The rail's width, and the gaps either side of it.
    static let rail: CGFloat = 8
    static let railGap: CGFloat = 6
    /// The least an hour is drawn: a quarter hour's block keeps its line.
    /// Shorter than this, the column shows the whole hours it can hold and
    /// scrolls through the rest.
    static let minimumHour: CGFloat = 28

    var body: some View {
        GeometryReader { proxy in
            let available = max(1, proxy.size.height - 2 * OLTimeline.inset)
            let count = CGFloat(max(1, hours.count - 1))
            if available / count >= Self.minimumHour {
                canvas(width: proxy.size.width, hourHeight: available / count)
                    .padding(.vertical, OLTimeline.inset)
            } else {
                // A landscape iPad's: whole hours from an hour before now,
                // so the hour at the top and the foot both show whole.
                let shown = max(1, (available / Self.minimumHour).rounded(.down))
                let hourHeight = available / shown
                ScrollView {
                    canvas(width: proxy.size.width, hourHeight: hourHeight)
                        .padding(.vertical, OLTimeline.inset)
                }
                .scrollIndicators(.hidden)
                .scrollPosition($position)
                .onAppear { position.scrollTo(y: CGFloat(firstHour(shown: Int(shown)) - hours.lowerBound) * hourHeight) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today’s hours")
        .accessibilityIdentifier("work.day")
    }

    /// The hour a scrolling column opens on: the one before now, as far
    /// down as leaves `shown` hours to its end.
    private func firstHour(shown: Int) -> Int {
        let hour = calendar.isDate(now, inSameDayAs: day) ? calendar.component(.hour, from: now) - 1 : hours.lowerBound
        return min(max(hours.lowerBound, hour), max(hours.lowerBound, hours.upperBound - shown))
    }

    private func canvas(width: CGFloat, hourHeight: CGFloat) -> some View {
        let offset = { (date: Date) -> CGFloat in self.offset(of: date, hourHeight: hourHeight) }
        let height = CGFloat(hours.count - 1) * hourHeight
        let railX = gutter + Self.railGap
        let leading = railX + Self.rail + Self.railGap
        let blocks = max(0, width - leading - OLTimeline.trailing)
        // A block's least height: a target's 28 pt, short of three quarters
        // of an hour, so a quarter hour's block never runs into the next hour's.
        let frames = OLTimeline.frames(items, top: offset, minimum: min(OLTimeline.minimumHeight, (hourHeight * 0.72).rounded()))
        let rail = RoundedRectangle(cornerRadius: 3, style: .continuous)
        let nowY: CGFloat? = calendar.isDate(now, inSameDayAs: day) ? offset(now) : nil
        return ZStack(alignment: .topLeading) {
            OLTimelineGrid(hours: hours, hourHeight: hourHeight, gutter: gutter)
            // The work recorded: flat segments down a rail, empty rail time
            // not worked, as the strip draws it across.
            ZStack(alignment: .top) {
                rail.fill(OL.sunken)
                ForEach(spans, id: \.self) { span in
                    let top = min(max(0, offset(span.start)), height)
                    Rectangle()
                        .fill(tint)
                        .frame(height: max(2, min(height, offset(span.end)) - top))
                        .offset(y: top)
                }
            }
            .frame(width: Self.rail, height: height, alignment: .top)
            .clipShape(rail)
            .offset(x: railX)
            .accessibilityHidden(true)
            if let y = nowY, y >= 0, y <= height {
                OLNowLine(now: now, gutter: gutter).offset(y: y - 1)
            }
            ForEach(items) { item in
                if let frame = frames[item.id] {
                    let column = (blocks + 2) / CGFloat(frame.count)
                    block(item, height: frame.height, width: max(0, column - 2))
                        .frame(width: max(0, column - 2), height: frame.height)
                        .offset(x: leading + CGFloat(frame.index) * column, y: frame.top)
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    /// A slot as the timeline draws it: done work drawn, the rest a button
    /// that opens it.
    @ViewBuilder private func block(_ item: OLTimelineItem, height: CGFloat, width: CGFloat) -> some View {
        let drawn = OLTimelineBlock(item: item, height: height, width: width, calendar: calendar)
        if item.kind == .done || item.taskID == nil {
            drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
        } else {
            Button { open(item) } label: { drawn }
                .buttonStyle(OLRowPressStyle())
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
        }
    }

    /// Wall-clock hours down the grid, anything before the day at its top
    /// and anything after it at 24:00.
    private func offset(of date: Date, hourHeight: CGFloat) -> CGFloat {
        let hour: Double
        if date <= day {
            hour = 0
        } else if !calendar.isDate(date, inSameDayAs: day) {
            hour = 24
        } else {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        }
        return CGFloat(hour - Double(hours.lowerBound)) * hourHeight
    }

    /// The hours for a day: 07:00 to 21:00, earlier or later for work or a
    /// slot outside them, as the strip's bounds.
    static func hours(spans: [OLDayStrip.Span], items: [OLTimelineItem], now: Date, calendar: Calendar) -> ClosedRange<Int> {
        let all = spans + items.map { OLDayStrip.Span(start: $0.start, end: $0.end) }
        let bounds = OLDayStrip.bounds(for: all, now: now, calendar: calendar)
        let day = calendar.startOfDay(for: now)
        let first = Int((bounds.from.timeIntervalSince(day) / 3600).rounded(.down))
        let last = Int((bounds.to.timeIntervalSince(day) / 3600).rounded(.up))
        return max(0, first)...min(24, max(first + 1, last))
    }
}

/// What the column's rail and blocks are: "Worked" beside a segment,
/// "Planned" beside a block's outline, for the eye; VoiceOver hears each
/// block named.
struct OLDayColumnKey: View {
    var tint: Color = OL.accentRing

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(tint).frame(width: 6, height: 12)
                Text("Worked")
            }
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(OL.surface)
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(OL.ink.opacity(0.3), lineWidth: 1)
                    }
                    .frame(width: 16, height: 12)
                Text("Planned")
            }
        }
        .font(OLFont.meta)
        .foregroundStyle(OL.muted)
        .accessibilityHidden(true)
    }
}
