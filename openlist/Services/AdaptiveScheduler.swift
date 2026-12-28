import Foundation

/// A list's hours as spans of time: each day's windows less its breaks.
enum AdaptiveScheduler {
    private struct Span {
        var start: Date
        var end: Date
    }

    static func availabilityIntervals(for category: AvailabilityCategory, preferences: CalendarPreferences,
                                      from: Date, to: Date, calendar: Calendar = .current) -> [DateInterval] {
        availableSpans(profile: preferences.profile(for: category), from: from, to: to, calendar: calendar)
            .map { DateInterval(start: $0.start, end: $0.end) }
    }

    private static func availableSpans(profile: AvailabilityProfile, from start: Date, to end: Date, calendar: Calendar) -> [Span] {
        var result: [Span] = []
        var day = calendar.startOfDay(for: start)
        while day < end {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let windows = profile.windows(on: day, calendar: calendar)
            let breaks = profile.breaks(on: day, calendar: calendar)
            func spans(_ windows: [AvailabilityWindow]) -> [Span] {
                windows.compactMap { window in
                    guard window.startMinute >= 0, window.endMinute <= 1440,
                          window.startMinute < window.endMinute else { return nil }
                    func time(_ minute: Int) -> Date {
                        if minute == 1440 { return next }
                        // Wall-clock matching handles spring-forward gaps and fall-back repeats.
                        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0,
                                             of: day, matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward) ?? next
                    }
                    let span = Span(start: max(start, time(window.startMinute)), end: min(end, time(window.endMinute)))
                    return span.end > span.start ? span : nil
                }
            }
            result += subtract(merge(spans(breaks)), from: merge(spans(windows)))
            day = next
        }
        return merge(result)
    }

    private static func merge(_ spans: [Span]) -> [Span] {
        var result: [Span] = []
        for span in spans.filter({ $0.end > $0.start }).sorted(by: { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }) {
            if let last = result.last, span.start <= last.end {
                result[result.count - 1].end = max(last.end, span.end)
            } else { result.append(span) }
        }
        return result
    }

    private static func subtract(_ busy: [Span], from windows: [Span]) -> [Span] {
        var result: [Span] = []
        for window in windows {
            var cursor = window.start
            for obstacle in busy where obstacle.end > cursor && obstacle.start < window.end {
                if obstacle.start > cursor { result.append(Span(start: cursor, end: min(window.end, obstacle.start))) }
                cursor = max(cursor, obstacle.end)
                if cursor >= window.end { break }
            }
            if cursor < window.end { result.append(Span(start: cursor, end: window.end)) }
        }
        return result
    }
}
