import SwiftUI

/// Opens a list from Find, search, or the heading above its open tasks.
/// Give long names the full width at accessibility sizes by stacking the count.
struct ListLinkRow: View {
    enum Placement { case card, page, heading }

    let list: TaskList
    var words: [String] = []
    var showsSeparator = false
    var placement: Placement = .card
    var beforeOpening: (() -> Void)?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let open = library.openCount(in: list.id)
        let stacks = dynamicTypeSize.isAccessibilitySize
        let inCard = placement == .card
        let inset: CGFloat = inCard ? 16 : OLMetrics.contentInset
        let mark: CGFloat = inCard ? 26 : 22
        let gap: CGFloat = inCard ? 14 : 12
        Button {
            beforeOpening?()
            env.navigator.open(list.isSystemInbox ? .inbox : .list(list.id))
        } label: {
            HStack(spacing: gap) {
                OLListRowMark(list: list, size: mark)
                let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 14))
                layout {
                    Text(OLMatchHighlight.attributed(library.hierarchy.path(for: list.id), words: words))
                        .font(placement == .heading ? OLFont.rowTitleStrong : OLFont.rowTitle)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(OL.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if placement == .heading {
                        Text("\(open) open")
                            .font(OLFont.trailing)
                            .foregroundStyle(OL.muted)
                            .rollingCount(open)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            // Ink, as every figure is: in a colour it read as a link.
                            Text(open, format: .number)
                                .font(OLFont.statSmall)
                                .foregroundStyle(OL.ink)
                            Text("open")
                                .font(OLFont.unit)
                                .foregroundStyle(OL.muted)
                        }
                    }
                }
                Image(systemName: "chevron.right")
                    .font(OLFont.meta.weight(.semibold))
                    .foregroundStyle(OL.muted)
            }
            .padding(.horizontal, inset)
            .padding(.vertical, 8)
            .frame(minHeight: OLMetrics.rowHeight + 6)
            .contentShape(.rect)
            .contentShape(.hoverEffect, OLTaskRowMetrics.highlightShape.inset(by: inCard ? 4 : 0))
        }
        .buttonStyle(OLRowPressStyle())
        .overlay(alignment: .top) {
            if showsSeparator { OLSeparatorLine(separator: .inset(inset + mark + gap)) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(library.hierarchy.path(for: list.id))
        .accessibilityValue("\(open) open")
        .accessibilityHint("Opens the list")
        .accessibilityAddTraits(placement == .heading ? .isHeader : [])
    }
}
