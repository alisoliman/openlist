//
//  OLTypography.swift
//  OpenlistiOS
//

import SwiftUI
/// Native text roles that follow Dynamic Type and the system weight settings.
enum OLFont {
    /// 15/20 semibold: "Wednesday 23 September", "6 to triage".
    static let eyebrow = Font.subheadline.weight(.semibold)
    /// 17/22 medium: a back link, Cancel, Done (`.tlink`).
    static let link = Font.body.weight(.medium)
    static let linkStrong = Font.body.weight(.semibold)
    /// 15/20 semibold: "Flagged", "Schedule" (`.gh`).
    static let groupHeader = Font.subheadline.weight(.semibold)
    /// 16/22: a row's title (`.tt`).
    static let rowTitle = Font.callout
    /// 17/22 bold: a list card's name.
    static let rowTitleStrong = Font.body.weight(.semibold)
    /// 13/18: `.lbl`, `.sub`, `.ts`.
    static let meta = Font.footnote
    /// 13/18 tabular: a row's trailing value (`.tr`), a time, "10:00–11:30".
    /// Times, timers, hours and counts are SF with tabular digits, never a
    /// monospaced face, which is for code alone (`mono`).
    static let trailing = Font.footnote.monospacedDigit()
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
    /// Code uses the document editor's 14-point face at the default text size.
    static let mono = Font.footnote.scaled(by: NXEditor.codePointSize / 13).monospaced()
    /// 11/14 tabular: the timeline's hours, "07:00", in SF.
    static let hour = Font.caption2.monospacedDigit()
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

    // MARK: Figures

    /// 22 medium, tabular: a figure inside a small card or a row.
    static let statSmall = Font.system(.title2, weight: .medium).monospacedDigit()

    /// A figure's unit or label in small capitals ("min", "done today"),
    /// 13/18 semibold, set in `muted` beside or under its figure.
    static let unit = Font.footnote.weight(.semibold).smallCaps()
}
