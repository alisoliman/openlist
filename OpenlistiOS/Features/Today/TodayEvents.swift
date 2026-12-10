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
    /// The lines a folded day shows after what's on now.
    static let upcomingCount = 3
    /// The most a day shows without folding.
    static let unfoldedCount = 4

    let events: [TodaySchedule.Item]
    let now: Date
    let calendar: Calendar
    @Environment(\.olStyle) private var style
    @State private var isOpen = false
    /// Taps on the toggle, which tick; the fold closing itself doesn't.
    @State private var toggles = 0
    /// The toggle's line, as tall as its words at the reader's text size.
    @ScaledMetric(relativeTo: .subheadline) private var toggleLine: CGFloat = 20
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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

    /// An event as the fold reads it.
    struct Span {
        let id: String
        let start: Date
        let end: Date
    }

    /// The day's events as they show. All of them when there are few
    /// enough, when the fold is open, or when folding would hold back a
    /// single line (the summary would take its place). Otherwise what's on
    /// now and the next three, with what comes later and what's over held
    /// back.
    static func fold(_ events: [Span], now: Date, isOpen: Bool) -> Fold {
        let all = events.map(\.id)
        guard !isOpen, events.count > unfoldedCount else { return Fold(shown: all) }
        let over = events.filter { $0.end <= now }
        let onNow = events.filter { $0.start <= now && now < $0.end }
        let upcoming = events.filter { $0.start > now }
        let next = upcoming.prefix(upcomingCount)
        let shown = Set((onNow + next).map(\.id))
        let fold = Fold(shown: all.filter(shown.contains), later: upcoming.count - next.count, earlier: over.count)
        return fold.later + fold.earlier <= 1 ? Fold(shown: all) : fold
    }

    /// "5 more · 3 earlier", or "3 earlier" once the day's are all over.
    static func summary(_ fold: Fold) -> String {
        [fold.later > 0 ? "\(fold.later) more" : nil, fold.earlier > 0 ? "\(fold.earlier) earlier" : nil]
            .compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        let spans = events.map { Span(id: $0.id, start: $0.start, end: $0.end) }
        // Whether the day folds at all; a day that stops folding (events
        // gone, a new day) closes it.
        let folds = Self.fold(spans, now: now, isOpen: false).folds
        let fold = Self.fold(spans, now: now, isOpen: isOpen && folds)
        let shown = Set(fold.shown)
        VStack(alignment: .leading, spacing: 0) {
            // Always here, empty on a day all over, so closing it shrinks
            // its edge over the lines going rather than leaving them drawn
            // over the page coming up.
            VStack(alignment: .leading, spacing: 6) {
                ForEach(events.filter { shown.contains($0.id) }) { item in
                    OLEventLine(time: CompactText.clock(item.start, calendar: calendar), title: item.title,
                                color: OLColorPair.color(item.meeting?.colorHex ?? Self.defaultEventHex),
                                isOver: item.end <= now)
                        // Closing, they're gone before the fold has risen
                        // past them.
                        .transition(.asymmetric(insertion: .opacity,
                                                removal: .opacity.animation(style.fading(.smooth(duration: 0.15)))))
                }
            }
            .clipped()
            if folds {
                toggle(fold, isOpen: isOpen && folds)
                    .padding(.top, shown.isEmpty ? 0 : 6)
                    .transition(.opacity)
            }
        }
        .animation(style.fading(OLStyle.smooth), value: fold)
        .onChange(of: folds) { _, folds in if !folds { isOpen = false } }
        .olHaptic(.selection, trigger: toggles)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today’s events")
        .accessibilityIdentifier("today.events")
    }

    /// "› 5 more · 3 earlier", its chevron turning down as it opens; open,
    /// "Show less". A 44 pt target that takes the height of an event line.
    private func toggle(_ fold: Fold, isOpen: Bool) -> some View {
        Button {
            toggles += 1
            withAnimation(style.fading(OLStyle.smooth)) { self.isOpen.toggle() }
        } label: {
            HStack(spacing: 0) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    // Under the bars, which don't grow with the text, so the
                    // words start where the times do: it stops growing
                    // before it would reach them.
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(width: 13, alignment: .leading)
                Text(isOpen ? "Show less" : Self.summary(fold))
                    .font(.subheadline)
                    // Swapped, not cross-faded: two phrases fading through
                    // each other read as neither. It still moves with the fold.
                    .contentTransition(.identity)
            }
            .foregroundStyle(OL.muted)
            .padding(.horizontal, Self.toggleOutset)
            .frame(minHeight: 44)
            .contentShape(.rect)
            // The pointer's highlight hugs the words, not the whole target.
            .contentShape(.hoverEffect, Band(inset: max(0, bleed - 2)))
        }
        .buttonStyle(OLPressStyle())
        // Laid out as a line of the events' own height.
        .padding(.horizontal, -Self.toggleOutset)
        // Only what the 44 pt target adds to the words' own line, which is
        // nothing once large text makes the line that tall.
        .padding(.vertical, -bleed)
        .accessibilityLabel(isOpen ? "Show fewer events" : "Show \(Self.spoken(fold))")
        .accessibilityIdentifier("today.events.more")
    }

    /// How far the toggle's 44 pt target reaches above and below its line.
    /// None at the accessibility sizes, where the words may wrap.
    private var bleed: CGFloat { dynamicTypeSize.isAccessibilitySize ? 0 : max(0, (44 - toggleLine) / 2) }

    /// How far the toggle's target reaches past its words on each side.
    private static let toggleOutset: CGFloat = 8

    /// A rounded band across a rect, `inset` in from its top and bottom.
    nonisolated private struct Band: Shape {
        let inset: CGFloat

        func path(in rect: CGRect) -> Path {
            Path(roundedRect: rect.insetBy(dx: 0, dy: inset), cornerRadius: 8)
        }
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
