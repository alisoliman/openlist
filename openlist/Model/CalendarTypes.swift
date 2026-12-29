import Foundation

/// Availability is inherited from the containing list; tasks can override it.
enum AvailabilityCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case work, personal
    var id: String { rawValue }
    var title: String { self == .work ? "Work" : "Personal" }
}

nonisolated struct AvailabilityWindow: Codable, Hashable, Sendable {
    var startMinute: Int
    var endMinute: Int

    init(startMinute: Int, endMinute: Int) {
        self.startMinute = startMinute
        self.endMinute = endMinute
    }
}

nonisolated struct AvailabilityOverride: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var date: Date
    /// An empty array explicitly makes the date unavailable.
    var windows: [AvailabilityWindow]
    var breaks: [AvailabilityWindow] = []
}

nonisolated struct AvailabilityProfile: Codable, Equatable, Sendable {
    /// Calendar weekday numbers: Sunday = 1, Monday = 2, … Saturday = 7.
    var weekly: [Int: [AvailabilityWindow]]
    var breaks: [Int: [AvailabilityWindow]] = [:]
    var overrides: [AvailabilityOverride] = []

    static var workDefault: AvailabilityProfile {
        AvailabilityProfile(
            weekly: Dictionary(uniqueKeysWithValues: (2...6).map {
                ($0, [AvailabilityWindow(startMinute: 9 * 60, endMinute: 17 * 60)])
            }),
            breaks: Dictionary(uniqueKeysWithValues: (2...6).map {
                ($0, [AvailabilityWindow(startMinute: 12 * 60, endMinute: 13 * 60)])
            })
        )
    }

    static var personalDefault: AvailabilityProfile {
        AvailabilityProfile(weekly: Dictionary(uniqueKeysWithValues: (1...7).map {
            ($0, [AvailabilityWindow(startMinute: 18 * 60, endMinute: 21 * 60)])
        }))
    }

    /// The date's own hours, when an override sets them; the latest one wins.
    func override(on day: Date, calendar: Calendar) -> AvailabilityOverride? {
        overrides.last { calendar.isDate($0.date, inSameDayAs: day) }
    }

    /// The hours available on `day`: its override's, else its weekday's.
    func windows(on day: Date, calendar: Calendar) -> [AvailabilityWindow] {
        override(on: day, calendar: calendar)?.windows ?? weekly[calendar.component(.weekday, from: day), default: []]
    }

    /// The breaks on `day`: its override's, else its weekday's.
    func breaks(on day: Date, calendar: Calendar) -> [AvailabilityWindow] {
        override(on: day, calendar: calendar)?.breaks ?? breaks[calendar.component(.weekday, from: day), default: []]
    }
}

nonisolated struct CalendarPreferences: Codable, Equatable, Sendable {
    var defaultEstimateMinutes: Double = 30
    /// Read by nothing now. Saved settings and backups from every version hold both.
    var minimumSessionMinutes: Int = 25
    var horizonDays: Int = 28
    var work: AvailabilityProfile = .workDefault
    var personal: AvailabilityProfile = .personalDefault

    func profile(for category: AvailabilityCategory) -> AvailabilityProfile {
        category == .work ? work : personal
    }
}

/// Equatable, so a look at the calendars can tell whether anything changed:
/// whatever a screen reads of a meeting has to be kept here.
struct FixedBusyTime: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    /// Where the meeting is, as its calendar has it, for the details Today
    /// shows under the pointer.
    var location: String? = nil
    /// The name of the calendar it comes from.
    var calendarTitle: String? = nil
    /// Its calendar's colour as 0xRRGGBB, which Today's event lines draw as
    /// their bar.
    var colorHex: UInt32? = nil
    /// Time a calendar shows only as busy, with no title of its own, which
    /// the Mac Calendar stripes.
    var isBusyOnly = false

    /// Busy time of 20 hours or more, like Out of office or a holiday: no
    /// meeting to draw, but Plan keeps clear of it, so the Calendar names it
    /// in the day's header and Today beside its schedule.
    var isAllDayHold: Bool { end.timeIntervalSince(start) >= 20 * 3600 }
}

/// Equatable, so working out the calendar's blocks again, as every save does,
/// redraws no page for them when they come out as they were.
struct PlannedBlock: Identifiable, Equatable, Sendable {
    var id: String
    var taskID: UUID
    var occurrenceID: UUID
    var start: Date
    var end: Date
    var isPinned: Bool
    var placementID: UUID?
    var isActive: Bool = false
    var completionID: UUID? = nil
    var titleSnapshot: String? = nil
    var isTimeTracked: Bool = false
    /// A done block drawn at the slot it was planned in, stretched to any
    /// work past its ends, as the design's done placement, rather than where
    /// recorded work happened.
    var keepsSlot: Bool = false
    var isCompleted: Bool { completionID != nil }
    var durationMinutes: Double { max(0, end.timeIntervalSince(start) / 60) }
}

extension Array where Element == PlannedBlock {
    /// Match the current occurrence so a repeat's history never schedules its next task.
    var scheduledOccurrenceIDs: Set<UUID> {
        Set(lazy.filter { !$0.isCompleted && $0.end > $0.start }.map(\.occurrenceID))
    }
}
