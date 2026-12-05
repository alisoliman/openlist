//
//  WorkTodayCard.swift
//  OpenlistiOS
//

import SwiftUI

/// The minutes worked today, in the tab's colour, over the day drawn as a
/// strip with each session filled in where it fell and now as a hairline
/// (ios-taste: show data, don't list it), and a line saying when the work
/// under way started, or when the last ended. Before anything is recorded
/// the strip is the empty skeleton of the day to come.
///
/// With nothing in hand it is the Work tab's hero card, the minutes at stat
/// size. With work in hand it is that card's foot (`TodayScheduleCard`'s
/// footer), under the work it names, so one card holds the session and the
/// day: the minutes a step down, beside its label, and the running line
/// without the title the card already shows.
///
/// On a wide iPad, with `day`'s slots, the strip grows into the day's hours
/// (`OLDayColumn`), filling the height it's given: a card of its own under
/// the work's, the minutes on one line over it.
struct WorkTodayCard: View {
    let now: Date
    /// The foot of the work's card rather than a card of its own.
    var isFooter = false
    /// The day's planned slots, to draw the hours as a column rather than
    /// the strip.
    var day: [OLTimelineItem]?
    /// The minutes on one line, as the foot sets them: under a card that
    /// names the work.
    var isCompact = false
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let calendar = env.settings.calendar
        let today = WorkToday(env: env, now: now, calendar: calendar)
        let tint = PhoneTab.work.identity.text
        let summary = VStack(alignment: .leading, spacing: isFooter ? 12 : 10) {
            if isFooter || isCompact {
                summaryLine(today, tint: tint)
            } else {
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
            }
            if day == nil {
                let bounds = OLDayStrip.bounds(for: today.spans, now: now, calendar: calendar)
                OLDayStrip(spans: today.spans, from: bounds.from, to: bounds.to, now: now, tint: tint, calendar: calendar)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Worked today")
        .accessibilityValue("\(today.minutes > 0 ? OLEstimateSlider.spoken(today.minutes) : "No time yet"). \(today.sentence(calendar: calendar, namesWork: !isCompact))")
        .accessibilityIdentifier("work.today")
        if isFooter {
            summary
        } else if let day {
            OLCard(padding: 16, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    summary
                    OLDayColumnKey(tint: tint)
                    OLDayColumn(items: day, spans: today.spans,
                                hours: OLDayColumn.hours(spans: today.spans, items: day, now: now, calendar: calendar),
                                day: calendar.startOfDay(for: now), now: now, tint: tint, calendar: calendar) { open($0) }
                        .frame(maxHeight: .infinity)
                        // The hours line up with the words over them, 10 pt into the grid.
                        .padding(.horizontal, -10)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        } else {
            OLCard(padding: 16, spacing: 0) { summary }
        }
    }

    /// A slot's tap: Working for the work under way, else its task.
    private func open(_ item: OLTimelineItem) {
        guard let taskID = item.taskID else { return }
        env.navigator.open(item.kind == .working ? .working : .taskDetail(taskID))
    }

    /// The foot's first line: "WORKED TODAY 40 min", and when the work
    /// started at its end, or under it where the line is narrow; at the
    /// largest sizes the label, the minutes and the line each on their own.
    private func summaryLine(_ today: WorkToday, tint: Color) -> some View {
        let label = OLModuleLabel("Worked today", symbol: "timer", tint: tint)
        let figure = Text(Self.minutes(today.minutes))
            .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
            .foregroundStyle(OL.ink)
            .contentTransition(.numericText(value: Double(today.minutes)))
        let lead = HStack(alignment: .firstTextBaseline, spacing: 8) {
            label
            figure.fixedSize()
        }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                lead
                Spacer(minLength: 0)
                caption(today, alignment: .trailing, namesWork: false).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                lead
                caption(today, alignment: .leading, namesWork: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                label
                figure
                caption(today, alignment: .leading, namesWork: false)
            }
        }
    }

    /// "40 min", "1 h 05".
    private static func minutes(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }

    private func figure(_ today: WorkToday, tint: Color) -> some View {
        let minutes = today.minutes
        return OLHeroMetric(minutes < 60 ? "\(minutes)" : "\(minutes / 60):\(String(format: "%02d", minutes % 60))",
                            value: Double(minutes), unit: minutes < 60 ? "min" : "h", tint: tint, scale: .stat)
    }

    private func caption(_ today: WorkToday, alignment: TextAlignment, namesWork: Bool = true) -> some View {
        Text(today.sentence(calendar: env.settings.calendar, namesWork: namesWork))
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

    /// "Draft Q3 OKRs since 10:00" ("Since 10:00" under a card that names
    /// the work), "2 sessions, the last ended 15:20", or that nothing's
    /// recorded yet.
    func sentence(calendar: Calendar, namesWork: Bool = true) -> String {
        if let running {
            let since = CompactText.clock(running.since, calendar: calendar)
            return namesWork ? "\(running.title) since \(since)" : "Since \(since)"
        }
        guard let lastEnd else { return "Nothing recorded yet" }
        let count = spans.count == 1 ? "1 session" : "\(spans.count) sessions"
        return "\(count), the last ended \(CompactText.clock(lastEnd, calendar: calendar))"
    }
}
