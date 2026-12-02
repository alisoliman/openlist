//
//  DesignTokenTests.swift
//  OpenlistiOSTests
//

import SwiftUI
import Testing
import UIKit
@testable import OpenlistiOS

/// The tokens' values, in both appearances: monochrome, as the Mac's.
struct DesignTokenTests {
    /// Every colour token the app draws with, light and dark.
    static let tokens: [(String, OLColorPair, UInt32, UInt32)] = [
        ("canvas", OL.Pair.canvas, 0xF4F4F2, 0x1C1C1E),
        ("surface", OL.Pair.surface, 0xFFFFFF, 0x2A2A2D),
        ("sunken", OL.Pair.sunken, 0xECECEA, 0x343437),
        ("line", OL.Pair.line, 0xE7E7E5, 0x3A3A3D),
        ("line-strong", OL.Pair.lineStrong, 0x7C7C7A, 0x818184),
        ("ink", OL.Pair.ink, 0x151417, 0xF2F1F4),
        ("muted", OL.Pair.muted, 0x6B6B69, 0x9F9FA2),
        ("accent", OL.Pair.accent, 0x151417, 0xF2F1F4),
        ("on-accent", OL.Pair.onAccent, 0xFFFFFF, 0x151417),
        ("accent-text", OL.Pair.accentText, 0x151417, 0xF2F1F4),
        ("accent-soft", OL.Pair.accentSoft, 0xECECEA, 0x343437),
        ("control-tint", OL.Pair.controlTint, 0x2E2E31, 0x8F8F92),
        ("star", OL.Pair.star, 0xC97109, 0xE8891A),
        ("star-text", OL.Pair.starText, 0xA45600, 0xF0A24A),
        ("danger", OL.Pair.danger, 0xC03928, 0xFF7D6E),
        ("on-danger", OL.Pair.onDanger, 0xFFFFFF, 0x3A0F0A),
        ("danger-soft", OL.Pair.dangerSoft, 0xFBE5E1, 0x3A2426),
        ("info", OL.Pair.info, 0x2F6FDC, 0x76A6FF),
        ("success", OL.Pair.success, 0x2A9466, 0x3A9772),
        ("success-text", OL.Pair.successText, 0x1C7750, 0x5CC796),
        ("success-soft", OL.Pair.successSoft, 0xE1F2E9, 0x1F3329),
        ("amber", OL.Pair.amber, 0xB57C00, 0xF2C14E),
    ]

    /// The surfaces, greys and the accent: no hue in either appearance.
    static let neutrals: [(String, OLColorPair)] = [
        ("canvas", OL.Pair.canvas), ("surface", OL.Pair.surface), ("sunken", OL.Pair.sunken),
        ("line", OL.Pair.line), ("line-strong", OL.Pair.lineStrong), ("ink", OL.Pair.ink),
        ("muted", OL.Pair.muted), ("accent", OL.Pair.accent), ("on-accent", OL.Pair.onAccent),
        ("accent-text", OL.Pair.accentText), ("accent-soft", OL.Pair.accentSoft),
        ("control-tint", OL.Pair.controlTint),
    ]

    @Test func pairsHoldTheirValues() {
        for (name, pair, light, dark) in Self.tokens {
            #expect(pair.light == light, "\(name) light")
            #expect(pair.dark == dark, "\(name) dark")
        }
    }

    /// The colours views draw with follow the trait collection.
    @Test func dynamicColoursResolvePerAppearance() {
        for (name, pair, light, dark) in Self.tokens {
            #expect(Self.hex(pair.uiColor, .light) == light, "\(name) light")
            #expect(Self.hex(pair.uiColor, .dark) == dark, "\(name) dark")
        }
        #expect(Self.hex(UIColor(OL.canvas), .dark) == 0x1C1C1E)
        #expect(Self.hex(UIColor(OL.canvas), .light) == 0xF4F4F2)
        #expect(Self.hex(UIColor(OL.band), .light) == OL.Pair.sunken.light)
        #expect(Self.hex(UIColor(OL.band), .dark) == OL.Pair.sunken.dark)
    }

    /// Widgets and the Live Activity draw one appearance whatever the phone's.
    @Test func palettesAreFixed() {
        #expect(Self.hex(UIColor(OLPalette.dark.surface), .light) == 0x2A2A2D)
        #expect(Self.hex(UIColor(OLPalette.light.ink), .dark) == 0x151417)
    }

    /// The surfaces lost their warm and violet casts, as the Mac's did: no
    /// channel strays more than 3 from the others, as the Mac's cool dark
    /// greys (`NX.card`'s 0x2A2A2D) at most.
    @Test func neutralTokensCarryNoHue() {
        for (name, pair) in Self.neutrals {
            for (appearance, hex) in [("light", pair.light), ("dark", pair.dark)] {
                let channels = [hex >> 16 & 0xFF, hex >> 8 & 0xFF, hex & 0xFF]
                #expect(channels.max()! - channels.min()! <= 3, "\(name) \(appearance) has a hue")
            }
        }
    }

    /// Muted words stay AA on every surface they sit on, and an open
    /// checkbox's ring stays 3:1 on a card.
    @Test func greysKeepTheirContrast() {
        for background in [OL.Pair.canvas, OL.Pair.surface, OL.Pair.sunken] {
            #expect(Self.contrast(OL.Pair.muted.light, background.light) >= 4.5)
            #expect(Self.contrast(OL.Pair.muted.dark, background.dark) >= 4.5)
        }
        #expect(Self.contrast(OL.Pair.lineStrong.light, OL.Pair.surface.light) >= 3)
        #expect(Self.contrast(OL.Pair.lineStrong.dark, OL.Pair.surface.dark) >= 3)
    }

    /// Words in a colour keep AA on every surface, and so do the danger and
    /// success words on their own soft chips; rings and symbols in a colour
    /// keep 3:1, as a control's edge needs.
    @Test func coloursKeepTheirContrast() {
        let surfaces = [OL.Pair.canvas, OL.Pair.surface, OL.Pair.sunken]
        for scheme in [ColorScheme.light, .dark] {
            for background in surfaces {
                for (name, words) in [("star-text", OL.Pair.starText), ("danger", OL.Pair.danger),
                                      ("success-text", OL.Pair.successText)] {
                    #expect(Self.contrast(words.hex(for: scheme), background.hex(for: scheme)) >= 4.5, "\(name) \(scheme)")
                }
                for (name, ring) in [("star", OL.Pair.star), ("amber", OL.Pair.amber), ("info", OL.Pair.info),
                                     ("success", OL.Pair.success), ("line-strong", OL.Pair.lineStrong)] {
                    #expect(Self.contrast(ring.hex(for: scheme), background.hex(for: scheme)) >= 3, "\(name) \(scheme)")
                }
            }
            #expect(Self.contrast(OL.Pair.danger.hex(for: scheme), OL.Pair.dangerSoft.hex(for: scheme)) >= 4.5)
            #expect(Self.contrast(OL.Pair.successText.hex(for: scheme), OL.Pair.successSoft.hex(for: scheme)) >= 4.5)
        }
    }

    /// Increase Contrast gives every word 7:1 and every ring and symbol 4.5:1
    /// on the surfaces, and hairlines enough to draw a card's edge: "a
    /// significantly higher amount of visual differentiation" (HIG, Color).
    @Test func increasedContrastStrengthensEveryToken() {
        let surfaces = [OL.Pair.canvas, OL.Pair.surface, OL.Pair.sunken]
        let words: [(String, OLColorPair)] = [("ink", OL.Pair.ink), ("muted", OL.Pair.muted), ("accent-text", OL.Pair.accentText),
                                              ("star-text", OL.Pair.starText), ("danger", OL.Pair.danger),
                                              ("success-text", OL.Pair.successText), ("info", OL.Pair.info)]
        let rings: [(String, OLColorPair)] = [("line-strong", OL.Pair.lineStrong), ("star", OL.Pair.star),
                                              ("amber", OL.Pair.amber), ("success", OL.Pair.success),
                                              ("control-tint", OL.Pair.controlTint)]
        for scheme in [ColorScheme.light, .dark] {
            for background in surfaces {
                let surface = background.hex(for: scheme, contrast: .increased)
                for (name, pair) in words {
                    #expect(Self.contrast(pair.hex(for: scheme, contrast: .increased), surface) >= 7, "\(name) \(scheme)")
                }
                for (name, pair) in rings {
                    #expect(Self.contrast(pair.hex(for: scheme, contrast: .increased), surface) >= 4.5, "\(name) \(scheme)")
                }
            }
            let line = OL.Pair.line
            #expect(Self.contrast(line.hex(for: scheme, contrast: .increased), OL.Pair.surface.hex(for: scheme))
                    > Self.contrast(line.hex(for: scheme), OL.Pair.surface.hex(for: scheme)) * 1.6)
        }
    }

    /// The colours views draw with take the increased values from the trait
    /// collection, and widgets' palettes from the contrast they're given.
    @Test func increasedContrastResolvesFromTraits() {
        for (name, pair, _, _) in Self.tokens {
            #expect(Self.hex(pair.uiColor, .light, contrast: .high) == pair.increasedLight, "\(name) light")
            #expect(Self.hex(pair.uiColor, .dark, contrast: .high) == pair.increasedDark, "\(name) dark")
        }
        #expect(Self.hex(UIColor(OLPalette(.light, contrast: .increased).muted), .dark) == OL.Pair.muted.increasedLight)
        #expect(Self.hex(UIColor(OLPalette(.dark).muted), .light) == OL.Pair.muted.dark)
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
