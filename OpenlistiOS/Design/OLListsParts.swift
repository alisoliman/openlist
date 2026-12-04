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

    /// A colour's palest poster tone, which follows the appearance: a well
    /// in the list's own hue.
    static func pale(_ hex: UInt32) -> Color { OLColorPair.posterTone(hex, tier: 1).color }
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
/// surface, its emoji on the list's 20% tile (`OLListTile`, 44 pt) under a
/// soft wash of its colour at the card's top, its name, its open count
/// large in ink, a bar of how far through it is in its colour once any is
/// done, and one line saying what's most pressing. The colour names the list in the wash, the
/// tile and the bar, and nowhere it would compete with the honey. One
/// VoiceOver element: the name, then "7 open"; the rest as custom content.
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

    /// The list's colour at the page wash's 10%, eased out by `wash`
    /// points down: its page's top, in miniature. The card clips it.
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
/// a 56 pt tile of the list's colour behind its glyph (Icon & colour, on a
/// list's page), the serif name beside it, and a quiet line of what's left
/// ("7 open · 2 of 9 done") with a thin bar of how far through it is at its
/// end. The list's colour names it in three quiet places: the tile, the
/// bar's fill and `OLListWash` at the very top of the page. The tile keeps
/// its size at every text size; at the accessibility sizes it sits beside
/// the name's first line, and the line's parts stack.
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

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: large ? .top : .center, spacing: OLListTile.gap) {
            tile
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: large ? .top : .center, spacing: 8) {
                    OLTitle(title)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    accessory
                }
                figures
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The line, and the bar at its end as the Mac's header has it; under
    /// the line when they don't fit side by side, and the line's parts one
    /// under another when they don't fit on one line.
    private var figures: some View {
        let parts = Self.parts(open: open, total: total, archived: archived)
        // A bar once something's done, as the Lists card has it: before
        // that, an empty track says nothing "3 open" doesn't.
        let showsBar = total > open
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                inline(parts)
                if showsBar {
                    Spacer(minLength: 0)
                    bar.frame(width: Self.barWidth)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                inline(parts)
                if showsBar { bar }
            }
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in text(part) }
                }
                if showsBar { bar }
            }
        }
        .font(OLFont.meta.monospacedDigit())
        .foregroundStyle(OL.muted)
    }

    /// The bar's length beside the line.
    private static var barWidth: CGFloat { 88 }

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

/// A list's glyph on a tile of its colour: its emoji, or a symbol in the
/// colour made readable, on the colour at 20% over the page (26% in dark,
/// where a fifth of a colour sinks into the near-black), radius 14. A fixed
/// 56 pt at every text size, as a page's icon is; 40 in Find's rows. With
/// Increase Contrast a hairline draws its edge.
struct OLListTile: View {
    let icon: String
    let hex: UInt32
    var size: CGFloat = OLListTile.size
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    static let size: CGFloat = 56
    /// Between the tile and the name.
    static let gap: CGFloat = 14

    /// How much of the list's colour the tile is.
    static func share(_ scheme: ColorScheme) -> Double { scheme == .dark ? 0.26 : 0.20 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4, style: .continuous)
        // An emoji drawn small in its own box (🗻) still fills the tile.
        OLListGlyph(icon: icon.isEmpty ? "📋" : icon, accent: OLAccentTone.readable(hex),
                    size: (size * 0.6).rounded(), scalesWithText: false)
            .frame(width: size, height: size)
            .background { shape.fill(OLColorPair.color(hex, opacity: Self.share(scheme))) }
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
