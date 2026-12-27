import SwiftUI

/// Top-level iPad pages share a title row with their actions when both fit.
/// A long title, a back button or the phone layout gets the full width below.
struct OLPageHeading<Title: View, Actions: View>: View {
    var back: OLRoundBackButton?
    var titleSpacing: CGFloat = 0
    @ViewBuilder let title: Title
    @ViewBuilder let actions: Actions
    @Environment(\.olPadMetrics) private var pad

    var body: some View {
        if pad, back == nil {
            ViewThatFits(in: .horizontal) {
                OLPageBar { title } trailing: { actions }
                stacked
            }
        } else {
            stacked
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: titleSpacing) {
            OLPageBar { back } trailing: { actions }
            title
        }
    }
}
