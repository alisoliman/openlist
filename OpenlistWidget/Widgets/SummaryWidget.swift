//
//  SummaryWidget.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// Summary, on the Mac: the day's ring with what's left, late, to file and
/// done, in the same quiet type as the rest; medium adds this week's
/// completions, a bar a day. The `Widgets` artboard has no Summary; this is
/// the 2030 ring and type on the counts it always showed, so a Summary on
/// someone's desktop keeps working.
struct SummaryWidget: Widget {
    static let kind = WidgetKind.summary

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SnapshotProvider()) { entry in
            WidgetEntryView(entry: entry) { family, style in
                SummaryWidgetView(entry: entry, family: family, style: style)
            }
            .widgetURL(WidgetLink.today.url)
        }
        .configurationDisplayName("Summary")
        .description("What’s left today, late, to file and done, and this week.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct SummaryWidgetView: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle

    var body: some View {
        if entry.isPlaceholder {
            OpenAppPrompt()
        } else if entry.state.isOutdated {
            // Counts days old would read as today's.
            OpenAppPrompt(isOutdated: true)
        } else if family == .systemSmall {
            SummaryCounts(state: entry.state)
        } else {
            HStack(spacing: 18) {
                SummaryCounts(state: entry.state)
                    .frame(width: 136)
                SummaryWeekBars(state: entry.state)
            }
        }
    }
}

/// The ring, then two rows of two counts: 20 semibold tabular figures over
/// 12-point words.
private struct SummaryCounts: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: WidgetState
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let snapshot = state.snapshot
        let progress = state.dayProgress
        VStack(alignment: .leading, spacing: 0) {
            TodayRing(state: state, size: 36)
            Spacer(minLength: 8)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    count(progress.total - progress.done, "left today")
                    count(snapshot.overdueCount, "late")
                }
                GridRow {
                    count(snapshot.inboxCount, "to file")
                    count(progress.done, "done")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func count(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value, format: .number)
                .widgetFont(20, .semibold, digits: true)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(value)))
                .animation(.widgetList(reduceMotion: reduceMotion), value: value)
            Text(label)
                .widgetFont(12)
                .foregroundStyle(style.sub)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(value == 0 ? 0.45 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }
}

/// This week, a bar a day in the ink, today's labelled in the ink.
private struct SummaryWeekBars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: WidgetState
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let days = SummaryWeek.days(activity: state.snapshot.activity, now: state.now, calendar: state.calendar)
        let total = days.reduce(0) { $0 + ($1.count ?? 0) }
        let best = max(1, days.compactMap(\.count).max() ?? 0)
        AppLink(.activity) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("This week")
                        .widgetFont(12, .semibold)
                        .foregroundStyle(style.sub)
                    Spacer(minLength: 0)
                    Text("\(total) done")
                        .widgetFont(12, .semibold, digits: true)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(total)))
                }
                GeometryReader { proxy in
                    let tallest = max(4, proxy.size.height - 18)
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(days) { day in
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(day.count == nil ? style.well : style.heat(day.count == 0 ? 0 : 4))
                                    .frame(height: max(4, tallest * CGFloat(day.count ?? 0) / CGFloat(best)))
                                    .widgetAccentable(day.isToday)
                                Text(day.letter)
                                    .widgetFont(11, day.isToday ? .bold : .medium)
                                    .foregroundStyle(day.isToday ? style.ink : style.faint)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .animation(.widgetList(reduceMotion: reduceMotion), value: days.map(\.count))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("This week, \(total) done")
        }
    }
}

#if RENDER_SUMMARY
extension SummaryWidget {
    static var renderCases: [RenderCase] {
        let view = { (entry: SnapshotEntry, family: WidgetFamily, style: WidgetStyle) in
            SummaryWidgetView(entry: entry, family: family, style: style)
        }
        return RenderCase.families("summary", [.systemSmall, .systemMedium], view: view)
    }
}
#endif
