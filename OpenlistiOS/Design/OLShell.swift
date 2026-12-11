//
//  OLShell.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - Selection wash

/// The app shell's selection: the place on show (the dock's tab, the iPad
/// sidebar's row) sits in one honey wash, whichever place it is, as a
/// system tab bar or sidebar keeps one selection colour; the place's own
/// colour stays in its glyph and words, so a screen is still known by its
/// colour as Health's domains are (ios-taste, Apple Design DNA §16). A
/// person's list keeps its own colour's wash (`listWash`): their colour,
/// not the app's.
///
/// It's derived, not picked (`docs/design/ios-taste/derive_tokens.py`,
/// `OL.Pair.selection`): this file's own wash of the collection's gold
/// (Today's, the brand's neighbour at a ring's end). Measured on it: the
/// accent's words, every place's colour's words (collection 1–5) and
/// `muted` at 4.7–4.8:1 in light and dark, 7.2–8.1:1 with Increase Contrast;
/// ink at 13:1 (light) and 10:1 (dark).
extension OL {
    /// The tab or sidebar row on show's background (`OL.Pair.selection`).
    static let selectionWash = Pair.selection.color
}

/// Mixing a colour into another, as the list appearance sheet's shades do.
extension OLColorPair {
    /// `a` with `share` of `b` mixed through it, channel by channel.
    static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let x = Double((a >> UInt32(shift)) & 0xFF), y = Double((b >> UInt32(shift)) & 0xFF)
            return result | (UInt32((x * (1 - share) + y * share).rounded()) << UInt32(shift))
        }
    }
}
