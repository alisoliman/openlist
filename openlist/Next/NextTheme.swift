//
//  NextTheme.swift
//  openlist
//

import AppKit
import CoreText
import SwiftUI

/// Native Mac surfaces and controls: the Openlist 2030 canvas. A warm grey
/// ground with two faint white lights, white cards on it, ink as the one
/// accent, wells and hairlines as strengths of the ink, glass only on what
/// floats, and red only for deadlines and what destroys (PLAN.md, Tokens).
/// Every colour has an Increase Contrast value.
enum NX {
    /// The window's ground, under everything: #EEECE9, black in dark mode.
    static let ground = dynamic(light: 0xEEECE9, dark: 0x000000, increasedLight: 0xE8E6E3, increasedDark: 0x000000)
    /// The pages sit straight on the ground.
    static let paper = ground
    /// A card on the ground, and a sheet's or popover's background.
    static let card = dynamic(light: 0xFFFFFF, dark: 0x0E0F12, increasedLight: 0xFFFFFF, increasedDark: 0x16171B)
    /// The inset sidebar card, white at 55% over the ground's lights; white at
    /// 5% on dark's black (MacTodayDark).
    static let sidebar = dynamicAlpha(light: (0xFFFFFF, 0.55), dark: (0xFFFFFF, 0.05),
                                      increasedLight: (0xFFFFFF, 0.8), increasedDark: (0xFFFFFF, 0.1))
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x1A1B1F, increasedLight: 0xFFFFFF, increasedDark: 0x222328)
    /// Hairlines: the ink at 7%, as the rows' rules.
    static let border = ink(0.07)
    static let ink = Color(nsColor: NXEditor.ink)
    /// The toast and the G hint: the ink's pill, a raised grey in dark mode.
    static let inverse = dynamic(light: 0x111214, dark: 0x2A2B30, increasedLight: 0x000000, increasedDark: 0x3A3B41)
    static let primaryButton = ink
    static let primaryButtonHover = dynamic(light: 0x2A2B30, dark: 0xD9DADF, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
    /// Words and glyphs on the ink: white, or the ink's black on dark mode's light ink.
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x111214, increasedLight: 0xFFFFFF, increasedDark: 0x000000)

    /// Cache each opacity so repeated renders reuse the same dynamic color.
    static func ink(_ opacity: Double) -> Color {
        if let shade = inkShades[opacity] { return shade }
        let shade = Color(nsColor: NXEditor.inkColor(CGFloat(opacity)))
        inkShades[opacity] = shade
        return shade
    }

    private static var inkShades: [Double: Color] = [:]

    static let matchWash = dynamic(light: 0xDEDCD8, dark: 0x2E2F34, increasedLight: 0xC9C7C3, increasedDark: 0x45464C)
    static let track = ink(0.1)
    /// A well: chips, fields and quiet buttons.
    static let tile = ink(0.05)
    static let well = ink(0.05)
    static let hoverFill = ink(0.05)
    static let selectedFill = ink(0.075)
    /// A selected row's well (MacDragSelect): grey whatever the accent, a
    /// step past the pointer's hover well so the two never read as one.
    static let selectedRow = dynamicAlpha(light: (0x111214, 0.10), dark: (0xFFFFFF, 0.12),
                                          increasedLight: (0x111214, 0.18), increasedDark: (0xFFFFFF, 0.22))
    /// A chosen place in the sidebar, and a pressed well.
    static let chosenFill = ink(0.12)
    static let highlightFill = ink(0.065)
    static let selectedRing = ink(0.35)
    static let dropRing = ink(0.5)
    static let controlTint = dynamic(light: 0x111214, dark: 0xF4F4F6, increasedLight: 0x000000, increasedDark: 0xFFFFFF)

    /// Secondary words: #63656B, #A1A3AA in dark mode.
    static let textSecondary = dynamic(light: 0x63656B, dark: 0xA1A3AA, increasedLight: 0x3A3C42, increasedDark: 0xD2D4DA)
    /// Tertiary words and the open checkbox's ring: #9A9CA2, #6B6E76 in dark mode.
    static let textTertiary = dynamic(light: 0x9A9CA2, dark: 0x6B6E76, increasedLight: 0x5E6066, increasedDark: 0xA9ABB2)
    static let textQuaternary = Color(nsColor: NXEditor.placeholderInk)
    /// Strong secondary words, #3A3C42.
    static let textStrong = dynamic(light: 0x3A3C42, dark: 0xD6D7DB, increasedLight: 0x1E1F23, increasedDark: 0xEDEEF1)
    /// Icons in bars and on quiet buttons, #4A4C52; #C9CBD1 in dark mode (MacTodayDark).
    static let icon = dynamic(light: 0x4A4C52, dark: 0xC9CBD1, increasedLight: 0x2A2C31, increasedDark: 0xE4E5E9)
    static let openRing = dynamic(light: 0x9A9CA2, dark: 0x6B6E76, increasedLight: 0x5E6066, increasedDark: 0xA9ABB2)
    /// A day's busy dots in the date panel.
    static let busyDot = dynamic(light: 0xB4B6BB, dark: 0x55585F, increasedLight: 0x7D7F85, increasedDark: 0x8C8F96)

    /// Deadlines and what destroys: the only red. #C2362F, #FF8A80 in dark mode.
    static let deadline = dynamic(light: 0xC2362F, dark: 0xFF8A80, increasedLight: 0x9E2620, increasedDark: 0xFFB3AC)
    static let deadlineWash = dynamicAlpha(light: (0xC2362F, 0.08), dark: (0xFF8A80, 0.12),
                                           increasedLight: (0xC2362F, 0.16), increasedDark: (0xFF8A80, 0.2))
    /// iCloud's cloud once synced.
    static let synced = dynamic(light: 0x1F8F6A, dark: 0x4CC79D, increasedLight: 0x146B4E, increasedDark: 0x7EDDBB)

    // Glass, only on what floats: toolbars, panels, toasts.
    static let glassFill = dynamicAlpha(light: (0xFFFFFF, 0.66), dark: (0x1C1C1E, 0.92),
                                        increasedLight: (0xFFFFFF, 0.92), increasedDark: (0x1C1C1E, 0.98))
    static let glassRim = dynamicAlpha(light: (0xFFFFFF, 0.8), dark: (0xFFFFFF, 0.06),
                                       increasedLight: (0x111214, 0.25), increasedDark: (0xFFFFFF, 0.3))
    /// The date panel's near-opaque white; PLAN.md's panel, #0E0F12, in dark mode.
    static let panel = dynamicAlpha(light: (0xFFFFFF, 0.94), dark: (0x0E0F12, 0.97),
                                    increasedLight: (0xFFFFFF, 1), increasedDark: (0x16171B, 1))
    static let panelRim = dynamicAlpha(light: (0xFFFFFF, 0.95), dark: (0xFFFFFF, 0.08),
                                       increasedLight: (0x111214, 0.3), increasedDark: (0xFFFFFF, 0.3))
    /// A row under the pointer: white at 75% over the ground.
    static let rowHover = dynamicAlpha(light: (0xFFFFFF, 0.75), dark: (0xFFFFFF, 0.06),
                                       increasedLight: (0xFFFFFF, 1), increasedDark: (0xFFFFFF, 0.12))
    /// A row whose date panel is open, raised white.
    static let rowRaised = dynamic(light: 0xFFFFFF, dark: 0x16171A, increasedLight: 0xFFFFFF, increasedDark: 0x1E1F23)
    /// The raised shadow's soft part, `rgba(30,30,60,.07–.2)`.
    static let raisedShadow = dynamicAlpha(light: (0x1E1E3C, 0.12), dark: (0x000000, 0.6))
    static let edgeShadow = dynamicAlpha(light: (0x111214, 0.05), dark: (0x000000, 0.4))

    // The check, overdue glyph, and status text carry the meaning in monochrome.
    static let green = dynamic(light: 0x63656B, dark: 0xA1A3AA, increasedLight: 0x3A3C42, increasedDark: 0xD2D4DA)
    static let greenText = textSecondary
    static let red = ink
    static let redText = ink
    static let amber = dynamic(light: 0x63656B, dark: 0x8A8D94, increasedLight: 0x3A3C42, increasedDark: 0xBABDC5)
    static let amberText = textSecondary
    /// The Inbox draws in the ink, on a faint well: it has no colour of its
    /// own (`ListAccent.inboxColor`, the adaptive ink pair).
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

    /// A change over about `ms`: a spring without bounce, as the 2030
    /// motion's springs, not curves (PLAN.md, "Motion and micro-interactions").
    static func ease(_ ms: Double) -> Animation {
        .smooth(duration: ms / 1000)
    }

    static let shadowWarm = Color.black

    /// What dims the window under the palette, search and capture: the
    /// ink's wash in light mode, a deeper black in dark mode, where an ink
    /// wash over charcoal wouldn't show.
    static let scrim = Color(nsColor: NSColor(name: nil) { appearance in
        let match = NXContrast.match(appearance)
        return match.isDark ? NSColor.black.withAlphaComponent(match.isIncreased ? 0.6 : 0.5)
            : NSColor(hex: 0x111214).withAlphaComponent(match.isIncreased ? 0.3 : 0.2)
    })
    /// An overlay card's drop shadow, deeper in dark mode to lift it off the dimmed window.
    static let overlayShadow = Color(nsColor: NSColor(name: nil) { appearance in
        NXContrast.match(appearance).isDark ? NSColor.black.withAlphaComponent(0.6) : NSColor(hex: 0x1E1E3C).withAlphaComponent(0.2)
    })
    static let overlayEdge = border

    /// A colour at an alpha of its own in each appearance, for the washes,
    /// glass and the sidebar card that let the ground's lights through.
    static func dynamicAlpha(light: (UInt32, CGFloat), dark: (UInt32, CGFloat), increasedLight: (UInt32, CGFloat)? = nil,
                             increasedDark: (UInt32, CGFloat)? = nil) -> Color {
        let increasedLight = increasedLight ?? light, increasedDark = increasedDark ?? dark
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = NXContrast.match(appearance)
            let (hex, alpha) = match.isDark ? (match.isIncreased ? increasedDark : dark)
                                            : (match.isIncreased ? increasedLight : light)
            return NSColor(hex: hex).withAlphaComponent(alpha)
        })
    }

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
    /// Secondary text, hints, pills, small buttons and menu rows' details,
    /// and the 2030 section labels (600).
    static let callout: CGFloat = 12
    /// Rows, menu items, controls, fields, group titles and reading text, as
    /// macOS's body. A popover's heading is this, semibold.
    static let body: CGFloat = 13
    /// The 2030 pill, chip and event-line text, and the date panel's field.
    static let subhead: CGFloat = 14
    /// A 2030 Today row's title.
    static let row: CGFloat = 15
    /// A list's summary and the Inbox's "Everything's filed".
    static let lead: CGFloat = 16
    /// The 2030 ⌘K and Quick capture fields.
    static let field: CGFloat = 20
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
    /// The 2030 page title, 700 with −0.025em.
    static let pageTitle: CGFloat = 40
    /// The 2030 Calendar's day numbers, and Activity's day card count.
    static let dayNumber: CGFloat = 20
    /// The 2030 Focus page's title, 600 with −0.02em.
    static let focusTitle: CGFloat = 30
    /// The 2030 Focus ring's timer, light, tabular.
    static let focusTimer: CGFloat = 92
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
    /// A 2030 bar or sidebar button's symbol, the design's 17px icons.
    static let bar: CGFloat = 15
    /// A 2030 row's or sidebar row's symbol, the design's 16px icons.
    static let row: CGFloat = 14
    /// The design's 13–14px icons in a chip, a field or a pill.
    static let chip: CGFloat = 12
    /// The ✦ of a suggestion, before its words.
    static let sparkle: CGFloat = 11
    /// A symbol in a 38pt well: the Inbox's tray, ⌘K's magnifier.
    static let well: CGFloat = 17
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
/// The ink is the one accent (Openlist 2030): every accent role draws in it,
/// whatever an older build saved as the accent.
struct NextStyle: Equatable {
    var accentChoice: NextAccent = .neutral
    var motion: Double = 0.6
    var slides = true
    var dwell: Double = 5
    var compact = false
    var serifTitles = false

    var rowVerticalPadding: CGFloat { compact ? 3 : 5 }
    var accent: Color { NX.ink }
    var accentText: Color { NX.ink }
    var accentMark: Color { NX.ink }
    var onAccent: Color { NX.onPrimary }
    /// A filled ink button under the pointer, a step toward the ground.
    var accentHover: Color { NX.primaryButtonHover }
    var selectedFill: Color { NX.selectedFill }
    var placeSelection: Color { NX.chosenFill }
    var chosenFill: Color { NX.chosenFill }
    var chosenText: Color { NX.ink }
    var controlTint: Color { NX.controlTint }
    var switchTint: Color { controlTint }
    var focusRing: Color { NX.ink }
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
    /// The editor's caret and links: the ink, the one accent (Openlist 2030),
    /// whatever an older build saved. The same instance across renders, so as
    /// a `BlockTextView.accentColor` it's set on the text view only when it
    /// changes.
    var editorColor: NSColor { NXEditor.ink }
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
        let light: [UInt32] = [0xFFFFFF, 0xEEECE9]
        let dark: [UInt32] = [0x000000, 0x0E0F12, 0x1A1B1F]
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
    /// The list's colour as 0xRRGGBB: the ink for the Inbox, which has no
    /// colour of its own, or its accent's.
    @MainActor var nxHex: UInt32 { isSystemInbox ? ListAccent.inboxHex : accent.hex }
}
