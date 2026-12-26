import SwiftUI

/// Readable document context stays between its tasks. Top-level headings
/// disclose their own section, using the shared document model's boundaries.
struct ListDocumentTextRow: View {
    let row: BlockRow
    let canDisclose: Bool
    let hasDraft: Bool
    let addTask: (() -> Void)?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @Environment(\.olPadMetrics) private var pad

    var body: some View {
        Group {
            if BlockTree.sectionLevel(of: row.block.kind) != nil {
                HStack(spacing: 8) {
                    heading
                    if let addTask {
                        Spacer(minLength: 0)
                        Button(action: addTask) {
                            Image(systemName: hasDraft ? "pencil" : "plus")
                                .font(.body.weight(.medium))
                                .foregroundStyle(hasDraft ? OL.ink : OL.muted)
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                        }
                        .olShapeButton(.circle, inset: 4)
                        .accessibilityLabel(hasDraft ? "Continue task under \(row.block.displayTitle)"
                                            : "Add task under \(row.block.displayTitle)")
                        .accessibilityIdentifier("list.inlineAdd.\(row.id)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
                .padding(.leading, CGFloat(row.depth) * 20)
            } else if row.block.kind == .divider {
                OLSeparatorLine(separator: .inset(16 + CGFloat(row.depth) * 20))
                    .padding(.vertical, 12)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if row.block.kind == .bullet { Text("•").accessibilityHidden(true) }
                    if row.block.kind == .numbered { Text("\(row.ordinal).").accessibilityHidden(true) }
                    if row.block.kind == .image {
                        Image(systemName: "photo").accessibilityHidden(true)
                    }
                    Text(row.block.kind == .image ? row.block.displayTitle : row.block.text)
                        .font(row.block.kind == .code ? OLFont.mono : .callout)
                        .foregroundStyle(OL.mutedStrong)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 8)
                .padding(.leading, CGFloat(row.depth) * 20)
                .accessibilityIdentifier("list.text.\(row.id)")
            }
        }
    }

    @ViewBuilder private var heading: some View {
        if canDisclose {
            Button {
                withAnimation(style.animation(OLStyle.fold)) { env.store.toggleCollapse(row.block) }
            } label: {
                HStack(spacing: 8) {
                    title
                    Image(systemName: "chevron.right")
                        .font(OLFont.meta)
                        .foregroundStyle(OL.muted)
                        .rotationEffect(.degrees(row.block.isCollapsed ? 0 : 90))
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 4)
                .frame(minWidth: 44, maxWidth: pad || addTask != nil ? nil : .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .olTaskRowButton()
            .olTaskHighlight(false)
            .accessibilityLabel(row.block.displayTitle)
            .accessibilityValue(row.block.isCollapsed ? "Collapsed" : "Expanded")
            .accessibilityHint(row.block.isCollapsed ? "Expand section" : "Collapse section")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("list.disclosure.\(row.id)")
        } else {
            title
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var title: some View {
        // The canvas's heading: 20 pt semibold, a hair tight.
        Text(row.block.displayTitle)
            .font(.title3.weight(.semibold))
            .tracking(-0.2)
            .foregroundStyle(OL.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}
