//
//  QuickAddWidget.swift
//  OpenlistWidget
//

import AppIntents
import SwiftUI
import WidgetKit

/// Quick add (`Widgets` artboard, small): a + in a quiet well over an ink
/// mic button. The + opens New task, the mic opens it listening. Medium sets
/// the Inbox's captures beside them, with "3 to file".
struct QuickAddWidget: Widget {
    static let kind = WidgetKind.quickAdd
    /// The captures its medium size shows, each with its age.
    static let captures = 3

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SnapshotProvider(captures: Self.captures)) { entry in
            WidgetEntryView(entry: entry) { family, style in
                QuickAddWidgetView(entry: entry, family: family, style: style)
            }
            // Widgets can't hold a text field: anywhere else opens New task.
            .widgetURL(WidgetLink.capture(listID: nil).url)
        }
        .configurationDisplayName("Quick capture")
        .description("Add a task, or say it. Shows what’s waiting in Inbox.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct QuickAddWidgetView: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let style: WidgetStyle

    var body: some View {
        if family == .systemSmall {
            // The artboard pads this one 14, not 16.
            QuickAddButtons()
                .padding(-2)
        } else {
            HStack(spacing: 16) {
                QuickAddButtons()
                    .frame(width: 128)
                    .padding(.vertical, -2)
                InboxColumn(entry: entry)
            }
        }
    }
}

/// The + well and the mic bar, ten points apart.
private struct QuickAddButtons: View {
    @Environment(\.widgetStyle) private var style

    var body: some View {
        VStack(spacing: 10) {
            // Buttons that open a link, not `Link`s: a small widget opens
            // only its own URL, so a link would open New task for both.
            Button(intent: OpenURLIntent(WidgetLink.capture(listID: nil).url)) {
                Image(systemName: "plus")
                    .widgetFont(26, .semibold)
                    .foregroundStyle(style.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(style.well))
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New task")
            Button(intent: OpenURLIntent(WidgetLink.captureVoice.url)) {
                Image(systemName: "mic")
                    .widgetFont(18, .medium)
                    .foregroundStyle(style.isVibrant ? style.ink : style.onInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                        if style.isVibrant {
                            // Tinted and clear Home Screens draw every shape
                            // in one colour: an outline keeps the mic legible.
                            shape.strokeBorder(style.ink, lineWidth: 1.5).widgetAccentable()
                        } else {
                            shape.fill(style.ink)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Say tasks")
        }
    }
}

/// The Inbox beside the buttons: "3 to file" and its newest captures.
private struct InboxColumn: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: SnapshotEntry
    @Environment(\.widgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let snapshot = entry.state.snapshot
        AppLink(.inbox) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "tray")
                        .widgetFont(13, .medium)
                    Text(count(snapshot.inboxCount))
                        .widgetFont(14, .bold, digits: true)
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(snapshot.inboxCount)))
                        .animation(.widgetList(reduceMotion: reduceMotion), value: snapshot.inboxCount)
                }
                .frame(height: 22)
                .padding(.bottom, 4)
                if entry.isPlaceholder {
                    Text("Open Openlist to see your Inbox")
                        .widgetFont(13)
                        .foregroundStyle(style.sub)
                } else if snapshot.inboxCount == 0 {
                    Text("All clear!")
                        .widgetFont(13)
                        .foregroundStyle(style.sub)
                } else {
                    ForEach(snapshot.inboxItems.prefix(QuickAddWidget.captures)) { capture in
                        HStack(spacing: 8) {
                            Text(capture.title)
                                .widgetFont(14)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(WidgetFormat.age(of: capture.createdAt, now: entry.date))
                                .widgetFont(12, .regular, digits: true)
                                .foregroundStyle(style.sub)
                        }
                        .frame(height: TaskLine.height(typeSize))
                        .transition(.widgetRow(reduceMotion: reduceMotion))
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(entry.isPlaceholder ? "Open Openlist to see your Inbox"
                            : snapshot.inboxCount == 0 ? "Inbox, all clear" : "Inbox, \(count(snapshot.inboxCount))")
    }

    private func count(_ value: Int) -> String {
        value == 0 ? "Inbox" : "\(value) to file"
    }
}

#if RENDER_QUICKADD
extension QuickAddWidget {
    static var renderCases: [RenderCase] {
        let view = { (entry: SnapshotEntry, family: WidgetFamily, style: WidgetStyle) in
            QuickAddWidgetView(entry: entry, family: family, style: style)
        }
        return RenderCase.families("quickadd", [.systemSmall, .systemMedium], view: view)
            + [RenderCase("quickadd", .systemMedium, state: "filed", entry: .artboard(clear: true), view: view)]
    }
}
#endif
