//
//  WidgetStyle.swift
//  OpenlistWidget
//

import SwiftUI
import WidgetKit

/// The resolved colours every widget draws with: the Openlist 2030 canvas's
/// `Widgets` artboard. A white surface, ink words, the tertiary grey's open
/// rings, a list's colour only in its ring, red only for deadlines; in dark
/// the iPhone's dark card under near-white ink.
///
/// Built once per render from the colour scheme and the rendering mode, so
/// views never branch on appearance themselves. Colours are plain values
/// rather than dynamic ones because a widget's view is archived and redrawn
/// by the system, and plain values survive that. Compiled into the Mac and
/// iPhone widget extensions alike, so it uses no AppKit or UIKit.
nonisolated struct WidgetStyle: Equatable, Sendable {
    enum Mode: String, CaseIterable, Sendable {
        case light
        case dark
        /// The Mac desktop's in-background look, and the iPhone's tinted and
        /// clear Home Screens: the system strips colour, so everything is a
        /// grey of white and only shape, weight and the accented group tell
        /// parts apart.
        case vibrant
    }

    let mode: Mode
    /// `false` when the system has removed the widget's background (the
    /// clear Home Screen, the desktop in vibrant mode), so views never paint
    /// a plate of their own in its place.
    let showsBackground: Bool
    let increasedContrast: Bool

    /// The widget's surface: white, the iPhone's dark card.
    let bg: Color
    /// Words, ticks, the + and the mic's fill: #111214, #F4F4F6.
    let ink: Color
    /// Secondary words: "5 December", "No time yet".
    let sub: Color
    /// The open checkbox's ring and tertiary words: #9A9CA2, #6B6E76.
    let faint: Color
    /// A hairline: the ink at .06.
    let line: Color
    /// A quiet well: Quick add's +, the ink at .05.
    let well: Color
    /// A stronger well: Up next's ▶, the ink at .12.
    let wellStrong: Color
    /// What sits on an ink fill: the mic's glyph, a done box's tick.
    let onInk: Color
    /// Deadlines, the only red.
    let deadline: Color
    /// The agenda's now line, the canvas's red #E5484D.
    let nowLine: Color

    var isVibrant: Bool { mode == .vibrant }
    /// The open checkbox's ring: 1.5 as the artboard draws it, 2 where the
    /// system strips colour, so it holds on tinted and clear Home Screens.
    var ringWidth: CGFloat { isVibrant ? 2 : 1.5 }
    var isDark: Bool { mode != .light }

    init(mode: Mode, showsBackground: Bool = true, increasedContrast: Bool = false) {
        self.mode = mode
        self.showsBackground = showsBackground
        self.increasedContrast = increasedContrast
        let high = increasedContrast
        switch mode {
        case .light:
            bg = Self.rgb(0xFFFFFF)
            ink = Self.rgb(high ? 0x000000 : 0x111214)
            sub = Self.rgb(high ? 0x3A3C42 : 0x63656B)
            faint = Self.rgb(high ? 0x5E6066 : 0x9A9CA2)
            line = Self.rgb(0x111214, high ? 0.3 : 0.06)
            well = Self.rgb(0x111214, high ? 0.1 : 0.05)
            wellStrong = Self.rgb(0x111214, high ? 0.2 : 0.12)
            onInk = Self.rgb(0xFFFFFF)
            deadline = Self.rgb(high ? 0x9E2620 : 0xC2362F)
            nowLine = Self.rgb(high ? 0xB3261E : 0xE5484D)
        case .dark:
            bg = Self.rgb(0x1C1D20)
            ink = Self.rgb(high ? 0xFFFFFF : 0xF4F4F6)
            sub = Self.rgb(high ? 0xD2D4DA : 0xA1A3AA)
            faint = Self.rgb(high ? 0xA9ABB2 : 0x6B6E76)
            line = Self.rgb(0xFFFFFF, high ? 0.32 : 0.07)
            well = Self.rgb(0xFFFFFF, high ? 0.14 : 0.07)
            wellStrong = Self.rgb(0xFFFFFF, high ? 0.26 : 0.18)
            onInk = Self.rgb(0x111214)
            deadline = Self.rgb(high ? 0xFFB3AC : 0xFF8A80)
            nowLine = Self.rgb(high ? 0xFF9A96 : 0xFF6B6F)
        case .vibrant:
            // Opaque greys, not white at an opacity, for words: the system's
            // vibrancy reads luminance, and "use opaque grayscale values,
            // rather than opacities of white, to achieve the best vibrant
            // material effect" (Widgets › Vibrant).
            bg = Self.rgb(0xFFFFFF, 0.18)
            ink = Self.rgb(high ? 0xFFFFFF : 0xF7F7F7)
            sub = Self.rgb(high ? 0xE0E0E0 : 0xBDBDBD)
            // Bright enough that an open ring holds on clear glass.
            faint = Self.rgb(high ? 0xE6E6E6 : 0xD2D2D2)
            line = Self.rgb(0xFFFFFF, 0.2)
            well = Self.rgb(0xFFFFFF, 0.14)
            wellStrong = Self.rgb(0xFFFFFF, 0.24)
            onInk = Self.rgb(0x2A2A2A)
            deadline = ink
            nowLine = ink
        }
    }

    /// The style for the current render environment.
    ///
    /// Accented (tinted and clear) and vibrant rendering both discard colour,
    /// so both use the white greys. Full colour follows the app's appearance
    /// choice, and the system's when that is System.
    init(colorScheme: ColorScheme, renderingMode: WidgetRenderingMode, showsBackground: Bool, snapshot: WidgetSnapshot,
         contrast: ColorSchemeContrast = .standard) {
        let mode: Mode = if renderingMode == .vibrant || renderingMode == .accented {
            .vibrant
        } else {
            switch snapshot.appearance {
            case "light": .light
            case "dark": .dark
            default: colorScheme == .dark ? .dark : .light
            }
        }
        self.init(mode: mode, showsBackground: showsBackground, increasedContrast: contrast == .increased)
    }

    static let light = WidgetStyle(mode: .light)
    static let dark = WidgetStyle(mode: .dark)
    static let vibrant = WidgetStyle(mode: .vibrant)

    // MARK: - List and calendar colours

    /// A list's ring, the one place its colour shows. List colours read on
    /// both surfaces; only vibrant rendering turns them white.
    func listColor(_ hex: UInt32) -> Color {
        isVibrant ? ink : Self.rgb(ListAccent.resolved(hex, dark: isDark))
    }

    /// An agenda block's fill: a meeting in its calendar's colour at .14, a
    /// planned task in the ink at .14 (`nil`), as the artboard tints them.
    func eventFill(_ hex: UInt32?) -> Color {
        switch mode {
        case .light: hex.map { Self.rgb($0, 0.14) } ?? Self.rgb(0x111214, 0.14)
        case .dark: hex.map { Self.rgb(Self.lifted($0), 0.22) } ?? Self.rgb(0xFFFFFF, 0.14)
        case .vibrant: Self.rgb(0xFFFFFF, 0.16)
        }
    }

    /// The words on an agenda block: the calendar's colour taken deep enough
    /// to read on its wash (#F07A3A's #8A3D12), lifted in dark; the ink on a
    /// planned task's.
    func eventText(_ hex: UInt32?) -> Color {
        guard let hex, !isVibrant else { return ink }
        return Self.rgb(isDark ? Self.lifted(hex) : Self.deepened(hex))
    }

    /// The heatmap's five steps, an empty day to the busiest: the ink at .06,
    /// .2, .4, .7 and 1, as the artboard draws them; white at the same steps
    /// in dark, a touch firmer at the bottom so an empty day still shows.
    func heat(_ level: Int) -> Color {
        let steps: [Double] = isDark ? [0.08, 0.24, 0.44, 0.72, 1] : [0.06, 0.2, 0.4, 0.7, 1]
        let alpha = steps[min(4, max(0, level))]
        switch mode {
        case .light: return Self.rgb(0x111214, alpha)
        case .dark: return Self.rgb(0xF4F4F6, alpha)
        case .vibrant: return Self.rgb(0xFFFFFF, max(0.14, alpha))
        }
    }

    // MARK: - Type

    /// Times, counts and timers: SF with tabular digits, so a changing figure
    /// keeps its width without a monospaced face.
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

    /// The hue at the lightness the artboard sets its words on a light wash:
    /// #F07A3A → #8A3D12, #1FA38A → #0E5E4F.
    /// A grey calendar stays a grey: its hue means nothing, and lifting its
    /// saturation would turn it red.
    static func deepened(_ hex: UInt32) -> UInt32 {
        let (hue, saturation, lightness) = hsl(hex)
        let colourful = saturation >= neutralSaturation
        return fromHSL(hue, colourful ? max(0.72, saturation * 0.95) : saturation, min(0.31, lightness * 0.56))
    }

    /// Below this, a calendar colour reads as grey.
    static let neutralSaturation = 0.2

    /// The hue lifted for a dark surface, light enough for small words.
    static func lifted(_ hex: UInt32) -> UInt32 {
        let (hue, saturation, lightness) = hsl(hex)
        return fromHSL(hue, min(0.85, saturation), max(0.72, lightness))
    }

    static func hsl(_ hex: UInt32) -> (Double, Double, Double) {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        let high = max(r, g, b), low = min(r, g, b)
        let lightness = (high + low) / 2
        guard high > low else { return (0, 0, lightness) }
        let delta = high - low
        let saturation = lightness > 0.5 ? delta / (2 - high - low) : delta / (high + low)
        var hue: Double
        switch high {
        case r: hue = (g - b) / delta + (g < b ? 6 : 0)
        case g: hue = (b - r) / delta + 2
        default: hue = (r - g) / delta + 4
        }
        hue /= 6
        return (hue, saturation, lightness)
    }

    static func fromHSL(_ hue: Double, _ saturation: Double, _ lightness: Double) -> UInt32 {
        func channel(_ t: Double, _ p: Double, _ q: Double) -> Double {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        let q = lightness < 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
        let p = 2 * lightness - q
        let parts = [channel(hue + 1 / 3, p, q), channel(hue, p, q), channel(hue - 1 / 3, p, q)]
        return parts.reduce(UInt32(0)) { ($0 << 8) | UInt32((min(1, max(0, $1)) * 255).rounded()) }
    }
}

extension EnvironmentValues {
    /// Set by `WidgetCanvas`, so shared parts pick up the widget's style
    /// without every call site passing it along.
    @Entry var widgetStyle: WidgetStyle = .light
}

// MARK: - The ring

/// The day's and a list's ring as the artboard draws it: at 44 a ring of
/// r 19 and stroke 3 round a pie of r 15; at 36, r 15 round 11; at 18, r 7,
/// stroke 2, round 4. The stroke's centre sits a stroke in from the edge,
/// and the pie stops a stroke and a point inside that centre, the rule every
/// ring on the canvas follows, the app icon's (`AppIcon`) and the Live
/// Activity's 2.6-point one included.
nonisolated struct RingGeometry: Equatable, Sendable {
    let stroke: CGFloat
    /// The ring's centre line.
    let radius: CGFloat
    /// The pie's diameter.
    let pie: CGFloat

    init(size: CGFloat, lineWidth: CGFloat? = nil) {
        stroke = lineWidth ?? (size >= 30 ? 3 : 2)
        radius = size / 2 - stroke
        pie = max(0, 2 * (radius - stroke - 1))
    }
}

// MARK: - Dynamic Type

/// The artboard sets widget type in fixed sizes at the default text size;
/// these scale them with the reader's, as body text scales (17 at Large).
/// Widgets clamp the size where their layout is tight
/// (`WidgetType.largest`), so the artboard holds at the default and words
/// grow up to that.
nonisolated enum WidgetType {
    /// The largest size a widget's layout holds.
    static let largest = DynamicTypeSize.xLarge

    /// How much bigger body text is at `size` than at Large.
    static func scale(_ size: DynamicTypeSize) -> CGFloat {
        let body: CGFloat = switch size {
        case .xSmall: 14
        case .small: 15
        case .medium: 16
        case .large: 17
        case .xLarge: 19
        case .xxLarge: 21
        case .xxxLarge: 23
        case .accessibility1: 28
        case .accessibility2: 33
        case .accessibility3: 40
        case .accessibility4: 47
        case .accessibility5: 53
        @unknown default: 17
        }
        return body / 17
    }

    /// SF at the artboard's `size` scaled for `typeSize`; `digits` sets
    /// tabular figures.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular, digits: Bool = false,
                     typeSize: DynamicTypeSize) -> Font {
        let font = Font.system(size: (size * scale(typeSize)).rounded(), weight: weight)
        return digits ? font.monospacedDigit() : font
    }
}

extension View {
    /// The artboard's `size` and `weight`, scaled with the text size.
    func widgetFont(_ size: CGFloat, _ weight: Font.Weight = .regular, digits: Bool = false) -> some View {
        modifier(WidgetFontModifier(size: size, weight: weight, digits: digits))
    }
}

private struct WidgetFontModifier: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let digits: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.font(WidgetType.font(size, weight, digits: digits, typeSize: typeSize))
    }
}
