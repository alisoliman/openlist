//
//  OLTypography.swift
//  OpenlistiOS
//

import SwiftUI
import UIKit

/// The design's type roles (design-system.css), each anchored to the iOS text
/// style of the same size so it follows Dynamic Type. At the default size the
/// CSS sizes are the text styles' own: 17 body, 16 callout, 15 subheadline,
/// 13 footnote, 12 caption, 11 caption 2, 22 title 2.
enum OLFont {
    /// A screen title (`.vt`): Instrument Serif 36/40.
    static let display = OLSerif.font(size: 36, relativeTo: .largeTitle)
    /// The empty state's title: serif 28/32.
    static let displayMedium = OLSerif.font(size: 28, relativeTo: .title)

    /// 15/20 semibold: "Wednesday 23 September", "6 to triage".
    static let eyebrow = Font.subheadline.weight(.semibold)
    /// 17/22 medium: a back link, Cancel, Done (`.tlink`).
    static let link = Font.body.weight(.medium)
    static let linkStrong = Font.body.weight(.semibold)
    /// 15/20 semibold: "Starred", "Schedule" (`.gh`).
    static let groupHeader = Font.subheadline.weight(.semibold)
    /// 16/22: a row's title (`.tt`).
    static let rowTitle = Font.callout
    /// 17/22 bold: the Now card's title, a list card's name.
    static let rowTitleStrong = Font.body.weight(.bold)
    /// 13/18: `.lbl`, `.sub`, `.ts`.
    static let meta = Font.footnote
    /// 13/18 tabular: a row's trailing value (`.tr`), a time, "10:00–11:30".
    /// Times, timers, hours and counts are SF with tabular digits, never a
    /// monospaced face, which is for code alone (`mono`).
    static let trailing = Font.footnote.monospacedDigit()
    /// 11/14 bold, tracked and upper-cased: "TRIAGE" (`.caps`).
    static let caps = Font.caption2.weight(.bold)
    /// 15/20 medium: a chip.
    static let chip = Font.subheadline.weight(.medium)
    /// 13 medium: a small chip.
    static let chipSmall = Font.footnote.weight(.medium)
    /// 16/20 semibold: a button.
    static let button = Font.callout.weight(.semibold)
    /// 17 semibold: Start working.
    static let buttonLarge = Font.body.weight(.semibold)
    /// 15 semibold: the capture sheet's Add, a tray's Undo.
    static let buttonSmall = Font.subheadline.weight(.semibold)
    /// 13 semibold: a segment.
    static let segment = Font.footnote.weight(.semibold)
    /// A segment's label: bold when it's the one picked, so the choice reads
    /// in its words as well as its fill; medium otherwise.
    static func segment(picked: Bool) -> Font { Font.footnote.weight(picked ? .bold : .medium) }
    /// 11 semibold: a dock tab's label, at the system tab bar's size. The dock
    /// holds it at the default text size and offers the Large Content Viewer.
    static let tabLabel = Font.system(size: 11, weight: .semibold)
    /// 11/18 bold: the dock's badge.
    static let badge = Font.caption2.weight(.bold)
    /// 13/18 monospaced: a code line in a list's notes. Code only: times
    /// are `trailing`.
    static let mono = Font.footnote.monospaced()
    /// 11/14 tabular: the timeline's hours, "07:00", in SF.
    static let hour = Font.caption2.monospacedDigit()
    /// The hours' old name, for the callers still using it: `hour`, in SF
    /// with tabular digits.
    static let monoHour = hour
    /// 22/28 bold: Task detail's title.
    static let detailTitle = Font.title2.weight(.bold)
    /// 22/28: the triage card's title.
    static let triageTitle = Font.title2
    /// 20/28: the capture field.
    static let captureInput = Font.title3
    /// 15/21: a note, a tray message.
    static let note = Font.subheadline
    /// 12/16 semibold: a timeline block.
    static let timelineBlock = Font.caption.weight(.semibold)
    /// 11/14 semibold: a week strip's weekday.
    static let weekday = Font.caption2.weight(.semibold)
    /// 17/22 semibold: a week strip's date.
    static let weekDate = Font.body.weight(.semibold)

    // MARK: Figures (ios-taste: hierarchy through scale)
    //
    // Numbers that are the screen's subject are SF Rounded, bold and tabular,
    // at a size that dwarfs everything around them; their unit and label
    // whisper beside and under them (`unit`, `meta` in `muted`). Draw a hero
    // with `OLHeroMetric` or `.olHeroFont()`, which scale it with Dynamic Type.

    /// The hero's size at the default text size: 60 pt, the ios-taste skill's
    /// display scale for the one number a dashboard is about.
    static let heroSize: CGFloat = 60
    /// As far as Dynamic Type grows a hero: 96 pt. Already larger than any
    /// text style, it needs less growth to stay legible, and a bigger figure
    /// would push the screen's other content off it.
    static let heroMaxSize: CGFloat = 96

    /// A hero figure at `size` (a `@ScaledMetric` of `heroSize`, capped at
    /// `heroMaxSize` by the caller): bold, rounded, tabular.
    static func hero(size: CGFloat = heroSize) -> Font {
        .system(size: size, weight: .bold, design: .rounded).monospacedDigit()
    }

    /// 34 bold rounded, tabular: a stat card's figure, as Activity's streak
    /// and count. The large title's text style, so it follows Dynamic Type
    /// by itself (the design DNA's metric value, ~34 pt).
    static let stat = Font.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit()

    /// 22 semibold rounded, tabular: a figure inside a small card or a row.
    static let statSmall = Font.system(.title2, design: .rounded, weight: .semibold).monospacedDigit()

    /// A figure's unit or label in small capitals ("min", "done today"),
    /// 13/18 semibold, set in `muted` beside or under its figure.
    static let unit = Font.footnote.weight(.semibold).smallCaps()

    /// The Working timer's minutes: 52/56 semibold rounded, tabular. `size`
    /// comes from a `@ScaledMetric` so it grows with Dynamic Type, capped by
    /// the caller.
    static func timer(size: CGFloat = 52) -> Font {
        .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
    }

    /// The tracking `.caps` asks for: 0.08 em of 11 pt.
    static let capsTracking: CGFloat = 0.88
    /// −0.02 em of the timer's 52 pt.
    static let timerTracking: CGFloat = -1.04

    /// How much taller than its CSS line box Instrument Serif lays out a
    /// single line at `size`: the face's ascent and descent run to about 1.3 em
    /// where the design's line is `lineHeight`. Half of it comes off above and
    /// below a one-line title, so the header's spacing matches the mockups.
    static func serifOverflow(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        guard OLSerif.isAvailable, let font = UIFont(name: OLSerif.fontName, size: size) else { return 0 }
        return max(0, (font.lineHeight - lineHeight) / 2)
    }
}

extension View {
    /// `.caps`: 11/14 bold, 0.08 em tracking, upper-cased.
    func olCaps() -> some View {
        font(OLFont.caps).tracking(OLFont.capsTracking).textCase(.uppercase)
    }

    /// The hero figure's font: `OLFont.heroSize` scaled with Dynamic Type
    /// from the large title, up to `maxSize`.
    func olHeroFont(size: CGFloat = OLFont.heroSize, maxSize: CGFloat = OLFont.heroMaxSize) -> some View {
        modifier(OLHeroFont(size: size, maxSize: maxSize))
    }
}

private struct OLHeroFont: ViewModifier {
    let maxSize: CGFloat
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat, maxSize: CGFloat) {
        self.maxSize = maxSize
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }

    func body(content: Content) -> some View {
        content.font(OLFont.hero(size: min(size, maxSize)))
    }
}
