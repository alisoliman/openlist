//
//  PhoneDueButton.swift
//  OpenlistiOS
//

import SwiftUI

/// A row's date opens the sheet on the date it shows.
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

    private var deadline: Bool { trailing.tone == .deadline }

    var body: some View {
        Button {
            guard env.navigator.lift == nil else { return }
            env.navigator.openDateSheet([task.id], picksDeadline: deadline)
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
        .accessibilityLabel(deadline ? "Deadline" : "Date")
        .accessibilityValue(trailing.accessibilityLabel ?? trailing.text ?? "")
        .accessibilityHint(deadline ? "Changes the deadline for \(task.displayTitle)" : "Changes when \(task.displayTitle) is planned")
        .accessibilityIdentifier("task.due.\(task.displayTitle)")
    }

    /// The value, its words rolling to a new date.
    private var value: some View {
        OLTrailingView(trailing)
            .contentTransition(olStyle.reduceMotion ? .opacity : .numericText())
            .animation(olStyle.fading(OLStyle.snappy), value: trailing)
    }
}
