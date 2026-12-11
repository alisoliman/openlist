//
//  OLInboxParts.swift
//  OpenlistiOS
//

import SwiftUI

// Parts the Inbox, Triage and Capture screens added in the ios-taste pass
// (docs/design/ios-taste/B.md), kept here until they're promoted beside the
// foundation's components.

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
            if let glyph = OLListSymbol.drawn(glyph) {
                Image(systemName: glyph).font(.system(size: 12 * scale, weight: .medium))
            }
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
