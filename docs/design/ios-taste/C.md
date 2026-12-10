# Session C: Lists, a list's page, Find and the task row

Phase 0 and Phase 1 of the `ios-taste` skill for each screen this session
owns, written before the code. Tokens, modes and components are the
foundation's (`docs/design/IOS_TASTE.md`); new parts are in
`OpenlistiOS/Design/OLListsParts.swift` and `OpenlistiOS/Design/OLTaskRowParts.swift`.

## Lists, Cards view (dashboard)

**0.5 s:** a shelf of cards in full rows, each headed as its list's page
is: its emoji on a small neutral tile, a faint wash of the colour at the
card's top, a large number in ink and a bar filling in that colour. A shelf
of projects, not a table of names.

- **Who:** someone between two things, thumb on the Lists tab, deciding
  which project to give the next ten minutes, or checking how the trip
  planning stands before a call about it.
- **Feel:** in control and calm. Every list is visibly theirs (their colour,
  their emoji); how much is left is a number they can compare at a glance.
- **Goals:** primary, open the right list. Secondary: see what's left in each
  (open count, how far through), notice the one with late work, make a new
  list, reach a label or an archived list. Pain point: names alone make
  every list look equally urgent and equally finished.
- **Features → components:** must: a card per list with name, colour and
  emoji (`OLListTile`, 44 pt, on the neutral `sunken`; round 5, owner
  decision O1: the pastel tile in the list's colour was the loudest thing
  on the screen), the
  open count as a rounded figure in ink, a progress bar of done over all
  (`OLProgressBar`, the list's colour, green when finished; round 4: drawn
  only once something's done, its room kept so the line under it sits level
  with its neighbour's). The card is the
  utility card on its own surface; its colour is a faint wash at its top,
  the page wash's strength (`OLListWash.strength`, P's to set) eased out
  over 76 pt, and every word and figure is ink (round 5, O2), so a card and the page it opens
  share one language (round 3: the gradient band was a miniature of the
  retired poster, and the coloured figure set Reading in the brand's ochre). Should: one
  line saying the most pressing fact, Weather's sentence under the figure,
  on every card by one rule (round 4, fix 14): late first ("2 late"), then
  the next due date ("Next due Sat"), otherwise "Nothing due" ("All done"
  with nothing open, "Empty" with nothing at all). Could: none. Kept: Find,
  the Cards/Tasks switch, labels, the archived fold, New list.
- **Shelf** (`OLListShelf`, `OLShelfGrid`; round 5, fix 25): as many
  columns of at least 150 pt as fit, then as few as still hold every card
  in that many rows, so five lists and New list are 3 + 3 on an iPad in
  either orientation and 2 + 2 + 2 on a phone, never 4 + 2 over half a row
  of nothing. Rows are as tall as their tallest card. The labels are a card
  (`OLLabelsShelfCard`) in whatever slots the last row leaves, or a row of
  their own, the shelf's width, under the cards when it's full (or when
  they'd stand taller than the cards beside them). One column at the
  accessibility sizes.
- **Screen:** `OLScreen(mode: .utility)` in both views (round 1 critique: the
  page changed colour under the Cards/Tasks switch); the card's tile and
  wash are its page's header in miniature, so tapping a card lands on the
  same tile and wash, one level deeper. The title shares its row with
  Settings (none on an iPad, whose sidebar has it). Header sub-line states a
  fact, the same in both views, adding up the cards' tasks and the Inbox's
  (round 2: "19 open" over a queue of 25 read as a disagreement):
  "25 open · 19 in lists · 6 in Inbox".
- **Tasks view:** the same screen's other view is a homogeneous queue of
  tasks, so it stays rows (card → row grammar). Its own count is the
  filter's, shown only once it's narrowed ("3 open" in the lists picked):
  with every list in, the sentence above already says "25 open" (round 3
  read it twice). The filter leads its header, as the group's title.

## A list's page (headed as the Mac's)

**0.5 s:** the list's emoji on a small neutral tile, its name in the
serif beside it, "7 open · 2 of 9 done" under the name with a thin bar a
quarter full right under that. Then the tasks, starting in the top third of the screen.

- **Who:** inside one project, often mid-task: ticking off, adding the next
  step under a heading, moving a date. They arrived from a card of the same
  colour.
- **Feel:** focused and at home, on the app's own paper: the project's
  colour names it without shouting over the ink.
- **Goals:** primary, act on the next task (tick, open, change its date).
  Secondary: see progress, add under a section, select many, change the
  list's look. Pain point: a long document where it's hard to see how far
  along it is.
- **Round 3** (critique fix 1; task detail's header, session D, is the same
  thing): the full-bleed poster, 120 pt glass disc and glass progress card
  pushed the first task to mid-screen (60% down at AX) and were the main
  thing diluting the ochre. Replaced by the Mac's header
  (`mac-light/06-list-document.png`):
  - **Ground:** the utility page's own (`OLScreen`, `canvas`).
  - **Wash** (`OLListWash`): the list's colour as chosen (`ListAccent.hex`)
    at 10% opacity, flat behind the status bar and in the overscroll above,
    then eased out to 0 over the 160 pt below the page's top (stops 10%,
    5.5% at 40%, 1.8% at 75%, 0 at 160 pt). Full scroll width, scrolls with
    the page.
  - **Top bar:** the standard one: `OLBackButton` and bare ink glyphs, 22 pt
    in 44 pt targets (`OLBarGlyph`), for Select and ⋯. On an iPad (beside
    the sidebar) Select and ⋯ sit on the title's row at its trailing edge,
    as the Inbox's Select sits by its title, and stay there with a task
    open in the column beside (round 4, fix 22); the window's toolbar holds
    only the sidebar button, the mic and the +.
  - **Tile** (`OLListTile`): 56 pt, radius 14 continuous, on `sunken`
    (round 5, O1: neutral, not the list's colour; the same fill everywhere
    a list's emoji sits on a tile), the emoji at 34 pt, 60% of it, so one drawn
    small in its own box (🗻) still fills it (a symbol at 27 pt in the colour
    made readable), a hairline edge (`OL.line`) with Increase
    Contrast. Fixed at every text size. Tap: Icon & colour. 8 pt under the
    top bar.
  - **Title:** `OLTitle` (Instrument Serif 36 on 40), 14 pt right of the
    tile, centred on it with the line under; at the accessibility sizes
    the tile sits beside the title's first line instead.
  - **Line:** `OLFont.meta` in `muted`: "7 open · 2 of 9 done" ("All done" in
    `successText`, "Empty", then "Archived"), each part its own VoiceOver
    element; the parts stack when they don't fit.
  - **Bar:** `OLProgressBar`, 4 pt high, the list's readable colour on
    `sunken`, 8 pt under the line, as long as the name or the line,
    whichever is wider (88 pt at least), so it belongs to the words (round
    5, fix 14: at the column's trailing edge it floated under the iPad's
    Select and ⋯, far from "1 of 5 done"). None until a task is done (round
    4, as the cards).
  - The first card 20 pt under the header: on an iPhone at the default
    size the first task starts about a quarter of the way down (40% at AX).
- **Empty list:** the skeleton of rows the list will hold
  (`OLSkeletonState(.rows)`), "Nothing here yet", "Add a task".

## List appearance sheet

**0.5 s:** the list's header in miniature at the top (its tile and name
under the wash), then rows of colour discs, then a grid of emoji. Picking
changes the header under your thumb.

- **Who:** just made a list, or tidying their Lists shelf; a playful, short
  moment.
- **Feel:** delighted and sure: what you pick is what you see.
- **Goals:** pick a colour, pick an emoji, leave. Pain point: picking blind
  from a form and closing it to see the result.
- **Features → components:** live preview (`OLListTile` + the name on
  `OLListWash`), colour swatches as 36 pt discs in 48 pt targets with a
  tick on the chosen one (shape, not only a ring), in rows as even as the
  width allows (`OLEvenGrid`: 6 and 5 on a phone, one row of 11 on an iPad;
  round 3 left one alone on a row), the colour's name in ink beside its
  header (O2), then the Icon card: the any-emoji field first, where it's on
  screen as the sheet opens at every text size and in an iPad's shorter
  sheet (round 5, fix 10: last, it was cut off at AX sizes), then the emoji
  grid, each on the neutral tile the list's own will sit on
  (`OLListTile.fill`; round 5, O1: the lavender plates read as a stock
  picker, and the paws vanished on purple in dark), the pick ringed in ink
  (2.5 pt), a hairline edge on every tile with Increase Contrast. One
  sheet, large detent, scrolling, its indicator flashed as it opens; Done.

## Find

**0.5 s:** a search field at the top; under it, results in small groups
(Lists, then tasks, then done ones) with the words you typed lit in bold
ink on a grey well inside each title.

- **Who:** remembers a word ("ryokan", "passport") or a label and wants
  the task now, often one-handed while talking about it.
- **Feel:** efficient. Fast, native, no ceremony.
- **Goals:** primary, reach the task. Secondary: narrow with a filter, jump
  to a list by name. Pain points: not seeing why something matched (it was
  in the note), and an empty screen that only explains syntax.
- **Features → components:** field with chips (`OLSearchField`), the filter
  chips as scopes, grouped results: Lists (rows with the page's tile at 40 pt
  and the open count in ink; round 5, fix 18: in the list's colour it read
  as a link) when the words name one, then "N tasks" (open rows, then done
  ones under their own small header; "4 tasks in Weekend in Kyoto" when
  every result is in one list, whose rows then leave out the list chip they
  would all repeat, round 5, fix 19), the match bold in ink on the ink at
  20% (`OLMatchHighlight.fill`: a mid grey on a white card, a lift on a dark
  one, deeper with Increase Contrast; round 5, fix 18: `accentSoft` sank
  into the dark card), a note's matching phrase shown when the match was in
  the note. Before typing: the person's labels and lists as chips to start
  from (content, not instructions). The filter chips in sentence case,
  "Today", "Overdue", "Starred", "Done", as every other control (round 4,
  fix 24); typed, the words stay lowercase. No results: ghost rows and the two ways
  on (Include done tasks, Clear search). At the accessibility sizes the
  focused field scrolls to the top, so its chips and the start's show above
  the keyboard (round 3).

## The task row (every screen's)

**0.5 s:** a calm row: a clear round checkbox, the title, and under it a few
small capsules (the date, the list, a repeat) rather than a sentence of grey
text.

- **Who:** everyone, everywhere; scanning a list for what to do next.
- **Feel:** efficient and calm. Rows stay rows: tasks are homogeneous.
- **Goals:** tick, open, change the date in place. Pain points: metadata
  that reads as one grey run; priority told only by a ring's hue.
- **Components:** 54 pt rows (the DNA's), 16 pt sides, a 24 pt checkbox in a
  44 pt target, the title in 16/22, and at the end of the title's first line
  the task's marks (`OLTaskMarks`; round 4, critique fix 8: the bars and the
  star sat alone on a second line, and the bars read as signal strength):
  - **Priority** (`OLRowPriorityFlag`), as Task detail's PRIORITY field
    draws it: SF Symbol `flag.fill` at its words' size, one step smaller
    (`.imageScale(.small)`), then its level word, "Low", "Medium" or
    "High", 3 pt after it, both in the chip font (12 pt medium, `.caption`)
    and `OL.ink` at every level. Always with the word on a row, so the level
    reads without colour or counting; no priority, no flag. VoiceOver hears
    "High priority". The same flag as the PRIORITY field and the widgets.
  - **Star:** `star.fill`, 12 pt semibold (`.caption`), in `OL.star`, 8 pt
    after the flag. Shown for every open starred task, whatever date the
    row shows (round 4, fix 19: on a list's page the date won the row's one
    trailing value, so starring a dated task never showed).
  - A done task has neither. At the accessibility sizes the flag and its
    word lead the chips under the title instead, leaving the title the
    row's width; the star, one glyph, stays at the title's end rather than
    alone on a line of its own.
  - Then, under the title (or at the row's end on a wide iPad row), chips:
  due (today in `accentSoft`, otherwise `sunken`, late too: late is `danger`
  words and the calendar-with-"!" glyph on the neutral well, round 5, fix
  22, as the saturated red fill was the heaviest thing on a dark screen; the
  date chip is the date menu; a calendar glyph for a day, a `clock` for a
  due time, with the day and time in one chip, "18:00" today, "Fri 25,
  18:00" later, as the Mac's chip since round 4's fix 20), the list with its glyph (Today's rows too
  since round 3, as the Mac's Today; the Inbox's is the tray), subtasks and
  repeat as glyphs. Red means late and nothing else, so the checkbox ring
  never carries priority (VoiceOver and Differentiate Without Color's ring
  dash still do). Wraps at accessibility sizes; one VoiceOver element
  per target, labels unchanged.

## What was built

- **New parts** (promote when another screen needs them):
  `OLTaskRowParts.swift`: `OLTaskChipRow` (the row), `OLTaskChip`,
  `OLTaskSource`, `OLTaskMetaFlow`, `OLMatchHighlight`.
  `OLListsParts.swift`: `OLAccentTone` (a list colour made readable, cached),
  `OLListShelfCard`, `OLListNote`, `OLListHeader`, `OLListTile`,
  `OLListWash`, `OLBarGlyph`, `OLListPosterPreview`, `OLColourSwatch`,
  `OLShelfGrid`, `OLListShelf`, `OLLabelsShelfCard` (round 5),
  `OLEvenGrid`, `OLCompactLabelStyle` (round 3 retired `OLPosterHeader`,
  `OLGlassBackButton`, `OLGlassCircle` and `OLListProgressCard`).
- `PhoneTaskRow` keeps its API (one new optional `highlight:`), so Today,
  a list's page, Lists' Tasks view, Find and Task detail's subtasks take the
  new row. Inbox and Select still draw `OLTaskRow` directly (their sessions'
  files); `OLTaskChipRow` takes the same arguments plus `priority:` and
  `highlight:`, so moving them is a rename. `PhoneDueMenu` gains a `style:`
  (`.text`, the default, for `OLTaskRow`; `.chip` for the new row).
- A row's swipe face is now the mode's card (`surface` or `card`), so rows
  slide cleanly inside dashboard cards too.
- Find's empty field no longer explains its syntax: it offers the person's
  labels and lists as chips. `InteractionUITests` now looks for `find.start`
  there instead of the old sentence (an intended change).
- Find opened with plain words (`find:plan`) keeps them in the field; before,
  only words it knew survived the launch.
- New capture states: `test25_find_words`, `test26_find_start`,
  `test27_list_priority`.

## Round 4

- **Fix 4, bars over content.** `OLScreen` gives every page the dock's
  room plus 16 pt and 40 pt below the last card, so Lists' last card and
  New list, a list's "N done" and Find's last row each scroll fully clear of
  the dock at every text size; at rest a scrolling page's content runs under
  the floating bar, the platform's norm. New capture states scrolled to
  their end: `test31_lists_end`, `test32_list_page_end`, `test33_find_end`.
- **Fix 8 and 19:** the row's marks, above. `OLTaskChipRow` gains
  `starred:`; a bare star given as `trailing` is drawn as the mark too, so
  Select's rows (session A's) show it without a change, though only for
  undated tasks until Select passes `starred:`.
- **Fix 14, 16, 22, 24:** above.
- **Fix 20 (the Mac's, matched here):** a due time's chip wears the clock
  and says day and time in one ("Fri 25, 18:00"); the bell is for
  reminders only. `OLTrailing.hasTime` carries it.
