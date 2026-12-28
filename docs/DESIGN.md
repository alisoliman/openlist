# Design

How Openlist looks, moves and reads on the Mac, iPhone and iPad, in widgets and
in the Live Activity. It is the owner's taste, written down. Read it before you
add or review a screen, a colour, a word or an animation.

If this page doesn't settle a question of taste, show the owner before you ship.

- **Artboards:** [`docs/design/artboards`](design/artboards) holds the design
  for each screen. Comments in the code name them, such as "(`MacInbox`)". Where
  an artboard and this page differ, this page is right.
- **Mac code:** `openlist/Next/NextTheme.swift` (colour, type), `NextMotion.swift`
  and `NextKit.swift` (controls).
- **iPhone and iPad code:** `SharediOS/OLTokens.swift` (colour) and
  `OpenlistiOS/Design/` (type, motion, components). Debug builds show every
  component in Settings › Component gallery.
- **Widget code:** `OpenlistWidget/Design/`.

## The taste

Calm, and light on the eye. Someone between commitments glances at the screen,
sees the next thing to do, and nothing competes with it. Ink on a soft grey page
does nearly all the work, and size, weight and space say what matters. Openlist
is as restrained as Linear, as roomy as a page of notes, and feels like it came
with the device.

### Reach for

- **Size, weight and space** to show what matters, before a colour, box or line.
- **Ink for the main action.** One filled button on a screen. The rest are quiet.
- **A row that says little:** the title on the left, and when on the right.
- **The system's own controls,** menus and gestures, before you build one.
- **A symbol alone** when its meaning is plain, with its name and key in the
  tooltip and for VoiceOver.
- **Changing things where they are.** Tap a date to move it. Drag the **+** to the
  spot where the task belongs.
- **Details on request.** History starts closed, optional detail goes in help, and
  active filters stay visible after their controls close.
- **A page, not a form.** A task is its title, one quiet line of facts, then room
  to write.

### Turn down

| Not this | But this |
| --- | --- |
| An accent hue: lavender, gold, honey, ochre, cream | Ink |
| Coloured symbols or tiles for places in the sidebar and dock | Ink. A list keeps its own colour |
| Red for a planned day that has passed | The day, in grey. Red is for deadlines |
| Priority levels | One flag |
| Emoji as list icons | A progress ring, or a symbol in the list's colour |
| Glass on the page itself | Glass on what floats over it |
| Serif or rounded titles, SF Mono for times | SF, with tabular digits |
| Badges, states and names crowding a row | The title, its date and its deadline |
| A label that repeats the screen, or a subtitle that describes it | Nothing, or a fact: a count, a date |
| "Are you sure?" | Do it, and offer Undo |
| Notes above a task's date and list | Those facts first, then the notes |
| A text box that is always there, or a search button on each page | **+**, **⌘K**, or pull down |
| Uneven dividers, or a menu that looks like plain text | One hairline, and arrows on the menu |

### Judge a screen

1. **Look for half a second.** What you saw first should be what the screen is for.
2. **Cover each thing in turn.** If nothing is lost, take it out.
3. **Read every word.** Cut what repeats the screen, explains it or fills space.
4. **Compare it with its neighbours** and with the same screen on the other device:
   the same margins, order and words.
5. **Try it for real:** dark, larger text, Increase Contrast, Reduce Motion, and the
   keyboard alone.

## Principles

- **Today comes first.** A screen shows what's needed now. Everything else waits
  in its list.
- **Colour means something:** a list's or label's own colour, a calendar's, or red
  for a deadline. Nothing else has a hue, apart from the small green cloud that says
  iCloud is up to date.
- **One of each thing.** One flag, one **+** that adds wherever you are, one word per
  action on every platform.
- **Everything can be undone.** Actions happen at once and offer Undo. Only
  permanent deletion asks first.
- **Say it once.** A row doesn't repeat its group's heading.

## Planning model

### When and Deadline

**When** is the day you plan to do a task. A planned day that has passed isn't
an error, so it's never red. **Deadline** is the day it's due, shown as red words
("Due Mon"). It's the only red in a row.

**Tonight** is the evening of a planned day and has its own section at the end of
Today. **Someday** shows unscheduled tasks. Choosing **Someday** in the date
picker clears the planned day and tells Inbox you set the task aside on purpose.

The date picker shows common choices alongside the full month. Choose the month
name to jump to a different month or year. Browsing leaves the saved date alone.
Choosing a day keeps each task's time. In the clock editor, **Set** saves the
day and time together. **Clear** affects only the active date. A deadline takes
a whole day. Typing a date previews it before Return.

On Mac, **D** opens the picker for the selected task. **Repeat** and **Reminder**
use the same panel. Back returns to the month you were browsing.

### Task actions

On Mac, right-click and the row's **More** button open the same native menu.
The checkbox, date and flag stay on the row where they fit. The menu offers
Focus, a separate window, moving, copying a link, duplicating and Trash.
A selection offers only actions that work on the group. Calendar blocks keep
their own actions for moving or removing a session. Planning options, text
exports and templates live in the task's details.

On iPad, **Change date…** in the context menu opens the row's date picker.
On iPhone, a long press keeps the shortcuts for moving a task with one hand.

### Source

A task remembers where it came from: the Share sheet, voice, quick capture, a web
page, a meeting or an AI client. The Inbox says so under the title, and the task's
details link back to it.

### List icons

A list is drawn as a progress ring in its own colour. A symbol can replace the
ring. Emoji saved by earlier versions stay in the data so they sync, but aren't
drawn. The Inbox is a tray in ink.

## Colour

Views use role tokens, never a colour value. The Mac's are in `NX`
(`NextTheme.swift`). The iPhone's are `OL` (`OLTokens.swift`), and
`Tools/derive-design-tokens.py` derives them from one base:

```sh
python3 Tools/derive-design-tokens.py --write     # rewrite OLPalette.swift and OLTokens.swift
python3 Tools/derive-design-tokens.py --report    # each token's worst contrast
python3 Tools/derive-design-tokens.py --markdown  # every token in a table
```

The main roles, with the iPhone's values. The Mac's are the same or a step away:

| Role | Light | Dark | Use |
| --- | --- | --- | --- |
| Ground | `EEECE9` | `000000` | Every page |
| Card | `FFFFFF` | `1C1D20` | Sheets, panels and raised cards |
| Well | ink at 5% | white at 7% | Chips, fields and quiet buttons |
| Hairline | ink at 7% | white at 7% | Separators |
| Ink | `111214` | `F4F4F6` | Words, primary buttons, selection, ticks |
| Secondary | `62646A` | `A1A3AA` | Metadata |
| Open checkbox | `9A9CA2` | `6B6E76` | The ring before a task is done |
| Red | `C2362F` | `FF8A80` | Deadlines and destructive actions |
| Synced | `1A7859` | `3DBF94` | iCloud is up to date |
| Toast | `111214` | `2A2B2F` | Short confirmations with Undo |

Every token also has light and dark values for Increase Contrast. List colours
are in `Shared/ListAccent.swift` and are the same in light and dark.

`DesignTokenTests` fails if a token loses contrast or an Increase Contrast value,
or picks up a hue it has no reason for:

| Kind | Standard | Increase Contrast |
| --- | --- | --- |
| Words on any surface | 4.5:1 | 7:1 |
| Rings and symbols | 3:1 | 4.5:1 |

## Type

System fonts throughout. Times, timers and counters use SF with tabular digits
(`.monospacedDigit()`). SF Mono is only for code and key caps.

| | iPhone and iPad | Mac |
| --- | --- | --- |
| Page title | 34 bold | 40 bold |
| Row | 16 | 15 on Today, 14 elsewhere |
| Metadata | 13 | 12 |
| Smallest allowed | 11 | 10 |

The iPhone's roles are in `OLFont` and follow Dynamic Type. The Mac's are in
`NXType`, and `Tools/run-type-scale-checks.sh` rejects literal sizes in views.

## Space and shape

Let space separate things. Use a hairline when it can't, and a card only for
something raised off the page. A heading, its rows and its **+** share the same edges.

| | iPhone and iPad | Mac |
| --- | --- | --- |
| Page margin | 24 for words and rows, 20 for cards | 36 |
| Widest page | 760 | 1,280 for tasks, 1,120 elsewhere |
| Widest column of text | 760 | 640 |
| Gap between groups | 24 | |
| Corners | 22 on cards, 16 on notes, pills fully round | 22 on the sidebar, 9 to 11 on rows |

The dock and the **+** are 60 pt high. The numbers are in `OLMetrics` on iPhone and
iPad and `NXShellMetrics` on the Mac.

## Switches

In the ink, Flagged's too. iPhone and iPad use the system switch. The Mac draws its
own, `NXSwitch`, so On stays clear in dark mode.

## Motion

Motion shows what changed. A screen isn't finished until its interactions move.

| Use | Animation |
| --- | --- |
| State changes: a chip, a selection, a list re-sorting | `snappy`, 0.3 s |
| Sheets and panels | `smooth`, 0.35 s |
| The completion tick and the lifted **+** | `bouncy`, and nothing else |
| Timers and progress | Linear, but Focus's ring steps once a second during a round |
| Press | Scale to 0.96 over 100 ms and back |
| Hover, on the Mac | A well over 120 ms |

- **Lists never jump.** Rows move and fade in and out. A row that changes section
  travels there when both ends are on screen.
- **Numbers roll** with `.contentTransition(.numericText())`.
- **Panels grow from what opened them.** The date panel grows from its chip, and
  Focus zooms from the row it was started on.
- **Finishing a task:** the ring fills and the tick springs in. The row stays,
  dimmed, while you can undo, then slides into Done today.
- **Calendars** zoom continuously between days and hours as you pinch.
- Animate transforms and opacity, not layout.

### Haptics

Light for finishing a task, selection for chips and swipe thresholds, success for
filing, rigid and soft for picking up and dropping the **+**, warning for Trash.
They follow the Haptics setting.

### Reduce Motion

The system setting or Openlist's own replaces movement and scale with fades of
200 ms or less. Read `OLStyle` on iPhone and iPad and `NXMotion` on the Mac rather
than animating directly, and this follows.

## First launch and empty pages

On iPhone and iPad, a new library gets one welcome screen after the first
iCloud import settles. The example checkmark only changes the illustration
and example row. **Add your first task** opens the normal editor for Today.
**Skip to Today** and cancelling the editor both leave the library empty.
Calendar access is optional and is requested only after a person chooses it.

<p>
  <img src="images/iphone-welcome.jpg" width="220" alt="The iPhone welcome screen with a practice task and a choice to add a first task or skip">
  <img src="images/iphone-empty-today.jpg" width="220" alt="An empty Today on iPhone with a button to add a task">
</p>

An empty page pairs a small ink drawing with a short explanation and a useful
next step. **Add a task** uses the page's list or date. For example, on
[an empty Today](images/mac-empty-today.png), it opens a task for today.
A filtered page offers to clear its filters. A failed read offers a retry,
an import shows progress and finishing the day earns the full ring. Keep
those states distinct.

## Getting around

- **iPhone:** a floating dock with Today, Upcoming, Inbox, Calendar and Lists, and
  **+** beside it. The dock shows symbols alone, with an ink outline round the one
  you're on. Tap **+** to type, hold it to speak, or drag it to the spot
  where the task belongs. Pull a tab down to search. Swipe a row right for its
  date and left to select it.
- **Mac:** Today, Inbox, Upcoming and Calendar sit above your lists in the
  sidebar. **⌘K** finds anything and runs any command. Shortcut hints show until
  you've used each one, then whenever you hold **⌘**.
- **iPad:** the sidebar at wide sizes and the dock at narrow ones, in one
  resizable window.

On iPhone and iPad, tap the count beside a step in task detail to expand or
collapse its subtasks. Each count covers that step's immediate children.
Tap the title to open the step. Tap the back chevron or swipe right to
return to the previous page. A downward pull scrolls the task. On iPad,
**×** closes the task column.

In **No date**, start at the top of the page and pull the card down until
you see **Release to move to Trash**. Pull back to cancel. The Trash
button and **⇧⌘D** do the same thing. Undo restores the task and its steps.
Left still snoozes the card and right applies a chosen day.

## Accessibility

Every change keeps these:

- **Contrast:** a new colour gets four values (light, dark and Increase Contrast
  for each) through `Tools/derive-design-tokens.py` or `NX.dynamic`.
- **Size:** words follow Dynamic Type on iPhone, iPad and iOS widgets. Targets are
  at least 44 pt on touch. Check at the largest accessibility size, where rows
  wrap and side-by-side layouts stack.
- **Never colour alone:** pair colour with words, a symbol or a shape.
- **VoiceOver:** each row reads as one element with its state, and swipes, drags
  and holds have named actions.
- **Keyboard:** everything on the Mac and iPad works without a pointer.

## Words

Plain and short, as you'd say it to a friend.

- A button says what it does: "Move to Trash", "Start Focus".
- A heading names the thing: "Nothing planned". No questions, no filler, no
  exclamation marks.
- Mac menus and buttons use Title Case. iPhone and iPad use sentence case.
- Errors say what happened and what to do next.
- Dates and times follow the device's locale.
