//
//  PhoneDueButton.swift
//  OpenlistiOS
//

import SwiftUI

/// A row's date opens the sheet on the date it shows.
struct PhoneDueButton: View {
    let task: Block
    /// The row's date as it reads, which the button draws in its place.
    let trailing: OLTrailing
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var olStyle

    private var deadline: Bool { trailing.tone == .deadline }

    var body: some View {
        Button {
            guard env.navigator.lift == nil else { return }
            env.navigator.openDateSheet([task.id], picksDeadline: deadline)
        } label: {
            value
                .frame(minWidth: OLTaskRowMetrics.dueTarget, minHeight: OLTaskRowMetrics.dueTarget)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .contentShape(.hoverEffect, .capsule)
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
