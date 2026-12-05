//
//  OLColorMath.swift
//  SharediOS
//

import Foundation
import SwiftUI

/// The colour maths `OL`'s tokens were derived with
/// (docs/design/ios-taste/derive_tokens.py), for colours that only exist at
/// run time: a list's own colour behind its poster, say. WCAG luminance and
/// contrast, and the one move the design makes to reach a ratio: HSL
/// lightness, at the colour's own hue and saturation, in 0.5% steps.
nonisolated enum OLColorMath {
    static func channels(_ hex: UInt32) -> (red: Double, green: Double, blue: Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    static func hex(red: Double, green: Double, blue: Double) -> UInt32 {
        func byte(_ value: Double) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }

    /// WCAG 2 relative luminance.
    static func luminance(_ hex: UInt32) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (r, g, b) = channels(hex)
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG 2 contrast ratio, 1…21.
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    // MARK: HSL and HSB, as Python's colorsys

    static func hsl(_ hex: UInt32) -> (hue: Double, saturation: Double, lightness: Double) {
        let (r, g, b) = channels(hex)
        let high = max(r, g, b), low = min(r, g, b)
        let lightness = (high + low) / 2
        guard high != low else { return (0, 0, lightness) }
        let range = high - low
        let saturation = lightness <= 0.5 ? range / (high + low) : range / (2 - high - low)
        return (hue(r, g, b, high: high, range: range), saturation, lightness)
    }

    static func hex(hue: Double, saturation: Double, lightness: Double) -> UInt32 {
        guard saturation > 0 else { return hex(red: lightness, green: lightness, blue: lightness) }
        let m2 = lightness <= 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
        let m1 = 2 * lightness - m2
        func value(_ h: Double) -> Double {
            let h = h - floor(h)
            if h < 1 / 6 { return m1 + (m2 - m1) * h * 6 }
            if h < 0.5 { return m2 }
            if h < 2 / 3 { return m1 + (m2 - m1) * (2 / 3 - h) * 6 }
            return m1
        }
        return hex(red: value(hue + 1 / 3), green: value(hue), blue: value(hue - 1 / 3))
    }

    static func hsb(_ hex: UInt32) -> (hue: Double, saturation: Double, brightness: Double) {
        let (r, g, b) = channels(hex)
        let high = max(r, g, b), low = min(r, g, b)
        guard high > 0, high != low else { return (0, 0, high) }
        let range = high - low
        return (hue(r, g, b, high: high, range: range), range / high, high)
    }

    static func hex(hue: Double, saturation: Double, brightness: Double) -> UInt32 {
        let h = (hue - floor(hue)) * 6, sector = Int(h) % 6, f = h - floor(h)
        let p = brightness * (1 - saturation), q = brightness * (1 - saturation * f)
        let t = brightness * (1 - saturation * (1 - f)), v = brightness
        let (r, g, b): (Double, Double, Double) = switch sector {
        case 0: (v, t, p)
        case 1: (q, v, p)
        case 2: (p, v, t)
        case 3: (p, q, v)
        case 4: (t, p, v)
        default: (v, p, q)
        }
        return hex(red: r, green: g, blue: b)
    }

    private static func hue(_ r: Double, _ g: Double, _ b: Double, high: Double, range: Double) -> Double {
        let rc = (high - r) / range, gc = (high - g) / range, bc = (high - b) / range
        let h = r == high ? bc - gc : g == high ? 2 + rc - bc : 4 + gc - rc
        let sixth = h / 6
        return sixth - floor(sixth)
    }

    // MARK: The design's move

    /// Moves `hex`'s HSL lightness at its hue and saturation, darker or
    /// lighter, until `ok` holds or the lightness runs out.
    static func walk(_ hex: UInt32, darker: Bool, until ok: (UInt32) -> Bool) -> UInt32 {
        let (h, s, start) = hsl(hex)
        var l = start, current = hex
        while !ok(current) {
            l += darker ? -0.005 : 0.005
            if l <= 0 || l >= 1 { return self.hex(hue: h, saturation: s, lightness: min(1, max(0, l))) }
            current = self.hex(hue: h, saturation: s, lightness: l)
        }
        return current
    }

    /// `hex`, moved until it reads at `ratio` on every one of `backgrounds`.
    static func readable(_ hex: UInt32, darker: Bool, on backgrounds: [UInt32], ratio: Double) -> UInt32 {
        walk(hex, darker: darker) { colour in backgrounds.allSatisfy { contrast(colour, $0) >= ratio } }
    }

    /// A fill moved until `words` read on it at `ratio`: lighter under dark
    /// words, darker under light ones.
    static func under(_ fill: UInt32, words: UInt32, ratio: Double) -> UInt32 {
        walk(fill, darker: luminance(words) > luminance(fill)) { contrast($0, words) >= ratio }
    }

    // MARK: Mixing and perceived difference

    /// `a` with `share` of `b` through it, channel by channel, halves rounded
    /// up, as derive_tokens.py's `mix`.
    static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let x = Double((a >> UInt32(shift)) & 0xFF), y = Double((b >> UInt32(shift)) & 0xFF)
            return result | (UInt32((x * (1 - share) + y * share + 0.5).rounded(.down)) << UInt32(shift))
        }
    }

}

extension OLColorPair {
    /// A fill tone of a person's colour (a list's accent) for its poster,
    /// at one of the palette generator's three collection tiers, scaled by
    /// the colour's own saturation so a grey list stays grey; then moved
    /// until ink reads on it at 4.5:1, or 7:1 with Increase Contrast.
    /// `tier` 0 is the deepest tone, 1 the palest, 2 between.
    static func posterTone(_ hex: UInt32, tier: Int) -> OLColorPair {
        // The generator's (saturation, brightness) per tier, dark and light.
        let dark: [(Double, Double)] = [(0.70, 0.55), (0.40, 0.78), (0.55, 0.68)]
        let light: [(Double, Double)] = [(0.45, 0.82), (0.20, 0.95), (0.35, 0.88)]
        let tier = min(2, max(0, tier))
        let (hue, saturation, _) = OLColorMath.hsb(hex)
        // The generator's primary is 0.70 saturated; a greyer colour keeps its share.
        let share = min(1, saturation / 0.70)
        let lightSeed = OLColorMath.hex(hue: hue, saturation: light[tier].0 * share, brightness: light[tier].1)
        let darkSeed = OLColorMath.hex(hue: hue, saturation: dark[tier].0 * share, brightness: dark[tier].1)
        let ink = OL.Pair.ink
        let lightTone = OLColorMath.under(lightSeed, words: ink.light, ratio: 4.5)
        let darkTone = OLColorMath.under(darkSeed, words: ink.dark, ratio: 4.5)
        return OLColorPair(light: lightTone, dark: darkTone,
                           increasedLight: OLColorMath.under(lightTone, words: ink.increasedLight, ratio: 7),
                           increasedDark: OLColorMath.under(darkTone, words: ink.increasedDark, ratio: 7))
    }

    /// A person's colour as words, a glyph or a ring on any of the design's
    /// surfaces: 4.5:1, or 7:1 with Increase Contrast.
    static func readable(_ hex: UInt32) -> OLColorPair {
        let surfaces = [OL.Pair.ground, OL.Pair.card, OL.Pair.canvas, OL.Pair.surface, OL.Pair.sunken]
        let light = OLColorMath.readable(hex, darker: true, on: surfaces.map(\.light), ratio: 4.5)
        let dark = OLColorMath.readable(hex, darker: false, on: surfaces.map(\.dark), ratio: 4.5)
        return OLColorPair(light: light, dark: dark,
                           increasedLight: OLColorMath.readable(light, darker: true, on: surfaces.map(\.light), ratio: 7),
                           increasedDark: OLColorMath.readable(dark, darker: false, on: surfaces.map(\.dark), ratio: 7))
    }
}
