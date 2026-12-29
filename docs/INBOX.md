# Inbox

Inbox holds tasks and notes until you choose a list. Filing moves a task with its subtasks, notes, attachments, labels and history. **Undo** puts the whole branch back.

Open **Inbox** in the sidebar or dock, or press ⌘3. Giving a task a date, repeating it, completing it or reopening it leaves it in the same list.

## File on Mac

Click the keyboard button beside **+** for Inbox shortcuts, even when the queue is empty. Use ↑ and ↓ to move through captures, oldest first. Each shows its age and, when available, where it came from. The open card suggests a list and sometimes a day. Press ⇧Return to edit its note.

| Key | Action |
| --- | --- |
| Return | Accept the suggestion. With several tasks selected, apply each task's own suggestion. |
| 1–9 | File in the numbered list, keeping the existing date. |
| D | Change the date. |
| S | Snooze until tomorrow. ⇧S snoozes until next week. |
| Delete | Move to **Trash**. |

**File all as suggested** files every task with a suggestion. One **Undo** (⌘Z) reverses the batch. If a task changed during filing, Openlist may skip it.

Standalone notes appear below the captures. Opening a search result in a note shows the Inbox document, where the list's completed-task setting applies. Open branches come first and children stay with their parents. Meeting notes waiting to be filed have their own **File** menu. Choose a parent list or **Keep as a List**.

## File on iPhone or iPad

Inbox shows captures under **Added today** and **Earlier**, newest first. The line under each task says where it came from and when. Expand a task to see its subtasks. The whole branch counts as one task to file.

- Tap **File 3 tasks** in Inbox, or **3 to file** on **Today**, to go through them one at a time, oldest first. The number depends on your queue.
- On a card, tap the list or day to change it. If you have no lists, tap **New list**. Swipe right or tap **File** to accept.
- Swipe left or tap **Snooze** for tomorrow. Hold **Snooze** for **This weekend**, **Next week** or **In a month**.
- Before changing a suggestion, tap the sparkle for **File all as suggested**. **Undo** reverses the batch.
- To file a single task from Inbox, tap the folder beside it. If it has a date or subtasks, hold the row and choose **Move to list…**.
- **Reviewed** holds tasks you skipped, or only gave a date, while filing. When nothing else is left to file, tap **Review again** to go through them. Relaunching also puts them back in the queue.
- **Snoozed** shows when each task comes back.
- Tap **Review 3 undated tasks** under **In your lists** to choose dates for tasks in their current lists.
- Use **⋯ › Select tasks** for [bulk actions](BLOCK_SELECTION.md).

### Remove an undated task

On the **No date** screen, pull the card down from the top of the page until **Release to move to Trash** appears. Let go to move the task and its subtasks to **Trash**, or slide back up to cancel. You can also tap the trash can or press ⇧⌘D. **Undo** brings the card back.

If you're reading a long note, scroll back to the top first. Then start a new pull on the card.

## Suggestions and counts

Openlist matches words in the title to list names and other tasks. If there's no clear match, it favors the list with the most captured tasks. It keeps an existing day or **Someday**. Otherwise it looks for a date in the title, then the note.

An open parent and its subtasks count once. An open task under completed parents counts separately. Standalone notes don't count. On Mac, the sidebar, **Inbox** and **Today** also count meeting notes awaiting filing. [Widgets](WIDGETS.md) count tasks only and can still include tasks set aside for the session.

Snoozing removes a task from filing, counts and undated review until the chosen day across synced devices. It doesn't schedule work for that day. To bring it back early, use **Undo** or choose **Stop Snoozing** in task details (**Stop snoozing** on iPhone and iPad).

## For contributors

`NextLibraryCore.swift` builds the queues. `InboxFiling.swift` supplies suggestions. Compare `Workbench+Inbox.swift` with `FilingScreen.swift` and `TriageSession.swift` for batch Undo and session state. Snoozing uses `Block.deferredUntil`. Preserve opaque `inboxMembershipData` through sync and backup without using it to decide what belongs in Inbox.
