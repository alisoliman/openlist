//
//  AgendaWidget.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// Agenda (`Widgets` artboard, large): "Saturday" and "5 December", the
/// day's meetings and planned tasks as tinted blocks with their times, the
/// red now line between them, and "No time yet" with the tasks that have no
/// time. Extra large, on the Mac, is the week in seven such columns.
struct AgendaWidget: Widget {
    static let kind = WidgetKind.agenda

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: AgendaProvider()) { entry in
            WidgetEntryView(entry: entry) { family, style in
                AgendaWidgetView(entry: entry, family: family, style: style)
            }
            .widgetURL(WidgetLink.calendar.url)
        }
        .configurationDisplayName("Agenda")
        .description("Today’s schedule, untimed tasks and a shortcut to this week.")
        #if os(iOS)
        .supportedFamilies([.systemLarge])
        #else
        .supportedFamilies([.systemLarge, .systemExtraLarge])
        #endif
        .contentMarginsDisabled()
    }
}

/// The rest of the agenda opens Calendar. Its week link takes you to all
/// open tasks for this week, including deadlines without a calendar slot.
private struct AgendaWeekLink: View {
    @Environment(\.widgetStyle) private var style
    var header = false

    var body: some View {
        Link(destination: WidgetLink.thisWeek.url) {
            HStack(spacing: 4) {
                Text("This week")
                    .widgetFont(header ? 17 : 13, header ? .bold : .semibold)
                Image(systemName: "chevron.forward")
                    .widgetFont(11, .semibold)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .foregroundStyle(header ? style.ink : style.sub)
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("This week in Upcoming")
    }
}

struct AgendaWidgetView: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle

    var body: some View {
        if entry.isPlaceholder {
            OpenAppPrompt()
        } else if family == .systemExtraLarge {
            AgendaWeek(state: entry.state)
        } else {
            AgendaDayView(state: entry.state)
        }
    }
}

// MARK: - Day

private struct AgendaDayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: WidgetState
    @Environment(\.widgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let plan = AgendaDayPlan(state: state)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(WidgetFormat.weekdayName(state.now, calendar: state.calendar))
                        .widgetFont(17, .bold)
                    Text(dayMonth)
                        .widgetFont(13)
                        .foregroundStyle(style.sub)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                AgendaWeekLink()
            }
            GeometryReader { proxy in
                let untimedRows = plan.blocks.isEmpty ? min(plan.untimed.count, 8) : min(plan.untimed.count, 2)
                let scale = WidgetType.scale(typeSize)
                let bottom: CGFloat = untimedRows == 0 ? 0 : 8 + 16 * scale + 8 + TaskLine.height(typeSize) * CGFloat(untimedRows)
                let fit = plan.fitting(height: max(0, proxy.size.height - bottom), spacing: 8, lineHeight: 18)
                VStack(alignment: .leading, spacing: 8) {
                    if plan.blocks.isEmpty {
                        Text(plan.untimed.isEmpty ? "Nothing planned today" : "No meetings today")
                            .widgetFont(13)
                            .foregroundStyle(style.sub)
                    }
                    ForEach(Array(fit.blocks.enumerated()), id: \.element.id) { index, block in
                        if index == fit.nowIndex { NowLine() }
                        AgendaBlock(block: block)
                            .transition(.opacity)
                    }
                    if let line = fit.nowIndex, line == fit.blocks.count, !fit.blocks.isEmpty { NowLine() }
                    Spacer(minLength: 0)
                    if untimedRows > 0 {
                        Text("No time yet")
                            .widgetFont(12, .semibold)
                            .foregroundStyle(style.sub)
                            .accessibilityAddTraits(.isHeader)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(plan.untimed.prefix(untimedRows), id: \.occurrenceID) { item in
                                TaskLine(item: item, state: state, showsTrailing: false)
                                    .transition(.widgetRow(reduceMotion: reduceMotion))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .animation(.widgetList(reduceMotion: reduceMotion), value: fit.blocks.map(\.id) + plan.untimed.map(\.id.uuidString))
            }
        }
    }

    /// "5 December".
    private var dayMonth: String {
        "\(state.calendar.component(.day, from: state.now)) \(WidgetFormat.monthName(state.now, calendar: state.calendar))"
    }
}

/// A meeting in its calendar's wash with its words in the deep hue, a
/// planned task in the ink's: "Morning coffee with Robin · 10:30".
private struct AgendaBlock: View {
    let block: AgendaDayPlan.Block
    var titleSize: CGFloat = 12
    @Environment(\.widgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let title = Text(block.title).font(WidgetType.font(titleSize, .semibold, typeSize: typeSize))
        let time = Text(" · \(block.time)").font(WidgetType.font(titleSize, .medium, digits: true, typeSize: typeSize))
        Text("\(title)\(time.foregroundStyle(style.eventText(block.calendarHex).opacity(0.8)))")
            .foregroundStyle(style.eventText(block.calendarHex))
            .strikethrough(block.isDone)
            .lineLimit(block.height >= 56 ? 3 : block.height >= 44 ? 2 : 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: block.height, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(style.eventFill(block.calendarHex)))
            .overlay {
                if block.isActive {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(style.ink, lineWidth: 1.5)
                }
            }
            .opacity(block.isDone ? 0.5 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(block.title), \(block.time)\(block.isDone ? ", done" : "")")
    }
}

/// The canvas's red now line, 2 points, rounded.
private struct NowLine: View {
    @Environment(\.widgetStyle) private var style

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(style.nowLine)
            .frame(height: 2)
            .padding(.vertical, 4)
            .accessibilityLabel("Now")
    }
}

// MARK: - Week

/// The Mac's extra large: Monday to Sunday, each day's blocks under its name,
/// today's on a well with the now line.
private struct AgendaWeek: View {
    let state: WidgetState
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let days = AgendaLayout.week(snapshot: state.snapshot, now: state.now, calendar: state.calendar)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                AgendaWeekLink(header: true)
                Spacer()
                if let first = days.first?.date {
                    Text(WidgetFormat.weekRange(from: first, calendar: state.calendar))
                        .widgetFont(13)
                        .foregroundStyle(style.sub)
                }
            }
            HStack(alignment: .top, spacing: 4) {
                ForEach(days) { day in
                    WeekColumn(day: day, state: state)
                }
            }
        }
    }
}

private struct WeekColumn: View {
    let day: AgendaDay
    let state: WidgetState
    @Environment(\.widgetStyle) private var style

    /// Blocks a column holds before "N more".
    private static let shown = 5

    var body: some View {
        let events = day.events.sorted { $0.start < $1.start }
        let visible = Array(events.prefix(Self.shown))
        // Today's now line goes before the first block still to start.
        let now = day.isToday ? (visible.firstIndex { $0.start > state.now } ?? visible.count) : nil
        VStack(alignment: .leading, spacing: 3) {
            Text(day.label)
                .widgetFont(12, day.isToday ? .bold : .semibold, digits: true)
                .foregroundStyle(day.isToday ? style.ink : style.sub)
                .padding(.bottom, 2)
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, event in
                if index == now { WeekNowLine() }
                WeekBlock(event: event, calendar: state.calendar)
            }
            if now == visible.count, !visible.isEmpty { WeekNowLine() }
            if events.count > Self.shown {
                Text("\(events.count - Self.shown) more")
                    .widgetFont(10.5, .medium, digits: true)
                    .foregroundStyle(style.sub)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if day.isToday { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(style.well) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AgendaLayout.summary(for: day))
    }
}

/// A day's block in the week: its time over its title in two lines, tinted
/// as the day's blocks are, with little padding so the narrow column keeps
/// the words.
private struct WeekBlock: View {
    let event: WidgetSnapshot.AgendaEvent
    let calendar: Calendar
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let hex = event.kind == .task ? nil : event.accentHex
        VStack(alignment: .leading, spacing: 1) {
            Text(WidgetFormat.clock(event.start, calendar: calendar))
                .widgetFont(9.5, .medium, digits: true)
                .opacity(0.8)
            Text(event.title)
                .widgetFont(10.5, .semibold)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(style.eventText(hex))
        .strikethrough(event.isCompleted)
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(style.eventFill(hex)))
        .opacity(event.isCompleted ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// The now line in today's column.
private struct WeekNowLine: View {
    @Environment(\.widgetStyle) private var style

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(style.nowLine)
            .frame(height: 1.5)
            .padding(.vertical, 1)
            .accessibilityLabel("Now")
    }
}

#if RENDER_AGENDA
extension AgendaWidget {
    static var renderCases: [RenderCase] {
        let view = { (entry: SnapshotEntry, family: WidgetFamily, style: WidgetStyle) in
            AgendaWidgetView(entry: entry, family: family, style: style)
        }
        return [RenderCase("agenda", .systemLarge, view: view),
                RenderCase("agenda", .systemLarge, state: "working", entry: .artboard(work: .working, at: 14.5), view: view),
                RenderCase("agenda", .systemLarge, state: "evening", entry: .artboard(at: 19), view: view),
                RenderCase("agenda", .systemLarge, state: "clear", entry: .artboard(clear: true), view: view),
                RenderCase("agenda", .systemExtraLarge, view: view)]
    }
}
#endif
