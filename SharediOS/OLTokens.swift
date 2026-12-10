//
//  OLTokens.swift
//  SharediOS
//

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

/// A translucent token: a colour at an alpha in each appearance, and the
/// alphas Increase Contrast raises them to. The canvas draws wells, hairlines
/// and glass this way (`rgba(17,18,20,.05)`); `over(_:)` composites one onto
/// an opaque colour for what can't draw translucency (widgets, tests).
nonisolated struct OLTint: Equatable, Hashable, Sendable {
    let light: UInt32
    let lightAlpha: Double
    let dark: UInt32
    let darkAlpha: Double
    let increasedLightAlpha: Double
    let increasedDarkAlpha: Double

    init(light: UInt32, _ lightAlpha: Double, dark: UInt32, _ darkAlpha: Double, increased: Double, _ increasedDark: Double) {
        self.light = light
        self.lightAlpha = lightAlpha
        self.dark = dark
        self.darkAlpha = darkAlpha
        increasedLightAlpha = increased
        increasedDarkAlpha = increasedDark
    }

    func value(for scheme: ColorScheme, contrast: ColorSchemeContrast = .standard) -> (hex: UInt32, alpha: Double) {
        switch (scheme == .dark, contrast == .increased) {
        case (false, false): (light, lightAlpha)
        case (true, false): (dark, darkAlpha)
        case (false, true): (light, increasedLightAlpha)
        case (true, true): (dark, increasedDarkAlpha)
        }
    }

    var color: Color { Color(uiColor: uiColor) }

    var uiColor: UIColor {
        let tint = self
        return UIColor { traits in
            let (hex, alpha) = tint.value(for: traits.userInterfaceStyle == .dark ? .dark : .light,
                                          contrast: traits.accessibilityContrast == .high ? .increased : .standard)
            return OLColorPair.uiColor(hex, alpha: alpha)
        }
    }

    func resolved(_ scheme: ColorScheme, contrast: ColorSchemeContrast = .standard) -> Color {
        let (hex, alpha) = value(for: scheme, contrast: contrast)
        return OLColorPair.color(hex, opacity: alpha)
    }

    /// The tint composited over `below`'s value in each appearance.
    func over(_ below: OLColorPair) -> OLColorPair {
        func mix(_ scheme: ColorScheme, _ contrast: ColorSchemeContrast) -> UInt32 {
            let (hex, alpha) = value(for: scheme, contrast: contrast)
            let base = below.hex(for: scheme, contrast: contrast)
            return [16, 8, 0].reduce(UInt32(0)) { result, shift in
                let top = Double((hex >> UInt32(shift)) & 0xFF), under = Double((base >> UInt32(shift)) & 0xFF)
                return result | (UInt32((top * alpha + under * (1 - alpha)).rounded()) << UInt32(shift))
            }
        }
        return OLColorPair(light: mix(.light, .standard), dark: mix(.dark, .standard),
                           increasedLight: mix(.light, .increased), increasedDark: mix(.dark, .increased))
    }
}

/// The Openlist 2030 colours (docs/design/openlist-2030/PLAN.md, "Tokens"),
/// shared by the app, widgets and Live Activity: a warm grey ground under
/// white cards, the ink as the only accent, red for deadlines alone; in dark
/// a black ground and near-white ink. The generated pairs account for each
/// surface and Increase Contrast. Regenerate with
/// `docs/design/ios-taste/derive_tokens.py --write`.
nonisolated enum OL {
    /// The canvas's translucent roles (wells, hairlines, glass), drawn as
    /// they are so a well reads the same on the ground and on a card.
    enum Tint {
        // BEGIN GENERATED TINTS (docs/design/ios-taste/derive_tokens.py --write)
        /// A well: chips, fields, quiet buttons
        static let well = OLTint(light: 0x111214, 0.05, dark: 0xFFFFFF, 0.07, increased: 0.1, 0.14)
        /// A pressed or picked well: Up next's play
        static let wellStrong = OLTint(light: 0x111214, 0.1, dark: 0xFFFFFF, 0.18, increased: 0.16, 0.26)
        /// The dock's tab on show
        static let tabSelected = OLTint(light: 0x111214, 0.13, dark: 0xFFFFFF, 0.18, increased: 0.2, 0.26)
        /// A hairline
        static let hairline = OLTint(light: 0x111214, 0.06, dark: 0xFFFFFF, 0.07, increased: 0.3, 0.32)
        /// The line between task rows
        static let rowLine = OLTint(light: 0x111214, 0.07, dark: 0xFFFFFF, 0.07, increased: 0.3, 0.32)
        /// A card on the ground
        static let panel = OLTint(light: 0xFFFFFF, 0.55, dark: 0xFFFFFF, 0.07, increased: 0.85, 0.12)
        /// Today's "3 to file" pill
        static let pill = OLTint(light: 0xFFFFFF, 0.6, dark: 0xFFFFFF, 0.07, increased: 0.85, 0.12)
        /// A floating round button
        static let glass = OLTint(light: 0xFFFFFF, 0.7, dark: 0xFFFFFF, 0.07, increased: 0.92, 0.14)
        /// A floating button's rim
        static let glassRim = OLTint(light: 0xFFFFFF, 0.85, dark: 0xFFFFFF, 0.08, increased: 1.0, 0.24)
        /// The dock's glass
        static let dock = OLTint(light: 0xFFFFFF, 0.72, dark: 0x1C1C1E, 0.92, increased: 0.94, 1.0)
        /// The dock's rim
        static let dockRim = OLTint(light: 0xFFFFFF, 0.85, dark: 0xFFFFFF, 0.06, increased: 1.0, 0.24)
        /// The red's wash
        static let dangerWash = OLTint(light: 0xC2362F, 0.08, dark: 0xFF8A80, 0.14, increased: 0.12, 0.2)
        /// Behind a sheet
        static let scrim = OLTint(light: 0x111214, 0.22, dark: 0x000000, 0.5, increased: 0.3, 0.6)
        // END GENERATED TINTS
    }

    enum Pair {
        // BEGIN GENERATED PAIRS (docs/design/ios-taste/derive_tokens.py --write)
        /// The page
        static let ground = OLColorPair(light: 0xEEECE9, dark: 0x000000)
        /// Sheets and raised cards
        static let card = OLColorPair(light: 0xFFFFFF, dark: 0x1C1D20)
        /// The page (the ground)
        static let canvas = OLColorPair(light: 0xEEECE9, dark: 0x000000)
        /// A card on the ground
        static let surface = OLColorPair(light: 0xF7F6F5, dark: 0x131416)
        /// A well: chips, fields, quiet buttons (opaque, over the ground)
        static let sunken = OLColorPair(light: 0xE3E1DE, dark: 0x1A1B1E)
        /// A quiet button's well
        static let accentSoft = OLColorPair(light: 0xE3E1DE, dark: 0x1A1B1E)
        /// A hairline (opaque: over the ground in light, the card in dark)
        static let line = OLColorPair(light: 0xE1DFDC, dark: 0x2C2D30, increasedLight: 0x8E8E8E, increasedDark: 0x65686F)
        /// The open checkbox's ring, tertiary grey
        static let lineStrong = OLColorPair(light: 0x9A9CA2, dark: 0x6B6E76, increasedLight: 0x62646A, increasedDark: 0x82858D)
        /// Primary text
        static let ink = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Secondary text
        static let muted = OLColorPair(light: 0x62646A, dark: 0xA1A3AA, increasedLight: 0x46474C, increasedDark: 0xA5A7AE)
        /// Strong secondary text: a list's summary, a note
        static let mutedStrong = OLColorPair(light: 0x3A3C42, dark: 0xC9CBD1)
        /// Icons in bars and on quiet buttons
        static let icon = OLColorPair(light: 0x4A4C52, dark: 0xC9CBD1, increasedLight: 0x46484E, increasedDark: 0xC9CBD1)
        /// The picked segment on a well
        static let raised = OLColorPair(light: 0xFFFFFF, dark: 0x3A3B3F)
        /// The ink as a fill: primary buttons, the +, selected chips
        static let accent = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// On the ink's fill
        static let onAccent = OLColorPair(light: 0xFFFFFF, dark: 0x111214)
        /// The ink: links and the tab on show
        static let accentText = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// The ink: selected symbols and progress
        static let star = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// A switch's track under its white knob
        static let controlTint = OLColorPair(light: 0x111214, dark: 0x949494, increasedLight: 0x111214, increasedDark: 0x757575)
        /// The ink: the flag's words
        static let starText = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// A badge: the ink
        static let highlight = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// On a badge
        static let onHighlight = OLColorPair(light: 0xFFFFFF, dark: 0x111214)
        /// Informational text: the secondary grey
        static let info = OLColorPair(light: 0x62646A, dark: 0xA1A3AA, increasedLight: 0x46474C, increasedDark: 0xA5A7AE)
        /// Deadlines and destructive actions
        static let danger = OLColorPair(light: 0xC2362F, dark: 0xFF8A80, increasedLight: 0x912823, increasedDark: 0xFF8A80)
        /// The red's wash, its words on it
        static let dangerSoft = OLColorPair(light: 0xF1E9E7, dark: 0x241312, increasedLight: 0xF3ECEA, increasedDark: 0x241312)
        /// On the red's fill
        static let onDanger = OLColorPair(light: 0xFFFFFF, dark: 0x000000)
        /// A done checkbox: the ink's fill
        static let success = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// The tick on a done checkbox
        static let onSuccess = OLColorPair(light: 0xFFFFFF, dark: 0x111214)
        /// When a task was done
        static let successText = OLColorPair(light: 0x62646A, dark: 0xA1A3AA, increasedLight: 0x46474C, increasedDark: 0xA5A7AE)
        /// A done label's well
        static let successSoft = OLColorPair(light: 0xE3E1DE, dark: 0x1A1B1E)
        /// Synced
        static let synced = OLColorPair(light: 0x1A7859, dark: 0x3DBF94, increasedLight: 0x135942, increasedDark: 0x3DBF94)
        /// Retired: the secondary grey
        static let amber = OLColorPair(light: 0x62646A, dark: 0xA1A3AA, increasedLight: 0x46474C, increasedDark: 0xA5A7AE)
        /// The toast: the ink's pill in light, a raised grey in dark
        static let tray = OLColorPair(light: 0x111214, dark: 0x2A2B2F)
        /// Words on the toast
        static let onTray = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// Select's bar, as the toast
        static let floatingBar = OLColorPair(light: 0x111214, dark: 0x2A2B2F)
        /// The dock's glass (opaque, over the ground)
        static let dock = OLColorPair(light: 0xFAFAF9, dark: 0x1A1A1C)
        /// Shadows: rgb(30,30,60) in light, as the canvas casts them
        static let warmShadow = OLColorPair(light: 0x1E1E3C, dark: 0x000000)
        /// An empty activity square
        static let heatEmpty = OLColorPair(light: 0xE3E1DE, dark: 0x1A1B1E)
        /// Neutral collection swatch 0
        static let item0 = OLColorPair(light: 0xF4F3F1, dark: 0x161719)
        /// Collection label
        static let item0Text = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 1
        static let item1 = OLColorPair(light: 0xF0EFEC, dark: 0x191A1C)
        /// Collection label
        static let item1Text = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 2
        static let item2 = OLColorPair(light: 0xECEAE7, dark: 0x1C1D1F)
        /// Collection label
        static let item2Text = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 3
        static let item3 = OLColorPair(light: 0xE8E6E3, dark: 0x1F2022)
        /// Collection label
        static let item3Text = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 4
        static let item4 = OLColorPair(light: 0xE4E2DF, dark: 0x222325)
        /// Collection label
        static let item4Text = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 5
        static let item5 = OLColorPair(light: 0xE0DEDB, dark: 0x252629)
        /// Collection label
        static let item5Text = OLColorPair(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// The tab on show, a selected row (opaque, over the dock)
        static let selection = OLColorPair(light: 0xDCDCDB, dark: 0x434345)
        // END GENERATED PAIRS
        /// A calendar's chosen day under its white figures, which
        /// `UICalendarView` also draws today's numeral and its arrows in, on
        /// the sheet's card (the Deadline page): the ink in light; in dark a
        /// grey 4.5:1 with white and 3:1 on the dark card, the same with
        /// Increase Contrast, which can't strengthen one without weakening
        /// the other. Hand-picked, outside the generated pairs.
        static let chosenDay = OLColorPair(light: 0x111214, dark: 0x707075, increasedLight: 0x000000, increasedDark: 0x707075)

        /// The app's own sets, palest first: each one's fill (under ink) and
        /// its words, glyphs and rings on a surface (the ink).
        static let items: [(fill: OLColorPair, text: OLColorPair)] = [
            (item0, item0Text), (item1, item1Text), (item2, item2Text),
            (item3, item3Text), (item4, item4Text), (item5, item5Text),
        ]
    }

    // Surfaces
    static let ground = Pair.ground.color
    /// Sheets and raised white cards.
    static let card = Pair.card.color
    static let canvas = Pair.canvas.color
    /// A card on the ground: white at .55 over it in light.
    static let surface = Pair.surface.color
    /// A well (chips, fields, quiet buttons): the ink at .05, translucent, so
    /// it reads the same on the ground and on a white card. `Pair.sunken` is
    /// its opaque value over the ground, for widgets.
    static let sunken = Tint.well.color
    /// The picked part of a control on a well: a segment, a pill's off part.
    static let raised = Pair.raised.color
    /// A hairline: the ink at .06, translucent (`Pair.line` over the ground).
    static let line = Tint.hairline.color
    /// The line between task rows, the ink at .07.
    static let rowLine = Tint.rowLine.color
    /// The open checkbox's ring: the tertiary grey.
    static let lineStrong = Pair.lineStrong.color

    // Words
    static let ink = Pair.ink.color
    static let muted = Pair.muted.color
    /// Strong secondary text: a list's summary, a note's words.
    static let mutedStrong = Pair.mutedStrong.color
    /// Icons in bars and on quiet buttons.
    static let icon = Pair.icon.color

    // Primary controls and their labels: the ink, the only accent
    static let accent = Pair.accent.color
    static let onAccent = Pair.onAccent.color
    static let accentText = Pair.accentText.color
    /// A quiet button's well.
    static let accentSoft = Tint.well.color
    static let controlTint = Pair.controlTint.color
    static let star = Pair.star.color
    static let starText = Pair.starText.color
    static let accentRing = Pair.star.color

    // Neutral, no colour of their own
    static let highlight = Pair.highlight.color
    static let onHighlight = Pair.onHighlight.color
    static let info = Pair.info.color

    // Status: red for deadlines and destructive actions alone
    static let danger = Pair.danger.color
    static let onDanger = Pair.onDanger.color
    static let dangerSoft = Pair.dangerSoft.color
    static let success = Pair.success.color
    static let onSuccess = Pair.onSuccess.color
    static let successText = Pair.successText.color
    static let successSoft = Pair.successSoft.color
    static let synced = Pair.synced.color
    static let amber = Pair.amber.color

    // The toast and bulk bar
    static let tray = Pair.tray.color
    static let onTray = Pair.onTray.color
    /// Select's bar, as the toast: the ink's pill in light, a raised grey
    /// in dark, white words (`onTray`) on it.
    static let floatingBar = Pair.floatingBar.color

    /// A list's band, behind its glyph: a well whatever the list's colour,
    /// which its glyph wears.
    static let band = Tint.well.color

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
    var mutedStrong: Color { color(OL.Pair.mutedStrong) }
    var icon: Color { color(OL.Pair.icon) }
    var synced: Color { color(OL.Pair.synced) }
    /// A translucent token in this appearance.
    func tint(_ tint: OLTint) -> Color { tint.resolved(scheme, contrast: contrast) }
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
    /// One of the app's own sets' colours: its fill, then its words.
    func collection(_ item: OLCollectionColor) -> (fill: Color, text: Color) {
        (color(item.fillPair), color(item.textPair))
    }
}
