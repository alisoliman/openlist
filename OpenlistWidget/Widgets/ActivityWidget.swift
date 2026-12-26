//
//  ActivityWidget.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// Activity (`Widgets` artboard, small): the ink heatmap of the last thirty
/// days, five to a column and today last, over "6-day streak". Medium
/// widens it to ten weeks and adds today's count.
struct ActivityWidget: Widget {
    static let kind = WidgetKind.activity

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SnapshotProvider(captures: 0)) { entry in
            WidgetEntryView(entry: entry) { family, style in
                ActivityWidgetView(entry: entry, family: family, style: style)
            }
            .widgetURL(WidgetLink.activity.url)
        }
        .configurationDisplayName("Activity")
        .description("What you’ve finished, day by day, and your streak.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct ActivityWidgetView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle

    var body: some View {
        let state = entry.state
        let columns = family == .systemSmall ? 6 : 14
        let cells = ActivityGrid.days(columns * 5, activity: state.snapshot.activity, now: state.now, calendar: state.calendar)
        let stats = ActivityStats(activity: state.snapshot.activity, now: state.now, calendar: state.calendar)
        VStack(alignment: .leading, spacing: 10) {
            Heatmap(cells: cells, columns: columns)
            HStack(alignment: .firstTextBaseline) {
                Text(streak(stats.streak))
                    .widgetFont(13, .semibold, digits: true)
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(stats.streak)))
                if family != .systemSmall {
                    Spacer(minLength: 8)
                    Text(stats.today == 0 ? "None done today" : "\(stats.today) done today")
                        .widgetFont(13, .regular, digits: true)
                        .foregroundStyle(style.sub)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(stats.today)))
                }
            }
            .lineLimit(1)
            .animation(.widgetList(reduceMotion: reduceMotion), value: [stats.streak, stats.today])
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func streak(_ days: Int) -> String {
        days == 0 ? (entry.isPlaceholder ? "Open Openlist" : "No streak yet") : "\(days)-day streak"
    }
}

/// The cells, four points apart, radius 4, filled down each column so the
/// newest day sits bottom right. A day's ink deepens with what was done.
private struct Heatmap: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let cells: [ActivityCell]
    let columns: Int
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let rows = 5
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(0..<rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        let index = column * rows + row
                        if index < cells.count {
                            let cell = cells[index]
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(style.heat(cell.band))
                                .aspectRatio(1, contentMode: .fit)
                                .widgetAccentable(cell.band >= 3)
                        }
                    }
                }
            }
        }
        .animation(.widgetList(reduceMotion: reduceMotion), value: cells.map(\.band))
        .accessibilityElement()
        .accessibilityLabel("Last \(cells.count) days")
        .accessibilityValue("\(cells.reduce(0) { $0 + ($1.count ?? 0) }) done, \(cells.count { ($0.count ?? 0) > 0 }) days with something done")
    }
}

#if RENDER_ACTIVITY
extension ActivityWidget {
    static var renderCases: [RenderCase] {
        let view = { (entry: SnapshotEntry, family: WidgetFamily, style: WidgetStyle) in
            ActivityWidgetView(entry: entry, family: family, style: style)
        }
        return RenderCase.families("activity", [.systemSmall, .systemMedium], view: view)
            + RenderCase.families("activity", [.systemSmall], state: "ticked", entry: .artboard(ticked: ["Reply to Robin"]), view: view)
    }
}
#endif
