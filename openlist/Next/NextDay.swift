//
//  NextDay.swift
//  openlist
//
//  The day it is, for what changes only with it, and the pages' clock.
//

import AppKit
import SwiftUI

/// The day it is. A row's words for a day ("Tomorrow", "Due Fri") and
/// Today's ring change only with it, so a view that reads `date` needs no
/// clock: it's drawn again when the day changes.
@Observable @MainActor
final class NXCurrentDay {
    /// A moment of the day, the same one until the day changes. Another time
    /// zone counts as a change: from New York to Panama in winter today starts
    /// at the same moment, but a day in July doesn't.
    private(set) var date: Date
    /// Counts the times the clock may have jumped.
    private var jumps = 0
    @ObservationIgnored private var zone = Calendar.current.timeZone
    @ObservationIgnored private let now: () -> Date

    init(now: @escaping () -> Date = { .now }) {
        self.now = now
        date = now()
        // Midnight, told on waking to a Mac that slept through it, waking the
        // same day, another time zone or clock setting, and coming to the
        // front, should one of those have gone by unseen.
        for (center, name) in [(NotificationCenter.default, Notification.Name.NSCalendarDayChanged),
                               (.default, .NSSystemTimeZoneDidChange), (.default, .NSSystemClockDidChange),
                               (.default, NSApplication.didBecomeActiveNotification),
                               (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.update()
                    self?.jumps += 1
                }
            }
        }
    }

    /// Reads the day again. Only a new one draws the rows.
    func update() {
        let now = now(), zone = Calendar.current.timeZone
        guard zone != self.zone || !Calendar.current.isDate(now, inSameDayAs: date) else { return }
        self.zone = zone
        date = now
    }

    /// The day a page drawn at `now` gives its rows: `date` while it's the same
    /// day, so a tick of the page's clock leaves them be, and `now` itself when
    /// the page finds a new day first.
    func date(for now: Date) -> Date { Calendar.current.isDate(now, inSameDayAs: date) ? date : now }

    /// The minute it is, which a page's clock counts from. A view that reads it
    /// is drawn again when the clock may have jumped.
    var minute: Date {
        _ = jumps
        let now = now()
        return Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
    }
}

/// `content` for the day it is. A change to something `content` reads draws
/// only `content` again, not the view around it.
struct NXDayView<Content: View>: View {
    @Environment(AppEnvironment.self) private var env
    @ViewBuilder let content: (Date) -> Content

    var body: some View { content(env.day.date) }
}

/// A page's clock: `content` is drawn at each whole minute, for that minute.
struct NXPageClock<Content: View>: View {
    @Environment(AppEnvironment.self) private var env
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        let day = env.day
        // A TimelineView sets its next tick ahead of time: after sleep it
        // comes up to a minute late, and once the clock is set back an hour,
        // an hour late. Counted from the minute it is, it starts again then
        // and draws at once.
        TimelineView(.periodic(from: day.minute, by: 60)) { context in
            content(context.now)
                // At midnight, the rest of the window moves on with the page.
                .onChange(of: context.now) { day.update() }
        }
    }
}
