# Task history

A task's history shows how it was created and what has changed since, so you can see when it moved, was finished or was reopened.

## See a task's history

On the Mac, open a task and look under **History** in its details. It shows the latest three lines. **Show all** opens the rest, and **Show older** loads 50 more changes at a time.

On iPhone and iPad, open the task's **⋯** menu and choose **Task history**.

History includes:

- how the task was created or captured
- title, date and deadline changes
- moves between lists
- completing, reopening and undoing a completion
- moving to Trash and restoring
- adding a label, a flag or a note

Undo doesn't erase the earlier entry. It adds a new one. Undoing an AI client's edit, move or completion in its review is different: that change's entries go too. Labels and notes are recorded only as changed, without what they said before. Older entries may have less detail.

When you finish a repeating task, one entry covers both the completion and its next date. Subtasks finished with their parent get entries of their own.

## See recent changes across Openlist

On the Mac, choose **View › Changes**, or type `Changes` in **⌘K**. **Show Earlier Changes** goes further back.

For finished tasks by day, see [Activity](ACTIVITY_HEATMAP.md).

## Review an assistant's changes

When a connected assistant changes tasks, **Today** on the Mac shows **Review 1 change**, or the number waiting. Open it to undo one change, or choose **Undo all** or **Keep all**. You can leave it closed and carry on.

This covers tasks an assistant adds, edits, moves, completes or puts in Trash. Changes to lists, labels, notes in a list and times on the calendar aren't listed there.

Task rows don't show the assistant's name. Point at the review line to see it. A change waiting for review also names the assistant in the task's history, such as "Moved to tomorrow by Claude".

## Keeping and clearing history

History has no time limit. It stays when a task or list is deleted. It can contain old titles, list names and dates.

It's stored in your library and syncs if you use iCloud. [Library backups](LIBRARY_BACKUP.md) include it. Markdown exports don't.

To remove it, open **Settings › Data and sync** on the Mac and choose **Clear All Activity History…**. This clears Changes, the Activity heatmap and every task's history, on synced devices too. Your tasks stay, and each still shows when and how it was created, because the task itself records that. AI changes waiting for review stay until you keep or undo them. **Delete Everything…** also removes history.

## For contributors

`ActivityEvent` stores each entry, with optional before and after details in `changeData`. `Store+Activity` creates them and `NXTaskHistory` words them on the Mac. The artboard is `MacTask`.

Keep these true:

- An event records only what was saved. Never rebuild missing details from the task's current state. Unreadable details fall back to the saved text.
- A task change and its history save in one transaction. A save with no tracked change adds no event.
- A line in a list document is one entry, written after you leave the line. Its text saves as you type. A new line left empty adds no entry.
- `Store` controls saving, and context autosave is off. Editor text saves after a short pause. Explicit actions, leaving a field, closing details and quitting save at once.
- A failed save keeps the edits for another try. Its events are excluded before paging and removed before the next save. Quitting stops if the last save fails.
- Assistant and capture changes save earlier edits first, and roll back only their own changes on failure.
- Task history filters by task before applying its limit, and orders equal times by event ID.
- Reading earlier values looks up only changed tasks and their lists, never the whole library.
- Trash must keep events. Clearing them is always a person's choice.

```sh
./Tools/run-task-history-checks.sh
```
