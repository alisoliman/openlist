//
//  NextTheme.swift
//  openlist
//

import AppKit
import CoreText
import SwiftUI

/// Tokens for the Openlist Next interface, on the iPhone's and iPad's
/// numbers (`OL`, SharediOS/OLTokens.swift): ink on neutral grounds, white
/// and Apple's system greys in light mode, a neutral near-black in dark, one
/// ink used at several strengths, and the ink itself as the default accent
/// (Neutral). Colour is kept for what it means: a list's own colour, red for
/// late and green for done. The Mac keeps its own density and native
/// controls; only the values are shared, copied here rather than imported, as
/// the Mac target builds no iOS code.
///
/// Every colour that carries words, symbols or edges has an Increase
/// Contrast value too, as the HIG asks of custom colours (Color › Best
/// practices: "an increased contrast option for each variant that provides a
/// significantly higher amount of visual differentiation"): the ink goes to
/// pure black or white, its weaker strengths and hairlines grow stronger
/// (`NXContrast.increasedAlpha`), and the semantic hues darken or lighten to
/// 7:1 for words.
enum NX {
    // MARK: Surfaces

    /// The page: white and a neutral near-black, #0E0E10, as the Mac's
    /// windows are. (The phone's `OL.ground` is the grouped grey under white
    /// cards from round 5; the Mac keeps a white page under grey cards.)
    static let paper = dynamic(light: 0xFFFFFF, dark: 0x0E0E10)
    /// The sidebar: the iPad sidebar's tone, halfway from `OL.canvas`
    /// (#F2F2F7) to `OL.sunken` (#E5E5EA), a step apart from the page, as a
    /// Mac's sidebar is; `OL.surface`, #2C2C2E, in dark.
    static let sidebar = dynamic(light: 0xEBEBF0, dark: 0x2C2C2E)
    /// The inspector: `OL.canvas` in light, #F2F2F7, and `OL.card` in dark,
    /// #1C1C1E.
    static let inspector = dynamic(light: 0xF2F2F7, dark: 0x1C1C1E)
    /// Raised cards, focused rows, popovers: apple.com's tile grey, #F5F5F7,
    /// on the white page, and `OL.card`, #1C1C1E, in dark.
    static let card = dynamic(light: 0xF5F5F7, dark: 0x1C1C1E)
    /// A segmented control's chosen segment and other controls raised off a
    /// card: `OL.surface`, white and #2C2C2E.
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x2C2C2E)
    /// Ink — every text colour is this at some opacity: `OL.ink`, #1D1D1F
    /// and #F5F5F7, black and white with Increase Contrast.
    static let ink = dynamic(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
    /// The tray and other inverted surfaces: `OL.tray`, #1C1C1E and #3A3A3C.
    static let inverse = dynamic(light: 0x1C1C1E, dark: 0x3A3A3C)
    /// A filled button in the ink, the Neutral accent's: solid ink,
    /// inverted in either appearance, with `onPrimary` words. Primary
    /// actions take `NextStyle.accent`, which is this while the accent is
    /// Neutral, the default.
    static let primaryButton = ink
    /// The ink's fill under the pointer: a step toward the paper.
    static let primaryButtonHover = dynamic(light: 0x3A3A3C, dark: 0xD1D1D6)
    static let onPrimary = paper

    /// The ink at `opacity`, for fills, hairlines and symbols, on the ink's
    /// own neutral base (#1D1D1F, #F5F5F7 in dark mode). Increase Contrast
    /// strengthens it and turns it to pure black or white, so every wash,
    /// rule and glyph darkens with the setting. One colour per strength,
    /// made once: SwiftUI compares a dynamic colour by identity, and a fresh
    /// one each render would redraw whatever wears it.
    static func ink(_ opacity: Double) -> Color {
        if let shade = inkShades[opacity] { return shade }
        let alpha = CGFloat(opacity)
        let shade = Color(nsColor: NSColor(name: nil) { appearance in
            switch NXContrast.match(appearance) {
            case (true, false): NSColor(hex: 0xF5F5F7).withAlphaComponent(alpha)
            case (true, true): NSColor(srgbRed: 1, green: 1, blue: 1, alpha: NXContrast.increasedAlpha(alpha))
            case (false, true): NSColor(srgbRed: 0, green: 0, blue: 0, alpha: NXContrast.increasedAlpha(alpha))
            case (false, false): NSColor(hex: 0x1D1D1F).withAlphaComponent(alpha)
            }
        })
        inkShades[opacity] = shade
        return shade
    }

    private static var inkShades: [Double: Color] = [:]

    // MARK: The ink as the phone draws it

    // The phone's accent tokens, which are the ink since the honey was
    // retired in December 2026 (`OL.accent`, `OL.accentText`, `OL.star`,
    // `OL.accentSoft`, `OL.selection`). The names stay from the Honey accent,
    // which is gone from the picker; a stored Honey moves to Neutral
    // (`AppSettings`), so these are drawn only where a view names them.

    /// `OL.accent`: the ink's fill, under the paper's words.
    static let honey = dynamic(light: 0x1D1D1F, dark: 0xF5F5F7, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
    /// The fill under the pointer: `primaryButtonHover`.
    static let honeyHover = dynamic(light: 0x3A3A3C, dark: 0xD1D1D6)
    /// `OL.accentText`: the ink.
    static let honeyText = honey
    /// `OL.star`: the ink as a ring, bar, dot or symbol.
    static let honeyMark = honey
    /// `OL.accentSoft`: the well, #E5E5EA and #3A3A3C, under the ink's words.
    static let honeySoft = dynamic(light: 0xE5E5EA, dark: 0x3A3A3C)
    /// `OL.selection`: the place on show's wash on the phone, #E8E8ED and
    /// #3A3A3C. The Mac's sidebar draws Neutral's ink wash instead
    /// (`NextStyle.placeSelection`), as this one would vanish into it.
    static let selectionWash = dynamic(light: 0xE8E8ED, dark: 0x3A3A3C)
    /// What a search matched, behind the match's words in the ink: a grey
    /// deep enough to stand off the card and off the selection's wash (1.2:1
    /// and more). The ink reads on it at 11:1 (light) and 7.9:1 (dark);
    /// with Increase Contrast, 12:1 and 8.5:1.
    static let matchWash = dynamic(light: 0xD1D1D6, dark: 0x545456, increasedLight: 0xC7C7CC, increasedDark: 0x48484A)
    /// `honeySoft` under the pointer: a step deeper.
    static let honeySoftHover = dynamic(light: 0xDADADF, dark: 0x444446)

    /// A ring's or bar's empty track: `OL.sunken`.
    static let track = dynamic(light: 0xE5E5EA, dark: 0x3A3A3C)
    /// A list's emoji tile (`NXListTile`), on its card and its page's
    /// header: the phone's `OL.sunken`, a neutral well, never a tint of the
    /// list's colour. It stands off the card and the page in both
    /// appearances: ΔE 5.7 on a card (#F5F5F7) and 9.3 on the paper in
    /// light, 14 on a card (#1C1C1E) and 20 on the paper in dark (the page
    /// tiles' #EBEBF0 sits 3.7 off a light card), and a dark emoji (🐾, 🎬)
    /// keeps more of a grey to show on in dark.
    static let tile = dynamic(light: 0xE5E5EA, dark: 0x3A3A3C)

    // MARK: States

    // Selection, chosen options and on-states take the accent's soft wash
    // (`NextStyle.selectedFill`); these are the ink's, which Neutral and the
    // hues keep, and the pointer's, which every accent shares.

    /// The pointer's wash on rows, menu items and quiet buttons.
    static let hoverFill = ink(0.05)
    /// A selected row or tile while the accent is Neutral.
    static let selectedFill = ink(0.075)
    /// A chip or pill that's on, a step darker than the grey chips at rest,
    /// like capture's destination.
    static let chosenFill = ink(0.12)
    /// Where something just landed, like a fresh row or a search hit, as it
    /// eases out.
    static let highlightFill = ink(0.065)
    /// The quiet ring around a focused row or a chosen tile.
    static let selectedRing = ink(0.14)
    /// Where a drag would land: a list, the inspector, a calendar column.
    static let dropRing = ink(0.35)
    /// Native switches and sliders while the accent is Neutral: the ink in
    /// light mode, systemGray in dark mode, where a white knob on white ink
    /// would disappear (`OL.controlTint`).
    static let controlTint = dynamic(light: 0x1D1D1F, dark: 0x8E8E93, increasedLight: 0x000000, increasedDark: 0x6C6C70)

    // MARK: Text

    // Text below full ink comes in three strengths, each tuned per
    // appearance so it keeps its contrast on paper, cards and the sidebar.
    // Use these for words; `ink(_:)` stays for fills, hairlines and symbols.

    /// Reading text under a title: notes, text lines, descriptions, a
    /// sidebar's unselected names. About 7:1 on paper.
    static let textSecondary = Color(nsColor: NXEditor.secondaryInk)
    /// Metadata: subtitles, crumbs, chip and field labels, times, counts
    /// beside a title, section labels. At least 4.5:1 on paper.
    static let textTertiary = Color(nsColor: NXEditor.inkColor(light: 0.62, dark: 0.56))
    /// Placeholders, hints, key caps' labels and disabled words: legible
    /// but out of the way. About 3:1 on paper.
    static let textQuaternary = Color(nsColor: NXEditor.placeholderInk)

    // MARK: Semantic

    static let green = dynamic(light: 0x2F9E6E, dark: 0x2F9E6E, increasedLight: 0x227954, increasedDark: 0x5FAB8D)
    /// The text variants: the design's chip text hexes in light mode, lighter
    /// in dark mode so they stay legible on their own tinted chip fill. Each
    /// keeps 4.5:1 on paper, the sidebar and cards; the green and amber went
    /// a shade darker in light mode to get there (#23865B and #A87A06 were
    /// 4.4:1 and 3.8:1).
    static let greenText = dynamic(light: 0x217F56, dark: 0x5CC596, increasedLight: 0x185E40, increasedDark: 0x7DD3AB)
    static let red = dynamic(light: 0xD8434B, dark: 0xD8434B, increasedLight: 0xA8323A, increasedDark: 0xF27E84)
    static let redText = dynamic(light: 0xC03A42, dark: 0xF07A80, increasedLight: 0x962D33, increasedDark: 0xF49FA4)
    /// What drew in amber (a paused timer, time past its estimate, a
    /// warning's words): the ink's grey since the palette went to ink, as
    /// amber meant nothing red or green doesn't; the words say what's wrong.
    /// The names stay. `amber` is systemGray as a dot, bar or soft fill;
    /// `amberText` the secondary ink's words.
    static let amber = dynamic(light: 0x8E8E93, dark: 0x8E8E93, increasedLight: 0x6C6C70, increasedDark: 0xAEAEB2)
    static let amberText = textSecondary
    /// The Inbox's own colour, which its glyph wears as a list's does.
    static let inbox = Color(hex: ListAccent.inboxHex)

    /// An open checkbox's ring: the phone's `OL.lineStrong`, 3:1 on the
    /// paper, cards and the sidebar (4.5:1 with Increase Contrast).
    static let openRing = dynamic(light: 0x828288, dark: 0x8E8E93, increasedLight: 0x66666C, increasedDark: 0xA3A3A7)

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

    /// A figure in SF Rounded, as the phone's hero numbers are set.
    static func rounded(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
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

    /// `cubic-bezier(0.2, 0.9, 0.2, 1)` — the house ease-out.
    static func ease(_ ms: Double) -> Animation { .timingCurve(0.2, 0.9, 0.2, 1, duration: ms / 1000) }
    /// `cubic-bezier(0.34, 1.56, 0.64, 1)` — the overshooting spring.
    static func spring(_ ms: Double) -> Animation { .timingCurve(0.34, 1.56, 0.64, 1, duration: ms / 1000) }
    static func standard(_ ms: Double) -> Animation { .timingCurve(0.4, 0, 0.2, 1, duration: ms / 1000) }
    /// CSS's plain `ease`, `cubic-bezier(0.25, 0.1, 0.25, 1)`.
    static func cssEase(_ ms: Double) -> Animation { .timingCurve(0.25, 0.1, 0.25, 1, duration: ms / 1000) }

    // MARK: Shadows

    /// Black: shadows are neutral since the palette went to ink (the name stays).
    static let shadowWarm = Color(red: 0, green: 0, blue: 0)

    // MARK: Helpers

    /// A colour for each appearance, and for each with Increase Contrast on
    /// (the light and dark values unless given).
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
    /// An overlay card's edge: a hairline lighter than the card in dark mode.
    static let overlayEdge = Color(nsColor: NSColor(name: nil) { appearance in
        let match = NXContrast.match(appearance)
        return match.isDark ? NSColor.white.withAlphaComponent(match.isIncreased ? 0.5 : 0.22)
            : NSColor(hex: 0x17161A).withAlphaComponent(match.isIncreased ? 0.5 : 0.18)
    })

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
    static let headline: CGFloat = 15
    /// A calendar day's number and other larger single words.
    static let title: CGFloat = 17
    /// The sans panel titles, and the triage card's task with serif titles off.
    static let largeTitle: CGFloat = 22
    /// The sans screen title, where serif titles are off and the serif's 34
    /// would be.
    static let display: CGFloat = 27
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
    /// The accent the settings choose. It marks the caret and focus,
    /// primary buttons, selection and chosen options, progress, links and
    /// on-states; hover and the chips at rest stay in the ink, and colour
    /// that means something (overdue, done, a list's own) keeps its meaning.
    var accentChoice: NextAccent = .neutral
    /// Multiplies the durations the design paces with ms() (rows, screens,
    /// triage, the inspector): 0.6 restrained, 1 expressive, 1.2 playful, 0.4
    /// reduced. Its fixed timings go through `NX` instead.
    var motion: Double = 1
    /// Whether the checkbox's bounce and ring play, as the design's lively().
    var lively = true
    /// Whether the inspector, notch, bottom bars and overlay cards slide in,
    /// Trash's restored row slides out, chips, the selection check and lifted
    /// cards rise into place, and the tick and switch knob overshoot. Reduce
    /// Motion fades and eases them instead, as its hint promises.
    var slides = true
    var dwell: Double = 5
    var compact = false
    var serifTitles = true

    var rowVerticalPadding: CGFloat { compact ? 3 : 5 }
    /// The accent's fill, under `onAccent` words: the ink while it's
    /// Neutral, the default, as the phone's `OL.accent`, else its hue.
    var accent: Color { accentChoice.color }
    /// The accent as words and figures on any surface: the fill itself,
    /// which already reads as words.
    var accentText: Color { accentChoice == .honey ? NX.honeyText : accent }
    /// The accent as a ring, bar, dot or symbol: the fill itself.
    var accentMark: Color { accentChoice == .honey ? NX.honeyMark : accent }
    /// Words and symbols on a filled accent: the paper on ink, white on a hue.
    var onAccent: Color { accentChoice == .neutral ? NX.onPrimary : .white }
    /// A filled accent button under the pointer. The ink lifts a step toward
    /// the paper; a hue takes 0x12 off each sRGB channel, as the design's
    /// Planned now Start goes from #7C4DF0 to #6A3BDE.
    var accentHover: Color {
        if accentChoice == .honey { return NX.honeyHover }
        guard accentChoice != .neutral, let rgb = NSColor(accent).usingColorSpace(.sRGB) else { return NX.primaryButtonHover }
        let shade = { (value: CGFloat) in max(0, value - 0x12 / 255) }
        return Color(.sRGB, red: shade(rgb.redComponent), green: shade(rgb.greenComponent),
                     blue: shade(rgb.blueComponent), opacity: rgb.alphaComponent)
    }
    /// A selected row or tile, and a chosen option: the ink's grey.
    var selectedFill: Color { accentChoice == .honey ? NX.honeySoft : NX.selectedFill }
    /// The place on show's sidebar row: the ink's grey, one for every place.
    var placeSelection: Color { accentChoice == .honey ? NX.selectionWash : NX.selectedFill }
    /// A chip or pill that's on, like capture's destination.
    var chosenFill: Color { accentChoice == .honey ? NX.honeySoft : NX.chosenFill }
    /// The words on `chosenFill`.
    var chosenText: Color { accentChoice == .honey ? NX.honeyText : NX.ink }
    /// The tint native controls take, a switch's or slider's on-state: the
    /// accent's fill, or a grey that keeps their white knob in sight while
    /// the accent is Neutral.
    var controlTint: Color {
        switch accentChoice {
        case .neutral: NX.controlTint
        case .honey: NX.honey
        default: accent
        }
    }
    /// The inspector's and Settings' own switches' on-track: the accent's
    /// `controlTint`.
    var switchTint: Color { accentChoice == .honey ? NX.honeyMark : controlTint }
    /// A text field's border while it has focus.
    var focusRing: Color { accent.opacity(accentChoice == .neutral ? 0.38 : 0.6) }
    func ms(_ base: Double) -> Double { (base * motion).rounded() }
    func ease(_ base: Double) -> Animation { NX.ease(ms(base)) }
    func spring(_ base: Double) -> Animation { lively ? NX.spring(ms(base)) : NX.ease(ms(base)) }
    func standard(_ base: Double) -> Animation { NX.standard(ms(base)) }
    func cssEase(_ base: Double) -> Animation { NX.cssEase(ms(base)) }
    /// The design's fixed overshooting spring, like its tick's and switch
    /// knob's, whatever the Motion setting. Reduce Motion eases instead.
    func bounce(_ ms: Double) -> Animation { slides ? NX.spring(ms) : NX.ease(ms) }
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
        wash: NX.dynamic(light: 0xEBEBF0, dark: 0x2C2C2E, increasedLight: 0xE5E5EA, increasedDark: 0x3A3A3C))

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

/// A list's or label's own colour on the Mac's surfaces, as the phone
/// derives it (`OLColorPair.readable` and its list wash, SharediOS): `text`
/// walks the colour's HSL lightness at its own hue until it reads at 4.5:1
/// on the paper, cards, the sidebar and its own `wash` (7:1 with Increase
/// Contrast); `wash` is its faint tint at the top of its card, with ink and
/// the secondary ink reading on it in every appearance. Made once per
/// colour: SwiftUI compares dynamic colours by identity.
@MainActor
enum NXListTone {
    static func text(_ hex: UInt32) -> Color { tones(hex).text }

    /// The list's colour as a faint wash at the top of its card, at its
    /// strongest: a tint, never a fill or a band, and never muddy in dark
    /// (the owner's call, round 5). Derived as the phone's is
    /// (`OLListTint`, SharediOS/OLColorMath.swift; derive_tokens.py's
    /// `wash_top`): mixed into the card (`NX.card`) until it's ΔE 6 from it
    /// in light, stopping before it grows darker than a well (`NX.track`), so
    /// every word that reads on a well reads on it; ΔE 5 in dark, walked back
    /// down to the card's own lightness, so it adds the list's hue without
    /// lifting the card into a grey haze (violet's is #1C1B23 there, where a
    /// quarter of the colour made #342853). Every colour sits the same
    /// distance from the card, so amber is as faint as violet; a grey list
    /// stays grey.
    static func wash(_ hex: UInt32) -> Color { tones(hex).wash }

    /// `wash` eased out to nothing down the card's top, for a
    /// `LinearGradient` over `NX.card`, as the phone's: about half by 40%, a
    /// fifth by 75%, gone at the foot.
    static func washStops(_ hex: UInt32) -> [Gradient.Stop] {
        let top = wash(hex)
        return [.init(color: top, location: 0), .init(color: top.opacity(0.55), location: 0.4),
                .init(color: top.opacity(0.18), location: 0.75), .init(color: top.opacity(0), location: 1)]
    }

    private static var cache: [UInt32: (text: Color, wash: Color)] = [:]

    /// The phone's `OLColorMath.washTop`.
    nonisolated static func washTop(_ hex: UInt32, over base: UInt32, dark: Bool, well: UInt32) -> UInt32 {
        let target = dark ? 5.0 : 6.0
        let baseLuminance = luminance(base), wellLuminance = luminance(well)
        func at(_ share: Double) -> UInt32 {
            let mixed = mix(base, hex, share)
            guard dark else { return mixed }
            let (h, s, start) = hsl(mixed)
            var l = start, current = mixed
            while luminance(current) > baseLuminance {
                l -= 0.005
                if l <= 0 { return fromHSL(h, s, 0) }
                current = fromHSL(h, s, l)
            }
            return current
        }
        func faint(_ colour: UInt32) -> Bool {
            deltaE(colour, base) <= target && (dark || luminance(colour) >= wellLuminance)
        }
        if faint(at(1)) { return at(1) }
        var low = 0.0, high = 1.0
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if faint(at(middle)) { low = middle } else { high = middle }
        }
        return at(low)
    }

    private static func tones(_ hex: UInt32) -> (text: Color, wash: Color) {
        if let known = cache[hex] { return known }
        let lightWash = washTop(hex, over: 0xF5F5F7, dark: false, well: 0xE5E5EA)
        let darkWash = washTop(hex, over: 0x1C1C1E, dark: true, well: 0x3A3A3C)
        let light: [UInt32] = [0xFFFFFF, 0xF5F5F7, 0xF2F2F7, 0xEBEBF0, lightWash]
        let dark: [UInt32] = [0x0E0E10, 0x1C1C1E, 0x2C2C2E, darkWash]
        let lightText = readable(hex, darker: true, on: light, ratio: 4.5)
        let darkText = readable(hex, darker: false, on: dark, ratio: 4.5)
        let tones = (text: NX.dynamic(light: lightText, dark: darkText,
                                      increasedLight: readable(lightText, darker: true, on: light, ratio: 7),
                                      increasedDark: readable(darkText, darker: false, on: dark, ratio: 7)),
                     wash: NX.dynamic(light: lightWash, dark: darkWash))
        cache[hex] = tones
        return tones
    }

    /// `a` with `share` of `b` mixed through it, channel by channel.
    nonisolated static func mix(_ a: UInt32, _ b: UInt32, _ share: Double) -> UInt32 {
        [16, 8, 0].reduce(UInt32(0)) { result, shift in
            let x = Double((a >> UInt32(shift)) & 0xFF), y = Double((b >> UInt32(shift)) & 0xFF)
            return result | (UInt32((x * (1 - share) + y * share).rounded()) << UInt32(shift))
        }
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

    /// CIE76 ΔE between two colours, through CIE L*a*b* (D65).
    nonisolated static func deltaE(_ a: UInt32, _ b: UInt32) -> Double {
        func lab(_ hex: UInt32) -> (Double, Double, Double) {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            let (r, g, b) = channels(hex)
            let (lr, lg, lb) = (linear(r), linear(g), linear(b))
            let x = 0.4124564 * lr + 0.3575761 * lg + 0.1804375 * lb
            let y = 0.2126729 * lr + 0.7151522 * lg + 0.0721750 * lb
            let z = 0.0193339 * lr + 0.1191920 * lg + 0.9503041 * lb
            func f(_ t: Double) -> Double { t > 0.008856 ? pow(t, 1 / 3) : 7.787 * t + 16 / 116 }
            let (fx, fy, fz) = (f(x / 0.95047), f(y), f(z / 1.08883))
            return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
        }
        let (l1, a1, b1) = lab(a), (l2, a2, b2) = lab(b)
        return ((l1 - l2) * (l1 - l2) + (a1 - a2) * (a1 - a2) + (b1 - b2) * (b1 - b2)).squareRoot()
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
