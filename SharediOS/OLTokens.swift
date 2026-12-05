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
/// Ink on neutral grounds: the accent is the ink itself, near-black in light
/// mode and near-white in dark, on Apple's system greys. Every value is
/// derived from `Palette` (OLPalette.swift, the base) by
/// docs/design/ios-taste/derive_tokens.py: surfaces are the base's own, and a
/// colour that words or rings read against walks its lightness at its own hue
/// until the ratio holds on every surface, 4.5:1 for words and 3:1 for rings,
/// then on to 7:1 and 4.5:1 for Increase Contrast, where the ink turns pure
/// black and white. Don't edit a value here; change the base or the script
/// and paste its output. docs/design/IOS_TASTE.md has the table.
///
/// Two surface modes, after the design DNA, on one page: every screen sits
/// on the same ground whatever its mode (`ground` and `canvas` are one
/// colour). In light that's the grouped grey under white cards, Today and
/// Work as much as Settings (the owner's call, round 5). In dark it's the
/// near-black, a dashboard's `card`s floating on it and a utility screen's
/// `surface` cards and rows a layer higher. `OLScreen(mode:)` picks the page
/// and tells `olCard()` which card to draw.
///
/// Colour is left to what means something: a list's or label's colour is the
/// person's (`ListAccent`), the same everywhere; red is late or destructive;
/// green is done. Nothing else carries a hue. The app's own sets (the dock's
/// screens, Today's sections, dashboard cards) take `OL.collection`, six
/// steps of one neutral with the ink for words.
nonisolated enum OL {
    enum Pair {
        /// systemGroupedBackground / a neutral near-black: a dashboard's page (the utility page's too)
        static let ground = OLColorPair(light: 0xF2F2F7, dark: 0x0E0E10)
        /// White / secondarySystemBackground: a dashboard's card (white in light, as a utility card)
        static let card = OLColorPair(light: 0xFFFFFF, dark: 0x1C1C1E)
        /// systemGroupedBackground / the near-black: a utility page (the dashboard's ground in both)
        static let canvas = OLColorPair(light: 0xF2F2F7, dark: 0x0E0E10)
        /// White / tertiarySystemBackground: a utility card, row or sheet
        static let surface = OLColorPair(light: 0xFFFFFF, dark: 0x2C2C2E)
        /// systemGray5 / systemGray4: wells, chips, tracks, bands
        static let sunken = OLColorPair(light: 0xE5E5EA, dark: 0x3A3A3C)
        /// The well: the ink's quiet buttons and soft fills (Fit, play), ink words on it
        static let accentSoft = OLColorPair(light: 0xE5E5EA, dark: 0x3A3A3C)
        /// systemGray5 / systemGray3; 3:1 on a card with Increase Contrast (systemGray in light)
        static let line = OLColorPair(light: 0xE5E5EA, dark: 0x48484A, increasedLight: 0x8E8E93, increasedDark: 0x757579)
        /// systemGray at 3:1: an open checkbox's ring
        static let lineStrong = OLColorPair(light: 0x828288, dark: 0x8E8E93, increasedLight: 0x66666C, increasedDark: 0xA3A3A7)
        /// apple.com's near-black / near-white; black and white with Increase Contrast
        static let ink = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// apple.com's secondary grey at 4.5:1
        static let muted = OLColorPair(light: 0x65656A, dark: 0xA4A4A8, increasedLight: 0x4A4A4D, increasedDark: 0xCBCBCD)
        /// White / systemGray2, ink at 4.5:1 (7:1): the picked part on a well
        static let raised = OLColorPair(light: 0xFFFFFF, dark: 0x636366, increasedLight: 0xFFFFFF, increasedDark: 0x58585A)
        /// The ink: filled buttons, the +, on-states, the selection's mark, the heatmap
        static let accent = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// White / the page: words on the accent
        static let onAccent = OLColorPair(light: 0xFFFFFF, dark: 0x0E0E10)
        /// The ink: links, the tab on show, hero figures
        static let accentText = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// The ink in light; systemGray in dark, under a native switch's white knob (3.3:1, 5:1 with Increase Contrast)
        static let controlTint = OLColorPair(light: 0x1D1D1F, dark: 0x8E8E93, increasedLight: 0x000000, increasedDark: 0x6C6C70)
        /// The ink: the star
        static let star = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// The ink: Starred
        static let starText = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// systemGray4's dark / systemGray3 under white words: badges (no colour of its own)
        static let highlight = OLColorPair(light: 0x3A3A3C, dark: 0x48484A, increasedLight: 0x2C2C2E, increasedDark: 0x3A3A3C)
        /// White: words on the highlight
        static let onHighlight = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// The secondary grey: low priority, a calendar's events (no colour of its own)
        static let info = OLColorPair(light: 0x65656A, dark: 0xA4A4A8, increasedLight: 0x4A4A4D, increasedDark: 0xCBCBCD)
        /// The red at 4.5:1, on its soft chip too
        static let danger = OLColorPair(light: 0xC52727, dark: 0xE78989, increasedLight: 0x901C1C, increasedDark: 0xF2C0C0)
        /// The red at a well's lightness
        static let dangerSoft = OLColorPair(light: 0xF9E0E0, dark: 0x721717)
        /// White in light mode; The red darkened under the light danger in dark
        static let onDanger = OLColorPair(light: 0xFFFFFF, dark: 0x711717)
        /// The green at 3:1: a done tick
        static let success = OLColorPair(light: 0x349551, dark: 0x3FB362, increasedLight: 0x297540, increasedDark: 0x41B965)
        /// White in light mode; The green darkened on the light success in dark: Done's tick
        static let onSuccess = OLColorPair(light: 0xFFFFFF, dark: 0x153C21, increasedLight: 0xFFFFFF, increasedDark: 0x0A1C0F)
        /// The green at 4.5:1, on its soft chip too
        static let successText = OLColorPair(light: 0x297540, dark: 0x42BB66, increasedLight: 0x1D532D, increasedDark: 0x98DBAC)
        /// The green at a well's lightness
        static let successSoft = OLColorPair(light: 0xCDEED7, dark: 0x174324)
        /// Retired (no amber): the secondary grey, for what drew medium priority
        static let amber = OLColorPair(light: 0x65656A, dark: 0xA4A4A8, increasedLight: 0x4A4A4D, increasedDark: 0xCBCBCD)
        /// The dark card / its well: the tray and the bulk bar
        static let tray = OLColorPair(light: 0x1C1C1E, dark: 0x3A3A3C)
        /// White: words on the tray
        static let onTray = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// Dark mode's utility card in light, its well in dark; with Increase Contrast a layer further from the page: the floating bars, the tray and Select's actions. White reads on it at 7:1 in each
        static let floatingBar = OLColorPair(light: 0x2C2C2E, dark: 0x3A3A3C, increasedLight: 0x1C1C1E, increasedDark: 0x48484A)
        /// systemGray4's dark / systemGray4's light, a step off the ink: a ring's start (the ink with Increase Contrast)
        static let ringStart = OLColorPair(light: 0x3A3A3C, dark: 0xD1D1D6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// The ink: a ring's end
        static let ringEnd = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Black: the light mode's shadows (no longer warm; the name stays)
        static let warmShadow = OLColorPair(light: 0x000000, dark: 0x000000)
        /// A heatmap's empty day: a quiet well, a layer stronger with Increase Contrast
        static let heatEmpty = OLColorPair(light: 0xEBEBF0, dark: 0x2C2C2E, increasedLight: 0xE5E5EA, increasedDark: 0x3A3A3C)
        /// Neutral step 0, ink on it: card meshes and the app's own chips
        static let item0 = OLColorPair(light: 0xF2F2F7, dark: 0x2C2C2E)
        /// The ink: a place's glyph and words
        static let item0Text = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral step 1, ink on it: card meshes and the app's own chips
        static let item1 = OLColorPair(light: 0xEFEFF4, dark: 0x303032)
        /// The ink: a place's glyph and words
        static let item1Text = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral step 2, ink on it: card meshes and the app's own chips
        static let item2 = OLColorPair(light: 0xECECF1, dark: 0x343436)
        /// The ink: a place's glyph and words
        static let item2Text = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral step 3, ink on it: card meshes and the app's own chips
        static let item3 = OLColorPair(light: 0xE8E8ED, dark: 0x38383A)
        /// The ink: a place's glyph and words
        static let item3Text = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral step 4, ink on it: card meshes and the app's own chips
        static let item4 = OLColorPair(light: 0xE5E5EA, dark: 0x3C3C3E)
        /// The ink: a place's glyph and words
        static let item4Text = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral step 5, ink on it: card meshes and the app's own chips
        static let item5 = OLColorPair(light: 0xE2E2E7, dark: 0x404042)
        /// The ink: a place's glyph and words
        static let item5Text = OLColorPair(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// A step lighter than the well (light) / the well (dark): the place on show's selection
        static let selection = OLColorPair(light: 0xE8E8ED, dark: 0x3A3A3C)

        /// The app's own sets, palest first: each one's fill (under ink) and
        /// its words, glyphs and rings on a surface (the ink).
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

    // The accent: the ink
    static let accent = Pair.accent.color
    static let onAccent = Pair.onAccent.color
    static let accentText = Pair.accentText.color
    static let accentSoft = Pair.accentSoft.color
    static let controlTint = Pair.controlTint.color
    static let star = Pair.star.color
    static let starText = Pair.starText.color
    /// The accent as a ring, bar or symbol on any surface: the ink, as the
    /// star is. The fill `accent` is for `onAccent` words.
    static let accentRing = Pair.star.color

    // Retired with the honey palette's teal: neutral, no colour of their own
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
    /// The floating bars over a page, the tray and Select's actions: a
    /// neutral dark in both appearances, never the page's near-black, white
    /// words (`onTray`) on it.
    static let floatingBar = Pair.floatingBar.color

    /// A list's band, behind its glyph on its card and atop its page: a well
    /// whatever the list's colour, which its glyph wears.
    static let band = Pair.sunken.color

    /// A ring's or gauge's stroke: the ink, from a step off it to the ink
    /// itself, each at a ring's 3:1 (4.5:1 with Increase Contrast).
    static let ringColors: [Color] = [Pair.ringStart.color, Pair.star.color, Pair.ringEnd.color]

    /// The app's own sets' colours, palest first (`OLCollectionColor`).
    static let collection: [OLCollectionColor] = Pair.items.indices.map(OLCollectionColor.init(index:))

    // MARK: Heatmap

    /// A heatmap cell's fill for `ActivityBand.level` 0…4: the ink at
    /// 0.2 / 0.4 / 0.65 / 1 over an empty day's quiet well, in dark at
    /// 0.26 / 0.45 / 0.7 / 1, so the first step stands clear of the card and
    /// of a hairline's outline (`OL.line`, #48484A): #535355 on the dark
    /// card, #D2D2D2 on the light one. Increase Contrast spaces the steps further
    /// apart and sets the empty day a layer off, so neighbouring levels stay
    /// tellable without the count beside them.
    static func heat(_ level: Int) -> Color {
        let level = min(4, max(0, level))
        let empty = Pair.heatEmpty, accent = Pair.accent, text = Pair.accentText
        let light: (UInt32, Double) = [(empty.light, 1), (accent.light, 0.2), (accent.light, 0.4),
                                       (accent.light, 0.65), (accent.light, 1)][level]
        let dark: (UInt32, Double) = [(empty.dark, 1), (text.dark, 0.26), (text.dark, 0.45),
                                      (text.dark, 0.7), (text.dark, 1)][level]
        let increasedLight: (UInt32, Double) = [(empty.increasedLight, 1), (accent.light, 0.3), (accent.light, 0.5),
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

/// One colour of the app's own sets, a step of one neutral: `fill` for a
/// card's mesh or a chip, which ink reads on; `text` for the set's words,
/// glyphs and rings on any surface, the ink. A list's colour is the
/// person's and never one of these.
nonisolated struct OLCollectionColor: Hashable, Sendable {
    /// Its place in the collection, 0 (the palest) to 5 (the deepest).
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
