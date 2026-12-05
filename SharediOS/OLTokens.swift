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

/// Adaptive Linear colors shared by the app, widgets and Live Activity.
/// The generated pairs account for each surface and Increase Contrast.
/// Regenerate with docs/design/ios-taste/derive_tokens.py.
nonisolated enum OL {
    enum Pair {
        /// Page behind dashboard panels
        static let ground = OLColorPair(light: 0xF2F2F5, dark: 0x08090A)
        /// Dashboard panel
        static let card = OLColorPair(light: 0xFFFFFF, dark: 0x0F1011)
        /// Page behind lists and sheets
        static let canvas = OLColorPair(light: 0xF2F2F5, dark: 0x08090A)
        /// Card, row or sheet
        static let surface = OLColorPair(light: 0xFFFFFF, dark: 0x0F1011)
        /// Control well or track
        static let sunken = OLColorPair(light: 0xE4E5EA, dark: 0x1B1C20)
        /// Tint behind an active control
        static let accentSoft = OLColorPair(light: 0xE5E7F7, dark: 0x1A1D2D)
        /// Hairline between panels
        static let line = OLColorPair(light: 0xD8D9DF, dark: 0x23252A, increasedLight: 0x9193A4, increasedDark: 0x5B606D)
        /// Outline of an unfilled control
        static let lineStrong = OLColorPair(light: 0x757880, dark: 0x646970, increasedLight: 0x64676D, increasedDark: 0x81868E)
        /// Primary text
        static let ink = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Secondary text at reading contrast
        static let muted = OLColorPair(light: 0x62666D, dark: 0x81868E, increasedLight: 0x474A4F, increasedDark: 0xA5A9AF)
        /// Picked segment on a control well
        static let raised = OLColorPair(light: 0xFFFFFF, dark: 0x34363C)
        /// Filled primary action
        static let accent = OLColorPair(light: 0x5E6AD2, dark: 0x5E6AD2, increasedLight: 0x3A49C8, increasedDark: 0x3A49C8)
        /// Label on a primary action
        static let onAccent = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// Lavender for links and selected labels
        static let accentText = OLColorPair(light: 0x4C59CD, dark: 0x747ED8, increasedLight: 0x303CAC, increasedDark: 0x9EA5E4)
        /// Lavender for selected symbols and progress
        static let star = OLColorPair(light: 0x5E6AD2, dark: 0x5E6AD2, increasedLight: 0x4C59CD, increasedDark: 0x747ED8)
        /// Switch track under its white knob
        static let controlTint = OLColorPair(light: 0x5E6AD2, dark: 0x5E6AD2, increasedLight: 0x3A49C8, increasedDark: 0x3A49C8)
        /// Selected label
        static let starText = OLColorPair(light: 0x4C59CD, dark: 0x747ED8, increasedLight: 0x303CAC, increasedDark: 0x9EA5E4)
        /// Neutral badge
        static let highlight = OLColorPair(light: 0x35373C, dark: 0x35373C)
        /// Badge label
        static let onHighlight = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// Informational text
        static let info = OLColorPair(light: 0x62666D, dark: 0x81868E, increasedLight: 0x474A4F, increasedDark: 0xA5A9AF)
        /// Destructive action or overdue label
        static let danger = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Warning or destructive action background
        static let dangerSoft = OLColorPair(light: 0xE4E5EA, dark: 0x1B1C20)
        /// Label on a destructive fill
        static let onDanger = OLColorPair(light: 0xFFFFFF, dark: 0x08090A)
        /// Completed control
        static let success = OLColorPair(light: 0x5E6AD2, dark: 0x5E6AD2, increasedLight: 0x4C59CD, increasedDark: 0x747ED8)
        /// Check on a completed control
        static let onSuccess = OLColorPair(light: 0xFFFFFF, dark: 0x08090A)
        /// Completed label
        static let successText = OLColorPair(light: 0x4C59CD, dark: 0x747ED8, increasedLight: 0x303CAC, increasedDark: 0x9EA5E4)
        /// Completed label background
        static let successSoft = OLColorPair(light: 0xE5E7F7, dark: 0x1A1D2D)
        /// Secondary priority label
        static let amber = OLColorPair(light: 0x62666D, dark: 0x81868E, increasedLight: 0x474A4F, increasedDark: 0xA5A9AF)
        /// Transient notice panel
        static let tray = OLColorPair(light: 0x0F1011, dark: 0x1B1C20)
        /// Notice panel label
        static let onTray = OLColorPair(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// Floating action panel
        static let floatingBar = OLColorPair(light: 0x0F1011, dark: 0x1B1C20)
        /// Elevation shadow
        static let warmShadow = OLColorPair(light: 0x000000, dark: 0x000000)
        /// Empty activity square
        static let heatEmpty = OLColorPair(light: 0xEBEBF0, dark: 0x0F1011, increasedLight: 0xE4E5EA, increasedDark: 0x1B1C20)
        /// Neutral collection swatch 0
        static let item0 = OLColorPair(light: 0xF2F2F5, dark: 0x161719)
        /// Collection label
        static let item0Text = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 1
        static let item1 = OLColorPair(light: 0xEFEFF3, dark: 0x191A1C)
        /// Collection label
        static let item1Text = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 2
        static let item2 = OLColorPair(light: 0xECECF0, dark: 0x1C1D1F)
        /// Collection label
        static let item2Text = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 3
        static let item3 = OLColorPair(light: 0xE9EAEE, dark: 0x1F2022)
        /// Collection label
        static let item3Text = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 4
        static let item4 = OLColorPair(light: 0xE6E7EB, dark: 0x222325)
        /// Collection label
        static let item4Text = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Neutral collection swatch 5
        static let item5 = OLColorPair(light: 0xE3E4E8, dark: 0x252629)
        /// Collection label
        static let item5Text = OLColorPair(light: 0x17181C, dark: 0xF7F8F8, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        /// Selected tab or sidebar row
        static let selection = OLColorPair(light: 0xE5E7F7, dark: 0x1A1D2D)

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

    // Primary controls and their labels
    static let accent = Pair.accent.color
    static let onAccent = Pair.onAccent.color
    static let accentText = Pair.accentText.color
    static let accentSoft = Pair.accentSoft.color
    static let controlTint = Pair.controlTint.color
    static let star = Pair.star.color
    static let starText = Pair.starText.color
    /// Lavender for graphics, independently adjusted for contrast.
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
