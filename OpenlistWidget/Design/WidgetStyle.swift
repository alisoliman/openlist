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

    // Accents.
    let acc: Color
    /// Today's own mark, the weekday and the sun: the ink, as the phone's
    /// hero figures are since its palette went to ink.
    let today: Color
    let red: Color
    let green: Color
    /// Work that's paused, waiting: the system's grey.
    let paused: Color
    let blue: Color
    let blueChip: Color
    /// Icons and checks drawn on an accent fill.
    let onAcc: Color
    let accShadow: Color
    /// Meeting blocks in the agenda.
    let meet: Color

    var isVibrant: Bool { mode == .vibrant }

    /// Text keeps 4.5:1 on the widget in light and dark: `sub` about 5.8:1
    /// and `faint`, for the quietest words, about 4.7:1 (it was 2.3:1 at 36%).
    /// With Increase Contrast on (`increasedContrast`) the ink goes to pure
    /// black or white and both reach 7:1, as the HIG asks of custom colours
    /// (Color › Best practices).
    init(mode: Mode, accentHex: UInt32 = WidgetSnapshot.neutralAccentHex, serifTitles: Bool = true, showsBackground: Bool = true,
         increasedContrast: Bool = false) {
        self.mode = mode
        self.serifTitles = serifTitles
        self.showsBackground = showsBackground
        // Neutral's accent is the ink, so it flips with the appearance and
        // its fills carry the background's colour for words.
        let neutral = accentHex == WidgetSnapshot.neutralAccentHex
        switch mode {
        case .light:
            let ink: UInt32 = increasedContrast ? 0x000000 : 0x1D1D1F
            bg = Self.rgb(0xFFFFFF)
            self.ink = Self.rgb(ink)
            sub = Self.rgb(ink, increasedContrast ? 0.8 : 0.66)
            faint = Self.rgb(ink, increasedContrast ? 0.72 : 0.6)
            line = Self.rgb(ink, increasedContrast ? 0.22 : 0.09)
            chip = Self.rgb(ink, 0.05)
            track = Self.rgb(ink, 0.08)
            acc = Self.rgb(neutral ? ink : accentHex)
            today = Self.rgb(ink)
            red = Self.rgb(increasedContrast ? 0xA8323A : 0xD8434B)
            green = Self.rgb(0x2F9E6E)
            paused = Self.rgb(increasedContrast ? 0x6C6C70 : 0x8E8E93)
            blue = Self.rgb(ListAccent.inboxHex)
            blueChip = Self.rgb(ListAccent.inboxHex, 0.12)
            onAcc = Self.rgb(0xFFFFFF)
            accShadow = Self.rgb(accentHex, neutral ? 0.2 : 0.32)
            meet = Self.rgb(ink, 0.055)
        case .dark:
            let ink: UInt32 = increasedContrast ? 0xFFFFFF : 0xF5F5F7
            let accent = neutral ? ink : Self.darkAccent(accentHex)
            bg = Self.rgb(0x1C1C1E)
            self.ink = Self.rgb(ink)
            sub = Self.rgb(ink, increasedContrast ? 0.82 : 0.66)
            faint = Self.rgb(ink, increasedContrast ? 0.74 : 0.55)
            line = Self.rgb(ink, increasedContrast ? 0.24 : 0.1)
            chip = Self.rgb(ink, 0.08)
            track = Self.rgb(ink, 0.12)
            acc = Self.rgb(accent)
            today = Self.rgb(ink)
            red = Self.rgb(0xFF6B72)
            green = Self.rgb(0x4CC08A)
            paused = Self.rgb(increasedContrast ? 0xAEAEB2 : 0x8E8E93)
            blue = Self.rgb(0x6AA1F0)
            blueChip = Self.rgb(0x6AA1F0, 0.16)
            onAcc = Self.rgb(neutral ? 0x1C1C1E : 0xFFFFFF)
            accShadow = neutral ? .clear : Self.rgb(accent, 0.3)
            meet = Self.rgb(ink, 0.08)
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
            today = accent
            red = accent
            green = accent
            paused = accent
            blue = accent
            blueChip = Self.rgb(white, 0.18)
            onAcc = Self.rgb(0x1C1C1E, 0.82)
            accShadow = .clear
            meet = Self.rgb(white, 0.13)
        }
    }

    /// The style for the current render environment.
    ///
    /// Accented (tinted) and vibrant rendering both discard colour, so both use
    /// the white palette; full colour follows the light or dark appearance.
    init(colorScheme: ColorScheme, renderingMode: WidgetRenderingMode, showsBackground: Bool, snapshot: WidgetSnapshot,
         contrast: ColorSchemeContrast = .standard) {
        let mode: Mode = if renderingMode == .vibrant || renderingMode == .accented {
            .vibrant
        } else {
            colorScheme == .dark ? .dark : .light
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
        isVibrant ? Self.rgb(0xFFFFFF, 0.92) : Self.rgb(hex)
    }

    /// The soft fill behind a list's glyph and its agenda blocks.
    func listTint(_ hex: UInt32) -> Color {
        switch mode {
        case .light: Self.rgb(hex, 0.14)
        case .dark: Self.rgb(hex, 0.24)
        case .vibrant: Self.rgb(0xFFFFFF, 0.16)
        }
    }

    /// The ring colour for an open task: late work is red, and only late
    /// work, as the apps keep red for lateness; anything else wears its
    /// list's colour, whatever its priority. Priority is the row's meter, in
    /// the ink (`PriorityMeter`), as the apps' rows draw it (`NX.priority`).
    func checkColor(for item: WidgetSnapshot.Item, isLate: Bool) -> Color {
        isLate ? red : listColor(item.accentHex)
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

    /// Titles and big numbers. Follows the app's serif-titles setting: with it
    /// off, the app sets headers in bold system type about a fifth smaller,
    /// and so do widgets.
    func display(_ size: CGFloat) -> Font {
        serifTitles ? serif(size) : .system(size: size * 0.8, weight: .bold)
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
    @Entry var widgetStyle: WidgetStyle = .light
}
