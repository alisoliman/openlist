import SwiftUI

/// Tab titles share the first row with their actions. On the phone move
/// them all below the buttons together as the text grows.
struct OLPageHeading<Title: View, Actions: View>: View {
    var back: OLRoundBackButton?
    var titleSpacing: CGFloat = 0
    @ViewBuilder let title: Title
    @ViewBuilder let actions: Actions
    @Environment(\.olPadMetrics) private var pad
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if back == nil, pad || type <= .xLarge {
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
