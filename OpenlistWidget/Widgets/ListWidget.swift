//
//  ListWidget.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// List (`Widgets` artboard, small): the list's ring in its colour and its
/// name, then its open tasks to tick. Medium sets them in two columns, large
/// shows the list at length, with what's done when the configuration asks.
struct ListWidget: Widget {
    static let kind = WidgetKind.lists

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: ListWidgetIntent.self, provider: ListProvider()) { entry in
            WidgetEntryView(entry: entry) { family, style in
                ListWidgetView(entry: entry, family: family, style: style)
            }
            .widgetURL((entry.selectedList.map { WidgetLink.list($0.id) } ?? .today).url)
        }
        .configurationDisplayName("List")
        .description("A list you pick: its ring and its tasks to tick.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct ListWidgetView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if entry.isPlaceholder {
            OpenAppPrompt()
        } else if let list = entry.selectedList {
            let state = entry.state
            let open = list.openItems.filter { !$0.isCompleted || state.isClosing($0) }
            let done = entry.list?.showsCompleted == true ? list.doneItems : []
            VStack(alignment: .leading, spacing: 0) {
                ListHeader(list: list, showsCount: family != .systemSmall)
                    .padding(.bottom, 10)
                if open.isEmpty, done.isEmpty {
                    Text(list.doneCount > 0 ? "All done" : "Nothing here yet")
                        .widgetFont(14)
                        .foregroundStyle(style.sub)
                        .frame(height: 30)
                } else {
                    switch family {
                    case .systemSmall:
                        rows(Array((open + done).prefix(3)), state: state, links: false)
                    case .systemMedium:
                        // Two even columns, the first the longer.
                        let shown = Array((open + done).prefix(6))
                        let split = (shown.count + 1) / 2
                        HStack(alignment: .top, spacing: 16) {
                            rows(Array(shown.prefix(split)), state: state, links: true)
                            rows(Array(shown.dropFirst(split)), state: state, links: true)
                        }
                    default:
                        // Larger text takes a row's room.
                        let fits = typeSize > .large ? 7 : 9
                        let shown = Array((open + done).prefix(fits))
                        rows(shown, state: state, links: true)
                        let hidden = list.openCount - open.prefix(fits).count
                        if hidden > 0 {
                            Text("\(hidden) more")
                                .widgetFont(12, .medium, digits: true)
                                .foregroundStyle(style.sub)
                                .padding(.leading, 28)
                                .padding(.top, 4)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                DayRing(fraction: 0, size: 18, color: style.faint)
                Spacer(minLength: 0)
                Text("No lists yet")
                    .widgetFont(14, .bold)
                Text("Make one in Openlist")
                    .widgetFont(13)
                    .foregroundStyle(style.sub)
            }
        }
    }

    private func rows(_ items: [WidgetSnapshot.Item], state: WidgetState, links: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items, id: \.occurrenceID) { item in
                TaskLine(item: item, state: state, showsTrailing: family == .systemLarge, linksTitle: links)
                    .transition(.widgetRow(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(.widgetList(reduceMotion: reduceMotion), value: items.map(\.occurrenceID))
    }
}

/// The list's ring, filled as its tasks are done, in the list's colour (the
/// only colour a widget draws besides red), and its name in 14 bold.
private struct ListHeader: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let list: WidgetSnapshot.ListSummary
    let showsCount: Bool
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let total = list.openCount + list.doneCount
        HStack(spacing: 8) {
            if list.isInbox {
                Image(systemName: "tray")
                    .widgetFont(13, .medium)
                    .frame(width: 18, height: 18)
            } else {
                DayRing(fraction: total == 0 ? 0 : Double(list.doneCount) / Double(total), size: 18,
                        color: style.listColor(list.accentHex))
            }
            Text(list.title)
                .widgetFont(14, .bold)
                .lineLimit(1)
            if showsCount {
                Spacer(minLength: 8)
                Text(list.openCount == 0 ? "Done" : "\(list.openCount) open")
                    .widgetFont(12, .regular, digits: true)
                    .foregroundStyle(style.sub)
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(list.openCount)))
                    .animation(.widgetList(reduceMotion: reduceMotion), value: list.openCount)
            }
        }
        .frame(height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(list.title)
        .accessibilityValue("\(list.openCount) open, \(list.doneCount) done")
        .accessibilityAddTraits(.isHeader)
    }
}

#if RENDER_LIST
extension ListWidget {
    static var renderCases: [RenderCase] {
        let view = { (entry: SnapshotEntry, family: WidgetFamily, style: WidgetStyle) in
            ListWidgetView(entry: entry, family: family, style: style)
        }
        let side = ListSelection(listID: WidgetSnapshot.canvasListID(3))
        return RenderCase.families("list", [.systemSmall, .systemMedium, .systemLarge], entry: .artboard(list: side), view: view)
            + [RenderCase("list", .systemSmall, state: "closing", entry: .artboard(pending: [.ticking("Demo GIF")], list: side), view: view),
               RenderCase("list", .systemSmall, state: "ticked", entry: .artboard(ticked: ["Demo GIF"], list: side), view: view),
               RenderCase("list", .systemLarge, state: "completed",
                          entry: .artboard(list: ListSelection(listID: WidgetSnapshot.canvasListID(3), showsCompleted: true)), view: view)]
    }
}
#endif
