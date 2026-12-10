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

/// A colour's own wash, for a person's list's selected row (`listWash`):
/// `OL.surface` with the colour's fill mixed through it, 40% in light and
/// 20% in dark, in sRGB. Those shares are the most that keep each
/// place's colour's `text` (collection 1–5) at 4.5:1 on its own wash (7:1
/// with Increase Contrast), the dock's 11 pt labels included; ink reads on
/// any wash. Measured: light 4.69–5.62, dark 4.72–4.79, increased 7.22 and
/// 8.01 at the least. Brick (0), no place's colour, has no wash (3.9:1).
extension OLColorPair {
    static let washShare = (light: 0.4, dark: 0.2)

    /// `colour`'s wash over the surface, in every appearance and contrast.
    static func wash(_ colour: OLColorPair) -> OLColorPair {
        let surface = OL.Pair.surface
        return OLColorPair(light: mix(surface.light, colour.light, washShare.light),
                           dark: mix(surface.dark, colour.dark, washShare.dark),
                           increasedLight: mix(surface.increasedLight, colour.increasedLight, washShare.light),
                           increasedDark: mix(surface.increasedDark, colour.increasedDark, washShare.dark))
    }

    /// A person's colour (a list's accent): the wash of its palest poster
    /// tone, so a vivid system colour is as quiet as the app's own pastels.
    /// Ink reads on it as on the tone.
    static func listWash(_ hex: UInt32) -> OLColorPair { wash(posterTone(hex, tier: 1)) }

    /// `a` with `share` of `b` mixed through it, channel by channel.
    static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let x = Double((a >> UInt32(shift)) & 0xFF), y = Double((b >> UInt32(shift)) & 0xFF)
            return result | (UInt32((x * (1 - share) + y * share).rounded()) << UInt32(shift))
        }
    }
}

extension OLCollectionColor {
    /// The tab or row on show's background: the shell's one selection wash
    /// (`OL.selectionWash`), the same for every place, which keeps its
    /// colour in its glyph and words on it.
    var wash: Color { OL.selectionWash }
}
