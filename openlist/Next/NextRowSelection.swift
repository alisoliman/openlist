//
//  NextRowSelection.swift
//  openlist
//

import Foundation

/// What a click with ⌘ or ⇧ does to the selected rows on a screen
/// (MacDragSelect), as a list on the Mac does: ⌘ adds the row or takes it
/// out, the focused row joining it when nothing is selected yet, so the
/// second row ⌘-clicked brings up the select bar; ⇧ adds the run from the
/// focused row to it, or toggles the row when no row on show is focused.
nonisolated enum RowSelectionClick {
    /// The selection after the click, or nil for a plain click, which
    /// focuses the row and clears the selection instead.
    static func selection(after id: UUID, command: Bool, shift: Bool, selected: Set<UUID>, focus: UUID?,
                          visible: [UUID]) -> Set<UUID>? {
        guard command || shift else { return nil }
        let anchor = focus.flatMap { visible.firstIndex(of: $0) }
        if shift, !command, let anchor, let target = visible.firstIndex(of: id) {
            return selected.union(visible[min(anchor, target)...max(anchor, target)])
        }
        if selected.contains(id) { return selected.subtracting([id]) }
        var next = selected
        if next.isEmpty, anchor != nil, let focus, focus != id { next.insert(focus) }
        next.insert(id)
        return next
    }
}
