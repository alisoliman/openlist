//
//  PhoneDueButton.swift
//  OpenlistiOS
//

import SwiftUI

/// A row's date as a button: it opens the date sheet (`PhoneSwipeDate`),
/// as swiping the row right does. Its label rolls when the date changes.
struct PhoneDueButton: View {
    /// How the button draws the date: the trailing words of an `OLTaskRow`,
    /// or the value of an `OLTaskChipRow`.
    enum Style { case text, chip }

    let task: Block
    /// The row's date as it reads, which the button draws in its place.
    let trailing: OLTrailing
    var style: Style = .text
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var olStyle

    var body: some View {
        Button {
            guard env.navigator.lift == nil else { return }
            env.navigator.openDateSheet([task.id])
        } label: {
            switch style {
            case .text:
                // The date at the top of a 44 pt target, at least as wide, as the
                // row asks of its control: it reaches down, clear of the title.
                value
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44, alignment: .top)
                    .contentShape(.rect)
            case .chip:
                // The row's value in the middle of the target the row centres
                // on it (`OLTaskRowMetrics.dueTarget`), filling it: the target
                // is what VoiceOver and a finger find.
                value
                    .frame(minWidth: OLTaskRowMetrics.dueTarget, minHeight: OLTaskRowMetrics.dueTarget)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                    .contentShape(.hoverEffect, .capsule)
            }
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel(trailing.symbol == "flag" ? "Deadline" : "Date")
        .accessibilityValue(trailing.accessibilityLabel ?? trailing.text ?? "")
        .accessibilityHint("Changes when \(task.displayTitle) is planned")
        .accessibilityIdentifier("task.due.\(task.displayTitle)")
    }

    /// The value, its words rolling to a new date.
    private var value: some View {
        OLTrailingView(trailing)
            .contentTransition(.numericText())
            .animation(olStyle.fading(OLStyle.snappy), value: trailing)
    }
}
