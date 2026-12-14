//
//  UpNextWidget.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// Up next (`Widgets` artboard, medium): the ring and the Next block with ▶,
/// which starts Focus on it in the app, beside the day's open tasks with
/// their rings. While the work records, the eyebrow counts it and ▶ pauses.
/// Small is the column alone; the Lock Screen gets the next thing in words.
struct UpNextWidget: Widget {
    static let kind = WidgetKind.upNext

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: UpNextProvider()) { entry in
            FamilyEntryView(entry: entry) { family, style in
                UpNextWidgetView(entry: entry, family: family, style: style)
            } lock: { family in
                #if os(iOS)
                UpNextLockView(entry: entry, inline: family == .accessoryInline)
                #endif
            }
            .widgetURL(UpNextWidget.link(for: entry).url)
        }
        .configurationDisplayName("Up next")
        .description("What’s next today, with ▶ to start focus, and the day’s tasks to tick.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
        #else
        .supportedFamilies([.systemSmall, .systemMedium])
        #endif
        .contentMarginsDisabled()
    }

    /// The task Next shows, else Today.
    static func link(for entry: SnapshotEntry) -> WidgetLink {
        guard !entry.isPlaceholder, let id = DayNext(state: entry.state).taskID else { return .today }
        return .task(id)
    }
}

struct UpNextWidgetView: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if entry.isPlaceholder {
            OpenAppPrompt()
        } else if entry.state.isOutdated {
            OpenAppPrompt(isOutdated: true)
        } else {
            let state = entry.state
            let next = DayNext(state: state)
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        TodayRing(state: state, size: 36)
                        Spacer(minLength: 8)
                        PlayButton(next: next)
                    }
                    Spacer(minLength: 8)
                    NextBlock(next: next, titleSize: 15, titleLines: 3)
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    NextColumn(state: state, next: next)
                        .frame(width: 120, alignment: .leading)
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                    // Larger text takes a row's room (132 points high on a Mac).
                    DayRows(state: state, excluding: next.taskID, limit: typeSize > .large ? 3 : 4, compactTrailing: true)
                }
            }
        }
    }
}

/// The artboard's left column: the 36-point ring at the top, and at the foot
/// the eyebrow, the title in 14 semibold and ▶ eight points under it.
private struct NextColumn: View {
    let state: WidgetState
    let next: DayNext

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodayRing(state: state, size: 36)
            Spacer(minLength: 6)
            NextBlock(next: next, titleSize: 14, titleLines: next.canPlay ? 2 : 3)
            if next.canPlay {
                PlayButton(next: next)
                    .padding(.top, 8)
            }
        }
    }
}

#if RENDER_UPNEXT
extension UpNextWidget {
    static var renderCases: [RenderCase] {
        let families: [WidgetFamily] = [.systemSmall, .systemMedium]
        let view = { (entry: SnapshotEntry, family: WidgetFamily, style: WidgetStyle) in
            UpNextWidgetView(entry: entry, family: family, style: style)
        }
        return RenderCase.families("upnext", families, view: view)
            + RenderCase.families("upnext", families, state: "closing", entry: .artboard(pending: [.ticking("Reply to Manar")]), view: view)
            + RenderCase.families("upnext", families, state: "ticked", entry: .artboard(ticked: ["Reply to Manar"]), view: view)
            + RenderCase.families("upnext", families, state: "working", entry: .artboard(work: .working), view: view)
            + RenderCase.families("upnext", families, state: "paused", entry: .artboard(work: .paused), view: view)
            + RenderCase.families("upnext", families, state: "clear", entry: .artboard(clear: true), view: view)
    }
}
#endif
