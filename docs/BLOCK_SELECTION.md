# Row selection and bulk actions

Select several tasks to change their dates, move them to a list or mark them done together. On Mac, you can also drag a selection onto a calendar day.

## Select tasks on Mac

Click a row, then ⌘-click another to select both. The round checkbox completes a task, so click the title or the space beside it to select. In a list document you can also use a task's grip.

| To do this | Use |
| --- | --- |
| Add or remove one row | ⌘-click, or X on the focused row |
| Add a range | ⇧-click the last row. The range starts at the focused row. With no focus, this toggles one row. |
| Move focus | ↑ or ↓, or K or J |
| Extend the selection | ⇧↑ or ⇧↓ |
| Select all visible tasks | ⌘A |
| Clear the selection | Esc, a plain click or the bar's close button |

Single keys work when you're outside a text field. Use them on **Today**, **Inbox**, **Upcoming**, lists, labels and search results. In **Calendar**, keyboard selection counts each task once and skips blocks hidden in a **+N** group.

## Change selected tasks

The bar at the bottom counts the selected rows on the page. Choose an action there or use a key.

- **Date** (D) changes open tasks. T and M set them for today and tomorrow.
- **Move** (L) opens the list picker.
- **Flag** (F or !) flags the whole selection. When all are flagged, it becomes **Unflag**.
- **Delete** (Delete) moves tasks and everything under them to **Trash**.

E completes open tasks and their open subtasks. A repeat rolls forward and resets its subtasks. To reopen completed tasks, select only those tasks and choose **Task › Reopen** (⌘D). Reopening a parent leaves completed subtasks alone. Use **Undo** (⌘Z) to reverse a batch.

In [Inbox](INBOX.md), Return files each selected task as suggested. A number from 1 to 9 files them all in the corresponding list.

## Drag on Mac

Drag a selected row, or its grip in a list document. The preview shows the first task and the count. The tasks move in display order, with their children.

- Drop on **Inbox** or a sidebar list to move there. Drop on a document line to place the selection before, after or inside it.
- Hold over **Calendar** in the sidebar until it opens. Drop on a day heading or column to change the day. Timed tasks keep their times. Openlist applies the date directly to a repeating task without asking about the series.

A document also remembers the line you're editing or lines selected by a paste or a link. **Format** and **Task** commands can act on those lines first. This selection stays separate from the bar.

## Select tasks on iPhone or iPad

Choose **Select tasks** from the page menu. Tap rows or drag down the right edge to select a range. Use the bottom bar to complete, date, move, flag or trash tasks. Completion, dates and flags apply to open tasks. Tap **Done** at the top to leave selection mode.

## For contributors

- `Workbench` tracks visible order and focus. `RowSelectionClick` handles modified clicks. Keep `Navigator`'s document selection separate. `NXSelectionBar` acts on visible IDs.
- `Workbench+Actions.swift` groups completions for Undo. Repeats advance immediately. Other rows allow cancellation before saving. `Store.setBulkCompletion` restores exact completion state on Undo.
- `Store+BulkActions.swift` validates the supplied rows and destinations, excluding trashed, erased and merged owners. Move only the outermost selected branches. Undo requires available rows and original destinations. Restore a destination's collapsed state only if the user hasn't changed it since. The UI can skip missing rows before calling `trashBlocks`, which validates the entire submitted set. Save failures roll back the transaction.
- `DragPayload` accepts up to 10,000 distinct block IDs from the same drag session. Reject malformed or foreign internal data, recheck destinations after loading and keep sidebar list drags separate. `Tools/verify-drag-types.py` checks both manifests. The block selection, drag payload, bulk action, Trash and Mac workflow checks cover these paths.
