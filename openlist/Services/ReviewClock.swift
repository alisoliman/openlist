//
//  ReviewClock.swift
//  openlist
//

import Foundation
import SwiftUI

/// What time it is for the Mac app: the system clock, unless a Debug or Dev
/// review session is pinned to a fixture's moment.
///
/// `OpenlistFixtureNow` in a review session's launch environment (an ISO 8601
/// moment, such as "2026-09-23T10:40:00") starts the app's clock there and
/// runs it on from launch, as the iPhone's `AppClock.pinned` does, so the Mac
/// opens on the same Wednesday morning as the phone's screenshots and undo
/// windows and "2 min ago" still move. Tools/capture-screens.sh sets it.
///
/// In Debug and Dev builds `Date.now`, below, reads this clock for all of the app's
/// own code, so Today, the calendar's now line, due chips, Activity and
/// everything the Store dates agree on the moment without each threading a
/// clock through. A `TimelineView` reports the system's time: read its
/// context's `now`, not its `date`. Outside a pinned review session the
/// offset is zero and every read is the system's.
nonisolated enum ReviewClock {
    /// How far the app's clock runs ahead of the system's, and whether a
    /// review session pinned it. Read once, at the first look at the time.
    private static let pin: (offset: TimeInterval, isPinned: Bool) = {
        #if DEBUG
        if ReviewSession.identifier != nil,
           let value = ProcessInfo.processInfo.environment["OpenlistFixtureNow"], let date = parse(value) {
            // `Date()`, not `.now`: that reads this.
            return (date.timeIntervalSince(Date()), true)
        }
        #endif
        return (0, false)
    }()

    /// Seconds to add to a system time for the app's.
    static var offset: TimeInterval { pin.offset }

    /// Whether a review session pinned the clock to a fixture's moment.
    static var isPinned: Bool { pin.isPinned }

    /// An ISO 8601 moment, read as the iPhone's `AppClock.parse` reads it: one
    /// without a zone ("2026-09-23T10:40:00") is in `timeZone`, so a
    /// screenshot shows the same clock time on any Mac.
    static func parse(_ value: String, timeZone: TimeZone = .current) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let date = local.date(from: value) { return date }
        }
        return nil
    }
}

#if DEBUG
extension Date {
    /// The app's clock (`ReviewClock`): Foundation's `Date.now` for the Mac
    /// app's code, moved to a pinned review session's moment. Declared in
    /// this module, it takes the place of Foundation's here; other modules
    /// and the system frameworks keep the system's.
    nonisolated static var now: Date { Date().addingTimeInterval(ReviewClock.offset) }
}
#endif

extension TimelineView.Context {
    /// The moment the view is drawn for, on the app's clock (`ReviewClock`).
    /// A pinned clock reads the time itself: a periodic schedule started at
    /// `.now` counts its entries from the pinned moment, so its `date` can
    /// fall up to a period behind the system's time.
    var now: Date { ReviewClock.isPinned ? .now : date }
}
