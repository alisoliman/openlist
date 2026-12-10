//
//  TodayWidget.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// Today (`Widgets` artboard, small): the day's ring top left, "Next ·
/// 14:00" and the next thing in bold. Medium adds the day's open tasks to
/// tick; large is Today in full, with Tonight and what's done.
struct TodayWidget: Widget {
    static let kind = WidgetKind.today

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: TodayPlanProvider()) { entry in
            FamilyEntryView(entry: entry) { family, style in
                TodayWidgetView(entry: entry, family: family, style: style)
            } lock: { family in
                #if os(iOS)
                TodayLockView(entry: entry)
                #endif
            }
            .widgetURL(WidgetLink.today.url)
        }
        .configurationDisplayName("Today")
        .description("Your day’s ring and what’s next. Tick tasks off without opening the app.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
        #else
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        #endif
        .contentMarginsDisabled()
    }
}

struct TodayWidgetView: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle

    var body: some View {
        if entry.isPlaceholder {
            OpenAppPrompt()
        } else if entry.state.isOutdated {
            OpenAppPrompt(isOutdated: true)
        } else {
            let state = entry.state
            let next = DayNext(state: state)
            switch family {
            case .systemSmall: TodaySmall(state: state, next: next)
            case .systemMedium: TodayMedium(state: state, next: next)
            default: TodayLarge(state: state, next: next)
            }
        }
    }
}

// MARK: - Families

/// The artboard's Today: the 44-point ring, and at the foot the eyebrow over
/// the next thing in 15 semibold.
private struct TodaySmall: View {
    let state: WidgetState
    let next: DayNext

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodayRing(state: state, size: 44)
            Spacer(minLength: 8)
            NextBlock(next: next, titleSize: 15, titleLines: 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The ring and Next on the left, as Up next's column, and the rest of the
/// day's open tasks to tick on the right.
private struct TodayMedium: View {
    let state: WidgetState
    let next: DayNext
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                TodayRing(state: state, size: 36)
                Spacer(minLength: 6)
                NextBlock(next: next, titleSize: 14, titleLines: 3)
            }
            .frame(width: 120, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            // Larger text takes a row's room (132 points high on a Mac).
            DayRows(state: state, excluding: next.taskID, limit: typeSize > .large ? 3 : 4, compactTrailing: true)
        }
    }
}

/// Today in full: the ring and the date, Next with its ▶, the day's open
/// tasks, Tonight's under the moon, and the count done.
private struct TodayLarge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: WidgetState
    let next: DayNext
    @Environment(\.widgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let progress = state.dayProgress
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                TodayRing(state: state, size: 44)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(WidgetFormat.weekdayName(state.now, calendar: state.calendar))
                        .widgetFont(17, .bold)
                    Text(dayMonth)
                        .widgetFont(13)
                        .foregroundStyle(style.sub)
                }
                .accessibilityElement(children: .combine)
            }
            HStack(alignment: .center, spacing: 12) {
                NextBlock(next: next, titleSize: 17, titleLines: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PlayButton(next: next, size: 36)
            }
            .padding(.top, 14)
            Rectangle().fill(style.line).frame(height: 1)
                .padding(.top, 12)
                .padding(.bottom, 6)
            // Larger text takes a row's room.
            DayRows(state: state, excluding: next.taskID, limit: typeSize > .large ? 4 : 6, showsTonight: true)
            Text(progress.done == 0 ? "Nothing done yet" : "\(progress.done) done today")
                .widgetFont(12, .medium, digits: true)
                .foregroundStyle(style.sub)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(progress.done)))
                .animation(.widgetList(reduceMotion: reduceMotion), value: progress.done)
                .padding(.top, 6)
        }
    }

    /// "5 December".
    private var dayMonth: String {
        "\(state.calendar.component(.day, from: state.now)) \(WidgetFormat.monthName(state.now, calendar: state.calendar))"
    }
}

#if RENDER_TODAY
extension TodayWidget {
    static var renderCases: [RenderCase] {
        let families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
        let view = { (entry: SnapshotEntry, family: WidgetFamily, style: WidgetStyle) in
            TodayWidgetView(entry: entry, family: family, style: style)
        }
        return RenderCase.families("today", families, view: view)
            + RenderCase.families("today", families, state: "closing", entry: .artboard(pending: [.ticking("Book Lisbon flights")]), view: view)
            + RenderCase.families("today", families, state: "ticked", entry: .artboard(ticked: ["Book Lisbon flights"]), view: view)
            + RenderCase.families("today", families, state: "working", entry: .artboard(work: .working), view: view)
            + RenderCase.families("today", families, state: "clear", entry: .artboard(clear: true), view: view)
            + [RenderCase("today", .systemSmall, state: "placeholder", entry: .placeholder, view: view)]
    }
}
#endif
