import SwiftUI

/// A saved occurrence can open its task, while its completed state stays
/// read-only. Drawn as the page's done rows are (`OLTaskChipRow`): its
/// density's ring, gap, title and height, at the page's edge, with the line
/// its page gives it. In Done today's fold it says where and when it was
/// done; kept in place beside the iPad's sidebar, its title alone, as the
/// done rows there (`Pad`). Open in the iPad's task column beside it, it
/// sits in the selection wash, as a task's row does.
struct TodaySavedCompletionRow: View {
    let completion: ActivityCompletion
    let separator: OLSeparator
    /// Where and when it was done, under the title: Done today's fold.
    var showsDetail = true
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olRowDensity) private var density
    @Environment(\.olOpenTaskID) private var openTaskID
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let title = completion.title.isEmpty ? "Untitled" : completion.title
        let time = CompactText.clock(completion.date, calendar: env.settings.calendar)
        let detail = [completion.listTitle, time].filter { !$0.isEmpty }.joined(separator: " · ")
        let isOpen = completion.taskID != nil && completion.taskID == openTaskID
        let under = dynamicTypeSize.isAccessibilitySize
        let padding = OLTaskChipRow<EmptyView>.labelPadding
        let label = HStack(alignment: under ? .top : .center, spacing: density.gap) {
            OLCheckmark(state: .done, size: density.ring(at: dynamicTypeSize))
                .padding(.top, under ? padding + density.ringInset(at: dynamicTypeSize) : 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(density.titleFont)
                    .lineLimit(under ? nil : 2)
                    .strikethrough(color: OL.muted)
                    .foregroundStyle(OL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if showsDetail, !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(OL.muted)
                }
            }
            .padding(.vertical, padding)
            .frame(maxWidth: .infinity, minHeight: density.rowHeight, alignment: .leading)
        }
        .contentShape(.rect)
        let value = ["Completed", completion.listTitle, time].filter { !$0.isEmpty }.joined(separator: ", ")

        Group {
            if let id = completion.taskID, env.store.block(id: id) != nil {
                // As a task row's: what a tap does, and selected while open beside it.
                Button { env.navigator.open(.taskDetail(id)) } label: { label }
                    .buttonStyle(OLRowPressStyle())
                    .accessibilityHint("Opens the task")
                    .accessibilityAddTraits(isOpen ? .isSelected : [])
            } else {
                label.accessibilityElement(children: .combine)
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .background(isOpen ? OL.selectionWash : .clear)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
    }
}
