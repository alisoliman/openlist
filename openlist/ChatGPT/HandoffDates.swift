//
//  HandoffDates.swift
//  openlist
//

import SwiftUI

/// A single control works in either direction. Set a length first, or
/// pick two dates and the length reflects the interval in calendar days.
struct StayLength: View {
    @Binding var answer: HandoffFieldValue
    @Environment(\.calendar) private var calendar

    var body: some View {
        let count = answer.nights ?? 0
        return HandoffCounter(label: "Number of nights", value: Binding(get: { answer.nights ?? 0 }, set: { value in
            if value > 0 { answer.setNights(value, calendar: calendar) }
            else { answer.nights = nil; answer.end = nil }
        }), range: 0...365, display: count == 0 ? "Nights" : count == 1 ? "1 night" : "\(count) nights")
        .accessibilityIdentifier("handoff.nights")
    }
}

/// The calendar and the length edit the same temporary answer. No selection
/// is implied by opening a popover, browsing a month, or pressing Escape.
struct HandoffStayPicker: View {
    @Binding var answer: HandoffFieldValue
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var type

    private var arrival: Date? { answer.localDay(answer.start, in: calendar) }
    private var range: ClosedRange<Date>? { answer.stayRange(in: calendar) }
    private var latest: Date? {
        guard range == nil, let arrival else { return nil }
        return calendar.date(byAdding: .day, value: 365, to: arrival)
    }

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        VStack(spacing: 14) {
            layout {
                Group {
                    if let range {
                        Text(range.lowerBound..<range.upperBound, format: .interval.day().month(.abbreviated))
                    } else {
                        Text(arrival == nil ? "Choose check-in" : "Choose check-out")
                    }
                }
                .font(HandoffStyle.label)
                .accessibilityAddTraits(.isHeader)
                if !type.isAccessibilitySize { Spacer(minLength: 0) }
                StayLength(answer: $answer)
            }
            CalendarMonthPicker(selection: range?.upperBound ?? arrival, calendar: calendar,
                                earliest: calendar.startOfDay(for: .now), latest: latest, interval: range) {
                answer.pickStayDay($0, calendar: calendar)
            }
        }
    }
}
