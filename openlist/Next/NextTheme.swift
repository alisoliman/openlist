//
//  NextTheme.swift
//  openlist
//

import AppKit
import CoreText
import SwiftUI

/// Tokens for the Openlist Next interface: near-neutral paper surfaces, one
/// ink colour used at several strengths, grey states, and a small semantic
/// palette kept for what colour means: overdue, done and priority.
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

    // Close to neutral in both appearances, so no surface carries a hue: the
    // dark ones lost their violet cast, the light sidebar its beige.
    static let paper = dynamic(light: 0xFCFCFB, dark: 0x1C1C1E)
    static let sidebar = dynamic(light: 0xF4F4F2, dark: 0x232325)
    static let inspector = dynamic(light: 0xF8F8F7, dark: 0x202022)
    /// Raised cards, focused rows, popovers.
    static let card = dynamic(light: 0xFFFFFF, dark: 0x2A2A2D)
    /// Ink — every text and hairline colour is this at some opacity.
    static let ink = dynamic(light: 0x17161A, dark: 0xF1EFEC, increasedLight: 0x000000, increasedDark: 0xFFFFFF)
    /// The tray and other inverted surfaces.
    static let inverse = dynamic(light: 0x17161A, dark: 0x39393C)
    /// The one filled primary action on a surface, like triage's "Keep for
    /// later": solid ink, inverted in either appearance, with `onPrimary`
    /// words. It's the neutral accent's fill too.
    static let primaryButton = ink
    static let primaryButtonHover = dynamic(light: 0x34333A, dark: 0xD9D7D3)
    static let onPrimary = paper

    /// The ink at `opacity`, for fills, hairlines and symbols. Increase
    /// Contrast strengthens it, so every wash, rule and glyph darkens with
    /// the setting. One colour per strength, made once: SwiftUI compares a
    /// dynamic colour by identity, and a fresh one each render would redraw
    /// whatever wears it.
    static func ink(_ opacity: Double) -> Color {
        if let shade = inkShades[opacity] { return shade }
        let shade = Color(nsColor: NXEditor.inkColor(light: opacity, dark: opacity))
        inkShades[opacity] = shade
        return shade
    }

    private static var inkShades: [Double: Color] = [:]

    // MARK: States

    // Grey in every accent: selection, hover, chips and highlights never
    // take the accent's hue, so colour is left to what it means.

    /// The pointer's wash on rows, menu items and quiet buttons.
    static let hoverFill = ink(0.05)
    /// A selected row or tile.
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

    /// A checkbox's ring by priority. Each keeps 3:1 against paper, the
    /// sidebar and cards in both appearances, as a control's edge needs
    /// (the softened 70% amber was 1.6:1 on light paper); the medium ring is
    /// a deeper amber than the chips' fill for it. Colour isn't all a ring
    /// says: `NXCheckbox` dashes it with Differentiate Without Color on and
    /// VoiceOver reads the priority.
    static func priorityStroke(_ priority: TaskPriority) -> Color? {
        switch priority {
        case .high: red
        case .medium: priorityAmber
        case .low: priorityBlue
        case .none: nil
        }
    }

    private static let priorityAmber = dynamic(light: 0xA67200, dark: 0xE8A917, increasedLight: 0x8F6200, increasedDark: 0xF6D07A)
    private static let priorityBlue = dynamic(light: ListAccent.inboxHex, dark: ListAccent.inboxHex,
                                              increasedLight: 0x22569F, increasedDark: 0x8DB6F5)

    /// An open checkbox's ring: 3:1 on every surface, as the phone's
    /// `lineStrong` ring is.
    static let openRing = ink(0.48)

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
    /// The sans panel titles and the triage card's task.
    static let largeTitle: CGFloat = 22
    /// The sans screen title, where serif titles are off and the serif's 34
    /// would be.
    static let display: CGFloat = 27
    /// A running session's clock, in SF Mono.
    static let timer: CGFloat = 28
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
    /// The accent the settings choose. It marks only the caret and focus,
    /// primary buttons, progress, links and on-states; selection, hover,
    /// chips and icons stay grey whatever it is.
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
    /// The accent's colour: the ink while it's Neutral, else its hue.
    var accent: Color { accentChoice.color }
    /// Words and symbols on a filled accent: the paper on ink, white on a hue.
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
    /// The tint native controls take, a switch's or slider's on-state: a
    /// grey that keeps their white knob in sight while the accent is Neutral.
    var controlTint: Color { accentChoice == .neutral ? NX.controlTint : accent }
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
