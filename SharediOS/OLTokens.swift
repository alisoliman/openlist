//
//  OLTokens.swift
//  SharediOS
//

import CoreText
import SwiftUI
import UIKit

/// One colour token of the iPhone design, as its light and dark sRGB values,
/// and the values Increase Contrast swaps in for each.
/// They started as docs/design/openlist-ios-companion/design-system.css's;
/// the surfaces and greys have since gone neutral with the Mac's (`NX`).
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

/// The iPhone design's colour tokens, for the app, its widgets and its Live
/// Activity. `OL.x` follows the appearance; `OL.Pair.x` holds the two values,
/// for tests, widgets and a Live Activity's fixed dark.
///
/// Monochrome, as the Mac is by default: neutral surfaces, the ink as the
/// accent, grey states. Colour is left to what it means: overdue and
/// destructive red, done green, priority, the star's orange, and each list's
/// or label's own colour on its glyph or dot (`ListAccent`, the same
/// everywhere). The phone keeps to the ink whatever the Mac's accent setting.
/// The Mac's `NX` palette is a separate, AppKit-bound set whose surfaces
/// these follow.
nonisolated enum OL {
    enum Pair {
        // Surfaces and text: neutral, with no warm or violet cast, as the
        // Mac's paper, sidebar and cards (`NX`): the canvas is its sidebar,
        // a dark surface its card.
        static let canvas = OLColorPair(light: 0xF4F4F2, dark: 0x1C1C1E)
        static let surface = OLColorPair(light: 0xFFFFFF, dark: 0x2A2A2D)
        static let sunken = OLColorPair(light: 0xECECEA, dark: 0x343437)
        static let line = OLColorPair(light: 0xE7E7E5, dark: 0x3A3A3D, increasedLight: 0xADADAB, increasedDark: 0x5C5C60)
        static let lineStrong = OLColorPair(light: 0x7C7C7A, dark: 0x818184, increasedLight: 0x5E5E5C, increasedDark: 0xA3A3A6)
        static let ink = OLColorPair(light: 0x151417, dark: 0xF2F1F4, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        static let muted = OLColorPair(light: 0x6B6B69, dark: 0x9F9FA2, increasedLight: 0x4A4A49, increasedDark: 0xC6C6C8)

        // The accent is the ink: primary actions, on-states, progress and
        // links. Selection and other states are grey (`accentSoft`).
        static let accent = OLColorPair(light: 0x151417, dark: 0xF2F1F4, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        static let onAccent = OLColorPair(light: 0xFFFFFF, dark: 0x151417, increasedDark: 0x000000)
        static let accentText = OLColorPair(light: 0x151417, dark: 0xF2F1F4, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
        static let accentSoft = OLColorPair(light: 0xECECEA, dark: 0x343437)
        /// A native switch's on-state, as the Mac's `NX.controlTint` without
        /// its violet cast: about the ink in light mode, a lighter grey in
        /// dark mode, where the white knob would vanish into the ink.
        static let controlTint = OLColorPair(light: 0x2E2E31, dark: 0x8F8F92, increasedLight: 0x151417, increasedDark: 0xA3A3A6)

        /// The star's orange, which was Today's colour. Screens have none of
        /// their own now: Today and the Inbox are grey like the rest. A shade
        /// darker in light mode than the CSS's #CF7409, so the star keeps 3:1
        /// on `sunken` as well as on cards.
        static let star = OLColorPair(light: 0xC97109, dark: 0xE8891A, increasedLight: 0x9F5907, increasedDark: 0xF2A65A)
        static let starText = OLColorPair(light: 0xA45600, dark: 0xF0A24A, increasedLight: 0x783F00, increasedDark: 0xF4B875)

        // Danger
        static let danger = OLColorPair(light: 0xC03928, dark: 0xFF7D6E, increasedLight: 0x8C2A1D, increasedDark: 0xFFAEA5)
        static let onDanger = OLColorPair(light: 0xFFFFFF, dark: 0x3A0F0A, increasedDark: 0x2A0A06)
        static let dangerSoft = OLColorPair(light: 0xFBE5E1, dark: 0x3A2426)

        /// A low-priority ring, as the Mac draws low priority in the Inbox's blue.
        static let info = OLColorPair(light: 0x2F6FDC, dark: 0x76A6FF, increasedLight: 0x204B96, increasedDark: 0xA5C4FF)

        // Success
        static let success = OLColorPair(light: 0x2A9466, dark: 0x3A9772, increasedLight: 0x227954, increasedDark: 0x5FAB8D)
        static let successText = OLColorPair(light: 0x1C7750, dark: 0x5CC796, increasedLight: 0x15593C, increasedDark: 0x81D4AE)
        static let successSoft = OLColorPair(light: 0xE1F2E9, dark: 0x1F3329)

        /// Not in the CSS: a medium-priority ring, since the star's orange is
        /// taken. The Mac rings medium priority amber too. Light mode's is
        /// dark enough for a ring's 3:1 on every surface.
        static let amber = OLColorPair(light: 0xB57C00, dark: 0xF2C14E, increasedLight: 0x8F6200, increasedDark: 0xF6D07A)

        /// rgb(40, 30, 20), the warm shadow every light-mode elevation uses,
        /// as the Mac's (`NX.shadowWarm`).
        static let warmShadow = OLColorPair(0x281E14)
    }

    static let canvas = Pair.canvas.color
    static let surface = Pair.surface.color
    static let sunken = Pair.sunken.color
    static let line = Pair.line.color
    static let lineStrong = Pair.lineStrong.color
    static let ink = Pair.ink.color
    static let muted = Pair.muted.color

    static let accent = Pair.accent.color
    static let onAccent = Pair.onAccent.color
    static let accentText = Pair.accentText.color
    static let accentSoft = Pair.accentSoft.color
    static let controlTint = Pair.controlTint.color

    static let star = Pair.star.color
    static let starText = Pair.starText.color

    static let danger = Pair.danger.color
    static let onDanger = Pair.onDanger.color
    static let dangerSoft = Pair.dangerSoft.color

    static let info = Pair.info.color

    static let success = Pair.success.color
    static let successText = Pair.successText.color
    static let successSoft = Pair.successSoft.color
    static let amber = Pair.amber.color

    /// A list's band, behind its glyph on its card and atop its page: grey
    /// whatever the list's colour, which its glyph wears.
    static let band = Pair.sunken.color

    // MARK: Heatmap

    /// A heatmap cell's fill for `ActivityBand.level` 0…4. Light is the
    /// mockup's accent at 0.2 / 0.4 / 0.65 / 1 over `sunken`. In dark, accent
    /// at 0.2 barely differs from `sunken`, so the steps lighten from the
    /// dark accent text over a slightly lifted empty cell instead. Increase
    /// Contrast spaces the steps further apart, so neighbouring levels and an
    /// empty day stay tellable without the count beside them.
    static func heat(_ level: Int) -> Color {
        let level = min(4, max(0, level))
        let light: (UInt32, Double) = [(Pair.sunken.light, 1), (Pair.accent.light, 0.2), (Pair.accent.light, 0.4),
                                       (Pair.accent.light, 0.65), (Pair.accent.light, 1)][level]
        let dark: (UInt32, Double) = [(0x39393C, 1), (Pair.accentText.dark, 0.22), (Pair.accentText.dark, 0.42),
                                      (Pair.accentText.dark, 0.66), (Pair.accent.dark, 1)][level]
        let increasedLight: (UInt32, Double) = [(0xE2E2E0, 1), (Pair.accent.light, 0.32), (Pair.accent.light, 0.56),
                                                (Pair.accent.light, 0.8), (Pair.accent.increasedLight, 1)][level]
        let increasedDark: (UInt32, Double) = [(0x434347, 1), (Pair.accentText.dark, 0.34), (Pair.accentText.dark, 0.56),
                                               (Pair.accentText.dark, 0.8), (Pair.accent.increasedDark, 1)][level]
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

    var canvas: Color { color(OL.Pair.canvas) }
    var surface: Color { color(OL.Pair.surface) }
    var sunken: Color { color(OL.Pair.sunken) }
    var line: Color { color(OL.Pair.line) }
    var lineStrong: Color { color(OL.Pair.lineStrong) }
    var ink: Color { color(OL.Pair.ink) }
    var muted: Color { color(OL.Pair.muted) }
    var accent: Color { color(OL.Pair.accent) }
    var onAccent: Color { color(OL.Pair.onAccent) }
    var accentText: Color { color(OL.Pair.accentText) }
    var accentSoft: Color { color(OL.Pair.accentSoft) }
    var danger: Color { color(OL.Pair.danger) }
    var dangerSoft: Color { color(OL.Pair.dangerSoft) }
    var success: Color { color(OL.Pair.success) }
    var successText: Color { color(OL.Pair.successText) }
    var successSoft: Color { color(OL.Pair.successSoft) }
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
