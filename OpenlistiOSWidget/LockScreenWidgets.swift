//
//  LockScreenWidgets.swift
//  OpenlistiOSWidget
//
//  The Lock Screen's sizes of Today and Up next: the same ring and the same
//  quiet type, in the Lock Screen's one vibrant tone.
//

import SwiftUI
import WidgetKit

/// Today on the Lock Screen: the day's ring and pie, large.
struct TodayLockView: View {
    let entry: SnapshotEntry

    var body: some View {
        let progress = entry.state.dayProgress
        ZStack {
            #if os(iOS)
            AccessoryWidgetBackground()
            #endif
            DayRing(fraction: entry.isPlaceholder ? 0 : entry.state.dayFraction, size: 50, color: .white, lineWidth: 4)
        }
        .containerBackground(for: .widget) { Color.clear }
        .accessibilityElement()
        .accessibilityLabel("Today")
        .accessibilityValue(progress.total == 0 ? "Nothing due" : "\(progress.done) of \(progress.total) done")
    }
}

/// Up next on the Lock Screen: "Next · 14:00" over the task. Beside a Live
/// Activity of the work in hand, it looks past that to what comes after.
struct UpNextLockView: View {
    let entry: SnapshotEntry
    /// The one line beside the clock, rather than the rectangle.
    var inline = false

    var body: some View {
        let line = LockLine(entry: entry)
        Group {
            if inline {
                Text(line.title.isEmpty ? line.eyebrow : "\(line.eyebrow) \(line.title)")
                    // A task's name beside the clock: hidden while the phone is
                    // locked if widget data is private.
                    .privacySensitive()
            } else {
                HStack(alignment: .top, spacing: 8) {
                    DayRing(fraction: entry.isPlaceholder ? 0 : entry.state.dayFraction, size: 20, color: .white)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(line.eyebrow)
                            .widgetFont(13, .semibold, digits: true)
                            .widgetAccentable()
                        Text(line.title)
                            .widgetFont(15, .semibold)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            // A task's name on the Lock Screen: hidden while
                            // the phone is locked if widget data is private.
                            .privacySensitive()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// What the Lock Screen names: the Next block's words, or past the work in
/// hand, the next thing after it.
private struct LockLine {
    var eyebrow: String
    var title: String

    init(entry: SnapshotEntry) {
        guard !entry.isPlaceholder else {
            eyebrow = "Up next"
            title = "Open Openlist"
            return
        }
        let state = entry.state
        let next = DayNext(state: state)
        let upNext = state.upNext
        if [.working, .paused, .now].contains(next.phase), let later = upNext.later.first {
            eyebrow = "Next · \(later.time)"
            title = later.title
        } else {
            eyebrow = next.phase == .clear ? "Today" : next.eyebrow
            title = next.phase == .clear ? "Nothing else planned" : next.title
        }
    }
}

#if RENDER_LIVE
/// The Lock Screen sizes on a dark wallpaper, in white as the Lock Screen
/// draws them.
enum LockScreenRender {
    static var cases: [RenderCase] {
        let entry = SnapshotEntry.artboard()
        func lock(_ name: String, _ size: CGSize, _ view: some View) -> RenderCase {
            RenderCase("lock", .systemSmall, state: name, entry: entry, size: size) { _, _, _ in
                view
                    .foregroundStyle(.white)
                    .frame(width: size.width, height: size.height)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: size.height / 2.6, style: .continuous))
            }
        }
        return [lock("circular", CGSize(width: 72, height: 72), TodayLockView(entry: entry)),
                lock("rectangular", CGSize(width: 172, height: 76), UpNextLockView(entry: entry).padding(8)),
                lock("inline", CGSize(width: 260, height: 24), UpNextLockView(entry: entry, inline: true))]
    }
}
#endif
