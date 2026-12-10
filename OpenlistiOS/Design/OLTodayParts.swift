//
//  OLTodayParts.swift
//  OpenlistiOS
//
//  The day's header, which Calendar's hours draw, and a tight label.
//

import SwiftUI

// MARK: - Day header

/// The header of a tab's day (Today, Today's hours, Work): the serif title
/// in the top bar with the page's buttons at its trailing edge, as the
/// Inbox and Lists set theirs, and the day under the title. Today's list and
/// its hours draw the same header, the List/Calendar toggle in one place,
/// so switching views changes only what's under it.
struct OLDayHeader<Trailing: View>: View {
    let title: String
    /// "Wednesday, 23 September"; nil where the page says the day itself
    /// (the day stepper at the accessibility sizes).
    var date: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, date: String?, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.date = date
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OLTopBar {
                OLTitle(title).padding(.leading, 10)
            } trailing: {
                HStack(spacing: 4) { trailing }
            }
            if let date {
                Text(date)
                    .font(OLFont.eyebrow)
                    .foregroundStyle(OL.muted)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Tight label

/// A label's glyph close to its words, as a status line sets it.
struct OLTightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}
