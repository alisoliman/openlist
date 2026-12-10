# Inbox

Inbox is the system capture document for new, unorganized tasks and notes.
Filing an item into a list moves its whole branch out of Inbox. The same identity,
rich text, notes, nested tasks, attachments, labels and history remain intact.
Native Undo returns the branch to its original location.

A due date, completion, recurrence or reopening does not change ownership.
Completed visibility uses the existing per-list preference; pending branches
appear before completed branches, without separating children from their parent.
The sidebar counts the tasks still to triage, as the design does: tasks the card
kept for later or scheduled, a repeating task that **Already done** rolled to its
next date, and subtasks under an open task, which go with its card, are left
out. Those the card set aside count again once **Review kept tasks** or a
relaunch starts triage over. The widgets count as the sidebar does, subtasks
under an open task left out, though they can't see what the card set aside in
the window; the menu bar counts every open task owned by the system Inbox.
Standalone notes remain visible and do not inflate task counts.

On the Mac the Inbox opens as the Openlist 2030 page (MacInbox): "3 captures
to file" and **File all as suggested**, then each capture with where it came
from ("Share sheet · 2 h ago", "Voice · Yesterday", "Quick capture · Mon").
The selected one opens into a card with its suggestion, **✦ Home · Mon 7 ↵**:
the list the task's words point to (the one whose name the title says, or
whose tasks share its words), else the list captures are most often filed
into; and the day the task already has, else a date its title or note says.
The other lists follow, keyed 1–9, then Snooze until tomorrow and Trash. ↑↓
move, ↩ files as suggested, 1–9 into the list keyed, D opens the date panel, S
snoozes and ⌫ trashes. Each is one step, which the toast's Undo (or ⌘Z) takes
back, selecting the capture again; File all files every capture with a
suggestion as one step. The Inbox's notes show as text under the captures.
The Inbox shown as its document, which a search hit in its notes opens, keeps
the document's own view.

## Snooze

Snooze puts a capture away until a day: it leaves triage's queue, its counts (the sidebar's, the
dock's badge and the widgets') and No date's pass, and comes back by itself
that morning, on every device, as `Block.deferredUntil` syncs with the task.
It isn't planned for that day, so it doesn't land on Today as well. Rows show
the day it's back; Stop snoozing on the iPhone's task page, or **Stop Snoozing**
under the "Snoozed until" chip in the Mac's task details, brings it back at once, as Undo does.

## iPhone

The iPhone's Inbox opens triage from **Triage one by one**: a card at a time,
each with **Delete**, **Already done**, **Snooze** and **Later**. A switch at the
top picks the pass. **Inbox** takes each capture, oldest first: pick a list, a
day or both, and **Next** files it in one step. The list its words point to
leads **Move to** with a sparkle; past eight lists, **More** finds any list by
name, nested ones by their path. A tap on the title edits it, tokens and all:
the title, repeat, labels, priority and estimate are written at once, with
Undo, and a day or `@list` it names is picked on the card for Next. The ⓘ button
opens the task's page over triage; Back returns to the card. **No date** takes
the open tasks in your lists that have no due date and aren't planned, deferred
or snoozed to a day, in the lists' order, a subtask going with its open parent.
A day's chip, or the date picker's **Set**, dates a No date card at once, with
Undo in the tray. **Snooze** offers tomorrow, the weekend, next week, a month
on or a date; **Later** skips a card until triage goes over what it kept or the
app relaunches. Under the captures, snoozed ones wait under **Snoozed** with the
day they're back, and **N without a date in your lists** opens the No date pass,
also once the Inbox is empty. **Select** (the ✓ in the top bar) picks several
captures to mark done, date, move or delete at once; moving picks the list in
the same searchable list as **More**, which a row's **Move to list** opens too.

## Compatibility

The old independent selected-task queue and its Add/Remove commands are removed.
Existing list-owned tasks remain in their lists. Existing Inbox content retains
its IDs and hierarchy. No task is copied, deleted or relocated during upgrade.

`Block.inboxMembershipData` remains an inert optional storage field solely for
CloudKit schema and lossless backup/restore compatibility. Runtime code never
interprets it or writes a new selection. Unknown payloads are retained byte for
byte; new content and copies have nil. The former codec lives only in test
fixtures that exercise earlier backup formats.

## Design

The triage card and its groups follow the Openlist Next v2 design in
[docs/design/openlist-next-v2](design/openlist-next-v2/); `openlist/Next/NextInbox.swift`
draws them.
