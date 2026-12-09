//
//  WidgetStyle.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// The resolved colours and fonts every widget draws with.
///
/// Built once per render from the colour scheme, the rendering mode and the
/// app's accent, so views never branch on appearance themselves. Colours are
/// resolved here rather than through dynamic `NSColor`s because a widget's view
/// is archived and redrawn by the system, and plain values survive that.
nonisolated struct WidgetStyle: Equatable, Sendable {
    enum Mode: String, CaseIterable, Sendable {
        case light
        case dark
        /// The desktop's in-background look (and tinted widgets): the system
        /// strips colour, so every accent collapses to white and only shape and
        /// weight tell parts apart.
        case vibrant
    }

    let mode: Mode
    let serifTitles: Bool
    /// `false` when the system has removed the widget's background (for
    /// example on the desktop in vibrant mode), so views never paint a plate
    /// of their own in its place.
    let showsBackground: Bool

    // Surfaces and text.
    let bg: Color
    let ink: Color
    let sub: Color
    let faint: Color
    let line: Color
    let chip: Color
    let track: Color

    // The fill and the readable foreground variant of the chosen accent.
    let acc: Color
    let accentText: Color
    let onAcc: Color
    let meet: Color

    var isVibrant: Bool { mode == .vibrant }

    init(mode: Mode, accentHex: UInt32 = WidgetSnapshot.defaultAccentHex, serifTitles: Bool = false,
         showsBackground: Bool = true, increasedContrast: Bool = false) {
        self.mode = mode
        self.serifTitles = serifTitles
        self.showsBackground = showsBackground
        // Ink, the default, is each appearance's own ink.
        let neutral = accentHex == WidgetSnapshot.neutralAccentHex || accentHex == WidgetSnapshot.defaultAccentHex
        switch mode {
        case .light, .dark:
            let dark = mode == .dark
            let background: UInt32 = dark ? 0x0F1011 : 0xFFFFFF
            let foreground: UInt32 = dark ? (increasedContrast ? 0xFFFFFF : 0xF7F8F8)
                                         : (increasedContrast ? 0x000000 : 0x17181B)
            bg = Self.rgb(background)
            ink = Self.rgb(foreground)
            sub = Self.rgb(dark ? (increasedContrast ? 0xDEDFE2 : 0xAAADB4)
                                : (increasedContrast ? 0x404249 : 0x565960))
            faint = Self.rgb(dark ? (increasedContrast ? 0xC4C7CD : 0x93969E)
                                  : (increasedContrast ? 0x494D55 : 0x62666D))
            line = Self.rgb(dark ? (increasedContrast ? 0x62666D : 0x23252A)
                                 : (increasedContrast ? 0x757880 : 0xDADBE0))
            chip = Self.rgb(dark ? 0x191B20 : 0xF1F2F4)
            track = Self.rgb(dark ? 0x33363D : 0xDADCE1)
            meet = chip

            let fill = neutral ? foreground : accentHex
            acc = Self.rgb(fill)
            onAcc = Self.rgb(neutral ? background : Self.labelHex(on: fill))
            if neutral {
                accentText = ink
            } else {
                // Pick the chosen hue only if small type is readable on a chip.
                let textHex = dark && !neutral ? Self.darkAccent(fill) : fill
                let chipHex: UInt32 = dark ? 0x191B20 : 0xF1F2F4
                let l1 = Self.luminance(textHex), l2 = Self.luminance(chipHex)
                let ratio = (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
                accentText = ratio >= (increasedContrast ? 7 : 4.5) ? Self.rgb(textHex) : ink
            }
        case .vibrant:
            let white: UInt32 = 0xFFFFFF
            let accent = Self.rgb(white, 0.95)
            bg = Self.rgb(white, 0.18)
            // Words in opaque greys, not white at an opacity: the system's
            // vibrancy reads luminance, and "use opaque grayscale values,
            // rather than opacities of white, to achieve the best vibrant
            // material effect" (Widgets › Vibrant). Same steps as before.
            ink = Self.rgb(increasedContrast ? 0xFFFFFF : 0xF7F7F7)
            sub = Self.rgb(increasedContrast ? 0xE0E0E0 : 0xBDBDBD)
            faint = Self.rgb(increasedContrast ? 0xC4C4C4 : 0x858585)
            line = Self.rgb(white, 0.2)
            chip = Self.rgb(white, 0.14)
            track = Self.rgb(white, 0.24)
            acc = accent
            accentText = accent
            onAcc = Self.rgb(0x0F1011)
            meet = Self.rgb(white, 0.13)
        }
    }

    /// The style for the current render environment.
    ///
    /// Accented (tinted) and vibrant rendering both discard colour, so both use
    /// the white palette. Full color uses the choice published by the app.
    init(colorScheme: ColorScheme, renderingMode: WidgetRenderingMode, showsBackground: Bool, snapshot: WidgetSnapshot,
         contrast: ColorSchemeContrast = .standard) {
        let mode: Mode = if renderingMode == .vibrant || renderingMode == .accented {
            .vibrant
        } else {
            switch snapshot.appearance {
            case "system": colorScheme == .dark ? .dark : .light
            case "light": .light
            default: .dark
            }
        }
        self.init(mode: mode, accentHex: snapshot.accentHex, serifTitles: snapshot.serifTitles, showsBackground: showsBackground,
                  increasedContrast: contrast == .increased)
    }

    static let light = WidgetStyle(mode: .light)
    static let dark = WidgetStyle(mode: .dark)
    static let vibrant = WidgetStyle(mode: .vibrant)

    // MARK: - List colours

    /// A list's own colour: checkbox rings, bars and progress. List colours
    /// are saturated enough to read on both backgrounds, so only vibrant
    /// rendering changes them.
    func listColor(_ hex: UInt32) -> Color {
        isVibrant ? Self.rgb(0xFFFFFF, 0.92) : Self.rgb(ListAccent.resolved(hex, dark: mode == .dark))
    }

    /// The soft fill behind a list's glyph and its agenda blocks.
    func listTint(_ hex: UInt32) -> Color {
        switch mode {
        case .light: Self.rgb(hex, 0.14)
        case .dark: Self.rgb(ListAccent.resolved(hex, dark: true), 0.24)
        case .vibrant: Self.rgb(0xFFFFFF, 0.16)
        }
    }

    /// Late tasks pair a stronger ring with an explicit overdue label.
    func checkColor(for item: WidgetSnapshot.Item, isLate: Bool) -> Color {
        isLate ? ink : listColor(item.accentHex)
    }

    /// Fill opacity for the activity heatmap's bands 1...4; band 0 draws
    /// `track` instead.
    static let heatOpacities: [Double] = [0, 0.28, 0.5, 0.75, 1]

    // MARK: - Fonts

    /// Instrument Serif, the app's display face, or the system serif when the
    /// font could not be registered.
    func serif(_ size: CGFloat) -> Font {
        WidgetFonts.hasSerif ? .custom(WidgetFonts.serifName, size: size) : .system(size: size, design: .serif)
    }

    /// System display type by default, with the optional serif face for
    /// people who selected it in the Mac app.
    func display(_ size: CGFloat) -> Font {
        serifTitles ? serif(size) : .system(size: size * 0.84, weight: .medium)
    }

    /// Times, ranges and hour labels: SF with tabular digits, as the app
    /// sets them, not a monospaced face.
    func digits(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }

    // MARK: - Colour maths

    static func rgb(_ hex: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB,
              red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255,
              opacity: opacity)
    }

    private static func luminance(_ hex: UInt32) -> Double {
        func channel(_ shift: Int) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return channel(16) * 0.2126 + channel(8) * 0.7152 + channel(0) * 0.0722
    }

    private static func labelHex(on fill: UInt32) -> UInt32 {
        let surface = luminance(fill) + 0.05
        return 1.05 / surface >= surface / 0.05 ? 0xFFFFFF : 0x000000
    }

    /// A hue accent lifted for dark backgrounds. Violet uses the design's
    /// hand-picked value; other accents are brightened and slightly
    /// desaturated the same way, which keeps them readable on #1C1C1E
    /// without glowing. Neutral never comes here: it turns to the ink.
    static func darkAccent(_ hex: UInt32) -> UInt32 {
        if hex == 0x7C4DF0 { return 0x9B78FF }
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        let high = max(r, g, b), low = min(r, g, b)
        guard high > 0 else { return 0x9B9A9F }
        let brightness = min(1, high + 0.13)
        let saturation = (high - low) / high * 0.78
        // Rescale each channel from the old value range into the new one,
        // which keeps the hue.
        func channel(_ value: Double) -> UInt32 {
            let position = high > low ? (value - low) / (high - low) : 1
            let newLow = brightness * (1 - saturation)
            return UInt32(((newLow + (brightness - newLow) * position) * 255).rounded())
        }
        return channel(r) << 16 | channel(g) << 8 | channel(b)
    }
}

extension EnvironmentValues {
    /// Set by `WidgetCanvas`, so shared components pick up the widget's style
    /// without every call site passing it along.
    @Entry var widgetStyle: WidgetStyle = .dark
}
