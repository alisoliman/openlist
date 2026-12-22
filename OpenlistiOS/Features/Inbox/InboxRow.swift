import SwiftUI

/// A capture's date and subtasks take precedence over the quick move
/// button. Every row also offers Move to list in its long-press menu.
struct InboxRow: View {
    let task: Block
    let depth: Int
    let now: Date
    let canMove: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.olOpenTaskID) private var openTaskID
    @Environment(\.olSelectionScope) private var selectionScope

    var body: some View {
        let closing = env.actions.isClosing(task.id)
        let details = metadata(closing: closing)
        let selection = env.selection
        let selecting = selection.isSelecting(in: selectionScope)
        let selectable = selecting && !task.isCompleted && !closing
        let picked = selectable && selection.contains(task.id)
        let select = { if selectable { selection.toggle(task.id) } }
        HStack(alignment: type.isAccessibilitySize ? .top : .center, spacing: type.isAccessibilitySize ? 12 : 6) {
            OLTaskChipRow(title: task.displayTitle,
                          state: PhoneTaskRow.check(for: task, closing: closing, now: now, calendar: env.settings.calendar),
                          flagged: task.isFlagged, depth: depth,
                          subtitle: details.subtitle, emphasizesTitle: depth == 0, trailing: details.trailing,
                          onToggle: selecting ? select : { if env.navigator.lift == nil { env.actions.tick(task) } },
                          onOpen: selecting ? select : {
                              guard env.navigator.lift == nil else { return }
                              env.navigator.open(.taskDetail(task.id))
                          },
                          openHint: selecting ? (selectable ? "Selects the task" : "") : "Opens the task",
                          dueControl: selecting ? nil : PhoneTaskRow.dueControl(for: task, trailing: details.trailing,
                                                                               closing: closing, style: .chip),
                          isOpen: openTaskID == task.id,
                          dwell: closing ? env.actions.dwells[task.id] : nil,
                          selectionMark: selectable ? picked : nil)
                .phoneTaskLift(task)
                .padTaskRow(task)
            if canMove && depth == 0 && !selecting && !closing && details.trailing == nil {
                OLIconButton("folder", label: "Move \(task.displayTitle) to a list", kind: .bare, iconSize: 17, tint: OL.muted) {
                    guard env.navigator.lift == nil else { return }
                    PhoneTaskQuickActions(task: task, env: env).moveToList()
                }
                .padding(.top, moveInset)
                .padding(.trailing, -OLTaskRowMetrics.highlightOutset)
                .accessibilityIdentifier("inbox.move.\(task.id)")
            }
        }
        .modifier(PhoneRowPosition(id: task.id))
        .phoneTaskSwipe(task, background: OL.surface)
        .phoneDropGap(task.id)
    }

    /// At accessibility sizes line up the folder with the checkbox on the
    /// first line, even when the task title wraps across several lines.
    private var moveInset: CGFloat {
        guard type.isAccessibilitySize else { return 0 }
        let density = OLRowDensity.list
        let ringTop = OLTaskChipRow<PhoneDueButton>.labelPadding + density.ringInset(at: type)
        return max(0, ringTop + (density.ring(at: type) - OLIconButton.Size.regular.rawValue) / 2)
    }

    private func metadata(closing: Bool) -> (subtitle: String?, trailing: OLTrailing?) {
        let calendar = env.settings.calendar
        let trailing = PhoneTaskRow.trailing(for: task, closing: closing, context: .list, now: now, calendar: calendar)
        if task.isCompleted {
            return (nil, trailing ?? .text("Done", tone: .done))
        }
        if let until = task.deferredUntil, InboxPolicy.isSnoozed(task, now: now, calendar: calendar) {
            let day = CompactText.dayOffset(from: now, to: until, calendar: calendar) == 1
                ? "tomorrow" : CompactText.day(until, now: now, calendar: calendar)
            return ("Back \(day)", trailing?.tone == .deadline ? trailing : nil)
        }
        let source = depth == 0 ? InboxContents.source(of: task, now: now, calendar: calendar) : nil
        if task.isSomeday {
            return (source, trailing ?? OLTrailing(text: "Someday", isDue: true))
        }
        return (source, trailing)
    }
}
