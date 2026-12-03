//
//  WorkTodayCard.swift
//  OpenlistiOS
//

import SwiftUI

/// The Work tab's hero: the minutes worked today, large in the tab's amber,
/// over the day drawn as a strip with each session filled in where it fell
/// and now as a tick (ios-taste: show data, don't list it). One line says
/// what's running, or when the last work ended. Before anything is
/// recorded the strip is the empty skeleton of the day to come.
struct WorkTodayCard: View {
    let now: Date
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let calendar = env.settings.calendar
        let today = WorkToday(env: env, now: now, calendar: calendar)
        let bounds = OLDayStrip.bounds(for: today.spans, now: now, calendar: calendar)
        let tint = PhoneTab.work.identity.text
        OLCard(padding: 16, spacing: 10) {
            OLModuleLabel("Worked today", symbol: "timer", tint: tint)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    figure(today, tint: tint)
                    Spacer(minLength: 0)
                    caption(today, alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 4) {
                    figure(today, tint: tint)
                    caption(today, alignment: .leading)
                }
            }
            OLDayStrip(spans: today.spans, from: bounds.from, to: bounds.to, now: now, tint: tint, calendar: calendar)
                .padding(.top, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Worked today")
        .accessibilityValue("\(today.minutes > 0 ? OLEstimateSlider.spoken(today.minutes) : "No time yet"). \(today.sentence(calendar: calendar))")
        .accessibilityIdentifier("work.today")
    }

    private func figure(_ today: WorkToday, tint: Color) -> some View {
        let minutes = today.minutes
        return OLHeroMetric(minutes < 60 ? "\(minutes)" : "\(minutes / 60):\(String(format: "%02d", minutes % 60))",
                            value: Double(minutes), unit: minutes < 60 ? "min" : "h", tint: tint, scale: .stat)
    }

    private func caption(_ today: WorkToday, alignment: TextAlignment) -> some View {
        Text(today.sentence(calendar: env.settings.calendar))
            .font(OLFont.meta)
            .foregroundStyle(OL.muted)
            .multilineTextAlignment(alignment)
            .lineLimit(2)
    }
}

/// Today's recorded work: each session's span, cut to the day, and the
/// minutes they add up to.
@MainActor
struct WorkToday {
    var spans: [OLDayStrip.Span] = []
    var minutes = 0
    /// The task under way and when it started, if one is running.
    var running: (title: String, since: Date)?
    var lastEnd: Date?

    init(env: PhoneEnvironment, now: Date, calendar: Calendar) {
        let dayStart = calendar.startOfDay(for: now)
        var total = 0.0
        for session in env.store.workSessions() where session.startedAt < now {
            let recorded = env.calendar.recordedMinutes(for: session, now: now)
            let end = min(now, session.startedAt.addingTimeInterval(recorded * 60))
            let start = max(dayStart, session.startedAt)
            guard end > start else { continue }
            spans.append(OLDayStrip.Span(start: start, end: end))
            total += end.timeIntervalSince(start) / 60
            if session.endedAt == nil, session.id == env.calendar.activeSession?.id {
                running = (session.title, session.startedAt)
            } else if lastEnd.map({ end > $0 }) ?? true {
                lastEnd = end
            }
        }
        spans.sort { $0.start < $1.start }
        minutes = Int(total.rounded(.down))
    }

    /// "Draft Q3 OKRs since 10:00", "2 sessions, the last ended 15:20", or
    /// that nothing's recorded yet.
    func sentence(calendar: Calendar) -> String {
        if let running { return "\(running.title) since \(CompactText.clock(running.since, calendar: calendar))" }
        guard let lastEnd else { return "Nothing recorded yet" }
        let count = spans.count == 1 ? "1 session" : "\(spans.count) sessions"
        return "\(count), the last ended \(CompactText.clock(lastEnd, calendar: calendar))"
    }
}
