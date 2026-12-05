//
//  DesignTokenTests.swift
//  OpenlistiOSTests
//

import SwiftUI
import Testing
import UIKit
@testable import OpenlistiOS

/// The tokens' invariants: every one derived from the neutral base palette,
/// with four values, words at AA on every surface (7:1 with Increase
/// Contrast), rings and symbols at 3:1 (4.5:1), and fills that carry their
/// words. The accent is the ink, and nothing but what means something
/// (red, green, a list's own colour) carries a hue.
@MainActor
struct DesignTokenTests {
    typealias Token = (name: String, pair: OLColorPair)

    /// Every surface words and rings may sit on.
    static let surfaces: [Token] = [
        ("ground", OL.Pair.ground), ("card", OL.Pair.card), ("canvas", OL.Pair.canvas),
        ("surface", OL.Pair.surface), ("sunken", OL.Pair.sunken), ("accent-soft", OL.Pair.accentSoft),
    ]

    /// Words: 4.5:1 on every surface, 7:1 with Increase Contrast.
    static let words: [Token] = [
        ("ink", OL.Pair.ink), ("muted", OL.Pair.muted), ("accent-text", OL.Pair.accentText),
        ("star-text", OL.Pair.starText), ("info", OL.Pair.info), ("danger", OL.Pair.danger),
        ("success-text", OL.Pair.successText),
    ] + OL.Pair.items.enumerated().map { ("item\($0.offset)-text", $0.element.text) }

    /// Rings, symbols and graphics: 3:1 on every surface, 4.5:1 with Increase Contrast.
    static let graphics: [Token] = [
        ("line-strong", OL.Pair.lineStrong), ("star", OL.Pair.star), ("ring-start", OL.Pair.ringStart),
        ("ring-end", OL.Pair.ringEnd), ("success", OL.Pair.success), ("amber", OL.Pair.amber),
    ]

    /// Fills and the words or glyphs drawn on them, at the ratio they need.
    static let fills: [(name: String, fill: OLColorPair, words: OLColorPair, ratio: Double, increased: Double)] = [
        ("accent", OL.Pair.accent, OL.Pair.onAccent, 4.5, 7),
        ("highlight", OL.Pair.highlight, OL.Pair.onHighlight, 4.5, 7),
        ("danger", OL.Pair.danger, OL.Pair.onDanger, 4.5, 7),
        ("tray", OL.Pair.tray, OL.Pair.onTray, 4.5, 7),
        ("floating-bar", OL.Pair.floatingBar, OL.Pair.onTray, 4.5, 7),
        // A tick: a symbol's 3:1.
        ("success", OL.Pair.success, OL.Pair.onSuccess, 3, 4.5),
        ("danger-soft", OL.Pair.dangerSoft, OL.Pair.danger, 4.5, 7),
        ("success-soft", OL.Pair.successSoft, OL.Pair.successText, 4.5, 7),
        // A picked segment's or pill part's words.
        ("raised", OL.Pair.raised, OL.Pair.ink, 4.5, 7),
    ] + OL.Pair.items.enumerated().map { ("item\($0.offset)", $0.element.fill, OL.Pair.ink, 4.5, 7) }

    static let allTokens: [Token] = surfaces + words + graphics
        + fills.map { ($0.name, $0.fill) } + [("line", OL.Pair.line), ("heat-empty", OL.Pair.heatEmpty)]

    static let schemes: [ColorScheme] = [.light, .dark]

    // MARK: The palette

    /// The surfaces are the base palette's own colours, not near them.
    @Test func surfacesAreThePalettes() {
        #expect(Self.near(OL.Pair.ground.light, Palette.lightGrouped))
        #expect(Self.near(OL.Pair.ground.dark, Palette.surface))
        #expect(Self.near(OL.Pair.card.light, Palette.lightSurface))
        #expect(Self.near(OL.Pair.card.dark, Palette.cardBackground))
        #expect(Self.near(OL.Pair.canvas.light, Palette.lightGrouped))
        #expect(Self.near(OL.Pair.surface.light, Palette.lightSurface))
        #expect(Self.near(OL.Pair.surface.dark, Palette.elevated))
        #expect(Self.near(OL.Pair.sunken.light, Palette.lightSecondary))
        #expect(Self.near(OL.Pair.sunken.dark, Palette.secondary))
        #expect(Self.near(OL.Pair.ink.light, Palette.lightTextPrimary))
        #expect(Self.near(OL.Pair.ink.dark, Palette.textPrimary))
        #expect(Self.near(OL.Pair.onAccent.light, Palette.lightSurface))
    }

    /// The accent is the ink, in every variant: the fill, its words' tone,
    /// the star and the rings, black and white with Increase Contrast.
    @Test func theAccentIsTheInk() {
        for (name, pair) in [("accent", OL.Pair.accent), ("accent-text", OL.Pair.accentText), ("star", OL.Pair.star),
                             ("star-text", OL.Pair.starText), ("ring-end", OL.Pair.ringEnd)] {
            #expect(pair == OL.Pair.ink, "\(name)")
        }
        #expect(OL.Pair.ink.increasedLight == 0x000000 && OL.Pair.ink.increasedDark == 0xFFFFFF)
    }

    /// No gold, honey, amber or cream: every token but the status colours
    /// is a neutral, CIE chroma 4 or less, Apple's greys' own cool cast
    /// included (their worst, `lineStrong`, is 3.6), and none of them leans
    /// warm: a tint of 1.5 or more never sits in the warm hues, 20°–120°,
    /// where the honey's cream (#FCFBF7, 2.1 at 90°) did. Colour is left to
    /// what means something.
    @Test func onlyMeaningCarriesAHue() {
        let meaningful: Set<String> = ["danger", "danger-soft", "success", "success-soft", "success-text",
                                       "on-danger", "on-success"]
        let named: [Token] = Self.allTokens + [("on-danger", OL.Pair.onDanger), ("on-success", OL.Pair.onSuccess),
                                               ("selection", OL.Pair.selection), ("ring-start", OL.Pair.ringStart),
                                               ("control-tint", OL.Pair.controlTint), ("raised", OL.Pair.raised),
                                               ("warm-shadow", OL.Pair.warmShadow), ("on-tray", OL.Pair.onTray)]
        for (name, pair) in named where !meaningful.contains(name) {
            for hex in [pair.light, pair.dark, pair.increasedLight, pair.increasedDark] {
                let (_, a, b) = Self.lab(hex)
                let chroma = (a * a + b * b).squareRoot()
                var hue = atan2(b, a) * 180 / .pi
                if hue < 0 { hue += 360 }
                #expect(chroma <= 4, "\(name) \(String(hex, radix: 16)) carries a hue (chroma \(chroma))")
                #expect(chroma < 1.5 || !(20...120).contains(hue),
                        "\(name) \(String(hex, radix: 16)) leans warm (chroma \(chroma) at \(hue)°)")
            }
        }
        // The old cream would fail it.
        let (_, a, b) = Self.lab(0xFCFBF7)
        #expect((a * a + b * b).squareRoot() >= 1.5 && (20...120).contains(atan2(b, a) * 180 / .pi))
    }

    /// Every token's Increase Contrast variants keep its hue (to the
    /// rounding of a byte), as the derivation only walks lightness.
    @Test func increasedContrastKeepsEachHue() {
        for (name, pair) in Self.words + Self.graphics where OLColorMath.hsl(pair.light).saturation > 0.15 {
            for (standard, increased) in [(pair.light, pair.increasedLight), (pair.dark, pair.increasedDark)] {
                let delta = abs(OLColorMath.hsl(standard).hue - OLColorMath.hsl(increased).hue) * 360
                #expect(min(delta, 360 - delta) < 6, "\(name) turns \(delta)°")
            }
        }
    }

    /// The run-time maths is the derivation script's: walking the base's
    /// light secondary grey to words' 4.5:1 on the surfaces lands on `muted`.
    @Test func theRunTimeMathsMatchesTheScript() {
        let start = Self.hex(UIColor(Palette.lightTextSecondary), .light)
        let backgrounds = Self.surfaces.map(\.pair.light)
        #expect(OLColorMath.readable(start, darker: true, on: backgrounds, ratio: 4.5) == OL.Pair.muted.light)
        let (h, s, l) = OLColorMath.hsl(0x8C6B31)
        #expect(OLColorMath.hex(hue: h, saturation: s, lightness: l) == 0x8C6B31)
        let (hb, sb, bb) = OLColorMath.hsb(0x3E7F89)
        #expect(OLColorMath.hex(hue: hb, saturation: sb, brightness: bb) == 0x3E7F89)
    }

    // MARK: Contrast

    /// Words keep AA on every surface, and 7:1 with Increase Contrast.
    @Test func wordsReadOnEverySurface() {
        for scheme in Self.schemes {
            for (surfaceName, surface) in Self.surfaces {
                for (name, pair) in Self.words {
                    #expect(Self.contrast(pair.hex(for: scheme), surface.hex(for: scheme)) >= 4.5,
                            "\(name) on \(surfaceName) \(scheme)")
                    #expect(Self.contrast(pair.hex(for: scheme, contrast: .increased),
                                          surface.hex(for: scheme, contrast: .increased)) >= 7,
                            "\(name) on \(surfaceName) \(scheme), increased")
                }
            }
        }
    }

    /// Rings, symbols and the checkbox's edge keep 3:1 on every surface, and
    /// 4.5:1 with Increase Contrast.
    @Test func graphicsReadOnEverySurface() {
        for scheme in Self.schemes {
            for (surfaceName, surface) in Self.surfaces {
                for (name, pair) in Self.graphics {
                    #expect(Self.contrast(pair.hex(for: scheme), surface.hex(for: scheme)) >= 3,
                            "\(name) on \(surfaceName) \(scheme)")
                    #expect(Self.contrast(pair.hex(for: scheme, contrast: .increased),
                                          surface.hex(for: scheme, contrast: .increased)) >= 4.5,
                            "\(name) on \(surfaceName) \(scheme), increased")
                }
            }
        }
    }

    /// Every fill carries its words: the page's colour on the ink's fill,
    /// white on the highlight and the tray, ink on the collection's fills,
    /// status words on their chips.
    @Test func fillsCarryTheirWords() {
        for scheme in Self.schemes {
            for (name, fill, words, ratio, increased) in Self.fills {
                #expect(Self.contrast(words.hex(for: scheme), fill.hex(for: scheme)) >= ratio, "\(name) \(scheme)")
                #expect(Self.contrast(words.hex(for: scheme, contrast: .increased),
                                      fill.hex(for: scheme, contrast: .increased)) >= increased,
                        "\(name) \(scheme), increased")
            }
        }
    }

    /// The ink's fill carries the page's colour at 7:1 or more in every
    /// appearance and contrast. A native switch takes the ink in light; in
    /// dark, where its white knob would vanish on a near-white track, a grey
    /// the knob shows on at 3:1 (4.5:1 with Increase Contrast).
    @Test func theAccentCarriesThePageAndSwitchesKeepTheirKnob() {
        for scheme in Self.schemes {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                #expect(Self.contrast(OL.Pair.onAccent.hex(for: scheme, contrast: contrast),
                                      OL.Pair.accent.hex(for: scheme, contrast: contrast)) >= 7, "\(scheme) \(contrast)")
            }
        }
        #expect(OL.Pair.controlTint.light == OL.Pair.accent.light)
        #expect(Self.contrast(0xFFFFFF, OL.Pair.controlTint.dark) >= 3)
        #expect(Self.contrast(0xFFFFFF, OL.Pair.controlTint.increasedDark) >= 4.5)
    }

    /// A gradient card's mesh blends neighbouring fills; ink reads on the
    /// blend halfway between each pair too.
    @Test func meshesStayReadable() {
        let items = OL.Pair.items.map(\.fill)
        for scheme in Self.schemes {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                let ink = OL.Pair.ink.hex(for: scheme, contrast: contrast)
                for index in items.indices.dropLast() {
                    let blend = Self.mix(items[index].hex(for: scheme, contrast: contrast),
                                         items[index + 1].hex(for: scheme, contrast: contrast))
                    #expect(Self.contrast(ink, blend) >= (contrast == .increased ? 7 : 4.5) * 0.95,
                            "items \(index)–\(index + 1) \(scheme) \(contrast)")
                }
            }
        }
    }

    /// Increase Contrast never weakens a token, and draws hairlines strong
    /// enough to edge a card: 3:1, well past the standard's.
    @Test func increasedContrastStrengthensEveryToken() {
        for scheme in Self.schemes {
            for (name, pair) in Self.words + Self.graphics {
                let standard = Self.surfaces.map { Self.contrast(pair.hex(for: scheme), $0.pair.hex(for: scheme)) }.min()!
                let increased = Self.surfaces.map {
                    Self.contrast(pair.hex(for: scheme, contrast: .increased), $0.pair.hex(for: scheme, contrast: .increased))
                }.min()!
                #expect(increased >= standard, "\(name) \(scheme)")
            }
            let line = OL.Pair.line, surface = OL.Pair.surface.hex(for: scheme)
            #expect(Self.contrast(line.hex(for: scheme, contrast: .increased), surface) >= 3)
            #expect(Self.contrast(line.hex(for: scheme, contrast: .increased), surface)
                    > Self.contrast(line.hex(for: scheme), surface) * 1.6)
        }
    }

    /// Every token has its four values, and each resolves from the trait
    /// collection: appearance and Increase Contrast.
    @Test func everyTokenResolvesItsFourValues() {
        for (name, pair) in Self.allTokens {
            #expect(Self.hex(pair.uiColor, .light) == pair.light, "\(name) light")
            #expect(Self.hex(pair.uiColor, .dark) == pair.dark, "\(name) dark")
            #expect(Self.hex(pair.uiColor, .light, contrast: .high) == pair.increasedLight, "\(name) increased light")
            #expect(Self.hex(pair.uiColor, .dark, contrast: .high) == pair.increasedDark, "\(name) increased dark")
        }
        #expect(Self.hex(UIColor(OL.band), .light) == OL.Pair.sunken.light)
        #expect(Self.hex(UIColor(OL.band), .dark) == OL.Pair.sunken.dark)
        #expect(Self.hex(UIColor(OLPalette(.light, contrast: .increased).muted), .dark) == OL.Pair.muted.increasedLight)
        #expect(Self.hex(UIColor(OLPalette(.dark).muted), .light) == OL.Pair.muted.dark)
    }

    /// Widgets and the Live Activity draw one appearance whatever the phone's.
    @Test func palettesAreFixed() {
        #expect(Self.hex(UIColor(OLPalette.dark.surface), .light) == OL.Pair.surface.dark)
        #expect(Self.hex(UIColor(OLPalette.light.ink), .dark) == OL.Pair.ink.light)
    }

    // MARK: Modes

    /// In dark every screen sits on one near-black page, whatever its mode:
    /// moving between a dashboard and a utility screen never changes the
    /// ground. A dashboard's cards float a layer above it, a utility
    /// screen's a layer higher still, and wells above those; each layer is
    /// tellable from the one beneath (CIE76 ΔE at least 3, as the skill's
    /// verifier asks of card and surface).
    @Test func modesLayerTheirSurfaces() {
        let ground = OL.Pair.ground.dark, card = OL.Pair.card.dark
        let canvas = OL.Pair.canvas.dark, surface = OL.Pair.surface.dark, sunken = OL.Pair.sunken.dark
        #expect(OLColorMath.luminance(ground) < 0.01)
        #expect(canvas == ground, "one page in dark")
        for (below, above) in [(ground, card), (card, surface), (canvas, surface), (surface, sunken)] {
            #expect(OLColorMath.luminance(above) > OLColorMath.luminance(below))
            #expect(Self.deltaE(below, above) >= 3)
        }
    }

    /// One ground in light too (the owner's call, round 5): every page, a
    /// dashboard's as much as a utility screen's, is the grouped grey under
    /// white cards, and a well still stands off both (ΔE 4.5 and more).
    @Test func everyPageSitsOnTheGroupedGreyInLight() {
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let ground = OL.Pair.ground.hex(for: .light, contrast: contrast)
            let card = OL.Pair.card.hex(for: .light, contrast: contrast)
            #expect(ground == OL.Pair.canvas.hex(for: .light, contrast: contrast))
            #expect(card == OL.Pair.surface.hex(for: .light, contrast: contrast))
            #expect(card == 0xFFFFFF)
            #expect(Self.deltaE(ground, card) >= 4.5)
            let well = OL.Pair.sunken.hex(for: .light, contrast: contrast)
            #expect(Self.deltaE(well, ground) >= 4.5 && Self.deltaE(well, card) >= 4.5)
        }
        #expect(OL.Pair.onAccent.light == 0xFFFFFF, "white words on the ink, not the grey page")
    }

    /// The picked segment or pill part stands out of its well: lighter than
    /// the well in both appearances and contrasts, a layer apart at least,
    /// so the choice reads without its label's weight or outline.
    @Test func thePickedPartStandsOutOfItsWell() {
        for scheme in Self.schemes {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                let raised = OL.Pair.raised.hex(for: scheme, contrast: contrast)
                let well = OL.Pair.sunken.hex(for: scheme, contrast: contrast)
                #expect(OLColorMath.luminance(raised) > OLColorMath.luminance(well), "\(scheme) \(contrast)")
                #expect(Self.deltaE(raised, well) >= 6, "\(scheme) \(contrast)")
            }
        }
    }

    // MARK: A person's colours

    /// A list's poster takes three tones of its colour that ink reads on, in
    /// every appearance and contrast, whatever colour the list has.
    @Test func postersCarryInkForEveryListColour() {
        for accent in ListAccent.allCases {
            for tier in 0..<3 {
                let tone = OLColorPair.posterTone(accent.hex, tier: tier)
                for scheme in Self.schemes {
                    #expect(Self.contrast(OL.Pair.ink.hex(for: scheme), tone.hex(for: scheme)) >= 4.5,
                            "\(accent) tier \(tier) \(scheme)")
                    #expect(Self.contrast(OL.Pair.ink.hex(for: scheme, contrast: .increased),
                                          tone.hex(for: scheme, contrast: .increased)) >= 7,
                            "\(accent) tier \(tier) \(scheme), increased")
                }
            }
            let readable = OLColorPair.readable(accent.hex)
            for scheme in Self.schemes {
                for (_, surface) in Self.surfaces.dropLast() {
                    #expect(Self.contrast(readable.hex(for: scheme), surface.hex(for: scheme)) >= 4.5, "\(accent) \(scheme)")
                }
            }
        }
    }

    /// A list's wash is a tint, never a fill: every list colour sits the
    /// same ΔE from the card or page beneath (6 in light, 5 in dark, no
    /// more), no darker than a well in light, so every word that reads on a
    /// well reads on it, and in dark at the near-black's own lightness or
    /// below, so it never lifts into a grey haze. Only a grey list may fall
    /// short of it.
    @Test func listWashesAreFaintTints() {
        let hexes = ListAccent.allCases.map(\.hex) + [ListAccent.inboxHex]
        for hex in hexes {
            for surface in [OL.Pair.surface, OL.Pair.card, OL.Pair.canvas] {
                let wash = OLListTint.washPair(hex, over: surface)
                for scheme in Self.schemes {
                    for contrast in [ColorSchemeContrast.standard, .increased] {
                        let top = wash.hex(for: scheme, contrast: contrast), base = surface.hex(for: scheme, contrast: contrast)
                        let label = "\(String(hex, radix: 16)) over \(String(base, radix: 16)) \(scheme) \(contrast)"
                        #expect(Self.deltaE(top, base) <= (scheme == .dark ? 5 : 6) + 0.01, "\(label): a fill")
                        #expect(Self.contrast(OL.Pair.ink.hex(for: scheme, contrast: contrast), top) >= (contrast == .increased ? 7 : 4.5))
                        #expect(Self.contrast(OL.Pair.muted.hex(for: scheme, contrast: contrast), top)
                                >= (contrast == .increased ? 7 : 4.5), "\(label): muted")
                        if scheme == .dark {
                            #expect(OLColorMath.luminance(top) <= OLColorMath.luminance(base), "\(label): lifts the ground")
                        } else {
                            let well = OL.Pair.sunken.hex(for: scheme, contrast: contrast)
                            #expect(OLColorMath.luminance(top) >= OLColorMath.luminance(well), "\(label): darker than a well")
                        }
                        if hex != ListAccent.graphite.hex, base != OL.Pair.ground.dark {
                            #expect(Self.deltaE(top, base) >= 4, "\(label): too faint to read as the list's")
                        }
                    }
                }
            }
        }
        // The run-time maths is the script's (derive_tokens.py --washes).
        #expect(OLListTint.washPair(ListAccent.violet.hex, over: OL.Pair.surface).light == 0xF7F5FE)
        #expect(OLListTint.washPair(ListAccent.amber.hex, over: OL.Pair.surface).dark == 0x2E2A26)
        #expect(OLListTint.washPair(ListAccent.teal.hex, over: OL.Pair.canvas).light == 0xDDE8EC)
    }

    /// A grey list's poster stays grey: the tones keep the colour's own share
    /// of saturation.
    @Test func greyListsKeepGreyPosters() {
        let tone = OLColorPair.posterTone(ListAccent.graphite.hex, tier: 0)
        #expect(OLColorMath.hsb(tone.light).saturation < 0.1)
        #expect(OLColorMath.hsb(tone.dark).saturation < 0.1)
    }

    /// The dock's screens draw their glyphs and words in the ink: a place
    /// is known by its glyph and name, not a colour of its own.
    @Test func screensDrawInTheInk() {
        for tab in PhoneTab.allCases {
            #expect(tab.identity.textPair == OL.Pair.ink, "\(tab)")
        }
    }

    /// The serif is bundled and registered through UIAppFonts.
    @Test func theSerifIsInstalled() {
        #expect(OLSerif.isAvailable)
        #expect(UIFont(name: OLSerif.fontName, size: 36) != nil)
    }

    // MARK: Helpers

    static func hex(_ color: UIColor, _ style: UIUserInterfaceStyle,
                    contrast: UIAccessibilityContrast = .normal) -> UInt32 {
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = style
            traits.accessibilityContrast = contrast
        }
        let resolved = color.resolvedColor(with: traits)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }

    /// Within a byte per channel of the palette's colour.
    static func near(_ hex: UInt32, _ color: Color) -> Bool {
        let other = Self.hex(UIColor(color), .light)
        return [16, 8, 0].allSatisfy { shift in
            abs(Int((hex >> UInt32(shift)) & 0xFF) - Int((other >> UInt32(shift)) & 0xFF)) <= 1
        }
    }

    static func mix(_ a: UInt32, _ b: UInt32) -> UInt32 {
        let (ar, ag, ab) = OLColorMath.channels(a), (br, bg, bb) = OLColorMath.channels(b)
        return OLColorMath.hex(red: (ar + br) / 2, green: (ag + bg) / 2, blue: (ab + bb) / 2)
    }

    /// CIE L*a*b* (D65), as derive_tokens.py computes it.
    static func lab(_ hex: UInt32) -> (Double, Double, Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (r, g, b) = OLColorMath.channels(hex)
        let (lr, lg, lb) = (linear(r), linear(g), linear(b))
        let x = 0.4124564 * lr + 0.3575761 * lg + 0.1804375 * lb
        let y = 0.2126729 * lr + 0.7151522 * lg + 0.0721750 * lb
        let z = 0.0193339 * lr + 0.1191920 * lg + 0.9503041 * lb
        func f(_ t: Double) -> Double { t > 0.008856 ? pow(t, 1 / 3) : 7.787 * t + 16 / 116 }
        let (fx, fy, fz) = (f(x / 0.95047), f(y), f(z / 1.08883))
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    static func deltaE(_ a: UInt32, _ b: UInt32) -> Double {
        let (l1, a1, b1) = lab(a), (l2, a2, b2) = lab(b)
        return ((l1 - l2) * (l1 - l2) + (a1 - a2) * (a1 - a2) + (b1 - b2) * (b1 - b2)).squareRoot()
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func channel(_ value: UInt32) -> Double {
                let c = Double(value) / 255
                return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(hex >> 16 & 0xFF) + 0.7152 * channel(hex >> 8 & 0xFF) + 0.0722 * channel(hex & 0xFF)
        }
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}
