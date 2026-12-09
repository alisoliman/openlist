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
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle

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
                        .font(.system(size: 14))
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
                        let shown = Array((open + done).prefix(9))
                        rows(shown, state: state, links: true)
                        let hidden = list.openCount - open.prefix(9).count
                        if hidden > 0 {
                            Text("\(hidden) more")
                                .font(style.digits(12, weight: .medium))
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
                    .font(.system(size: 14, weight: .bold))
                Text("Make one in Openlist")
                    .font(.system(size: 13))
                    .foregroundStyle(style.sub)
            }
        }
    }

    private func rows(_ items: [WidgetSnapshot.Item], state: WidgetState, links: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items, id: \.occurrenceID) { item in
                TaskLine(item: item, state: state, showsTrailing: family == .systemLarge, linksTitle: links)
                    .transition(.widgetRow)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(.smooth, value: items.map(\.occurrenceID))
    }
}

/// The list's ring, filled as its tasks are done, in the list's colour (the
/// only colour a widget draws besides red), and its name in 14 bold.
private struct ListHeader: View {
    let list: WidgetSnapshot.ListSummary
    let showsCount: Bool
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let total = list.openCount + list.doneCount
        HStack(spacing: 8) {
            if list.isInbox {
                Image(systemName: "tray")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18, height: 18)
            } else {
                DayRing(fraction: total == 0 ? 0 : Double(list.doneCount) / Double(total), size: 18,
                        color: style.listColor(list.accentHex))
            }
            Text(list.title)
                .font(.system(size: 14, weight: .bold))
                .lineLimit(1)
            if showsCount {
                Spacer(minLength: 8)
                Text(list.openCount == 0 ? "Done" : "\(list.openCount) open")
                    .font(style.digits(12, weight: .regular))
                    .foregroundStyle(style.sub)
                    .contentTransition(.numericText(value: Double(list.openCount)))
                    .animation(.smooth, value: list.openCount)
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
