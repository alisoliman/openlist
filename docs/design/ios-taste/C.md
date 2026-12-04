# Session C: Lists, a list's page, Find and the task row

Phase 0 and Phase 1 of the `ios-taste` skill for each screen this session
owns, written before the code. Tokens, modes and components are the
foundation's (`docs/design/IOS_TASTE.md`); new parts are in
`OpenlistiOS/Design/OLListsParts.swift` and `OpenlistiOS/Design/OLTaskRowParts.swift`.

## Lists, Cards view (dashboard)

**0.5 s:** a two-column shelf of cards, each headed as its list's page is:
its emoji on a small tile of its colour, a soft wash of the colour at the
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
  emoji (`OLListTile`, 44 pt, the list's colour at 20%, 26% in dark), the
  open count as a rounded figure in ink, a progress bar of done over all
  (`OLProgressBar`, the list's colour, green when finished). The card is the
  utility card on its own surface; its colour is a wash at its top, the
  page wash's 10% eased out over 76 pt, so a card and the page it opens
  share one language (round 3: the gradient band was a miniature of the
  retired poster, and the coloured figure set Reading in the brand's ochre). Should: one
  line saying the most pressing fact ("2 late", "Next due Sat", "All done",
  "Empty"), Weather's sentence under the figure. Could: none. Kept: Find,
  the Cards/Tasks switch, labels, the archived fold, New list.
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

**0.5 s:** the list's emoji on a small tile of its colour, its name in the
serif beside it, "7 open · 2 of 9 done" under the name with a thin bar a
quarter full at its end. Then the tasks, starting in the top third of the screen.

- **Who:** inside one project, often mid-task: ticking off, adding the next
  step under a heading, moving a date. They arrived from a card of the same
  colour.
- **Feel:** focused and at home, on the app's own paper: the project's
  colour names it without shouting over the honey.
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
  - **Top bar:** the standard one: `OLBackButton` (honey link) and bare ink
    glyphs, 22 pt in 44 pt targets (`OLBarGlyph`), for Select and ⋯.
  - **Tile** (`OLListTile`): 56 pt, radius 14 continuous, the list's colour
    at 20% opacity (26% in dark), the emoji at 34 pt, 60% of it, so one drawn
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
  - **Bar:** `OLProgressBar`, 4 pt high and 88 pt long, the list's readable
    colour on `sunken`, at the line's trailing end (the column's edge), as
    the Mac's sits at its header's end; under the line, the column's width,
    when they don't fit side by side. None for an empty list.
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
  round 3 left one alone on a row), emoji grid with a raised, ringed
  selection, any-emoji field. One sheet, large detent, Done.

## Find

**0.5 s:** a search field at the top; under it, results in small groups
(Lists, then tasks, then done ones) with the words you typed lit in bold
honey inside each title.

- **Who:** remembers a word ("ryokan", "passport") or a label and wants
  the task now, often one-handed while talking about it.
- **Feel:** efficient. Fast, native, no ceremony.
- **Goals:** primary, reach the task. Secondary: narrow with a filter, jump
  to a list by name. Pain points: not seeing why something matched (it was
  in the note), and an empty screen that only explains syntax.
- **Features → components:** field with chips (`OLSearchField`), the filter
  chips as scopes, grouped results: Lists (rows with the page's tile at 40 pt
  and the open count) when the words name one, then "N tasks" (open rows,
  then done ones under their own small header), the match highlighted by
  weight and colour, a note's matching phrase shown when the match was in
  the note. Before typing: the person's labels and lists as chips to start
  from (content, not instructions). No results: ghost rows and the two ways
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
  44 pt target, the title in 16/22, metadata led by priority as Task
  detail's three rising bars (`OLPriorityMeter`), as many filled as it's
  urgent, in ink (readable without colour; round 2 retired Reminders' "!!!"
  so priority has one mark everywhere, first among the row's facts as on the
  Mac; round 3: red means late and nothing else, so the checkbox ring never
  carries priority either, though VoiceOver and Differentiate Without
  Color's ring dash still do), then chips:
  due (late in `dangerSoft`, today in `accentSoft`, otherwise `sunken`; the
  date chip is the date menu), the list with its glyph (Today's rows too
  since round 3, as the Mac's Today; the Inbox's is the tray), subtasks, repeat
  and star as glyphs. Wraps at accessibility sizes; one VoiceOver element
  per target, labels unchanged.

## What was built

- **New parts** (promote when another screen needs them):
  `OLTaskRowParts.swift`: `OLTaskChipRow` (the row), `OLTaskChip`,
  `OLTaskSource`, `OLTaskMetaFlow`, `OLMatchHighlight`.
  `OLListsParts.swift`: `OLAccentTone` (a list colour made readable, cached),
  `OLListShelfCard`, `OLListNote`, `OLListHeader`, `OLListTile`,
  `OLListWash`, `OLBarGlyph`, `OLListPosterPreview`, `OLColourSwatch`,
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
