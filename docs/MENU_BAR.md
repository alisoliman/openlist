# The menu bar (Mac)

With Settings › General › **Show in menu bar** on, Openlist's menu bar item is
the Today ring (`MacMenuBar`): a 15-point ring whose pie fills as the day's
tasks are done, the same count as the sidebar's Today ring. While Focus runs,
its time left shows beside the ring in tabular digits ("18:42"). Focus
shrunk to the menu bar keeps the item there even with the setting off.

A click opens the panel under it, growing from the item (a fade with Reduce
Motion); a click elsewhere, Esc or another app taking the keyboard closes it.
It doesn't make Openlist the active app.

- **Today**, with the ring (a click opens Activity) and **Open Openlist**
  (⌘O).
- **Up next**, as Today says it: "Next · 14:00 · 90 min" and its title, with
  the ink ▶ that opens Focus on it in the window. Work under way reads "Now ·
  until 15:30" with Pause; while Focus is on it, its title brings Focus back.
- Today's open rows, Tonight's after them, up to six, with "N more in
  Today" for the rest. The checkbox ticks a row off as the window's rows do,
  with the dwell in which a second click takes it back, and Undo; the title
  opens the task in the window; a timed task shows its time.
- **New task**: Return adds what's typed to Today, read as capture reads it
  (`@list`, dates and the rest), and the window's Undo takes it back. The
  ⌃Space cap shows while Quick capture's shortcut is on.

The item is AppKit's own `NSStatusItem` (`NXMenuBarItem`,
`openlist/Next/NextMenuBar.swift`), redrawn on saves and each minute, and each
second during Focus, so the window's scenes never redraw with it.
