//
//  OLTodayParts.swift
//  OpenlistiOS
//
//  Session A's parts for Today (docs/design/ios-taste/A.md), kept apart from
//  the foundation's files so they can be promoted into it later: the day's
//  ring, the Now card's heavy first line and a section card with its label
//  inside.
//

import SwiftUI

// MARK: - Day ring

/// The day's progress as a dashboard's hero (ios-taste: hierarchy through
/// scale): the brand's gradient ring, the count done at display size in its
/// middle and "of 13" whispering under it. Its size follows Dynamic Type up
/// to a cap, and the figure with it. With `total` 0 it is the skeleton a ring
/// shows before there's anything in it: the empty track with a dotted guide,
/// and `symbol` in its middle if given. VoiceOver reads it as one: "Today's
/// progress, 2 of 13 done".
struct OLDayRing: View {
    let done: Int
    let total: Int
    /// The glyph in an empty ring's middle, in place of a figure.
    var symbol: String?
    /// The words under the figure: "of 13" by default.
    var caption: String?
    @ScaledMetric private var diameter: CGFloat
    private let maxDiameter: CGFloat
    @Environment(\.olStyle) private var style
    /// Set as the ring appears, which bounces an empty ring's symbol once.
    @State private var hasAppeared = false

    /// - Parameter size: the diameter at the default text size; it grows with
    ///   the large title's text style, to `maxSize`.
    init(done: Int, total: Int, symbol: String? = nil, caption: String? = nil, size: CGFloat = 140,
         maxSize: CGFloat = 220) {
        self.done = done
        self.total = total
        self.symbol = symbol
        self.caption = caption
        _diameter = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
        maxDiameter = maxSize
    }

    var body: some View {
        let size = min(diameter, maxDiameter)
        let line = (size * 0.086).rounded()
        let value = total > 0 ? Double(done) / Double(total) : 0
        ZStack {
            OLProgressRing(value: value, lineWidth: line)
            if total == 0 {
                Circle()
                    .inset(by: line * 1.6)
                    .stroke(OL.line, style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }
            middle(size: size)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private func middle(size: CGFloat) -> some View {
        if total == 0, let symbol {
            // A clear day's sun greets it with a small bounce.
            Image(systemName: symbol)
                .font(.system(size: size * 0.22, weight: .medium))
                .foregroundStyle(OL.muted)
                .symbolEffect(.bounce.up, options: .nonRepeating, value: hasAppeared)
                .onAppear { hasAppeared = true }
                .accessibilityHidden(true)
        } else if total > 0 {
            VStack(spacing: 0) {
                Text("\(done)")
                    .font(OLFont.hero(size: size * 0.37))
                    .foregroundStyle(OL.accentText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: Double(done)))
                Text(caption ?? "of \(total)")
                    .font(OLFont.unit)
                    .foregroundStyle(OL.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText(value: Double(total)))
            }
            .frame(maxWidth: size * 0.62)
            .animation(style.animation(.snappy(duration: 0.35)), value: done)
        }
    }
}

// MARK: - Day header

/// The header of a tab's day (Today, Today's hours, Work): the serif title
/// in the top bar with the page's buttons at its trailing edge, as the
/// Inbox and Lists set theirs, and the day under the title. Today's list and
/// its hours draw the same header, the List/Calendar toggle in one place,
/// so switching views changes only what's under it.
struct OLDayHeader<Trailing: View>: View {
    let title: String
    /// "Wednesday, 23 September"; nil where the page says the day itself
    /// (the day stepper at the accessibility sizes).
    var date: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, date: String?, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.date = date
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OLTopBar {
                OLTitle(title).padding(.leading, 10)
            } trailing: {
                HStack(spacing: 4) { trailing }
            }
            if let date {
                Text(date)
                    .font(OLFont.eyebrow)
                    .foregroundStyle(OL.muted)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - The Now card's lead

/// The Now card's first line, given the screen's weight after its hero: what
/// to do now (or next) as a module label, the title at title 2, and its time
/// as a rounded figure in the accent with its place beside it. The caller
/// puts the primary action under it. VoiceOver reads it as one, as
/// `OLNowCardLine` does: "Now: Draft Q3 OKRs", then the detail.
struct OLNowLead: View {
    let role: OLNowRole
    /// "Now", "Now · Working", "Next".
    let label: String
    let symbol: String
    let title: String
    /// The time, set as a figure: "50 min left", "Until 15:00", "11:30".
    let figure: String
    /// What follows the figure: "in 50 min · Hiring loop", a list's name.
    var context: String?
    /// A session's list's glyph before its context, as task rows wear it:
    /// its emoji, or its symbol in `listAccent` (the Inbox's tray).
    var listIcon: String?
    var listAccent: Color = OL.muted
    /// VoiceOver's whole detail: "Working · 50 min left · Q3 planning".
    let detail: String
    var tint: Color = OL.accentText
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            OLModuleLabel(label, symbol: symbol, tint: tint)
            Text(title)
                .font(.title2.weight(.bold))
                .foregroundStyle(OL.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                Text(figure)
                    .font(OLFont.statSmall)
                    .foregroundStyle(tint)
                    .contentTransition(.numericText(countsDown: true))
                    .lineLimit(1)
                    .layoutPriority(1)
                if let context {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let listIcon { OLListGlyph(icon: listIcon, accent: listAccent, size: 12) }
                        Text(context)
                            .font(OLFont.meta)
                            .monospacedDigit()
                            .foregroundStyle(OL.muted)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(role == .alsoNow ? "Also now: \(title)" : "\(role.label): \(title)")
        .accessibilityValue(detail)
    }
}

// MARK: - Section card

/// One of a dashboard's sections as a card (the DNA's card grammar, the rows
/// a level down inside it): its label and count as a module label at the top
/// of the card, then its rows, separated as `OLCardRows` separates them. The
/// card is the fill its task rows paint under them (their swipe), so the
/// header and the rows are one surface. A section that means something
/// (Overdue) says so in its symbol's colour alone (`symbolTint`); its words
/// stay the section's ink, so no header shouts.
struct OLSectionCard<Item: Identifiable, Row: View>: View {
    let title: String
    let symbol: String
    var tint: Color = OL.muted
    /// The symbol's colour where it differs from the words'.
    var symbolTint: Color?
    let count: Int
    let items: [Item]
    var depth: (Item) -> Int = { _ in 0 }
    var shadow: OLShadow?
    @ViewBuilder var row: (Item, _ separator: OLSeparator) -> Row
    @Environment(\.olSurfaceMode) private var surfaceMode

    init(_ title: String, symbol: String, tint: Color = OL.muted, symbolTint: Color? = nil, count: Int, items: [Item],
         depth: @escaping (Item) -> Int = { _ in 0 }, shadow: OLShadow? = nil,
         @ViewBuilder row: @escaping (Item, _ separator: OLSeparator) -> Row) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.symbolTint = symbolTint
        self.count = count
        self.items = items
        self.depth = depth
        self.shadow = shadow
        self.row = row
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The header's element is its words alone, not the row's empty
            // end: VoiceOver's ring hugs them, and a point on them finds it.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // `OLModuleLabel`'s, with the symbol's own colour.
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .imageScale(.small)
                        .foregroundStyle(symbolTint ?? tint)
                    Text(title)
                }
                .font(OLFont.unit)
                .foregroundStyle(tint)
                Text("\(count)")
                    .font(OLFont.unit.monospacedDigit())
                    .foregroundStyle(OL.muted)
                    .contentTransition(.numericText(value: Double(count)))
            }
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue("\(count)")
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 2)
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item, .task(depth: depth(item), previousDepth: index > 0 ? depth(items[index - 1]) : nil))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .olCard(fill: surfaceMode.card, shadow: shadow ?? .card)
    }
}

// MARK: - Day figure

/// A figure in a row of the day's numbers, centred over its label: "6" with
/// "days" beside it and "Streak" under. One VoiceOver element.
struct OLDayFigure: View {
    let text: String
    let value: Double
    var unit: String?
    let label: String

    var body: some View {
        OLHeroMetric(text, value: value, unit: unit, label: label, tint: OL.ink, scale: .stat, alignment: .center)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Tight label

/// A label's glyph close to its words, as a status line sets it.
struct OLTightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}
