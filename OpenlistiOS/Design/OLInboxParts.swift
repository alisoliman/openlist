//
//  OLInboxParts.swift
//  OpenlistiOS
//

import SwiftUI

// Parts the Inbox, Triage and Capture screens added in the ios-taste pass
// (docs/design/ios-taste/B.md), kept here until they're promoted beside the
// foundation's components.

// MARK: - Segmented progress

/// Progress through a batch taken one step at a time (a story's bars, a
/// lesson's): one segment a step, the steps done filled in the ring's
/// gradient (amber → honey → gold, spread over the whole bar so the fill
/// warms as it goes), the step on show in `lineStrong`, the rest a `sunken`
/// track. Past `maxSegments` it's one continuous bar. Done, current and to
/// come differ in lightness as well as hue, so colour isn't the only cue.
/// Hidden from VoiceOver: put the count beside it ("2 of 6"), which says it.
struct OLSegmentedProgress: View {
    let done: Int
    let total: Int
    /// Whether a step is on show after those done; false once the batch is through.
    var showsCurrent = true
    var maxSegments = 24
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 6
    @Environment(\.olStyle) private var style
    @Environment(\.colorSchemeContrast) private var contrast

    init(done: Int, total: Int, showsCurrent: Bool = true, maxSegments: Int = 24) {
        self.done = done
        self.total = total
        self.showsCurrent = showsCurrent
        self.maxSegments = maxSegments
    }

    var body: some View {
        let total = max(total, 1)
        let done = min(max(done, 0), total)
        let thickness = min(height, 10)
        Group {
            if total <= maxSegments {
                segments(total: total) { index in
                    index == done && showsCurrent ? OL.lineStrong : track
                }
                .overlay {
                    fill.mask { segments(total: total) { index in index < done ? .black : .clear } }
                }
            } else {
                Capsule(style: .continuous)
                    .fill(track)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            fill.frame(width: proxy.size.width * Double(done) / Double(total))
                        }
                    }
                    .clipShape(.capsule)
            }
        }
        .frame(height: thickness)
        .animation(style.animation(OLStyle.progress), value: done)
        .accessibilityHidden(true)
    }

    /// A well a layer apart from the page, or a hairline at 3:1 with
    /// Increase Contrast, so the steps to come still show.
    private var track: Color { contrast == .increased ? OL.line : OL.sunken }

    private var fill: LinearGradient {
        LinearGradient(colors: OL.ringColors, startPoint: .leading, endPoint: .trailing)
    }

    private func segments(total: Int, color: @escaping (Int) -> Color) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<total, id: \.self) { index in
                Capsule(style: .continuous).fill(color(index))
            }
        }
    }
}

// MARK: - Token chip

/// What a typed token was read as, in its own colour: a small capsule (30 pt,
/// 13 pt words, the small `OLChip`'s measure) on a palette fill, with a
/// glyph, a list's emoji or a label's dot before the words. The fill and
/// words come in pairs that hold contrast (a collection's `fill` under ink,
/// a status's soft chip under its words), and every token says what it is
/// in words or a glyph too, so colour is never the only cue.
struct OLTokenChip: View {
    let label: String
    var symbol: String?
    var glyph: String?
    var dot: Color?
    var fill: Color
    var foreground: Color
    /// The glyph's own colour, when not the words': medium priority's amber
    /// mark on a neutral chip.
    var symbolTint: Color?
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1

    init(_ label: String, symbol: String? = nil, glyph: String? = nil, dot: Color? = nil,
         fill: Color = OL.sunken, foreground: Color = OL.ink, symbolTint: Color? = nil) {
        self.label = label
        self.symbol = symbol
        self.glyph = glyph
        self.dot = dot
        self.fill = fill
        self.foreground = foreground
        self.symbolTint = symbolTint
    }

    static let height: CGFloat = 30

    var body: some View {
        HStack(spacing: 5) {
            if let dot { OLLabelDot(color: dot) }
            if let glyph { Text(glyph).font(.system(size: 14 * scale)) }
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12 * scale, weight: .bold))
                    .foregroundStyle(symbolTint ?? foreground)
            }
            if !label.isEmpty { Text(label) }
        }
        .font(OLFont.chipSmall)
        .foregroundStyle(foreground)
        .lineLimit(1)
        .padding(.horizontal, 11)
        .frame(minHeight: Self.height)
        .background(fill, in: .capsule)
    }
}

// MARK: - Stat tile

/// A count in a small card (Fitness's stat cards): a glyph, the figure in
/// the small stat's rounded type and its name under it. VoiceOver hears one
/// element, "Filed, 2".
struct OLStatTile: View {
    let value: Int
    let title: String
    let symbol: String
    var tint: Color = OL.muted
    /// One line for every glyph, so the figures beside each other line up.
    @ScaledMetric(relativeTo: .subheadline) private var glyphHeight: CGFloat = 22

    init(_ value: Int, title: String, symbol: String, tint: Color = OL.muted) {
        self.value = value
        self.title = title
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(height: glyphHeight, alignment: .leading)
                .accessibilityHidden(true)
            OLHeroMetric(value, label: title, scale: .small)
        }
        // As tall as its row, where a grid gives it the row's height.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .olCard()
    }
}

// MARK: - Primary label

/// A filled primary button's words (`.olPrimaryButton()`): white on the
/// accent, muted while disabled. Set explicitly because `OLScreen` gives its
/// column ink, which `.borderedProminent`'s own white would otherwise lose
/// to: ink on the accent is under 4:1.
struct OLPrimaryLabel: View {
    let title: String
    var symbol: String?
    var block = false
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, symbol: String? = nil, block: Bool = false) {
        self.title = title
        self.symbol = symbol
        self.block = block
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
        }
        .foregroundStyle(isEnabled ? OL.onAccent : OL.muted)
        .frame(maxWidth: block ? .infinity : nil)
    }
}
