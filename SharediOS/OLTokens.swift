//
//  OLTokens.swift
//  SharediOS
//

import CoreText
import SwiftUI
import UIKit

/// One colour token of the iPhone and iPad design, as its light and dark sRGB
/// values, and the values Increase Contrast swaps in for each. `OL.Pair`'s are
/// derived from `Palette`; see `OL`.
///
/// The app draws with `color`, which follows the view's appearance and
/// contrast. Widgets and Live Activities resolve a pair for a scheme with
/// `resolved(_:contrast:)`: an archived widget view keeps no dynamic colour
/// provider, and a Live Activity is drawn on the dark palette whatever the
/// phone's appearance.
///
/// Apple asks every custom colour for "an increased contrast option for each
/// variant that provides a significantly higher amount of visual
/// differentiation" (HIG, Color › Best practices). Words reach 7:1 on every
/// surface with it on, rings and symbols 4.5:1, and hairlines darken enough
/// to draw a card's edge.
nonisolated struct OLColorPair: Equatable, Hashable, Sendable {
    let light: UInt32
    let dark: UInt32
    /// The light value with Increase Contrast on.
    let increasedLight: UInt32
    /// The dark value with Increase Contrast on.
    let increasedDark: UInt32

    /// A token whose increased-contrast values default to its own: surfaces
    /// and fills that words are measured against rather than drawn in.
    init(light: UInt32, dark: UInt32, increasedLight: UInt32? = nil, increasedDark: UInt32? = nil) {
        self.light = light
        self.dark = dark
        self.increasedLight = increasedLight ?? light
        self.increasedDark = increasedDark ?? dark
    }

    /// The same value in both appearances and contrasts.
    init(_ both: UInt32) {
        self.init(light: both, dark: both)
    }

    func hex(for scheme: ColorScheme, contrast: ColorSchemeContrast = .standard) -> UInt32 {
        switch (scheme == .dark, contrast == .increased) {
        case (false, false): light
        case (true, false): dark
        case (false, true): increasedLight
        case (true, true): increasedDark
        }
    }

    /// Follows the appearance and contrast of whatever draws it.
    var color: Color { Color(uiColor: uiColor) }

    var uiColor: UIColor {
        let pair = self
        return UIColor { traits in
            OLColorPair.uiColor(pair.hex(for: traits.userInterfaceStyle == .dark ? .dark : .light,
                                         contrast: traits.accessibilityContrast == .high ? .increased : .standard))
        }
    }

    /// Fixed to one appearance.
    func resolved(_ scheme: ColorScheme, contrast: ColorSchemeContrast = .standard) -> Color {
        OLColorPair.color(hex(for: scheme, contrast: contrast))
    }

    static func color(_ hex: UInt32, opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }

    static func uiColor(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// The iPhone and iPad design's colour tokens, for the app, its widgets and
/// its Live Activity. `OL.x` follows the appearance; `OL.Pair.x` holds the
/// four values, for tests, widgets and a Live Activity's fixed dark.
///
/// Every value is derived from `Palette` (OLPalette.swift, the ios-taste
/// generator's seed-38 honey palette) by docs/design/ios-taste/derive_tokens.py:
/// surfaces are the palette's own, and a colour that words or rings read
/// against walks its lightness at its own hue until the ratio holds on every
/// surface, 4.5:1 for words and 3:1 for rings, then on to 7:1 and 4.5:1 for
/// Increase Contrast. Don't edit a value here; change the seed or the script
/// and paste its output. docs/design/IOS_TASTE.md has the table.
///
/// Two surface modes, after the design DNA, on one page in dark: every screen
/// sits on the near-black `ground` (`canvas` is the same in dark), a
/// dashboard's `card`s floating on it, a utility screen's `surface` cards and
/// rows a layer higher. In light a utility page keeps the cream `canvas`.
/// `OLScreen(mode:)` picks the page and tells `olCard()` which card to draw.
///
/// Colour that means something keeps its meaning: danger, success and
/// warning come from the palette's semantic colours; a list's or label's
/// colour is the person's (`ListAccent`), the same everywhere. The app's own
/// sets (the dock's screens, Today's sections, dashboard cards) take the
/// palette's analogous collection (`OL.collection`).
nonisolated enum OL {
    enum Pair {
        /// Palette.lightSurface / Palette.surface: a dashboard's page
        static let ground = OLColorPair(light: 0xFCFBF7, dark: 0x141413)
        /// Palette.lightCardBackground / Palette.cardBackground: a dashboard's card
        static let card = OLColorPair(light: 0xF7F4ED, dark: 0x24221F)
        /// Palette.lightCardBackground / Palette.surface: a utility page (the dashboard's ground in dark)
        static let canvas = OLColorPair(light: 0xF7F4ED, dark: 0x141413)
        /// Palette.lightSurface / cardBackground one layer up: a utility card, row or sheet
        static let surface = OLColorPair(light: 0xFCFBF7, dark: 0x35322D)
        /// Palette.lightSecondary / one more layer up: wells, chips, tracks, bands
        static let sunken = OLColorPair(light: 0xE6DDCF, dark: 0x46423B)
        /// Palette.lightSecondary / Palette.secondary darkened until textSecondary reads at 4.5:1
        static let accentSoft = OLColorPair(light: 0xE6DDCF, dark: 0x3F3A31)
        /// Palette.lightSecondary / one layer above a well; 3:1 on a card with Increase Contrast
        static let line = OLColorPair(light: 0xE6DDCF, dark: 0x58534A, increasedLight: 0xAB8D5F, increasedDark: 0x827A6D)
        /// Palette.lightSecondary / Palette.secondary at 3:1: an open checkbox's ring
        static let lineStrong = OLColorPair(light: 0x967A4E, dark: 0x968C78, increasedLight: 0x745F3D, increasedDark: 0xB5AEA0)
        /// Palette.lightTextPrimary / Palette.textPrimary
        static let ink = OLColorPair(light: 0x1A1A1A, dark: 0xFFFFFF)
        /// Palette.lightTextSecondary / Palette.textSecondary at 4.5:1
        static let muted = OLColorPair(light: 0x626262, dark: 0xAEAEAE, increasedLight: 0x464646, increasedDark: 0xD8D8D8)
        /// Palette.lightSurface / two layers above a well, ink at 4.5:1 (7:1): the picked part on a well
        static let raised = OLColorPair(light: 0xFCFBF7, dark: 0x6B655A, increasedLight: 0xFCFBF7, increasedDark: 0x5D584E)
        /// Palette.lightPrimary / Palette.primary under white words (7:1 in dark): filled buttons, the +, on-states
        static let accent = OLColorPair(light: 0x8C6B31, dark: 0x715422, increasedLight: 0x6E5426, increasedDark: 0x715422)
        /// Palette.textPrimary: words on the accent
        static let onAccent = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// Palette.lightPrimary / Palette.primary at 4.5:1: links, the tab on show, brand figures
        static let accentText = OLColorPair(light: 0x795D2A, dark: 0xD0A963, increasedLight: 0x57431E, increasedDark: 0xE9D6B5)
        /// The accent: a native switch's or slider's on-state
        static let controlTint = OLColorPair(light: 0x8C6B31, dark: 0x715422, increasedLight: 0x6E5426, increasedDark: 0x715422)
        /// Palette.lightPrimary / Palette.primary at 3:1: the star
        static let star = OLColorPair(light: 0x8C6B31, dark: 0xB38636, increasedLight: 0x795D2A, increasedDark: 0xD0A963)
        /// The accent text: Starred
        static let starText = OLColorPair(light: 0x795D2A, dark: 0xD0A963, increasedLight: 0x57431E, increasedDark: 0xE9D6B5)
        /// Palette.lightAccent / Palette.accent under white words: badges, highlights
        static let highlight = OLColorPair(light: 0x3E7F89, dark: 0x2A7F8C, increasedLight: 0x2F6068, increasedDark: 0x20616B)
        /// Palette.textPrimary: words on the highlight
        static let onHighlight = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// Palette.lightAccent / Palette.accent at 4.5:1: low priority, highlighted words
        static let info = OLColorPair(light: 0x346A72, dark: 0x57BDCD, increasedLight: 0x254B51, increasedDark: 0xB1E1E8)
        /// Palette.error at 4.5:1, on its soft chip too
        static let danger = OLColorPair(light: 0xBC2626, dark: 0xEB9A9A, increasedLight: 0x871B1B, increasedDark: 0xF6D1D1)
        /// Palette.error at a well's lightness
        static let dangerSoft = OLColorPair(light: 0xF7D7D7, dark: 0x821A1A)
        /// White in light mode; Palette.error darkened under the light danger in dark
        static let onDanger = OLColorPair(light: 0xFFFFFF, dark: 0x831A1A)
        /// Palette.success at 3:1: a done tick
        static let success = OLColorPair(light: 0x318E51, dark: 0x3EB265, increasedLight: 0x266E3F, increasedDark: 0x55C47A)
        /// White in light mode; Palette.success darkened on the light success in dark: Done's tick
        static let onSuccess = OLColorPair(light: 0xFFFFFF, dark: 0x153D22, increasedLight: 0xFFFFFF, increasedDark: 0x0F2A18)
        /// Palette.success at 4.5:1, on its soft chip too
        static let successText = OLColorPair(light: 0x266E3E, dark: 0x55C47A, increasedLight: 0x1B4E2C, increasedDark: 0xB4E5C4)
        /// Palette.success at a well's lightness
        static let successSoft = OLColorPair(light: 0xBEE8CD, dark: 0x1A4C2B)
        /// Palette.warning at 3:1: medium priority
        static let amber = OLColorPair(light: 0xA47415, dark: 0xE6AC39, increasedLight: 0x805A10, increasedDark: 0xE6AC39)
        /// Palette.surface / a dark well: the tray and the bulk bar
        static let tray = OLColorPair(light: 0x141413, dark: 0x46423B)
        /// Palette.textPrimary: words on the tray
        static let onTray = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// The dark mode's utility card in light, a warm dark a layer off the near-black page, and its well in
        /// dark; with Increase Contrast a layer further from the page (Palette.cardBackground, a layer above the
        /// well): the floating bars, the tray and Select's actions. White reads on it at 7:1 in each
        static let floatingBar = OLColorPair(light: 0x35322D, dark: 0x46423B, increasedLight: 0x24221F, increasedDark: 0x58534A)
        /// Palette.lightItem2 / Palette.item2 at 3:1: a ring's start
        static let ringStart = OLColorPair(light: 0xAB7131, dark: 0xB28555, increasedLight: 0x855826, increasedDark: 0xC9AA88)
        /// Palette.lightItem3 / Palette.item3 at 3:1: a ring's end
        static let ringEnd = OLColorPair(light: 0x947B31, dark: 0xA78B32, increasedLight: 0x736026, increasedDark: 0xCAAC4D)
        /// Palette.surface: the light mode's shadows
        static let warmShadow = OLColorPair(light: 0x141413, dark: 0x141413)
        /// A heatmap's empty day: a well, a layer apart with Increase Contrast
        static let heatEmpty = OLColorPair(light: 0xE6DDCF, dark: 0x58534A, increasedLight: 0xD0C8BB, increasedDark: 0x6B655A)
        /// Palette.lightItem0 / Palette.item0 under ink: card and poster fills
        static let item0 = OLColorPair(light: 0xD17873, dark: 0x8C302A, increasedLight: 0xDA928E, increasedDark: 0x8C302A)
        /// Palette.lightItem0 / Palette.item0 at 4.5:1: the set's glyphs, words and rings
        static let item0Text = OLColorPair(light: 0xA93E38, dark: 0xE19E9A, increasedLight: 0x792C28, increasedDark: 0xF1D1CF)
        /// Palette.lightItem1 / Palette.item1 under ink: card and poster fills
        static let item1 = OLColorPair(light: 0xF2D0C2, dark: 0x946A59, increasedLight: 0xF2D0C2, increasedDark: 0x715144)
        /// Palette.lightItem1 / Palette.item1 at 4.5:1: the set's glyphs, words and rings
        static let item1Text = OLColorPair(light: 0xA04722, dark: 0xC5A99E, increasedLight: 0x723218, increasedDark: 0xE4D6D1)
        /// Palette.lightItem2 / Palette.item2 under ink: card and poster fills
        static let item2 = OLColorPair(light: 0xE0BB92, dark: 0x946D43, increasedLight: 0xE0BB92, increasedDark: 0x715333)
        /// Palette.lightItem2 / Palette.item2 at 4.5:1: the set's glyphs, words and rings
        static let item2Text = OLColorPair(light: 0x855826, dark: 0xC8A986, increasedLight: 0x5F3F1B, increasedDark: 0xE5D6C5)
        /// Palette.lightItem3 / Palette.item3 under ink: card and poster fills
        static let item3 = OLColorPair(light: 0xD1B973, dark: 0x8C742A, increasedLight: 0xD1B973, increasedDark: 0x69571F)
        /// Palette.lightItem3 / Palette.item3 at 4.5:1: the set's glyphs, words and rings
        static let item3Text = OLColorPair(light: 0x736026, dark: 0xCAAC4F, increasedLight: 0x52451B, increasedDark: 0xE6D8AD)
        /// Palette.lightItem4 / Palette.item4 under ink: card and poster fills
        static let item4 = OLColorPair(light: 0xF2F1C2, dark: 0x757446, increasedLight: 0xF2F1C2, increasedDark: 0x5B5B37)
        /// Palette.lightItem4 / Palette.item4 at 4.5:1: the set's glyphs, words and rings
        static let item4Text = OLColorPair(light: 0x676516, dark: 0xB2B17E, increasedLight: 0x4A4810, increasedDark: 0xDADAC1)
        /// Palette.lightItem5 / Palette.item5 under ink: card and poster fills
        static let item5 = OLColorPair(light: 0xD0E092, dark: 0x6C7A37, increasedLight: 0xD0E092, increasedDark: 0x525C2A)
        /// Palette.lightItem5 / Palette.item5 at 4.5:1: the set's glyphs, words and rings
        static let item5Text = OLColorPair(light: 0x58671D, dark: 0xA5B760, increasedLight: 0x3E4915, increasedDark: 0xD5DDB4)
        /// Palette.item3's wash (40% light, 20% dark, through a utility card): the place on show's
        /// selection, under every place's words at 4.5:1 (7:1)
        static let selection = OLColorPair(light: 0xEBE1C2, dark: 0x463F2C, increasedLight: 0xEBE1C2, increasedDark: 0x3F392A)

        /// The analogous collection, in hue order: each one's fill (under ink)
        /// and its words, glyphs and rings on a surface.
        static let items: [(fill: OLColorPair, text: OLColorPair)] = [
            (item0, item0Text), (item1, item1Text), (item2, item2Text),
            (item3, item3Text), (item4, item4Text), (item5, item5Text),
        ]
    }

    // Surfaces
    static let ground = Pair.ground.color
    static let card = Pair.card.color
    static let canvas = Pair.canvas.color
    static let surface = Pair.surface.color
    static let sunken = Pair.sunken.color
    /// The picked part of a control on a well: a segment, a pill's off part.
    static let raised = Pair.raised.color
    static let line = Pair.line.color
    static let lineStrong = Pair.lineStrong.color

    // Words
    static let ink = Pair.ink.color
    static let muted = Pair.muted.color

    // The brand: Palette.primary
    static let accent = Pair.accent.color
    static let onAccent = Pair.onAccent.color
    static let accentText = Pair.accentText.color
    static let accentSoft = Pair.accentSoft.color
    static let controlTint = Pair.controlTint.color
    static let star = Pair.star.color
    static let starText = Pair.starText.color
    /// The accent as a ring, bar or symbol on any surface: the star's 3:1
    /// (4.5:1 with Increase Contrast). The fill `accent` is for white words.
    static let accentRing = Pair.star.color

    // The split complement: Palette.accent
    static let highlight = Pair.highlight.color
    static let onHighlight = Pair.onHighlight.color
    static let info = Pair.info.color

    // Status
    static let danger = Pair.danger.color
    static let onDanger = Pair.onDanger.color
    static let dangerSoft = Pair.dangerSoft.color
    static let success = Pair.success.color
    static let onSuccess = Pair.onSuccess.color
    static let successText = Pair.successText.color
    static let successSoft = Pair.successSoft.color
    static let amber = Pair.amber.color

    // The tray and bulk bar
    static let tray = Pair.tray.color
    static let onTray = Pair.onTray.color
    /// The floating bars over a page, the tray and Select's actions: a warm
    /// dark in both appearances, never the page's near-black, white words
    /// (`onTray`) on it.
    static let floatingBar = Pair.floatingBar.color

    /// A list's band, behind its glyph on its card and atop its page: a well
    /// whatever the list's colour, which its glyph wears.
    static let band = Pair.sunken.color

    /// A ring's or gauge's stroke: the brand between its two collection
    /// neighbours, each at a ring's 3:1 (4.5:1 with Increase Contrast).
    static let ringColors: [Color] = [Pair.ringStart.color, Pair.star.color, Pair.ringEnd.color]

    /// The app's own sets' colours, in hue order (`OLCollectionColor`).
    static let collection: [OLCollectionColor] = Pair.items.indices.map(OLCollectionColor.init(index:))

    // MARK: Heatmap

    /// A heatmap cell's fill for `ActivityBand.level` 0…4: the accent at
    /// 0.2 / 0.4 / 0.65 / 1 over an empty day's well. In dark the steps
    /// lighten from the accent text, as the dark accent is a fill for white
    /// words. Increase Contrast spaces the steps further apart and sets the
    /// empty day a layer off, so neighbouring levels stay tellable without
    /// the count beside them.
    static func heat(_ level: Int) -> Color {
        let level = min(4, max(0, level))
        let empty = Pair.heatEmpty, accent = Pair.accent, text = Pair.accentText
        let light: (UInt32, Double) = [(empty.light, 1), (accent.light, 0.2), (accent.light, 0.4),
                                       (accent.light, 0.65), (accent.light, 1)][level]
        let dark: (UInt32, Double) = [(empty.dark, 1), (text.dark, 0.22), (text.dark, 0.42),
                                      (text.dark, 0.66), (text.dark, 1)][level]
        let increasedLight: (UInt32, Double) = [(empty.increasedLight, 1), (accent.light, 0.32), (accent.light, 0.56),
                                                (accent.light, 0.8), (accent.increasedLight, 1)][level]
        let increasedDark: (UInt32, Double) = [(empty.increasedDark, 1), (text.dark, 0.34), (text.dark, 0.56),
                                               (text.dark, 0.8), (text.increasedDark, 1)][level]
        return Color(uiColor: UIColor { traits in
            let (hex, alpha) = switch (traits.userInterfaceStyle == .dark, traits.accessibilityContrast == .high) {
            case (false, false): light
            case (true, false): dark
            case (false, true): increasedLight
            case (true, true): increasedDark
            }
            return OLColorPair.uiColor(hex, alpha: alpha)
        })
    }
}

/// One colour of the app's own sets, from the palette's analogous collection:
/// `fill` for a card, a poster or a tab's identity, which ink reads on; `text`
/// for the set's words, glyphs and rings on any surface. A list's colour is
/// the person's and never one of these.
nonisolated struct OLCollectionColor: Hashable, Sendable {
    /// Its place in the collection, 0 (the reddest) to 5 (the greenest).
    let index: Int

    init(index: Int) {
        self.index = min(OL.Pair.items.count - 1, max(0, index))
    }

    var fillPair: OLColorPair { OL.Pair.items[index].fill }
    var textPair: OLColorPair { OL.Pair.items[index].text }
    var fill: Color { fillPair.color }
    var text: Color { textPair.color }

    /// Its neighbours in the collection, for a gradient that stays in key.
    var previous: OLCollectionColor { OLCollectionColor(index: index - 1) }
    var next: OLCollectionColor { OLCollectionColor(index: index + 1) }
}

/// Every token fixed to one appearance, for views that must not follow the
/// phone's: widget timelines, which are archived, and the Live Activity,
/// which the design draws on the dark palette in both. It still takes the
/// view's contrast, so Increase Contrast reaches widgets too.
nonisolated struct OLPalette: Sendable {
    let scheme: ColorScheme
    let contrast: ColorSchemeContrast

    init(_ scheme: ColorScheme, contrast: ColorSchemeContrast = .standard) {
        self.scheme = scheme
        self.contrast = contrast
    }

    static let light = OLPalette(.light)
    static let dark = OLPalette(.dark)

    func color(_ pair: OLColorPair) -> Color { pair.resolved(scheme, contrast: contrast) }

    var ground: Color { color(OL.Pair.ground) }
    var card: Color { color(OL.Pair.card) }
    var canvas: Color { color(OL.Pair.canvas) }
    var surface: Color { color(OL.Pair.surface) }
    var sunken: Color { color(OL.Pair.sunken) }
    var raised: Color { color(OL.Pair.raised) }
    var line: Color { color(OL.Pair.line) }
    var lineStrong: Color { color(OL.Pair.lineStrong) }
    var ink: Color { color(OL.Pair.ink) }
    var muted: Color { color(OL.Pair.muted) }
    var accent: Color { color(OL.Pair.accent) }
    var onAccent: Color { color(OL.Pair.onAccent) }
    var accentText: Color { color(OL.Pair.accentText) }
    var accentSoft: Color { color(OL.Pair.accentSoft) }
    var star: Color { color(OL.Pair.star) }
    var highlight: Color { color(OL.Pair.highlight) }
    var onHighlight: Color { color(OL.Pair.onHighlight) }
    var info: Color { color(OL.Pair.info) }
    var danger: Color { color(OL.Pair.danger) }
    var dangerSoft: Color { color(OL.Pair.dangerSoft) }
    var success: Color { color(OL.Pair.success) }
    var successText: Color { color(OL.Pair.successText) }
    var successSoft: Color { color(OL.Pair.successSoft) }
    var amber: Color { color(OL.Pair.amber) }
    var tray: Color { color(OL.Pair.tray) }
    var ringColors: [Color] { [color(OL.Pair.ringStart), color(OL.Pair.star), color(OL.Pair.ringEnd)] }
    /// One of the app's own sets' colours: its fill, then its words.
    func collection(_ item: OLCollectionColor) -> (fill: Color, text: Color) {
        (color(item.fillPair), color(item.textPair))
    }
}

/// The design's serif, Instrument Serif (OFL), bundled from Shared/Fonts and
/// listed under UIAppFonts in the app's and widget's Info.plist.
nonisolated enum OLSerif {
    static let fontName = "InstrumentSerif-Regular"

    /// Whether the face is installed. Registration from the bundle is the
    /// fallback for a process whose Info.plist didn't load it (a test host
    /// built without UIAppFonts, a preview).
    static let isAvailable: Bool = {
        if UIFont(name: fontName, size: 12) != nil { return true }
        guard let url = Bundle.main.url(forResource: fontName, withExtension: "ttf") else { return false }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return UIFont(name: fontName, size: 12) != nil
    }()

    /// Instrument Serif at `size`, scaling with Dynamic Type from `style`,
    /// or the system serif when the face is missing.
    static func font(size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        isAvailable ? .custom(fontName, size: size, relativeTo: style) : .system(style, design: .serif)
    }

    /// At `size` and no other: widgets draw at their own fixed sizes.
    static func fixed(size: CGFloat) -> Font {
        isAvailable ? .custom(fontName, fixedSize: size) : .system(size: size, design: .serif)
    }
}
