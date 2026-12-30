# Capture

Add a task where you're working or send it to [Inbox](INBOX.md) to sort later. Try typing `Call the plumber friday 10am #calls ~15m` to set the day, time, label and estimate in one go.

- On Mac, press ⌘N, type a title and press Return. To capture over another app, press ⌃Space while Openlist is running.
- On iPhone and iPad, tap **+**, type a title and tap ✓. On iPad you can also press ⌘N to start.
- To [say a task](VOICE_CAPTURE.md), press ⌥⌘R on Mac or hold **+** and release it in place on iPhone or iPad.

## Type the details

Openlist removes highlighted details from the saved title. Include a task name too. Date recognition is on by default. On Mac, toggle **Edit › Read Dates as You Type**.

| Type | What it sets |
| --- | --- |
| `friday 6pm`, `in 2 weeks`, `every monday` | Day, time or repeat |
| `@Home`, `@Vienna trip` | The destination list, overriding the current choice |
| `#errands` | A label, created on save if needed |
| `!` on its own | A flag. `!high`, `!med`, `!medium`, `!low` and `!1` through `!3` all set the same flag. |
| `~15m`, `~2h` | An estimate, up to 28 days |

“Tonight at 8” means 20:00 today. “In 30 minutes” keeps the exact time, even across midnight. Try “every other Monday” for a fortnightly task or “every Mon, Wed, and Fri” for three days a week.

Openlist uses the first matching `@` and the longest complete list name. Unknown names and email addresses stay in the title. On Mac, if there's no matching `@`, a word like `#side-projects` can name the list **Side projects** when no label has that name. Use `@` for consistent routing across devices and pasted batches.

**Quick capture** on Mac and the mobile sheet suggest up to six lists or labels as you type. Tap a suggestion, or on Mac use ↑ and ↓ and press Tab or Return. Esc hides suggestions until the text changes. A full match hides them too. Choosing another list removes the typed list name.

If "Buy sun cream" picks up Sunday, tap the date summary on iPhone or iPad and choose **Keep "sun" as text**. That word stays literal for this draft. On Mac, reword the title or change the date. In the new-task row, choosing a date or repeat replaces the corresponding words. **Repeat › Never** clears a repeat.

## Add in place on Mac

Use **+**, ⌘N or, when you're outside a text field, N or Space. A new row follows the focused task or the last selected task where possible.

| Page | Where the task goes |
| --- | --- |
| **Today** | After the task in its list, for today or **Tonight** to match the row. Otherwise, at the top of Inbox for today. |
| A list or the Inbox document | After the task and its children, at the same level, or at the top. |
| **Inbox** | At the end of the filing queue. |
| **Upcoming** | Into the filtered list or Inbox. It uses the selected day or week, otherwise today in the current period or the first day of another period. **Someday** sets the task aside. Click a suggested label to remove it. |
| **Calendar** | Into Inbox for today if the displayed week includes it, otherwise the week's first day. |
| A label | Into Inbox with that label. |

A typed date overrides the page default. Sending a task to another list appends it there. Where there's no row, including **Lists**, **Activity**, **Trash**, **Settings** and meeting notes, ⌘N opens Quick capture.

Use **Flag**, **Deadline**, **Repeat** or **Add a note** (⌘↓, then ⌘↑ to return). **Say it instead** keeps your typed draft and starts voice capture for the row's destination.

Return adds and opens another row. ⇧Return adds and opens task details. Esc closes the row, keeping text, notes and choices for the next row, even on another page. Clicking away closes an empty row. Use ⌘Z to undo an addition. Use **Show** to find a task added elsewhere. Additions also appear in **Changes**.

When available, **Ask Openlist** in ⌘K answers questions on this Mac. Choose **Add as task instead** to use your question as the draft.

## Quick capture on Mac

Choose **File › Quick Capture…** or use the [widget](WIDGETS.md). The global shortcut defaults to on in release builds. Check **Settings › General › Quick capture** if ⌃Space is unavailable.

A fresh card starts in Inbox without a date. Tab and ⇧Tab cycle lists when suggestions are closed. ⌥Return switches between title and note. Return saves and closes. ⇧Return also opens the task. Esc, ⌘W or clicking away keeps the draft for five minutes. The [menu bar](MENU_BAR.md) has a separate field that defaults to today.

When opened over a supported browser, Quick capture tries to attach the front tab's title and web address as the source. macOS may ask permission for each browser. Press Option alone to toggle the attachment or click × to remove it. Supported browsers include Safari, Safari Technology Preview, Chrome, Brave, Edge, Arc and Vivaldi.

## Add on iPhone or iPad

The **+** button uses the open list, otherwise Inbox. **Today** and **Calendar** default to today, the timeline uses its day and **Upcoming** follows its filters.

On iPhone, hold and drag the dock's **+** between rows to choose a position or to a list's left edge to add a heading. To send a task straight to Inbox from another list, drag **+** onto **Drop for Inbox** in the dock. Let go when it fills in.

Use the toolbar for a date, list, label, flag or note. A date you pick overrides crossed-out date words. Hold **Date** to clear the date or deadline without deleting what you typed. Openlist trims trailing space from notes.

Return adds and keeps the sheet open for another task in the same list, with **Undo**. Tap ✓ to add and close, or **Done** when the field is empty after adding. To pause, choose **Cancel › Keep for later**.

## Paste several tasks

Paste at least two unfinished lines. Openlist removes common bullets, numbers and checkboxes, skips blank and checked lines, and reads each task's details separately. With fewer than two unfinished lines, the paste stays text. On Mac, ⇧⌘V pastes lines as one.

- The Mac new-task row **saves immediately** on paste or drop. The lines inherit the page's defaults. Choices made for the typed task stay with that task.
- Quick capture and the mobile sheet show rows for review. Press Return on Mac or tap ✓ on mobile to save them.

Your typed title stays in place. One **Undo** reverses the batch. On Mac, it also folds any headings the paste opened.

## Share from another app

On Mac, select text or a link and choose **Services › Add to Openlist**. Review it in Quick capture before pressing Return. A bare web address goes in the note, leaving the title for you to type.

On iPhone or iPad, choose **Add to Openlist** in the share sheet. Edit the text or the suggested title, such as "Read: Vienna guide". The task keeps the page title and link as its source. Choose a list and **Today**, **Tonight**, **Tomorrow**, **Next week** or **Someday**, then tap **Add**.

Openlist imports pending shares when it next comes forward, with one **Undo**. A chosen active list wins, followed by a typed `@list`, then Inbox. A typed date overrides the default **Someday**. Relative days count from when you shared. Failed saves wait for another attempt.

## For contributors

`CaptureParse`, `CaptureDraft.swift` and `Store+Capture.swift` handle parsing, suggestions and per-task saves. Compare `NextNewTask.swift` with `QuickCaptureView.swift` for paste behavior. The Dev build defaults the global shortcut to off. The share extension reads the last widget list snapshot and queues `SharedCaptures` in the App Group without opening the library. Unsigned builds lack that shared container. See the capture, shared logic and iOS checks.
