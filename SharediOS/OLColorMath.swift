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

    /// CIE L*a*b* (D65).
    static func lab(_ hex: UInt32) -> (l: Double, a: Double, b: Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (r, g, b) = channels(hex)
        let (lr, lg, lb) = (linear(r), linear(g), linear(b))
        let x = 0.4124564 * lr + 0.3575761 * lg + 0.1804375 * lb
        let y = 0.2126729 * lr + 0.7151522 * lg + 0.0721750 * lb
        let z = 0.0193339 * lr + 0.1191920 * lg + 0.9503041 * lb
        func f(_ t: Double) -> Double { t > 0.008856 ? pow(t, 1 / 3) : 7.787 * t + 16 / 116 }
        let (fx, fy, fz) = (f(x / 0.95047), f(y), f(z / 1.08883))
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// CIE76 ΔE: how far apart two colours look.
    static func deltaE(_ a: UInt32, _ b: UInt32) -> Double {
        let (l1, a1, b1) = lab(a), (l2, a2, b2) = lab(b)
        return ((l1 - l2) * (l1 - l2) + (a1 - a2) * (a1 - a2) + (b1 - b2) * (b1 - b2)).squareRoot()
    }

    // MARK: A list's wash

    /// How far a list's wash sits from what's beneath it at its strongest,
    /// in ΔE: a tint, about the step from the grouped grey to a white card,
    /// never a fill. The same for every colour, so amber is as faint as
    /// violet; a little less in dark, where a hue shows more.
    static let washDeltaE = (light: 6.0, dark: 5.0)

    /// A list's colour (`hex`, as `ListAccent` stores it) as a faint wash over
    /// `base`, at its strongest: mixed into `base` until it's `washDeltaE`
    /// from it. In light it stops sooner if it would grow darker than a well
    /// (`well`), so every word that reads on a well reads on it. In dark the
    /// mix is walked back down to `base`'s own lightness at its hue and
    /// saturation, so the wash adds the list's hue and never lifts the
    /// near-black into a grey haze (a warm colour mixed into a dark grey is
    /// what reads as mud). A grey list stays grey: one that never gets that
    /// far keeps the whole colour, walked down. derive_tokens.py's
    /// `wash_top`; `--washes` prints every list colour's.
    static func washTop(_ hex: UInt32, over base: UInt32, dark: Bool, well: UInt32) -> UInt32 {
        let target = dark ? washDeltaE.dark : washDeltaE.light
        let baseLuminance = luminance(base), wellLuminance = luminance(well)
        func at(_ share: Double) -> UInt32 {
            let mixed = mix(base, hex, share)
            return dark ? walk(mixed, darker: true) { luminance($0) <= baseLuminance } : mixed
        }
        func faint(_ colour: UInt32) -> Bool {
            deltaE(colour, base) <= target && (dark || luminance(colour) >= wellLuminance)
        }
        if faint(at(1)) { return at(1) }
        var low = 0.0, high = 1.0
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if faint(at(middle)) { low = middle } else { high = middle }
        }
        return at(low)
    }
}

/// A list's colour as a faint wash at the top of its card, its page and a
/// triage card (the owner's call, round 5: a tint, not a fill, and never
/// muddy in dark). Its strength is derived, not picked
/// (`OLColorMath.washTop`): every list colour sits the same ΔE from the
/// card or page beneath, ink and `muted` read on it as on a well, and in
/// dark it keeps the near-black's lightness. Pass the surface the wash lies
/// on: `OL.Pair.surface` for a card (white in light), `OL.Pair.canvas` for a
/// page. Worked out once per colour and surface.
enum OLListTint {
    private struct Key: Hashable { let hex: UInt32; let surface: OLColorPair }
    private static var pairs: [Key: OLColorPair] = [:]

    /// The wash at its strongest over `surface`, opaque, in every appearance
    /// and contrast.
    static func washPair(_ hex: UInt32, over surface: OLColorPair = OL.Pair.surface) -> OLColorPair {
        let key = Key(hex: hex, surface: surface)
        if let pair = pairs[key] { return pair }
        let well = OL.Pair.sunken
        let pair = OLColorPair(
            light: OLColorMath.washTop(hex, over: surface.light, dark: false, well: well.light),
            dark: OLColorMath.washTop(hex, over: surface.dark, dark: true, well: well.dark),
            increasedLight: OLColorMath.washTop(hex, over: surface.increasedLight, dark: false, well: well.increasedLight),
            increasedDark: OLColorMath.washTop(hex, over: surface.increasedDark, dark: true, well: well.increasedDark))
        pairs[key] = pair
        return pair
    }

    /// The wash at its strongest over `surface`: the flat part above a
    /// page's top, or a gradient's first stop.
    static func wash(_ hex: UInt32, over surface: OLColorPair = OL.Pair.surface) -> Color {
        washPair(hex, over: surface).color
    }

    /// The wash eased out to nothing, top to bottom, for a `LinearGradient`
    /// over `surface`: strongest at the top, about half by 40%, a fifth by
    /// 75%, gone at the foot, so it has no edge where it ends.
    static func stops(_ hex: UInt32, over surface: OLColorPair = OL.Pair.surface) -> [Gradient.Stop] {
        let top = wash(hex, over: surface)
        return [.init(color: top, location: 0), .init(color: top.opacity(0.55), location: 0.4),
                .init(color: top.opacity(0.18), location: 0.75), .init(color: top.opacity(0), location: 1)]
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
