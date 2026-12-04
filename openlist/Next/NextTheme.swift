//
//  NextTheme.swift
//  openlist
//

import AppKit
import CoreText
import SwiftUI

/// Tokens for the Openlist Next interface, on the iPhone's and iPad's
/// numbers (`OL`, SharediOS/OLTokens.swift, the ios-taste generator's seed-38
/// honey palette): warm paper surfaces, one ink used at several strengths,
/// the honey accent for what's chosen, on and primary, and a small semantic
/// palette kept for what colour means: overdue, done and priority. The Mac
/// keeps its own density and native controls; only the values are shared,
/// copied here rather than imported, as the Mac target builds no iOS code.
///
/// Every colour that carries words, symbols or edges has an Increase
/// Contrast value too, as the HIG asks of custom colours (Color › Best
/// practices: "an increased contrast option for each variant that provides a
/// significantly higher amount of visual differentiation"): the ink goes to
/// pure black or white, its weaker strengths and hairlines grow stronger
/// (`NXContrast.increasedAlpha`), and the semantic and honey hues darken or
/// lighten to 7:1 for words.
enum NX {
    // MARK: Surfaces

    /// The page: `OL.ground`, #FCFBF7 and #141413.
    static let paper = dynamic(light: 0xFCFBF7, dark: 0x141413)
    /// The sidebar: the iPad sidebar's tone, halfway from `OL.canvas` to
    /// `OL.sunken`, a step apart from the page and warm where the system's
    /// grey would read cold beside it.
    static let sidebar = dynamic(light: 0xEFE9DE, dark: 0x35322D)
    /// The inspector: `OL.canvas`, #F7F4ED and #24221F.
    static let inspector = dynamic(light: 0xF7F4ED, dark: 0x24221F)
    /// Raised cards, focused rows, popovers: `OL.card`, #F7F4ED and #24221F,
    /// as the phone's dashboard cards on its ground.
    static let card = dynamic(light: 0xF7F4ED, dark: 0x24221F)
    /// A segmented control's chosen segment and other controls raised off a
    /// card: `OL.surface`, #FCFBF7 and #35322D.
    static let surface = dynamic(light: 0xFCFBF7, dark: 0x35322D)
    /// Ink — every text colour is this at some opacity.
    static let ink = dynamic(light: 0x17161A, dark: 0xF1EFEC, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
    /// The tray and other inverted surfaces: `OL.tray`, #141413 and #46423B.
    static let inverse = dynamic(light: 0x141413, dark: 0x46423B)
    /// A filled button in the ink, for the Neutral accent: solid ink,
    /// inverted in either appearance, with `onPrimary` words. Primary
    /// actions take `NextStyle.accent`, which is this only while the accent
    /// is Neutral.
    static let primaryButton = ink
    static let primaryButtonHover = dynamic(light: 0x34333A, dark: 0xD9D7D3)
    static let onPrimary = paper

    /// The ink at `opacity`, for fills, hairlines and symbols. Its base is a
    /// near-black honey brown, #1C1405 (a cream, #FFF2DC, in dark mode), so
    /// every wash, rule and glyph sits warm on the paper as the phone's wells
    /// do; at the strengths symbols and quiet words take (0.45–0.6) it reads
    /// at least as well as the neutral ink did, 4.5:1 at 0.6 on the sidebar. Increase Contrast strengthens it and turns it to pure
    /// black or white, so every wash, rule and glyph darkens with the
    /// setting. One colour per strength, made once: SwiftUI compares a
    /// dynamic colour by identity, and a fresh one each render would redraw
    /// whatever wears it.
    static func ink(_ opacity: Double) -> Color {
        if let shade = inkShades[opacity] { return shade }
        let alpha = CGFloat(opacity)
        let shade = Color(nsColor: NSColor(name: nil) { appearance in
            switch NXContrast.match(appearance) {
            case (true, false): NSColor(hex: 0xFFF2DC).withAlphaComponent(alpha)
            case (true, true): NSColor(srgbRed: 1, green: 1, blue: 1, alpha: NXContrast.increasedAlpha(alpha))
            case (false, true): NSColor(srgbRed: 0, green: 0, blue: 0, alpha: NXContrast.increasedAlpha(alpha))
            case (false, false): NSColor(hex: 0x1C1405).withAlphaComponent(alpha)
            }
        })
        inkShades[opacity] = shade
        return shade
    }

    private static var inkShades: [Double: Color] = [:]

    // MARK: Honey

    // The phone's brand, `OL`'s accent pairs, which the Honey accent
    // (`NextStyle`) draws with: a fill under white words, the same hue as
    // words and figures, and as rings, bars and symbols.

    /// `OL.accent`: filled buttons and on-states, under white words at 4.5:1
    /// (7:1 with Increase Contrast).
    static let honey = dynamic(light: 0x8C6B31, dark: 0x96702D, increasedLight: 0x6E5426, increasedDark: 0x715422)
    /// The fill under the pointer: each sRGB channel 0x12 darker, as another
    /// accent's hover is.
    static let honeyHover = dynamic(light: 0x7A591F, dark: 0x845E1B, increasedLight: 0x5C4214, increasedDark: 0x5F4210)
    /// `OL.accentText`: links, figures and words in the accent, 4.5:1 on the
    /// paper, cards and the sidebar (7:1 with Increase Contrast).
    static let honeyText = dynamic(light: 0x795D2A, dark: 0xD0A963, increasedLight: 0x57431E, increasedDark: 0xE9D6B5)
    /// `OL.star`: the accent as a ring, bar, dot or symbol, 3:1 on every
    /// surface (4.5:1 with Increase Contrast).
    static let honeyMark = dynamic(light: 0x8C6B31, dark: 0xB38636, increasedLight: 0x795D2A, increasedDark: 0xD0A963)
    /// `OL.accentSoft`: what's chosen, a selected row or an option that's
    /// on, and the accent's quiet buttons. Ink and the honey's words read on it.
    static let honeySoft = dynamic(light: 0xE6DDCF, dark: 0x3F3A31)
    /// `OL.selectionWash`: the place on show's sidebar row, whichever place
    /// it is, as the iPhone's dock and the iPad's sidebar select. Each
    /// place's colour stays in its glyph; a list's row keeps its own wash.
    /// The iPhone's and iPad's values, which the palette derives
    /// (`OL.selectionWash`). Measured: the ink 13.8:1 (light) and 9.1:1
    /// (dark), every place's glyph colour 4.7:1 (7.2–8.1:1 with Increase
    /// Contrast), the secondary ink 8.1 and 6.3:1.
    static let selectionWash = dynamic(light: 0xEBE1C2, dark: 0x463F2C, increasedDark: 0x3F392A)
    /// What a search matched, behind the match's words in the ink: a honey
    /// deep enough to stand off the card and off the soft wash of the row
    /// on show (1.2:1 and more), as the soft wash alone faded into dark
    /// mode's cards. The ink reads on it at 10.9:1 (light) and 6.2:1
    /// (dark); with Increase Contrast, 11:1 and 7.3:1.
    static let matchWash = dynamic(light: 0xE5C684, dark: 0x6B5530, increasedLight: 0xDDB86C, increasedDark: 0x5E4B2B)
    /// `honeySoft` under the pointer: a step deeper, toward the fill, with
    /// the ink's words on it, as the honey's would fall under 4.5:1.
    static let honeySoftHover = dynamic(light: 0xDDD0BB, dark: 0x4A4337)

    /// A progress ring's stroke, the phone's `OL.ringColors`: the honey
    /// between its two collection neighbours, each 3:1 on the paper.
    static let ringColors: [Color] = [
        dynamic(light: 0xAB7131, dark: 0xB28555, increasedLight: 0x855826, increasedDark: 0xC9AA88),
        honeyMark,
        dynamic(light: 0x947B31, dark: 0xA78B32, increasedLight: 0x736026, increasedDark: 0xCAAC4D),
    ]
    /// A ring's or bar's empty track: `OL.sunken`.
    static let track = dynamic(light: 0xE6DDCF, dark: 0x46423B)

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
    /// light mode, a lighter grey in dark mode, where a white knob on white
    /// ink would disappear.
    static let controlTint = dynamic(light: 0x2E2D33, dark: 0x8F8C95, increasedLight: 0x17161A, increasedDark: 0xA9A6AF)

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
    static let amber = dynamic(light: 0xE8A917, dark: 0xE8A917, increasedLight: 0x8F6200, increasedDark: 0xF6D07A)
    static let amberText = dynamic(light: 0x906905, dark: 0xE8B84A, increasedLight: 0x6A4D04, increasedDark: 0xF0CB75)
    /// The Inbox's own colour, which its glyph wears as a list's does.
    static let inbox = Color(hex: ListAccent.inboxHex)

    /// A task's priority: the meter's filled bars, in the secondary ink
    /// (7:1 on the paper, cards and the sidebar), whatever the level, as the
    /// bars' count says it. Red is lateness alone, and a checkbox's ring is
    /// its open ring whatever the priority, as on the iPhone's rows.
    static let priority = textSecondary

    /// An open checkbox's ring: the phone's `OL.lineStrong`, 3:1 on the
    /// paper, cards and the sidebar (5:1 with Increase Contrast).
    static let openRing = dynamic(light: 0x967A4E, dark: 0x968C78, increasedLight: 0x745F3D, increasedDark: 0xB5AEA0)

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

    static let shadowWarm = Color(red: 40 / 255, green: 30 / 255, blue: 20 / 255)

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
    var accentChoice: NextAccent = .honey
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
    /// The accent's fill, under `onAccent` words: Honey's `OL.accent`, the
    /// ink while it's Neutral, else its hue.
    var accent: Color { accentChoice.color }
    /// The accent as words and figures on any surface: Honey's `OL.accentText`,
    /// the fill itself for the others, which already read as words.
    var accentText: Color { accentChoice == .honey ? NX.honeyText : accent }
    /// The accent as a ring, bar, dot or symbol: Honey's `OL.star`, 3:1 on
    /// every surface where its dark fill isn't.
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
    /// A selected row or tile, and a chosen option: Honey's soft wash, as the
    /// phone's selected segment and Fit button, else the ink's grey.
    var selectedFill: Color { accentChoice == .honey ? NX.honeySoft : NX.selectedFill }
    /// The place on show's sidebar row: one honey wash for every place
    /// (`NX.selectionWash`), the ink's grey while the accent isn't Honey.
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
    /// The inspector's and Settings' own switches' on-track: Honey's mark
    /// (`OL.star`, 3:1 on every surface), the bright ochre in dark mode
    /// where the fill for words (`honey`) reads as a muddy, disabled brown;
    /// the other accents' `controlTint`.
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
        case .honey: NXEditor.accentHoney
        case .neutral: NXEditor.ink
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

/// Each place's own colour, the iPad sidebar's (`PhoneTab.identity`,
/// OpenlistiOS/Design/OLIdentity.swift): its glyph wears `text`, from the
/// palette's analogous collection at 4.5:1 on the sidebar and on the
/// selection wash, and its page's tile and its capture chips sit in `wash`,
/// the collection's fill washed into `OL.surface` (40% in light, 20% in
/// dark). Its row on show sits in the one selection wash every place
/// shares (`NextStyle.placeSelection`), as on the iPhone and iPad. The places the Mac alone has take the
/// colour of the phone's place that holds them: Activity is Today's, Tasks
/// is Lists' Tasks mode, and Calendar takes straw, the iPad's Find, as the
/// Mac's search is a field, not a place.
struct NXPlaceColor {
    let text: Color
    let wash: Color

    /// Collection 1: Inbox.
    static let copper = NXPlaceColor(
        text: NX.dynamic(light: 0xA04722, dark: 0xC5A99E, increasedLight: 0x723218, increasedDark: 0xE4D6D1),
        wash: NX.dynamic(light: 0xF8EAE2, dark: 0x483D36, increasedLight: 0xF8EAE2, increasedDark: 0x413832))
    /// Collection 2: Work.
    static let amber = NXPlaceColor(
        text: NX.dynamic(light: 0x855826, dark: 0xC8A986, increasedLight: 0x5F3F1B, increasedDark: 0xE5D6C5),
        wash: NX.dynamic(light: 0xF1E1CF, dark: 0x483E31, increasedLight: 0xF1E1CF, increasedDark: 0x41392E))
    /// Collection 3: Today and Activity.
    static let gold = NXPlaceColor(
        text: NX.dynamic(light: 0x736026, dark: 0xCAAC4F, increasedLight: 0x52451B, increasedDark: 0xE6D8AD),
        wash: NX.dynamic(light: 0xEBE1C2, dark: 0x463F2C, increasedLight: 0xEBE1C2, increasedDark: 0x3F392A))
    /// Collection 4: Calendar.
    static let straw = NXPlaceColor(
        text: NX.dynamic(light: 0x676516, dark: 0xB2B17E, increasedLight: 0x4A4810, increasedDark: 0xDADAC1),
        wash: NX.dynamic(light: 0xF8F7E2, dark: 0x423F32, increasedLight: 0xF8F7E2, increasedDark: 0x3D3A2F))
    /// Collection 5: Lists and Tasks.
    static let olive = NXPlaceColor(
        text: NX.dynamic(light: 0x58671D, dark: 0xA5B760, increasedLight: 0x3E4915, increasedDark: 0xD5DDB4),
        wash: NX.dynamic(light: 0xEAF0CF, dark: 0x40402F, increasedLight: 0xEAF0CF, increasedDark: 0x3B3A2C))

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
/// Contrast); `wash` mixes it into the paper, for a list chip's fill or a
/// list's selected row, with ink reading on it in every appearance. Made once
/// per colour: SwiftUI compares dynamic colours by identity.
@MainActor
enum NXListTone {
    static func text(_ hex: UInt32) -> Color { tones(hex).text }
    static func wash(_ hex: UInt32) -> Color { tones(hex).wash }

    private static var cache: [UInt32: (text: Color, wash: Color)] = [:]

    private static func tones(_ hex: UInt32) -> (text: Color, wash: Color) {
        if let known = cache[hex] { return known }
        let lightWash = mix(0xFCFBF7, hex, 0.16), darkWash = mix(0x24221F, hex, 0.26)
        let light: [UInt32] = [0xFCFBF7, 0xF7F4ED, 0xEFE9DE, lightWash]
        let dark: [UInt32] = [0x141413, 0x24221F, 0x35322D, darkWash]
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

    /// WCAG 2 contrast ratio, 1…21.
    nonisolated static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            let (r, g, b) = channels(hex)
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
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
