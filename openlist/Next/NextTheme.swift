//
//  NextTheme.swift
//  openlist
//

import AppKit
import CoreText
import SwiftUI

/// Native Mac surfaces and controls. The dark canvas is the default.
enum NX {
    static let paper = dynamic(light: 0xFFFFFF, dark: 0x08090A)
    static let card = dynamic(light: 0xF5F5F7, dark: 0x0F1011)
    static let sidebar = card
    static let inspector = card
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x191A1C)
    static let border = dynamic(light: 0xDADBE0, dark: 0x23252A, increasedLight: 0x72767F, increasedDark: 0x777B83)
    static let ink = Color(nsColor: NXEditor.ink)
    static let inverse = dynamic(light: 0x17181B, dark: 0x202126)
    static let primaryButton = ink
    static let primaryButtonHover = dynamic(light: 0x303136, dark: 0xD5D6D9)
    static let onPrimary = paper

    /// Cache each opacity so repeated renders reuse the same dynamic color.
    static func ink(_ opacity: Double) -> Color {
        if let shade = inkShades[opacity] { return shade }
        let shade = Color(nsColor: NXEditor.inkColor(CGFloat(opacity)))
        inkShades[opacity] = shade
        return shade
    }

    private static var inkShades: [Double: Color] = [:]

    static let matchWash = dynamic(light: 0xDDE0F5, dark: 0x333756, increasedLight: 0xC6CAE8, increasedDark: 0x424966)
    static let track = dynamic(light: 0xE5E5EA, dark: 0x2B2D32)
    static let tile = dynamic(light: 0xE5E5EA, dark: 0x23252A)
    static let hoverFill = ink(0.05)
    static let selectedFill = ink(0.075)
    static let chosenFill = ink(0.12)
    static let highlightFill = ink(0.065)
    static let selectedRing = ink(0.35)
    static let dropRing = ink(0.5)
    static let controlTint = dynamic(light: 0x17181B, dark: 0x82858D, increasedLight: 0x000000, increasedDark: 0x727680)

    static let textSecondary = Color(nsColor: NXEditor.secondaryInk)
    static let textTertiary = dynamic(light: 0x53565E, dark: 0x989BA2, increasedLight: 0x34363A, increasedDark: 0xCDCFD4)
    static let textQuaternary = Color(nsColor: NXEditor.placeholderInk)
    static let openRing = dynamic(light: 0x747881, dark: 0x747881, increasedLight: 0x53565D, increasedDark: 0xA6A9B0)

    // The check, overdue glyph, and status text carry the meaning in monochrome.
    static let green = dynamic(light: 0x60636C, dark: 0xA2A5AD, increasedLight: 0x41444A, increasedDark: 0xCDD0D6)
    static let greenText = textSecondary
    static let red = ink
    static let redText = ink
    static let amber = dynamic(light: 0x62666D, dark: 0x83878F, increasedLight: 0x43464C, increasedDark: 0xBABDC5)
    static let amberText = textSecondary
    static let inbox = ListAccent.inboxColor

    // MARK: Type

    /// Looked up once, after `registerFonts()` has run at launch.
    private static let hasSerif = NSFont(name: "InstrumentSerif-Regular", size: 12) != nil

    static func serif(_ size: CGFloat) -> Font {
        hasSerif ? .custom("InstrumentSerif-Regular", size: size) : .system(size: size, design: .serif)
    }

    /// Half the difference between the design's CSS line box (`size × lineHeight`)
    /// and the serif's line as SwiftUI lays it out (`serifLineHeight`).
    /// Negative: the design packs Instrument Serif tighter than its metrics.
    static func serifLeading(_ size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        guard let line = serifLineHeight(size) else { return 0 }
        return (size * lineHeight - line) / 2
    }

    /// Dashboard figures use the same sans as the headings, with tabular digits.
    static func figure(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }

    /// Times, timers, hour labels and counters: SF at `size` with tabular
    /// digits, so a ticking figure keeps its width without a third,
    /// monospaced face (the owner's call, round 5; the phone's
    /// `.monospacedDigit()`).
    static func digits(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }

    /// The monospaced face, for what is set in it on purpose: keyboard
    /// keycaps and shortcuts, and code. Times take `digits`.
    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// Registers the bundled display face once per process.
    static func registerFonts() {
        guard let url = Bundle.main.url(forResource: "InstrumentSerif-Regular", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    // MARK: Motion

    static func ease(_ ms: Double) -> Animation {
        .timingCurve(0.25, 0.46, 0.45, 0.94, duration: ms / 1000)
    }

    static let shadowWarm = Color.black

    /// What dims the window under the palette, search and capture: the
    /// ink's wash in light mode, a deeper black in dark mode, where an ink
    /// wash over charcoal wouldn't show.
    static let scrim = Color(nsColor: NSColor(name: nil) { appearance in
        let match = NXContrast.match(appearance)
        return match.isDark ? NSColor.black.withAlphaComponent(match.isIncreased ? 0.6 : 0.5)
            : NSColor(hex: 0x17161A).withAlphaComponent(match.isIncreased ? 0.28 : 0.18)
    })
    /// An overlay card's drop shadow, deeper in dark mode to lift it off the dimmed window.
    static let overlayShadow = Color(nsColor: NSColor(name: nil) { appearance in
        NXContrast.match(appearance).isDark ? NSColor.black.withAlphaComponent(0.6) : NSColor(hex: 0x17161A).withAlphaComponent(0.3)
    })
    static let overlayEdge = border

    static func dynamic(light: UInt32, dark: UInt32, increasedLight: UInt32? = nil, increasedDark: UInt32? = nil) -> Color {
        let increasedLight = increasedLight ?? light, increasedDark = increasedDark ?? dark
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = NXContrast.match(appearance)
            return NSColor(hex: match.isDark ? (match.isIncreased ? increasedDark : dark)
                                             : (match.isIncreased ? increasedLight : light))
        })
    }
}

// MARK: - Type scale

/// The Mac's one type scale, on macOS's own text-style sizes. Each kind of
/// text takes one step wherever it appears, so a count, a chip or a section
/// label is the same size on every screen, and hierarchy comes from the clear
/// steps between them. Nothing that's read goes below `micro`.
///
/// Two families stand apart: the list document's text, and the rows that line
/// up with it, keep the editor's sizes (`NXEditor`), and serif titles keep
/// `NX.serif`'s display sizes. Tools/TypeScaleChecks keeps literal sizes out
/// of the views.
enum NXType {
    /// Badges, key caps, calendar times and tiny counters: the floor for any text.
    static let micro: CGFloat = 10
    /// Metadata: times, counts, a row's chips, crumbs, field and section labels.
    static let caption: CGFloat = 11
    /// Secondary text, hints, pills, small buttons and menu rows' details.
    static let callout: CGFloat = 12
    /// Rows, menu items, controls, fields, group titles and reading text, as
    /// macOS's body. A popover's heading is this, semibold.
    static let body: CGFloat = 13
    /// Card titles, and the capture, search and command fields.
    static let headline: CGFloat = 18
    /// A calendar day's number and other larger single words.
    static let title: CGFloat = 17
    /// The sans panel titles, and the triage card's task with serif titles off.
    static let largeTitle: CGFloat = 22
    /// The sans screen title, where serif titles are off and the serif's 34
    /// would be.
    static let display: CGFloat = 28
    static let screenTitle: CGFloat = 48
    /// A running session's clock, in SF Mono.
    static let timer: CGFloat = 28
    /// A dashboard's hero figure, in SF Rounded as the phone's are: Today's
    /// done count, Work's recorded minutes, Activity's count.
    static let hero: CGFloat = 34
}

/// SF Symbol sizes drawn to fixed geometry, off the type scale: icons aren't
/// text, and each of these fills a shape of its own. Symbols beside words
/// take the words' step on `NXType` instead.
enum NXGlyph {
    /// The tick in a calendar block's 12pt done circle.
    static let tick: CGFloat = 7
    /// The chevron in a pop-up pill or beside a section label.
    static let disclosure: CGFloat = 8.5
    /// The checkmark in a filled 16pt circle.
    static let check: CGFloat = 9
    /// The symbol in a screen header's 44pt tile.
    static let tile: CGFloat = 19
    /// An empty or failed state's large symbol.
    static let hero: CGFloat = 34
}

// MARK: - Hairlines

/// A rule one device pixel thick: half a point on a Retina display and a
/// whole point on a 1x one, where a half-point line falls between pixels and
/// fades to nothing, as the calendar's hour lines and the toolbar's foot did.
struct NXHairline: View {
    let color: Color
    var axis: Axis = .horizontal
    @Environment(\.displayScale) private var displayScale

    init(_ color: Color, axis: Axis = .horizontal) {
        self.color = color
        self.axis = axis
    }

    var body: some View {
        let thickness = 1 / displayScale
        Rectangle().fill(color)
            .frame(width: axis == .vertical ? thickness : nil, height: axis == .horizontal ? thickness : nil)
    }
}

/// A shape's border one device pixel thick, as `NXHairline` draws a rule.
struct NXHairlineBorder<S: InsettableShape>: View {
    let shape: S
    let color: Color
    @Environment(\.displayScale) private var displayScale

    init(_ shape: S, _ color: Color) {
        self.shape = shape
        self.color = color
    }

    var body: some View {
        shape.strokeBorder(color, lineWidth: 1 / displayScale)
    }
}

/// Per-window style resolved from settings and the system reduce-motion flag.
struct NextStyle: Equatable {
    var accentChoice: NextAccent = .lavender
    var motion: Double = 0.6
    var lively = false
    var slides = true
    var dwell: Double = 5
    var compact = false
    var serifTitles = false

    var rowVerticalPadding: CGFloat { compact ? 3 : 5 }
    var accent: Color { accentChoice.color }
    /// Labels use a lighter lavender on dark surfaces for small-text contrast.
    var accentText: Color { accentChoice == .lavender ? Color(nsColor: NXEditor.accentLavenderText) : accent }
    var accentMark: Color { accent }
    var onAccent: Color { accentChoice == .neutral ? NX.onPrimary : .white }
    /// A filled accent button under the pointer. The ink lifts a step toward
    /// the paper; a hue takes 0x12 off each sRGB channel, as the design's
    /// Planned now Start goes from #7C4DF0 to #6A3BDE.
    var accentHover: Color {
        guard accentChoice != .neutral, let rgb = NSColor(accent).usingColorSpace(.sRGB) else { return NX.primaryButtonHover }
        let shade = { (value: CGFloat) in max(0, value - 0x12 / 255) }
        return Color(.sRGB, red: shade(rgb.redComponent), green: shade(rgb.greenComponent),
                     blue: shade(rgb.blueComponent), opacity: rgb.alphaComponent)
    }
    var selectedFill: Color { accentChoice == .lavender ? accent.opacity(0.14) : NX.selectedFill }
    var placeSelection: Color { selectedFill }
    var chosenFill: Color { accentChoice == .lavender ? accent.opacity(0.18) : NX.chosenFill }
    var chosenText: Color { NX.ink }
    var controlTint: Color { accentChoice == .neutral ? NX.controlTint : accent }
    var switchTint: Color { controlTint }
    var focusRing: Color { accent }
    func ms(_ base: Double) -> Double { (base * motion).rounded() }
    func ease(_ base: Double) -> Animation { NX.ease(ms(base)) }
    /// `transition`, or a fade where the style doesn't slide.
    func slide(_ transition: AnyTransition) -> AnyTransition { slides ? transition : .opacity }
}

private struct NextStyleKey: EnvironmentKey {
    static let defaultValue = NextStyle()
}

extension EnvironmentValues {
    var nextStyle: NextStyle {
        get { self[NextStyleKey.self] }
        set { self[NextStyleKey.self] = newValue }
    }
}

extension NextAccent {
    /// The accent as one of the editor's shared colours. It stays the same
    /// instance across renders, so as a `BlockTextView.accentColor` it's set
    /// on the text view only when it changes, where `NSColor(style.accent)`
    /// would be a new colour on every update.
    var editorColor: NSColor {
        switch self {
        case .lavender: NXEditor.accentLavenderText
        case .honey, .neutral: NXEditor.ink
        case .violet: NXEditor.accentViolet
        case .blue: NXEditor.accentBlue
        case .green: NXEditor.accentGreen
        case .orange: NXEditor.accentOrange
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

// MARK: - Places

/// A place's glyph and wash, the iPad sidebar's (`PhoneTab.identity`,
/// OpenlistiOS/Design/OLIdentity.swift): since the palette went to ink, one
/// neutral for every place, as no place's colour means anything a list's,
/// red or green doesn't. Its glyph wears `text`, the secondary ink (7:1 on
/// the sidebar, as Finder's sidebar draws its glyphs in grey), and its
/// page's tile and its capture chips sit in `wash`, a quiet well. Its row on
/// show sits in the selection every place shares (`NextStyle.placeSelection`).
/// The names stay from the honey palette's collection.
struct NXPlaceColor {
    let text: Color
    let wash: Color

    private static let neutral = NXPlaceColor(
        text: NX.textSecondary,
        wash: NX.tile)

    /// Inbox.
    static let copper = neutral
    /// Work.
    static let amber = neutral
    /// Today and Activity.
    static let gold = neutral
    /// Calendar.
    static let straw = neutral
    /// Lists and Tasks.
    static let olive = neutral

    @MainActor
    static func of(_ route: AppRoute) -> NXPlaceColor? {
        switch route {
        case .today, .activity: gold
        case .inbox: copper
        case .lists, .tasks: olive
        case .work: amber
        case .calendar: straw
        default: nil
        }
    }
}

// MARK: - A person's colour

/// Preserve each user-selected list hue while keeping its text legible.
@MainActor
enum NXListTone {
    private static var cache: [UInt32: Color] = [:]

    static func text(_ hex: UInt32) -> Color {
        if let known = cache[hex] { return known }
        // The Inbox is ink in either appearance (`ListAccent.inboxColor`).
        if hex == ListAccent.inboxHex {
            let ink = NX.dynamic(light: ListAccent.inboxHex, dark: ListAccent.inboxDarkHex,
                                 increasedLight: ListAccent.inboxHex, increasedDark: ListAccent.inboxDarkHex)
            cache[hex] = ink
            return ink
        }
        let light: [UInt32] = [0xFFFFFF, 0xF5F5F7]
        let dark: [UInt32] = [0x08090A, 0x0F1011, 0x191A1C]
        let tone = NX.dynamic(light: readable(hex, darker: true, on: light, ratio: 4.5),
                              dark: readable(hex, darker: false, on: dark, ratio: 4.5),
                              increasedLight: readable(hex, darker: true, on: light, ratio: 7),
                              increasedDark: readable(hex, darker: false, on: dark, ratio: 7))
        cache[hex] = tone
        return tone
    }

    /// WCAG 2 relative luminance.
    nonisolated static func luminance(_ hex: UInt32) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (r, g, b) = channels(hex)
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG 2 contrast ratio, 1…21.
    nonisolated static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// `hex`, its HSL lightness moved in 0.5% steps until it reads at `ratio`
    /// on every one of `backgrounds`, as the phone's tokens were derived.
    nonisolated static func readable(_ hex: UInt32, darker: Bool, on backgrounds: [UInt32], ratio: Double) -> UInt32 {
        let (h, s, start) = hsl(hex)
        var l = start, current = hex
        while !backgrounds.allSatisfy({ contrast(current, $0) >= ratio }) {
            l += darker ? -0.005 : 0.005
            if l <= 0 || l >= 1 { return fromHSL(h, s, min(1, max(0, l))) }
            current = fromHSL(h, s, l)
        }
        return current
    }

    private nonisolated static func channels(_ hex: UInt32) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    private nonisolated static func hsl(_ hex: UInt32) -> (Double, Double, Double) {
        let (r, g, b) = channels(hex)
        let high = max(r, g, b), low = min(r, g, b), lightness = (high + low) / 2
        guard high != low else { return (0, 0, lightness) }
        let range = high - low
        let saturation = lightness <= 0.5 ? range / (high + low) : range / (2 - high - low)
        let rc = (high - r) / range, gc = (high - g) / range, bc = (high - b) / range
        let hue = (r == high ? bc - gc : g == high ? 2 + rc - bc : 4 + gc - rc) / 6
        return (hue - floor(hue), saturation, lightness)
    }

    private nonisolated static func fromHSL(_ hue: Double, _ saturation: Double, _ lightness: Double) -> UInt32 {
        func byte(_ value: Double) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        guard saturation > 0 else { return byte(lightness) << 16 | byte(lightness) << 8 | byte(lightness) }
        let m2 = lightness <= 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
        let m1 = 2 * lightness - m2
        func value(_ h: Double) -> Double {
            let h = h - floor(h)
            if h < 1 / 6 { return m1 + (m2 - m1) * h * 6 }
            if h < 0.5 { return m2 }
            if h < 2 / 3 { return m1 + (m2 - m1) * (2 / 3 - h) * 6 }
            return m1
        }
        return byte(value(hue + 1 / 3)) << 16 | byte(value(hue)) << 8 | byte(value(hue - 1 / 3))
    }
}

extension TaskList {
    /// The list's colour as 0xRRGGBB: the Inbox's blue, or its accent's.
    @MainActor var nxHex: UInt32 { isSystemInbox ? ListAccent.inboxHex : accent.hex }
}
