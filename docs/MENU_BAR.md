# The menu bar on Mac

Click the Today ring in the menu bar to add a task, check off work or start Focus. The panel leaves your current app active. Press Esc, click outside or switch apps to close it.

## Use the panel

- Type in **New task** and press Return. Tasks go to Inbox for today unless you [type a list or date](CAPTURE.md). Unfinished text waits when you close the panel. The ⌃Space hint appears when the global shortcut works.
- Click ▶ in **Up next** to start Focus in the main window. Use **Pause** or **Resume** during work. Click the Focus task's title to return to Focus.
- Up to six other tasks follow, with **Tonight** last. Click a title to open it or a red deadline to change it. Click a circle to finish a task. Click again before it disappears to cancel, or use **Undo** in Openlist.
- Click the remaining count for **Today**, the panel's ring for **Activity**, or **Open Openlist** (⌘O) for the main window.

The ring tracks today's progress and appears by default. Hide it in **Settings › General › Show in menu bar**. Shrinking Focus to the menu bar keeps it visible anyway. The timer counts down the round or break and holds when paused.

The Dock icon fills as you finish tasks, even if you hide the menu bar ring. Turn it off in **Settings › General › Show Today’s progress in the Dock**. On iPhone and iPad, the [Today widget](WIDGETS.md) shows this progress. The app icon badge is off by default.

## For contributors

`NXMenuBarItem` refreshes on saves, at midnight, when the Mac's time zone or clock changes, and every second during a running Focus clock. Closing the panel releases its views and keeps `NXMenuBarDraft`.
