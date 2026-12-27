//
//  DesignTokenTests.swift
//  OpenlistiOSTests
//

import SwiftUI
import Testing
import UIKit
@testable import OpenlistiOS

/// The design's swatches, adaptive variants and minimum contrast against
/// every background used by the app and widget extensions.
@MainActor
struct DesignTokenTests {
    typealias Token = (name: String, pair: OLColorPair)

    @Test func captureChangesAHighlightsColourInPlace() throws {
        let field = CaptureTextView.FieldView(frame: CGRect(x: 0, y: 0, width: 300, height: 80), textContainer: nil)
        field.reducesMotion = true
        field.text = "Friday"
        let colour = UIColor { $0.userInterfaceStyle == .dark ? .white : .black }
        field.washes = [.init(range: NSRange(location: 0, length: 6), text: "Friday", color: colour)]
        func highlight(_ appearance: UIUserInterfaceStyle) throws -> CAShapeLayer {
            field.overrideUserInterfaceStyle = appearance
            field.updateTraitsIfNeeded()
            field.layoutIfNeeded()
            return try #require(field.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first)
        }
        let light = try highlight(.light)
        #expect(light.fillColor == UIColor.black.cgColor)
        let dark = try highlight(.dark)
        #expect(dark === light)
        #expect(dark.fillColor == UIColor.white.cgColor)
        #expect(dark.animation(forKey: "wash") == nil)
    }

    /// Every surface words and rings may sit on: the page, its cards and
    /// its wells (chips, fields, quiet buttons).
    static let surfaces: [Token] = [
        ("ground", OL.Pair.ground), ("card", OL.Pair.card), ("canvas", OL.Pair.canvas), ("surface", OL.Pair.surface),
        ("sunken", OL.Pair.sunken), ("accent-soft", OL.Pair.accentSoft),
    ]

    /// The page and its cards, without the wells: where the red and the
    /// synced green sit. The red never sits on a neutral well; on its own
    /// wash it's a fill's words (`fills`, "danger-soft").
    static let pageAndCards: [Token] = Array(surfaces.prefix(4))

    /// Words: 4.5:1 on every surface, 7:1 with Increase Contrast.
    static let words: [Token] = [
        ("ink", OL.Pair.ink), ("muted", OL.Pair.muted), ("muted-strong", OL.Pair.mutedStrong), ("icon", OL.Pair.icon),
        ("accent-text", OL.Pair.accentText), ("info", OL.Pair.info),
        ("success-text", OL.Pair.successText),
    ] + OL.Pair.items.enumerated().map { ("item\($0.offset)-text", $0.element.text) }

    /// Words that keep off the wells: 4.5:1 on the page and its cards, 7:1
    /// with Increase Contrast.
    static let pageWords: [Token] = [("danger", OL.Pair.danger), ("synced", OL.Pair.synced)]

    /// Rings, symbols and graphics: 3:1 on every surface, 4.5:1 with Increase Contrast.
    static let graphics: [Token] = [
        ("success", OL.Pair.success), ("amber", OL.Pair.amber),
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

    static let allTokens: [Token] = surfaces + words + pageWords + graphics
        + fills.map { ($0.name, $0.fill) } + [("line", OL.Pair.line), ("line-strong", OL.Pair.lineStrong),
                                              ("sunken", OL.Pair.sunken), ("heat-empty", OL.Pair.heatEmpty)]

    /// The canvas's translucent roles.
    static let tints: [(name: String, tint: OLTint)] = [
        ("well", OL.Tint.well), ("well-strong", OL.Tint.wellStrong), ("tab-selected", OL.Tint.tabSelected),
        ("hairline", OL.Tint.hairline), ("row-line", OL.Tint.rowLine), ("panel", OL.Tint.panel),
        ("glass", OL.Tint.glass), ("glass-rim", OL.Tint.glassRim), ("dock", OL.Tint.dock), ("dock-rim", OL.Tint.dockRim),
        ("danger-wash", OL.Tint.dangerWash), ("scrim", OL.Tint.scrim),
    ]

    static let schemes: [ColorScheme] = [.light, .dark]

    // MARK: The palette

    /// The surfaces are the base palette's own colours, not near them.
    @Test func surfacesAreThePalettes() {
        #expect(Self.near(OL.Pair.ground.light, Palette.lightGround))
        #expect(Self.near(OL.Pair.ground.dark, Palette.darkGround))
        #expect(Self.near(OL.Pair.card.light, Palette.lightCard))
        #expect(Self.near(OL.Pair.card.dark, Palette.darkCard))
        #expect(Self.near(OL.Pair.canvas.light, Palette.lightGround))
        #expect(Self.near(OL.Pair.surface.light, Palette.lightPanel))
        #expect(Self.near(OL.Pair.surface.dark, Palette.darkPanel))
        #expect(Self.near(OL.Pair.sunken.light, Palette.lightWell))
        #expect(Self.near(OL.Pair.sunken.dark, Palette.darkWell))
        #expect(Self.near(OL.Pair.ink.light, Palette.lightTextPrimary))
        #expect(Self.near(OL.Pair.ink.dark, Palette.darkTextPrimary))
        #expect(Self.near(OL.Pair.onAccent.light, Palette.lightCard))
    }

    /// The design canvas's own values (docs/DESIGN.md,
    /// "Tokens"), and the ink as the only accent: no lavender left.
    @Test func thePaletteKeepsTheCanvasSwatches() {
        #expect(OL.Pair.ground.light == 0xEEECE9 && OL.Pair.ground.dark == 0x000000)
        #expect(OL.Pair.ink.light == 0x111214 && OL.Pair.ink.dark == 0xF4F4F6)
        // #63656B a step darker, so it reads on a well too.
        #expect(Self.within(OL.Pair.muted.light, 0x63656B, 1) && OL.Pair.muted.dark == 0xA1A3AA)
        #expect(OL.Pair.lineStrong.light == 0x9A9CA2 && OL.Pair.lineStrong.dark == 0x6B6E76)
        #expect(OL.Pair.danger.light == 0xC2362F && OL.Pair.danger.dark == 0xFF8A80)
        #expect(OL.Pair.card.light == 0xFFFFFF)
        // The canvas's rgba() roles, composited over the ground.
        #expect(OL.Pair.sunken.light == OL.Tint.well.over(OL.Pair.ground).light)
        #expect(OL.Pair.line.light == OL.Tint.hairline.over(OL.Pair.ground).light)
        // In dark over the raised card, so it's lighter than every card
        // rather than a groove darker than them.
        #expect(OL.Pair.line.dark == OL.Tint.hairline.over(OL.Pair.card).dark)
        for token in [OL.Pair.accent, OL.Pair.accentText, OL.Pair.success, OL.Pair.highlight] {
            #expect(token == OL.Pair.ink)
        }
        for (name, token) in Self.allTokens where name != "danger" && name != "danger-soft" && name != "synced" {
            for hex in [token.light, token.dark, token.increasedLight, token.increasedDark] {
                #expect(OLColorMath.hsl(hex).saturation < 0.2 || OLColorMath.hsl(hex).lightness < 0.12
                        || OLColorMath.hsl(hex).lightness > 0.9, "\(name) has a hue: \(String(hex, radix: 16))")
            }
        }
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

    /// The run-time maths is the derivation script's: walking the light
    /// secondary grey to words' 4.5:1 on where words sit, as the script
    /// walks it (the page, cards and the well), lands on `muted`, and on to
    /// 7:1 on its Increase Contrast value.
    @Test func theRunTimeMathsMatchesTheScript() {
        let start = Self.hex(UIColor(Palette.lightTextSecondary), .light)
        let backgrounds = [OL.Pair.ground, OL.Pair.card, OL.Pair.surface, OL.Pair.sunken].map(\.light)
        #expect(OLColorMath.readable(start, darker: true, on: backgrounds, ratio: 4.5) == OL.Pair.muted.light)
        // Increase Contrast walks on from the standard value, as the script does.
        #expect(OLColorMath.readable(OL.Pair.muted.light, darker: true, on: backgrounds, ratio: 7)
            == OL.Pair.muted.increasedLight)
        let (h, s, l) = OLColorMath.hsl(0x8C6B31)
        #expect(OLColorMath.hex(hue: h, saturation: s, lightness: l) == 0x8C6B31)
        let (hb, sb, bb) = OLColorMath.hsb(0x3E7F89)
        #expect(OLColorMath.hex(hue: hb, saturation: sb, brightness: bb) == 0x3E7F89)
    }

    // MARK: Contrast

    /// Words keep AA on every surface, and 7:1 with Increase Contrast; the
    /// red and the synced green on the page and its cards.
    @Test func wordsReadOnEverySurface() {
        let checks = Self.surfaces.flatMap { surface in Self.words.map { (surface, $0) } }
            + Self.pageAndCards.flatMap { surface in Self.pageWords.map { (surface, $0) } }
        for scheme in Self.schemes {
            for ((surfaceName, surface), (name, pair)) in checks {
                #expect(Self.contrast(pair.hex(for: scheme), surface.hex(for: scheme)) >= 4.5,
                        "\(name) on \(surfaceName) \(scheme)")
                #expect(Self.contrast(pair.hex(for: scheme, contrast: .increased),
                                      surface.hex(for: scheme, contrast: .increased)) >= 7,
                        "\(name) on \(surfaceName) \(scheme), increased")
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

    /// The open checkbox's ring is the canvas's quiet tertiary grey (#9A9CA2,
    /// 2.3:1 on the ground), as the design draws it, so it's tested at 2:1
    /// rather than the 3:1 of other graphics: the row's title beside it
    /// names the control, and Increase Contrast takes it to 4.5:1.
    @Test func theOpenRingIsQuietButSeen() {
        for scheme in Self.schemes {
            for (surfaceName, surface) in Self.surfaces {
                let ring = OL.Pair.lineStrong
                #expect(Self.contrast(ring.hex(for: scheme), surface.hex(for: scheme)) >= 2, "\(surfaceName) \(scheme)")
                #expect(Self.contrast(ring.hex(for: scheme, contrast: .increased),
                                      surface.hex(for: scheme, contrast: .increased)) >= 4.5, "\(surfaceName) \(scheme)")
            }
        }
    }

    /// Wells carry the ink: chips, fields and quiet buttons on the ground
    /// and on a card.
    @Test func wellsCarryTheInk() {
        for scheme in Self.schemes {
            for below in [OL.Pair.ground, OL.Pair.surface, OL.Pair.card] {
                let well = OL.Tint.well.over(below)
                #expect(Self.contrast(OL.Pair.ink.hex(for: scheme), well.hex(for: scheme)) >= 7, "\(scheme)")
            }
        }
    }

    /// Increase Contrast never washes a soft fill out to the white of a card:
    /// it's measured against its words' own Increase Contrast values.
    @Test func softFillsKeepTheirTintWithIncreaseContrast() {
        for pair in [OL.Pair.dangerSoft, OL.Pair.successSoft] {
            #expect(pair.increasedLight != 0xFFFFFF && pair.increasedLight != OL.Pair.card.increasedLight)
            #expect(pair.increasedDark != OL.Pair.card.increasedDark)
        }
    }

    /// The opaque hairline (widgets') stands off every card in light and
    /// dark, lighter than the dark cards rather than a groove.
    @Test func theOpaqueLineShowsOnCards() {
        for scheme in Self.schemes {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                let line = OL.Pair.line.hex(for: scheme, contrast: contrast)
                for card in [OL.Pair.card, OL.Pair.surface] {
                    let fill = card.hex(for: scheme, contrast: contrast)
                    #expect(Self.deltaE(line, fill) >= 4, "\(scheme) \(contrast)")
                    if scheme == .dark {
                        #expect(OLColorMath.luminance(line) > OLColorMath.luminance(fill), "a dark line isn't a groove")
                    }
                }
            }
        }
    }

    @Test func switchesKeepTheirWhiteKnobVisible() {
        for scheme in Self.schemes {
            #expect(Self.contrast(0xFFFFFF, OL.Pair.controlTint.hex(for: scheme)) >= 3)
            #expect(Self.contrast(0xFFFFFF, OL.Pair.controlTint.hex(for: scheme, contrast: .increased)) >= 4.5)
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
        for (name, tint) in Self.tints {
            for (scheme, style) in [(ColorScheme.light, UIUserInterfaceStyle.light), (.dark, .dark)] {
                for (contrast, trait) in [(ColorSchemeContrast.standard, UIAccessibilityContrast.normal), (.increased, .high)] {
                    let (hex, alpha) = tint.value(for: scheme, contrast: contrast)
                    #expect(Self.hex(tint.uiColor, style, contrast: trait) == hex, "\(name) \(scheme) \(contrast)")
                    #expect(abs(Self.alpha(tint.uiColor, style, contrast: trait) - alpha) < 0.01, "\(name) \(scheme)")
                }
            }
        }
        #expect(Self.alpha(UIColor(OL.band), .light) < 0.1, "a list's band is the translucent well")
        #expect(Self.hex(UIColor(OLPalette(.light, contrast: .increased).muted), .dark) == OL.Pair.muted.increasedLight)
        #expect(Self.hex(UIColor(OLPalette(.dark).muted), .light) == OL.Pair.muted.dark)
    }

    /// Widgets and the Live Activity draw one appearance whatever the phone's.
    @Test func palettesAreFixed() {
        #expect(Self.hex(UIColor(OLPalette.dark.surface), .light) == OL.Pair.surface.dark)
        #expect(Self.hex(UIColor(OLPalette.light.ink), .dark) == OL.Pair.ink.light)
    }

    // MARK: Modes

    @Test func darkPanelsAndWellsSitAboveTheCanvas() {
        #expect(OL.Pair.ground == OL.Pair.canvas)
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let canvas = OL.Pair.canvas.hex(for: .dark, contrast: contrast)
            let panel = OL.Pair.surface.hex(for: .dark, contrast: contrast)
            let well = OL.Pair.sunken.hex(for: .dark, contrast: contrast)
            #expect(OLColorMath.luminance(canvas) < OLColorMath.luminance(panel))
            #expect(OLColorMath.luminance(panel) < OLColorMath.luminance(well))
        }
    }

    /// One warm grey ground in light under cards that are a step lighter
    /// (white at .55) and sheets that are white, each standing off the one
    /// beneath; a well stands off the ground.
    @Test func everyPageSitsOnTheWarmGroundInLight() {
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let ground = OL.Pair.ground.hex(for: .light, contrast: contrast)
            let surface = OL.Pair.surface.hex(for: .light, contrast: contrast)
            let card = OL.Pair.card.hex(for: .light, contrast: contrast)
            #expect(ground == OL.Pair.canvas.hex(for: .light, contrast: contrast))
            #expect(card == 0xFFFFFF)
            #expect(OLColorMath.luminance(ground) < OLColorMath.luminance(surface))
            #expect(OLColorMath.luminance(surface) < OLColorMath.luminance(card))
            #expect(Self.deltaE(ground, card) >= 4.5)
            let well = OL.Pair.sunken.hex(for: .light, contrast: contrast)
            #expect(Self.deltaE(well, ground) >= 3)
        }
        #expect(OL.Pair.onAccent.light == 0xFFFFFF, "white words on the ink")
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
                for (_, surface) in Self.surfaces {
                    #expect(Self.contrast(readable.hex(for: scheme), surface.hex(for: scheme)) >= 4.5, "\(accent) \(scheme)")
                }
            }
        }
    }

    /// A grey list's poster stays grey: the tones keep the colour's own share
    /// of saturation.
    @Test func greyListsKeepGreyPosters() {
        let tone = OLColorPair.posterTone(ListAccent.graphite.hex, tier: 0)
        #expect(OLColorMath.hsb(tone.light).saturation < 0.1)
        #expect(OLColorMath.hsb(tone.dark).saturation < 0.1)
    }

    @Test func dockIconsKeepFullTouchTargetsBesideCapture() {
        #expect(PhoneTab.allCases == [.today, .upcoming, .inbox, .calendar, .lists])
        #expect(OLMetrics.dockHeight - 2 * OLDock.wellInset >= 44)
        for screen: CGFloat in [320, 340, 350, 375, 390, 430, 540, OLMetrics.paperWidth] {
            let gutter = OLDock.gutter(in: screen)
            let width = screen - 2 * gutter - OLMetrics.dockHeight - OLDock.gap - 2 * OLDock.wellInset
            #expect(width / CGFloat(PhoneTab.allCases.count) >= 44)
            #expect(gutter > 0)
            if screen >= 350 { #expect(gutter == OLMetrics.gutter) }
        }
    }

    /// Each tab has its own icon and uses the same ink.
    @Test func screensDrawInTheInk() {
        for tab in PhoneTab.allCases {
            #expect(tab.identity.textPair == OL.Pair.ink, "\(tab)")
            #expect(UIImage(systemName: tab.symbol) != nil, "\(tab.symbol)")
        }
        #expect(!PhoneTab.upcoming.symbol.hasPrefix(PhoneTab.calendar.symbol))
    }

    // MARK: Helpers

    static func alpha(_ color: UIColor, _ style: UIUserInterfaceStyle,
                      contrast: UIAccessibilityContrast = .normal) -> Double {
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = style
            traits.accessibilityContrast = contrast
        }
        var alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(nil, green: nil, blue: nil, alpha: &alpha)
        return Double(alpha)
    }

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

    /// Within `bytes` per channel of each other.
    static func within(_ a: UInt32, _ b: UInt32, _ bytes: Int) -> Bool {
        [16, 8, 0].allSatisfy { shift in
            abs(Int((a >> UInt32(shift)) & 0xFF) - Int((b >> UInt32(shift)) & 0xFF)) <= bytes
        }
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
