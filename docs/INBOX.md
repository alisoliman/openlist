# Inbox

Inbox is the system capture document for new, unorganized tasks and notes.
Filing an item into a list moves its whole branch out of Inbox. The same identity,
rich text, notes, nested tasks, attachments, labels and history remain intact.
Native Undo returns the branch to its original location.

A due date, completion, recurrence or reopening does not change ownership.
Completed visibility uses the existing per-list preference; pending branches
appear before completed branches, without separating children from their parent.
The sidebar counts the tasks still to triage, as the design does: tasks filing
set aside or only dated, and subtasks under an open task, which go with its
card, are left out. Those set aside count again once **Review what you
skipped** or a relaunch starts filing over. The widgets count as the sidebar does, subtasks
under an open task left out, though they can't see what the card set aside in
the window.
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

The iPhone's Inbox (`PhoneInboxList`) is the first of the lists, opened as a
document: the tray beside its name, **File N tasks** as its one ink button,
then the captures, newest first, each with where and when it came in, and the
snoozed ones at the end with the day they're back. Today's **N to file** opens
the same filing. Filing (`PhoneInbox`, `OpenlistiOS/Features/Triage/FilingScreen.swift`)
deals the captures one at a time, oldest first, on a card: where it came from,
its title and note, and **✦ Suggested** with the Mac's suggestion as list and
day chips, which a tap changes, over **‹ Snooze**, "Tap to change" and
**File ›**. A swipe right files the card and a swipe left snoozes it until
tomorrow; holding Snooze offers tomorrow, this weekend, next week or a month
on. Each filing is one step with Undo in the tray; **✦ File all as suggested**
files the captures one after another as one step, and "Everything's filed"
fades in once the last has gone. The Inbox's ⋯ has **Select tasks**, to mark
several done, date, move or delete them at once; **N without a date in your
lists**, which deals the lists' open tasks with no day (and not planned,
deferred or snoozed) on the same card, its list kept and File giving it the
day picked; and **Review what you skipped** for captures set aside with
nothing to file.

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

Both follow the Openlist 2030 canvas ([the plan](design/openlist-2030/PLAN.md):
`MacInbox`, `PhoneInbox` and `PhoneInboxList`); `openlist/Next/NextInbox.swift`
draws the Mac's.
