//
//  OLListsParts.swift
//  OpenlistiOS
//

import SwiftUI

// Session C's parts for Lists, a list's page and its Icon & colour
// (docs/design/ios-taste/C.md): the shelf card, the page's header (its
// tile, wash and bar glyphs), the live preview, the swatch and its grid.
// Candidates for the foundation once another screen needs them.

// MARK: - A person's colour, readable

/// A list's colour (`ListAccent.hex`, kept as chosen) moved until it reads
/// at 4.5:1 (7:1 with Increase Contrast) on every surface, for figures,
/// bars and glyphs; worked out once per colour.
enum OLAccentTone {
    private static var pairs: [UInt32: OLColorPair] = [:]

    static func readablePair(_ hex: UInt32) -> OLColorPair {
        if let pair = pairs[hex] { return pair }
        let pair = OLColorPair.readable(hex)
        pairs[hex] = pair
        return pair
    }

    static func readable(_ hex: UInt32) -> Color { readablePair(hex).color }
    static func readable(_ accent: ListAccent) -> Color { readable(accent.hex) }
}

// MARK: - The shelf card (Lists)

/// What a list card says under its figure, Weather's sentence: the most
/// pressing fact about the list.
struct OLListNote: Equatable {
    enum Tone: Equatable { case muted, late, done }
    let text: String
    var tone: Tone = .muted

    var symbol: String? {
        switch tone {
        case .late: "exclamationmark.circle.fill"
        case .done: "checkmark.circle.fill"
        case .muted: nil
        }
    }

    var color: Color {
        switch tone {
        case .late: OL.danger
        case .done: OL.successText
        case .muted: OL.muted
        }
    }
}

/// A list on Lists' shelf, headed as its page is: on the card's own
/// surface, its emoji on the neutral tile (`OLListTile`, 44 pt) under a
/// faint wash of its colour at the card's top, its name, its open count
/// large in ink, a bar of how far through it is in its colour once any is
/// done, and one line saying what's most pressing. Every word and figure is
/// ink (owner decision O2): the colour names the list only in the faint
/// wash and the bar's fill. One VoiceOver element: the name, then "7 open";
/// the rest as custom content.
struct OLListShelfCard: View {
    let title: String
    let icon: String
    let hex: UInt32
    let open: Int
    let total: Int
    /// "7 open", "All done" or "Empty": what VoiceOver reads after the name.
    let detail: String
    var note: OLListNote?
    var shadow: OLShadow? = nil
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let tile: CGFloat = 44
    /// How far down the card its colour's wash reaches.
    private static let wash: CGFloat = 76

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                OLListTile(icon: icon, hex: hex, size: Self.tile)
                Text(title)
                    .font(OLFont.rowTitleStrong)
                    .foregroundStyle(OL.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(open, format: .number)
                        .font(OLFont.stat)
                        .foregroundStyle(OL.ink)
                        .contentTransition(.numericText(value: Double(open)))
                    Text("open")
                        .font(OLFont.unit)
                        .foregroundStyle(OL.muted)
                }
                .padding(.top, 4)
                // Only once something's done: an empty track says nothing
                // the figure doesn't. Its room stays, so the line under it
                // sits level with its neighbour's.
                OLProgressBar(value: total == 0 ? 0 : Double(total - open) / Double(total),
                              tint: OLAccentTone.readable(hex), height: 5)
                    .opacity(total > open ? 1 : 0)
                    .accessibilityHidden(true)
                    .padding(.top, 6)
                if let note {
                    Label {
                        Text(note.text)
                    } icon: {
                        if let symbol = note.symbol { Image(systemName: symbol) }
                    }
                    .labelStyle(OLCompactLabelStyle())
                    .font(OLFont.meta)
                    .foregroundStyle(note.color)
                    .padding(.top, 8)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(alignment: .top) { wash }
            .olCard(shadow: shadow)
            .contentShape(.rect(cornerRadius: OLMetrics.cardRadius))
            .contentShape(.hoverEffect, .rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
        }
        .buttonStyle(OLPressStyle(scale: 0.97, hover: .lift))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityCustomContent("Done", "\(total - open) of \(total)", importance: total == 0 ? .default : .high)
        .accessibilityCustomContent("Status", note?.text ?? "")
    }

    /// The list's colour at the page wash's strength (`OLListWash`), eased
    /// out by `wash` points down: its page's top, in miniature, faint
    /// enough to read as a tint. The card clips it.
    private var wash: some View {
        let color = OLColorPair.color(hex)
        return LinearGradient(stops: [.init(color: color.opacity(OLListWash.strength), location: 0),
                                      .init(color: color.opacity(OLListWash.strength * 0.55), location: 0.4),
                                      .init(color: color.opacity(OLListWash.strength * 0.18), location: 0.75),
                                      .init(color: color.opacity(0), location: 1)],
                              startPoint: .top, endPoint: .bottom)
            .frame(height: Self.wash)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A label with its glyph tight against its words.
struct OLCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

// MARK: - The page header (a list's page)

/// The top of a list's page, as the Mac's header: on the page's own ground,
/// its glyph on the 56 pt neutral tile (Icon & colour, on a list's page),
/// the serif name beside it, a quiet line of what's left ("7 open · 2 of 9
/// done") and, right under that line, a thin bar of how far through it is,
/// as wide as the name or the line, whichever is wider. The list's colour
/// names it in two quiet places: the bar's fill and `OLListWash` at the
/// very top of the page. The tile keeps its size at every text size; at the
/// accessibility sizes it sits beside the name's first line, and the line's
/// parts stack.
///
/// The parts of the line are each a VoiceOver element, read as they show:
/// "7 open", "2 of 9 done", "Archived".
struct OLListHeader<Tile: View, Accessory: View>: View {
    let title: String
    let open: Int
    let total: Int
    let hex: UInt32
    var archived = false
    @ViewBuilder var tile: Tile
    /// At the title row's trailing edge, beside the name, as the Inbox's
    /// Select sits by its title: an iPad's Select and ⋯ for the page.
    @ViewBuilder var accessory: Accessory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(title: String, open: Int, total: Int, hex: UInt32, archived: Bool = false, @ViewBuilder tile: () -> Tile,
         @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.open = open
        self.total = total
        self.hex = hex
        self.archived = archived
        self.tile = tile()
        self.accessory = accessory()
    }

    /// The name's and the line's own widths, which the bar under them
    /// matches: it belongs to the words, not to the page's edge.
    @State private var titleWidth: CGFloat = 0
    @State private var lineWidth: CGFloat = 0

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: large ? .top : .center, spacing: OLListTile.gap) {
            tile
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: large ? .top : .center, spacing: 8) {
                    OLTitle(title)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { titleWidth = $0 }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    accessory
                }
                figures
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The line, its parts one under another when they don't fit on one
    /// line, and right under it the bar, as wide as the name or the line,
    /// whichever is wider: the Mac's bar sits by "2 of 9 done" too.
    private var figures: some View {
        let parts = Self.parts(open: open, total: total, archived: archived)
        // A bar once something's done, as the Lists card has it: before
        // that, an empty track says nothing "3 open" doesn't.
        let showsBar = total > open
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                inline(parts)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in text(part) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { lineWidth = $0 }
            if showsBar {
                bar.frame(maxWidth: max(titleWidth, lineWidth, Self.barMinimum))
            }
        }
        .font(OLFont.meta.monospacedDigit())
        .foregroundStyle(OL.muted)
    }

    /// The bar's least length, under a short name and line ("Home", "1 open").
    private static var barMinimum: CGFloat { 88 }

    /// How far through the list is, in its colour; the line says it in words.
    private var bar: some View {
        OLProgressBar(value: total == 0 ? 0 : Double(total - open) / Double(total), tint: OLAccentTone.readable(hex), height: 4)
            .accessibilityHidden(true)
    }

    /// "7 open · 2 of 9 done", "All done", "Empty", with "Archived" after.
    private func inline(_ parts: [Part]) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                if index > 0 { Text("·").accessibilityHidden(true) }
                text(part)
            }
        }
        .fixedSize()
    }

    private func text(_ part: Part) -> some View {
        Text(part.text)
            .foregroundStyle(part.isDone ? OL.successText : OL.muted)
            .contentTransition(.numericText())
    }

    struct Part: Equatable {
        let text: String
        var isDone = false
    }

    /// The line's parts: what's open (or "All done", or "Empty" with
    /// nothing at all), how many of all are done once some are, and
    /// "Archived".
    static func parts(open: Int, total: Int, archived: Bool) -> [Part] {
        var parts: [Part] = []
        if open > 0 {
            parts.append(Part(text: "\(open) open"))
            if total > open { parts.append(Part(text: "\(total - open) of \(total) done")) }
        } else {
            parts.append(total == 0 ? Part(text: "Empty") : Part(text: "All done", isDone: true))
        }
        if archived { parts.append(Part(text: "Archived")) }
        return parts
    }
}

extension OLListHeader where Accessory == EmptyView {
    init(title: String, open: Int, total: Int, hex: UInt32, archived: Bool = false, @ViewBuilder tile: () -> Tile) {
        self.init(title: title, open: open, total: total, hex: hex, archived: archived, tile: tile) { EmptyView() }
    }
}

/// A list's glyph on a neutral tile: its emoji (or a symbol in the colour
/// made readable) on `sunken`, radius a quarter of its side. Neutral, not
/// the list's colour (owner decision O1): the emoji is colour enough, and
/// `sunken` reads on a card and on the page's ground alike, in light, dark
/// and Increase Contrast, where a hairline draws its edge too. A fixed
/// 56 pt at every text size, as a page's icon is; 44 on a Lists card, 40
/// in Find's rows.
struct OLListTile: View {
    let icon: String
    let hex: UInt32
    var size: CGFloat = OLListTile.size
    @Environment(\.colorSchemeContrast) private var contrast

    static let size: CGFloat = 56
    /// Between the tile and the name.
    static let gap: CGFloat = 14
    /// The tile's fill, the same wherever a list's emoji sits.
    static var fill: Color { OL.sunken }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4, style: .continuous)
        // An emoji drawn small in its own box (🗻) still fills the tile.
        OLListGlyph(icon: icon.isEmpty ? "📋" : icon, accent: OLAccentTone.readable(hex),
                    size: (size * 0.6).rounded(), scalesWithText: false)
            .frame(width: size, height: size)
            .background { shape.fill(Self.fill) }
            .overlay { if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) } }
            .accessibilityHidden(true)
    }
}

/// The list's colour as a soft wash at the very top of its page: 10% of the
/// colour as chosen, flat behind the status bar and the top bar's overscroll,
/// fading to nothing by `fade` (160 pt) below the page's top. Put it in the
/// header's `.background(alignment: .top)`; it runs the scroll's width,
/// scrolls with the page, and never takes a tap.
struct OLListWash: View {
    let hex: UInt32
    var fade: CGFloat = OLListWash.fade

    /// The strongest it gets.
    static let strength = 0.10
    static let fade: CGFloat = 160
    /// How far above the page's top it reaches, for a pull down.
    private static var overscroll: CGFloat { 800 }

    var body: some View {
        let color = OLColorPair.color(hex)
        VStack(spacing: 0) {
            color.opacity(Self.strength).frame(height: Self.overscroll)
            // Eased out, so it has no edge where it ends.
            LinearGradient(stops: [.init(color: color.opacity(Self.strength), location: 0),
                                   .init(color: color.opacity(Self.strength * 0.55), location: 0.4),
                                   .init(color: color.opacity(Self.strength * 0.18), location: 0.75),
                                   .init(color: color.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: fade)
        }
        .padding(.top, -Self.overscroll)
        .containerRelativeFrame(.horizontal)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A top-bar glyph to be a `Button`'s or `Menu`'s label: ink in a 44 pt
/// target, as `OLIconButton(kind: .bare)` draws it, growing with the text
/// beside it as far as the target leaves room.
struct OLBarGlyph: View {
    let symbol: String
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(_ symbol: String) { self.symbol = symbol }

    var body: some View {
        let size = max(22, min(22 * scale, 44 * 0.7))
        Image(systemName: symbol)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(OL.ink)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .contentShape(.hoverEffect, .circle)
    }
}

// MARK: - Icon & colour

/// The list's header in miniature, live as its colour and emoji change: its
/// tile and name on the page's ground under the wash, as the page will
/// show them, before leaving the sheet.
struct OLListPosterPreview: View {
    let title: String
    let icon: String
    let hex: UInt32
    @Environment(\.olStyle) private var style

    var body: some View {
        HStack(spacing: OLListTile.gap) {
            OLListTile(icon: icon, hex: hex)
                .id(icon)
                .transition(.opacity)
            OLTitle(title, size: 28, lineHeight: 32, style: .title)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            OLListWash(hex: hex, fade: 100)
        }
        .background(OL.canvas)
        .clipShape(.rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: OLMetrics.cardRadius, style: .continuous).strokeBorder(OL.line, lineWidth: 1)
        }
        .animation(style.animation(.easeOut(duration: 0.25)), value: hex)
        .animation(style.animation(.easeOut(duration: 0.2)), value: icon)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview")
        .accessibilityValue(title)
    }
}

/// A colour to pick: a 36 pt disc of the colour as chosen, in a 44 pt
/// target. The picked one is ringed and holds a tick, so it reads without
/// telling colours apart.
struct OLColourSwatch: View {
    let hex: UInt32
    let isOn: Bool

    var body: some View {
        // White or ink on the colour, whichever reads.
        let tick: Color = OLColorMath.contrast(hex, 0xFFFFFF) >= 3 ? .white : OLColorPair.color(0x1A1A1A)
        Circle()
            .fill(OLColorPair.color(hex))
            .frame(width: 36, height: 36)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(tick)
                }
            }
            .overlay {
                Circle().strokeBorder(OL.ink, lineWidth: 2.5).padding(-5).opacity(isOn ? 1 : 0)
            }
            .frame(width: 48, height: 48)
            .contentShape(.circle)
            .contentShape(.hoverEffect, .circle)
    }
}

/// Cells of one size in rows as even as the width allows: as many columns
/// as fit, then as few as still hold every cell in that many rows, so eleven
/// colours on a phone are six and five, never ten and one. Each column is
/// an equal share of the width, the cell in its middle, offered the whole
/// share as its target.
nonisolated struct OLEvenGrid: Layout {
    var cell: CGFloat = 48
    var spacing: CGFloat = 4

    /// How many columns `count` cells take across `width`.
    func columns(count: Int, width: CGFloat) -> Int {
        guard count > 0 else { return 1 }
        let fit = max(1, Int((width + spacing) / (cell + spacing)))
        let rows = (count + fit - 1) / fit
        return (count + rows - 1) / rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = CGFloat(subviews.count) * (cell + spacing) - spacing
        let width = proposal.width ?? natural
        let columns = columns(count: subviews.count, width: width)
        let rows = CGFloat((subviews.count + columns - 1) / max(columns, 1))
        return CGSize(width: width, height: max(0, rows * cell + (rows - 1) * spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = columns(count: subviews.count, width: bounds.width)
        let share = bounds.width / CGFloat(columns)
        for (index, subview) in subviews.enumerated() {
            let row = CGFloat(index / columns), column = CGFloat(index % columns)
            subview.place(at: CGPoint(x: bounds.minX + share * (column + 0.5), y: bounds.minY + row * (cell + spacing) + cell / 2),
                          anchor: .center, proposal: ProposedViewSize(width: share, height: cell))
        }
    }
}

// MARK: - The shelf

/// Lists' cards in rows as full as the width allows: as many columns of at
/// least `minimum` as fit, then as few as still hold every card in that
/// many rows, so five lists and "New list" are three and three on an iPad,
/// not four and two over half a row of nothing. Each row is as tall as its
/// tallest card, and every card in it is offered that height, so their last
/// lines sit level. One column with `single` (the accessibility sizes).
///
/// A view marked `.olShelfFiller()` (Labels) takes the last row's free
/// slots when the cards leave some, spanning them; otherwise it's a row of
/// its own, the shelf's width, under the cards.
nonisolated struct OLShelfGrid: Layout {
    var minimum: CGFloat = 150
    var spacing: CGFloat
    var single = false

    /// Where everything goes: each card's column and row, and the filler's
    /// first column, span and row.
    struct Plan: Equatable {
        var columns: Int
        var rows: Int
        var fillerColumn = 0
        var fillerSpan = 0
        var fillerRow: Int?
    }

    /// The columns `cards` cards take across `width`, and where a filler goes.
    func plan(cards: Int, hasFiller: Bool, width: CGFloat) -> Plan {
        let fit = single ? 1 : max(1, Int((width + spacing) / (minimum + spacing)))
        guard cards > 0 else { return Plan(columns: fit, rows: 0, fillerSpan: fit, fillerRow: hasFiller ? 0 : nil) }
        let rows = (cards + fit - 1) / fit
        let columns = (cards + rows - 1) / rows
        var plan = Plan(columns: columns, rows: rows)
        guard hasFiller else { return plan }
        let free = rows * columns - cards
        if free > 0 {
            plan.fillerColumn = columns - free
            plan.fillerSpan = free
            plan.fillerRow = rows - 1
        } else {
            plan.fillerSpan = columns
            plan.fillerRow = rows
        }
        return plan
    }

    private func split(_ subviews: Subviews) -> (cards: [LayoutSubview], filler: LayoutSubview?) {
        var cards: [LayoutSubview] = []
        var filler: LayoutSubview?
        for subview in subviews {
            if subview[OLShelfFillerKey.self], filler == nil { filler = subview } else { cards.append(subview) }
        }
        return (cards, filler)
    }

    private func cellWidth(_ width: CGFloat, columns: Int) -> CGFloat {
        max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    }

    private func spanWidth(_ cell: CGFloat, span: Int) -> CGFloat {
        cell * CGFloat(span) + spacing * CGFloat(span - 1)
    }

    /// Each row's height: its tallest card's. A filler that would stand
    /// taller than the cards beside it (many labels in one slot) takes a
    /// row of its own instead, so no row grows past its cards.
    private func rowHeights(_ subviews: Subviews, width: CGFloat) -> (plan: Plan, cell: CGFloat, heights: [CGFloat]) {
        let (cards, filler) = split(subviews)
        var plan = plan(cards: cards.count, hasFiller: filler != nil, width: width)
        let cell = cellWidth(width, columns: plan.columns)
        var heights = Array(repeating: CGFloat(0), count: plan.rows)
        for (index, card) in cards.enumerated() {
            let row = index / plan.columns
            heights[row] = max(heights[row], card.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height)
        }
        guard let filler, let row = plan.fillerRow else { return (plan, cell, heights) }
        if row < plan.rows {
            let beside = filler.sizeThatFits(ProposedViewSize(width: spanWidth(cell, span: plan.fillerSpan), height: nil)).height
            if beside <= heights[row] { return (plan, cell, heights) }
            plan.fillerColumn = 0
            plan.fillerSpan = plan.columns
            plan.fillerRow = plan.rows
        }
        heights.append(filler.sizeThatFits(ProposedViewSize(width: spanWidth(cell, span: plan.fillerSpan), height: nil)).height)
        return (plan, cell, heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? (minimum * 2 + spacing)
        let heights = rowHeights(subviews, width: width).heights
        let height = heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (plan, cell, heights) = rowHeights(subviews, width: bounds.width)
        var tops: [CGFloat] = []
        var y = bounds.minY
        for height in heights {
            tops.append(y)
            y += height + spacing
        }
        var card = 0
        for subview in subviews {
            if subview[OLShelfFillerKey.self], let row = plan.fillerRow {
                let x = bounds.minX + CGFloat(plan.fillerColumn) * (cell + spacing)
                subview.place(at: CGPoint(x: x, y: tops[row]), anchor: .topLeading,
                              proposal: ProposedViewSize(width: spanWidth(cell, span: plan.fillerSpan), height: heights[row]))
                continue
            }
            let row = card / plan.columns, column = card % plan.columns
            card += 1
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(column) * (cell + spacing), y: tops[row]), anchor: .topLeading,
                          proposal: ProposedViewSize(width: cell, height: heights[row]))
        }
    }
}

nonisolated private struct OLShelfFillerKey: LayoutValueKey {
    static let defaultValue = false
}

extension View {
    /// Marks the view `OLShelfGrid` puts in the last row's free slots.
    func olShelfFiller() -> some View { layoutValue(key: OLShelfFillerKey.self, value: true) }
}

/// Lists' shelf: `OLShelfGrid` with the design's card gap, one column at
/// the accessibility sizes, as the card grid has it.
struct OLListShelf<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        OLShelfGrid(spacing: OLMetrics.cardGap, single: dynamicTypeSize.isAccessibilitySize) { content }
    }
}

/// The person's labels as a card on the shelf, each a chip that opens Find
/// on it: in the free slots beside the last list cards, or a row of its own
/// under them. Its top is level with the cards' beside it.
struct OLLabelsShelfCard<Chips: View>: View {
    @ViewBuilder var chips: Chips

    init(@ViewBuilder chips: () -> Chips) { self.chips = chips() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Labels")
                .font(OLFont.groupHeader)
                .foregroundStyle(OL.muted)
                .accessibilityAddTraits(.isHeader)
            OLFlowLayout { chips }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .olCard()
        .accessibilityElement(children: .contain)
    }
}
