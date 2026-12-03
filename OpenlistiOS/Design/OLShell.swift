//
//  OLShell.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - Selection wash

/// The app shell's selection: the place on show sits in a wash of its own
/// colour (the dock's tab, the iPad sidebar's row), so a screen is known by
/// its colour as Health's domains are (ios-taste, Apple Design DNA §16).
///
/// The wash is `OL.surface` with the colour's fill mixed through it, 40% in
/// light and 20% in dark, in sRGB. Those shares are the most that keep each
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
    /// The tab or row on show's background: its fill washed into the surface.
    var wash: Color { OLColorPair.wash(fillPair).color }
}
