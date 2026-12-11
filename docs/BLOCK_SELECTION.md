# Row selection and bulk actions

On Next screens (Today, a list, the Inbox, Tasks and search results, labels),
and on the task lines of a list document, ⌘-click adds a row to the selection
or takes it out, the focused row joining it when nothing was selected yet, as a
list on the Mac does; ⇧-click selects every row from the focused one to it (or
toggles the row when none is focused); **X** toggles the focused row, and ⌘A
selects every visible row. In a document the click can be on a task line's
text, beside it or on its grip; the page publishes its task lines as its
visible rows, so the same selection and bar act on them. Plain click focuses a
row and clears the selection; Escape clears it too, before it closes the task's
details. A task's round checkbox still means completion. Selected rows sit in a
grey well (radius 11), a step darker than the pointer's hover well
(MacDragSelect).

While rows are selected, the select bar rises at the foot of the page on a
spring: a glass capsule with "3 selected", whose count rolls, then **Date**
(D, the date panel, rising from the bar), **Move** (L, ⌘K's Move to list…),
**Flag** (! or F) and **Delete** (⌫, to Trash), and esc. It leaves as the
selection clears. Each acts on the whole selection as one change, reported in
the tray with Undo. The page's hint line then says "⌘-click or ⇧-click to
select. Drop on a list to move, on a Calendar day to plan.", risen over the bar.

A row drags with the rows selected alongside it, in screen order (on a list
page, by its grip). The drag lifts a white card turned 2° with the first task
and an ink badge counting the rows; the rows keep their places. A list in the
sidebar under it is outlined 1.5pt in the ink as the drop target, and dropping
there moves the rows into it. Held over Calendar in the sidebar, the drag opens
the Calendar, where a day (its head or its column) is outlined the same way and
dropping plans the rows for that day, each timed one keeping its time; a
repeating task's occurrence moves there as any change of its date on the Mac
does, without asking whether the repeat should follow. Both come with the
tray's Undo. A row also drags onto a line of a list document, to
move there.

Apart from that row selection, a list document keeps a scoped selection of its
own in the Navigator: the line being written, or the lines a reveal or a paste
leaves selected, which the Format and Task menus act on first until the caret or
focus moves on. It never feeds the select bar. A line's grip drags it with the
rows selected alongside it.

## Files

`Next/Workbench.swift` owns the row selection, focus and visible row order, a
document's task lines included, and `RowSelectionClick` in
`Next/NextRowSelection.swift` what a ⌘- or ⇧-click does to it;
`Next/NextBars.swift` draws the select bar, `Next/NextRow.swift` the rows and
the lifted card (`NXDragCard`), `Next/NextDocument.swift` a document line's
clicks and grip, and `Next/NextCalendar.swift` a day taking dropped rows. `Model/BlockSelection.swift`, through
`Services/Navigator.swift`, holds the list document's scoped line selection.
`Services/DragPayload.swift` carries and validates multi-root drags, and
`Next/NextSidebar.swift` and the Calendar accept them.

## Store invariants

Done and Reopen are explicit operations. Done completes each selected task
through `Store.toggleCompletion`, a repeat at once and the rest when the undo
window ends, grouped as one Undo for the batch. Reopen uses
`Store.setBulkCompletion`, whose one Undo restores each task's completion
exactly. A drag move uses `Store.moveSelection`: it preserves the selected
display order and descendants, and registers one move Undo.

Trash goes through `Store.trashBlocks` with the selected tasks that still exist
and everything nested under them, in one transaction with one Undo. It is not
all-or-nothing across the selection: a row trashed or erased since it was
selected is skipped and the rest go to Trash.

`setBulkCompletion` and `moveSelection` snapshot the selection first, excluding
retained and permanently erased blocks, retained lists, and merged list aliases
before selection, hierarchy, completion or move validation, and reject the
whole action if any selected row is unavailable. A raw alias is never accepted
as an available document owner. Move Undo requires its affected content and
original parent/list destinations to remain available; older Undo cannot
revive Trash content. A failed save rolls back the whole bulk action, Trash
included.

`moveSelection(... expandsParent: true)` expands a collapsed destination in the
same save as a positional move. One move Undo/Redo includes that expansion only
while its expected collapse state remains unchanged; later explicit collapse
choices are preserved.

Versioned drag payloads carry a per-Navigator session nonce. A document line
and a sidebar list take only those: an older single-row UUID payload and
malformed internal payloads are rejected, never inserted as text or moved. Drop handlers recheck the target model before
dispatching a mutation, so a target deleted during payload loading produces an
unavailable-target notice and no partial drop. A sidebar list drags on a
private type of its own, `app.openlist.list-drag`, which only the sidebar takes,
so a document line neither takes it in as text nor marks a drop for it. Both
app manifests export `app.openlist.block-drag` and `app.openlist.list-drag` as
`public.data`; `Tools/verify-drag-types.py` checks both manifests, and the Dev
and Release verifiers run it on the built Info.plist.

## Checks

`Tools/run-block-selection-checks.sh` covers the document selection's scope
and what ⌘- and ⇧-clicks select,
`Tools/run-drag-payload-checks.sh` malformed, cross-session and manifest cases,
`Tools/run-bulk-action-checks.sh` bulk completion, moves, multi-list Trash and
its Undo, stale selections and destinations, save failures and separate-process
reopening, `Tools/run-trash-checks.sh` the `trashBlocks` path the select bar's Delete
takes, including trashing several roots as one change, and
`Tools/run-mac-2030-checks.sh` the select bar's keys, a drop on a list or a
Calendar day and their Undo through the app's own Workbench.
