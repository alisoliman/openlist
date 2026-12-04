//
//  OLWorkParts.swift
//  OpenlistiOS
//

import SwiftUI

// Working's and the Work tab's parts (session D of the ios-taste pass),
// kept here until they're promoted beside the foundation's components.

// MARK: - Day strip

/// A day's waking hours as a track, each span of recorded work filled in
/// where it fell and now as a tick (Calendar's lesson: time as space, so
/// empty track is time not worked). The first and last hours under its
/// ends. VoiceOver reads it through the figure beside it; the strip is
/// decorative.
struct OLDayStrip: View {
    struct Span: Hashable {
        let start: Date
        let end: Date
    }

    let spans: [Span]
    /// The track's first and last moments, on the hour.
    let from: Date
    let to: Date
    let now: Date
    var tint: Color = OL.accentRing
    var calendar: Calendar = .current
    /// Thick enough to read a session's span at a glance, not a sliver.
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 14

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = { (date: Date) -> CGFloat in position(date, width: width) }
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous).fill(OL.sunken)
                    ForEach(spans, id: \.self) { span in
                        let start = x(span.start)
                        Capsule(style: .continuous)
                            .fill(tint)
                            .frame(width: max(height, x(span.end) - start))
                            .offset(x: min(start, width - height))
                    }
                }
                .frame(height: height)
                .overlay(alignment: .leading) {
                    // Now: a tick standing past the track's edges.
                    Capsule(style: .continuous)
                        .fill(OL.ink)
                        .frame(width: 2, height: height + 8)
                        .offset(x: min(max(0, x(now) - 1), width - 2))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: height + 8)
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

    /// Where `date` falls along a track `width` wide.
    private func position(_ date: Date, width: CGFloat) -> CGFloat {
        let length = max(1, to.timeIntervalSince(from))
        return width * CGFloat(min(1, max(0, date.timeIntervalSince(from) / length)))
    }

    /// The track for a day: from the earlier of 07:00 and the first work's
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
