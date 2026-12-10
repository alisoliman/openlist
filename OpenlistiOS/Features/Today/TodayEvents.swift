//
//  TodayEvents.swift
//  OpenlistiOS
//

import SwiftUI

/// Today's events (`PhoneToday`): each a line with its calendar's bar,
/// above the day's tasks. A light day shows them all, those already over
/// quieter. A busy one folds so the tasks stay in reach: what's on now and
/// the next three show, and "5 more · 3 earlier" opens the rest in place,
/// the page below making way. Today's ⋯ and Settings can hide them all
/// (`showsKey`).
struct TodayEvents: View {
    /// Whether Today shows the day's events at all (⋯ › Show events, and
    /// Settings › Events on Today).
    static let showsKey = "today.showsEvents"
    /// The lines a folded day shows.
    static let foldedCount = 3

    let events: [TodaySchedule.Item]
    let now: Date
    let calendar: Calendar
    @Environment(\.olStyle) private var style
    @State private var isOpen = false

    /// What shows of the day's events, and what the fold holds back.
    struct Fold: Equatable {
        /// The lines on show, in the day's order.
        var shown: [String]
        /// Still to come, under the fold.
        var later = 0
        /// Over already, under the fold.
        var earlier = 0

        /// Whether there's anything to open or close.
        var folds: Bool { later > 0 || earlier > 0 }
    }

    /// The day's events as they show: all of them when there are few enough
    /// or the fold is open; otherwise the one on now and the next three,
    /// with the rest and those over held back. One more than fits shows
    /// rather than folding a single line away.
    static func fold(_ events: [(id: String, end: Date)], now: Date, isOpen: Bool) -> Fold {
        let all = events.map(\.id)
        guard !isOpen, events.count > foldedCount + 1 else { return Fold(shown: all) }
        let over = events.filter { $0.end <= now }
        let ahead = events.filter { $0.end > now }
        let shown = ahead.count > foldedCount + 1 ? Array(ahead.prefix(foldedCount)) : ahead
        return Fold(shown: shown.map(\.id), later: ahead.count - shown.count, earlier: over.count)
    }

    /// "5 more · 3 earlier", or "3 earlier" once the day's are all over.
    static func summary(_ fold: Fold) -> String {
        [fold.later > 0 ? "\(fold.later) more" : nil, fold.earlier > 0 ? "\(fold.earlier) earlier" : nil]
            .compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        let fold = Self.fold(events.map { ($0.id, $0.end) }, now: now, isOpen: isOpen)
        let shown = Set(fold.shown)
        // Opened, the toggle stays to close it again.
        let canFold = isOpen || fold.folds
        VStack(alignment: .leading, spacing: 6) {
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(events.filter { shown.contains($0.id) }) { item in
                        OLEventLine(time: CompactText.clock(item.start, calendar: calendar), title: item.title,
                                    color: OLColorPair.color(item.meeting?.colorHex ?? Self.defaultEventHex),
                                    isOver: item.end <= now)
                            // Closing, they're gone before the fold has
                            // risen past them.
                            .transition(style.reduceMotion ? .opacity
                                : .asymmetric(insertion: .opacity.combined(with: .offset(y: -6)),
                                              removal: .opacity.animation(.easeOut(duration: 0.12))))
                    }
                }
                // Lines closing away go under the fold's edge as it rises,
                // not over the page coming up below.
                .clipped()
                .transition(.opacity)
            }
            if canFold {
                toggle(fold)
                    .transition(.opacity)
            }
        }
        .animation(style.fading(OLStyle.smooth), value: fold)
        .olHaptic(.selection, trigger: isOpen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today’s events")
        .accessibilityIdentifier("today.events")
    }

    /// "› 5 more · 3 earlier", its chevron turning down as it opens; open,
    /// "Show less".
    private func toggle(_ fold: Fold) -> some View {
        Button {
            withAnimation(style.fading(OLStyle.snappy)) { isOpen.toggle() }
        } label: {
            HStack(spacing: 0) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    // Under the bars, so the words start where the times do.
                    .frame(width: 13, alignment: .leading)
                Text(isOpen ? "Show less" : Self.summary(fold))
                    .font(.subheadline)
                    .contentTransition(.opacity)
            }
            .foregroundStyle(OL.muted)
            .frame(minHeight: 20)
            // A 44 pt target round a line the height of the events'.
            .contentShape(Rectangle().inset(by: -12))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(isOpen ? "Show fewer events" : "Show \(Self.spoken(fold))")
        .accessibilityIdentifier("today.events.more")
    }

    /// "8 more events and 3 earlier", for VoiceOver.
    private static func spoken(_ fold: Fold) -> String {
        switch (fold.later, fold.earlier) {
        case (0, let earlier): "\(earlier) earlier \(earlier == 1 ? "event" : "events")"
        case (let later, 0): "\(later) more \(later == 1 ? "event" : "events")"
        case (let later, let earlier): "\(later) more \(later == 1 ? "event" : "events") and \(earlier) earlier"
        }
    }

    /// An event whose calendar has no colour: the canvas's orange.
    static let defaultEventHex: UInt32 = 0xF07A3A
}
