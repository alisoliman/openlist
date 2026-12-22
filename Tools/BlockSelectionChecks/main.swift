import Foundation

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    precondition(value(), message)
}

let ids = (0..<6).map { _ in UUID() }
let document = UUID(), otherDocument = UUID()
var controller = BlockSelection()
var selected = controller.select(ids[1], in: document, visible: ids, selected: [])
check(selected == [ids[1]] && controller.scopeID == document, "Editing a line selects it alone, in its document's scope")
selected = controller.select(ids[4], in: document, visible: ids, selected: selected)
check(selected == [ids[4]], "Editing another line replaces the selection")
check(controller.select(UUID(), in: document, visible: ids, selected: selected) == [ids[4]],
      "A line not on show leaves the selection as it was")
selected = controller.reconcile(in: document, visible: [ids[4], ids[1], ids[4]], selected: selected)
check(selected == [ids[4]] && controller.visibleIDs == [ids[4], ids[1]], "Repeated appearances count once in their first visible position")
check(controller.reconcile(in: otherDocument, visible: [ids[0]], selected: selected) == selected,
      "Another document's updates cannot destroy the active selection")
selected = controller.select(ids[0], in: otherDocument, visible: [ids[0]], selected: selected)
check(selected == [ids[0]] && controller.scopeID == otherDocument, "Changing documents starts a new visible scope")
selected = controller.reconcile(in: otherDocument, visible: [], selected: selected)
check(selected.isEmpty && controller.visibleIDs.isEmpty, "An empty filtered view clears hidden selection")
controller.clear()
check(controller.scopeID == nil && controller.visibleIDs.isEmpty, "Clearing forgets the scope and its rows")

// MARK: - ⌘- and ⇧-clicks on rows (MacDragSelect)

let rows = ids
func click(_ id: UUID, command: Bool = false, shift: Bool = false, selected: Set<UUID> = [], focus: UUID? = nil,
           visible: [UUID] = rows) -> Set<UUID>? {
    RowSelectionClick.selection(after: id, command: command, shift: shift, selected: selected, focus: focus, visible: visible)
}
check(click(rows[2], focus: rows[0]) == nil, "A plain click selects nothing: it focuses the row")
check(click(rows[2], command: true, focus: rows[0]) == [rows[0], rows[2]],
      "⌘-clicking a second row selects it with the focused one, as a Mac list does, so the select bar rises")
check(click(rows[2], command: true) == [rows[2]], "With nothing focused, ⌘-click selects the row alone")
check(click(rows[2], command: true, focus: rows[2]) == [rows[2]], "⌘-clicking the focused row selects it alone")
check(click(rows[2], command: true, focus: rows[0], visible: [rows[1], rows[2]]) == [rows[2]],
      "A focused row off the screen doesn't join")
check(click(rows[3], command: true, selected: [rows[0], rows[2]], focus: rows[0]) == [rows[0], rows[2], rows[3]],
      "⌘-click adds a row to a selection")
check(click(rows[2], command: true, selected: [rows[0], rows[2]], focus: rows[0]) == [rows[0]],
      "⌘-click takes a selected row out, the rest staying")
check(click(rows[0], command: true, selected: [rows[0]], focus: rows[0])?.isEmpty == true,
      "⌘-clicking the last selected row clears the selection, and the bar leaves")
check(click(rows[4], shift: true, focus: rows[1]) == Set(rows[1...4]), "⇧-click selects the run from the focused row")
check(click(rows[0], shift: true, focus: rows[2]) == Set(rows[0...2]), "upwards too")
check(click(rows[5], shift: true, selected: [rows[0]], focus: rows[4]) == [rows[0], rows[4], rows[5]],
      "⇧-click extends what's selected")
check(click(rows[3], shift: true) == [rows[3]], "With nothing focused, ⇧-click toggles the row")
check(click(rows[3], command: true, shift: true, selected: [rows[3]], focus: rows[0]) == [],
      "⌘⇧-click toggles, as ⌘-click does")
print("\(checks) block selection checks passed")
