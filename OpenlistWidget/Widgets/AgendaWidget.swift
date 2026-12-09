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
        .description("Today’s meetings and plan, and what has no time yet.")
        #if os(iOS)
        .supportedFamilies([.systemLarge])
        #else
        .supportedFamilies([.systemLarge, .systemExtraLarge])
        #endif
        .contentMarginsDisabled()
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
    let state: WidgetState
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let plan = AgendaDayPlan(state: state)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(WidgetFormat.weekdayName(state.now, calendar: state.calendar))
                    .font(.system(size: 17, weight: .bold))
                Spacer(minLength: 8)
                Text(dayMonth)
                    .font(.system(size: 13))
                    .foregroundStyle(style.sub)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            GeometryReader { proxy in
                let untimedRows = plan.blocks.isEmpty ? min(plan.untimed.count, 8) : min(plan.untimed.count, 2)
                let bottom: CGFloat = untimedRows == 0 ? 0 : 8 + 16 + 8 + 30 * CGFloat(untimedRows)
                let fit = plan.fitting(height: max(0, proxy.size.height - bottom), spacing: 8, lineHeight: 18)
                VStack(alignment: .leading, spacing: 8) {
                    if plan.blocks.isEmpty {
                        Text(plan.untimed.isEmpty ? "Nothing planned today" : "No meetings today")
                            .font(.system(size: 13))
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(style.sub)
                            .accessibilityAddTraits(.isHeader)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(plan.untimed.prefix(untimedRows), id: \.occurrenceID) { item in
                                TaskLine(item: item, state: state, showsTrailing: false)
                                    .transition(.widgetRow)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .animation(.smooth, value: fit.blocks.map(\.id) + plan.untimed.map(\.id.uuidString))
            }
        }
    }

    /// "5 December".
    private var dayMonth: String {
        "\(state.calendar.component(.day, from: state.now)) \(WidgetFormat.monthName(state.now, calendar: state.calendar))"
    }
}

/// A meeting in its calendar's wash with its words in the deep hue, a
/// planned task in the ink's: "Coffee Habits with Manar · 10:30".
private struct AgendaBlock: View {
    let block: AgendaDayPlan.Block
    var titleSize: CGFloat = 12
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let title = Text(block.title).font(.system(size: titleSize, weight: .semibold))
        let time = Text(" · \(block.time)").font(style.digits(titleSize, weight: .medium))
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
                Text("This week")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                if let first = days.first?.date {
                    Text(WidgetFormat.weekRange(from: first, calendar: state.calendar))
                        .font(.system(size: 13))
                        .foregroundStyle(style.sub)
                }
            }
            HStack(alignment: .top, spacing: 6) {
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

    var body: some View {
        let events = day.events.sorted { $0.start < $1.start }
        VStack(alignment: .leading, spacing: 4) {
            Text(day.label)
                .font(style.digits(12, weight: day.isToday ? .bold : .semibold))
                .foregroundStyle(day.isToday ? style.ink : style.sub)
                .padding(.bottom, 2)
            ForEach(events.prefix(6)) { event in
                let block = AgendaDayPlan.Block(
                    id: event.id, title: event.title, time: WidgetFormat.clock(event.start, calendar: state.calendar),
                    height: 34, calendarHex: event.kind == .task ? nil : event.accentHex, start: event.start, end: event.end,
                    taskID: event.taskID, isDone: event.isCompleted, isActive: event.isActive)
                AgendaBlock(block: block, titleSize: 10.5)
            }
            if events.count > 6 {
                Text("\(events.count - 6) more")
                    .font(style.digits(10.5))
                    .foregroundStyle(style.sub)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if day.isToday { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(style.well) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AgendaLayout.summary(for: day))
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
