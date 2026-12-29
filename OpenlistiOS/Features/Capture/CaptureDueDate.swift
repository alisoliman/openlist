//
//  CaptureDueDate.swift
//  OpenlistiOS
//

import Foundation

/// A date picked in Capture, distinct from accepting a typed or default date.
enum CaptureDueDate: Equatable, Codable {
    case automatic
    case chosen(Date, includesTime: Bool)
    /// That day's evening, Tonight (`TaskWhen.evening`), no time of its own.
    case evening(Date)
    /// That day's evening at a time of its own ("tonight 8pm").
    case eveningAt(Date)
    case someday
    case cleared

    /// The date sheet's choice as Capture keeps it.
    init(_ when: TaskWhen, calendar: Calendar) {
        if when.isSomeday {
            self = .someday
        } else if let date = when.date {
            if when.isEvening {
                self = when.includesTime ? .eveningAt(date) : .evening(calendar.startOfDay(for: date))
            } else {
                self = .chosen(date, includesTime: when.includesTime)
            }
        } else {
            self = .cleared
        }
    }

    func snapshot(_ parse: CaptureParse, defaultDay: Date?, calendar: Calendar,
                  defaultSomeday: Bool = false, labels: [String] = []) -> CaptureSnapshot {
        var snapshot = parse.snapshot(labels: labels)
        let picked: TaskWhen
        switch self {
        case .automatic:
            // A task typed for tomorrow keeps its day. Removing that word
            // restores the page's default, including Someday.
            if snapshot.date == nil, !snapshot.isSomeday {
                if defaultSomeday, parse.schedule == nil {
                    snapshot.isSomeday = true
                } else if let defaultDay {
                    snapshot.date = calendar.startOfDay(for: defaultDay)
                }
            }
            return snapshot
        case let .chosen(date, includesTime):
            picked = includesTime ? TaskWhen(date: date, includesTime: true) : .day(date, calendar: calendar)
        case let .evening(day):
            picked = .evening(of: day, calendar: calendar)
        case let .eveningAt(moment):
            picked = TaskWhen(date: moment, includesTime: true, isEvening: true)
        case .someday: picked = .someday
        case .cleared: picked = .unscheduled
        }
        snapshot.apply(picked, over: parse.schedule, calendar: calendar)
        return snapshot
    }

    /// Editing the title or other metadata keeps the picked date. A newly
    /// typed day or time takes over from the picked date. Deleting superseded
    /// date words keeps the choice, including an explicitly cleared date.
    func afterEditing(from old: CaptureParse, to new: CaptureParse) -> Self {
        func tokens(_ parse: CaptureParse) -> [String] {
            parse.marks.filter {
                $0.kind == .date || $0.kind == .time || ((self == .cleared || self == .someday) && $0.kind == .repeatRule)
            }.map { $0.kind.rawValue + ":" + $0.raw.lowercased() }
        }
        let previous = tokens(old)
        return tokens(new).allSatisfy { previous.contains($0) } ? self : .automatic
    }
}
