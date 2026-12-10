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

// MARK: - A list's note (Lists)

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

/// A label with its glyph tight against its words.
struct OLCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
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
            OLTitle(title, size: 28, style: .title)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background(OL.canvas)
        .clipShape(.rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: OLMetrics.cardRadius, style: .continuous).strokeBorder(OL.line, lineWidth: 1)
        }
        .animation(style.animation(OLStyle.press), value: hex)
        .animation(style.animation(OLStyle.press), value: icon)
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

