# Capture

New tasks start in a capture: on the Mac, a new-task row where you are (⌘N,
Space or a page's **+**, below), Quick Add floating over any app (⌃Space or
a widget), the menu bar panel's **New task**, which adds to Today
([The menu bar](MENU_BAR.md)), the iPhone's Capture sheet (the dock's **+**), or by
voice ([Voice capture](VOICE_CAPTURE.md)). Each saves into the list it's
aimed at, the Inbox unless a list's page opened it.

## New task in place (Mac)

⌘N, Space while nothing is being written, or the **+** in a page's header
opens a white card row where you are (`openlist/Next/NextNewTask.swift`):
under the focused row, in its section, or at the top of the page. Its task is
for that place:

| Page | The row opens | Its task |
|---|---|---|
| Today | under the focused row, or at the top | in that row's list, right after it (else the Inbox's first line), for today; in Tonight, for tonight |
| A list (or the Inbox as a document) | under the focused line, past the lines under it, or at the top | that list, right after the line, at its level (else its first line) |
| Inbox | at the end of the captures, where a new one lands | the Inbox |
| Calendar | at the top of Not planned yet | the Inbox, for the day in view (today while the week shows it, else its first day) |
| A label, Tasks | at the top | the Inbox (Tasks: the one list its sentence picked), with the label |

Lists, Activity, Trash, Work, Settings and a meeting's notes have no rows to add
among: ⌘N there opens Quick Add. The title reads tokens as every capture does,
each turning secondary over a dotted rule, with a moment's wash as it's read;
chips say what they set (the day, the list in its colour, labels, a repeat, a
red deadline). After them: **Flag** (or `!`), **Deadline** (the date panel in
deadline mode), **Repeat**, **Add a note** (⌘↓, ⌘↑ back) and **Say it
instead**, voice capture for the same list and day. Keys:

- **↵** adds the task and opens another row under it; **⇧↵** adds it and opens
  its details. Tokens alone add nothing.
- **esc** closes the row: an empty one goes; what's written, or a flag,
  deadline, day or repeat set, is kept for the next ⌘N, on any page. A click
  away from an empty row closes it too.
- **Paste lines** (⌘V, Edit ▸ Paste, the field's menu or a drop) to add one
  task a line, in order, where the row is, with one Undo that also folds again
  any heading the paste opened; ⇧⌘V pastes them into the title as one line.
- **Repeat** and the date panel's day replace a repeat or day typed in the
  title, whose words go; **Never** clears a typed repeat.

Each task added has its Undo and a line in Changes; the toast shows only when
it went somewhere off the page (with **Show**). A quiet line at the foot of
each page says "**Space** or **⌘N** opens a row where you are · **⌃Space**
captures from any app · paste lines for many tasks". Ask Openlist is in ⌘K: it
offers **Ask Openlist** for what's typed (first when it reads as a question)
and answers in its panel, on this Mac.

## What the words say

What's typed is read as it's typed, each token tinted, and the chips under the
field show what Add saves:

| Typed | Saves |
|---|---|
| `friday 6pm`, `in 2 weeks`, `every monday` | The day, time and repeat, while Settings reads dates from text |
| `#errands` | A label; one nobody has yet shows as **New #errands** before Add makes it. On the Mac, a `#word` no label goes by but a list does (`#home`, `#side-projects`) names that list |
| `@Groceries`, `@Japan trip` | The list it goes to, in place of the one picked |
| `!` on its own | The flag; `!high`, `!med`, `!low` (`!3`–`!1`) flag it too, as there are no priority levels |
| `~15m`, `~2h` | The estimate |

An `@` names a list by its whole name, spaces and all, the longest name it can
be; a name nobody has, or an address like `bob@home.com`, stays text. "Buy milk
to @Groceries" saves "Buy milk". Picking another list, by its chip or Tab, takes
the token out of the text.

While an `@` or `#` is being typed, the lists or labels it could become show
under the field, those whose names start so first. On the Mac ↑ and ↓ move
through them and Tab or Return takes one; Escape puts them away until the text
changes. On the iPhone a tap takes one. A name typed in full suggests nothing,
so Return adds the task as typed.

## Words read wrongly

A word read as a date, a label or a list by mistake goes back to being words:
"Buy sun cream" reads *sun* as Sunday. On the Mac a click on its chip keeps it
as text; on the iPhone, its chip's menu, or the date chip's, has **Keep “sun”
as text**. It stays in the title, wherever it's typed in this capture, and
the rest is still read: "Buy sun cream fri" is then due Friday.

## A note

On the Mac, **Add a note** or ⌘↓ in the new-task row opens a note line under
the title (⌘↑ goes back), and in Quick Add ⌥↩ opens it and goes back; on the
iPhone, the Capture sheet's note button. The note is saved with the task,
without trailing space, and a capture put aside keeps it.

## Several at once

- **Paste a list.** Lines pasted at once wait as rows, a task each, read for
  their own tokens, `@list` included; bullets, numbers and boxes go, and items
  ticked done (`[x]`, ✓) are left out. Add (Return on the Mac) adds them all,
  with one Undo, and what was typed stays in the field. A single line pastes as
  words; on the Mac ⇧⌘V pastes lines as one.
- **Add another.** On the Mac, ↵ in the new-task row adds and opens the next
  row under it; in Quick Add ⇧↩ adds it and opens it in Openlist. On the iPhone Return
  adds and clears the field for the next task, aimed at the same list, saying in
  the sheet what it added, with Undo; **Add** adds and closes, and **Done**
  closes once the field is empty.

## From other apps

- **Mac:** select words or right-click a link in any app, then Services ▸
  **Add to Openlist**. Quick Add opens with them as the title and a link as the
  note, to edit, aim and add; nothing is saved until Return.
- **iPhone:** the Share sheet's **Add to Openlist** (`PhoneShare`) is a card
  on the sheet iOS presents share extensions in (iOS ignores a full-screen
  presentation, so the page behind doesn't show): a page becomes "Read: <its title>", text the
  words shared, to edit; a page's address shows under it and stays with the
  task as where it came from (Share sheet, with the page's title and link).
  Its chips choose the list (the Inbox until changed, from the lists the app
  last published for its widgets) and the day (Someday until changed: Today,
  Tonight, Tomorrow, Next week). It's left in the App Group, and the app files
  it the next time it comes forward, into the list chosen, else the one an
  `@` in the words names, else the Inbox, on the day chosen (a day typed in
  the words wins over the chip's Someday), with one tray and Undo for
  everything shared meanwhile. The extension never opens the library.
  Unsigned builds have no App Group and say so.

## Checks

`./Tools/run-capture-checks.sh` covers the grammar (lists, words kept as text,
notes, the triage edit line); `./Tools/run-shared-logic-checks.sh` the draft's
suggestions, pasting, destinations and Snooze. `./Tools/run-ios-checks.sh`
includes `CaptureTriageUITests`, and verifies the embedded share extension.
