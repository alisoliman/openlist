# Session C: Lists, a list's page, Find and the task row

Phase 0 and Phase 1 of the `ios-taste` skill for each screen this session
owns, written before the code. Tokens, modes and components are the
foundation's (`docs/design/IOS_TASTE.md`); new parts are in
`OpenlistiOS/Design/OLListsParts.swift` and `OpenlistiOS/Design/OLTaskRowParts.swift`.

## Lists, Cards view (dashboard)

**0.5 s:** a two-column shelf of cards, each topped by a band of the list's
own colour with its emoji on glass, a large rounded number under it and a
bar filling in that colour. A shelf of projects, not a table of names.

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
  emoji (`OLPosterBackground` band, `OLGlassMonogram`), the open count as a
  rounded figure in the list's readable colour, a progress bar of done over
  all (`OLProgressBar`, the list's colour, green when finished). Should: one
  line saying the most pressing fact ("2 late", "Next due Sat", "All done",
  "Empty"), Weather's sentence under the figure. Could: none. Kept: Find,
  the Cards/Tasks switch, labels, the archived fold, New list.
- **Screen:** `OLScreen(mode: .utility)` in both views (round 1 critique: the
  page changed colour under the Cards/Tasks switch); the band is a
  miniature of the list page's poster, so tapping a card lands in the same
  colour (card to poster, one level deeper). The title shares its row with
  Settings (none on an iPad, whose sidebar has it). Header sub-line states a
  fact, the same in both views, adding up the cards' tasks and the Inbox's
  (round 2: "19 open" over a queue of 25 read as a disagreement):
  "25 open · 19 in lists · 6 in Inbox".
- **Tasks view:** the same screen's other view is a homogeneous queue of
  tasks, so it stays rows (card → row grammar). Its own count is the
  filter's: "25 open", or "3 open" in the lists picked.

## A list's page (the screen becomes the content)

**0.5 s:** the list's colour fills the top of the screen, a large glass disc
holds its emoji, its name sits under it in the serif, and a frosted strip
says "7 open" beside a bar a seventh full. Then the tasks.

- **Who:** inside one project, often mid-task: ticking off, adding the next
  step under a heading, moving a date. They arrived from a card of the same
  colour.
- **Feel:** focused and at home: this is the project's own room, the Contacts
  poster rather than a record.
- **Goals:** primary, act on the next task (tick, open, change its date).
  Secondary: see progress, add under a section, select many, change the
  list's look. Pain point: a long document where it's hard to see how far
  along it is.
- **Features → components:** must: the document card of task rows. Should:
  the poster (`OLPosterBackground` behind the top bar, fading into the page),
  the 120 pt `OLGlassMonogram` (tap: Icon & colour), the title, progress on
  a glass card (`.regularMaterial`: the open figure, "1 of 8 done", a bar).
  Top-bar controls on glass in ink, since honey links don't hold contrast on
  every list colour. Could: nothing more; adding tasks stays with the +.
- **Empty list:** the skeleton of rows the list will hold
  (`OLSkeletonState(.rows)`), "Nothing here yet", "Add a task".

## List appearance sheet

**0.5 s:** a miniature poster of the list in its colour at the top, then a
row of colour discs, then a grid of emoji. Picking changes the poster under
your thumb.

- **Who:** just made a list, or tidying their Lists shelf; a playful, short
  moment.
- **Feel:** delighted and sure: what you pick is what you see.
- **Goals:** pick a colour, pick an emoji, leave. Pain point: picking blind
  from a form and closing it to see the result.
- **Features → components:** live preview (`OLPosterBackground` +
  `OLGlassMonogram` + the name), colour swatches as a grid of 44 pt discs
  with a tick on the chosen one (shape, not only a ring), emoji grid with a
  raised, ringed selection, any-emoji field. One sheet, large detent, Done.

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
  chips as scopes, grouped results: Lists (rows with a 44 pt glass monogram
  and the open count) when the words name one, then "N tasks" (open rows,
  then done ones under their own small header), the match highlighted by
  weight and colour, a note's matching phrase shown when the match was in
  the note. Before typing: the person's labels and lists as chips to start
  from (content, not instructions). No results: ghost rows and the two ways
  on (Include done tasks, Clear search).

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
  urgent, in its colour (readable without colour; round 2 retired Reminders'
  "!!!" so priority has one mark everywhere, first among the row's facts as
  on the Mac), then chips:
  due (late in `dangerSoft`, today in `accentSoft`, otherwise `sunken`; the
  date chip is the date menu), the list with its glyph, subtasks, repeat
  and star as glyphs. Wraps at accessibility sizes; one VoiceOver element
  per target, labels unchanged.

## What was built

- **New parts** (promote when another screen needs them):
  `OLTaskRowParts.swift`: `OLTaskChipRow` (the row), `OLTaskChip`,
  `OLTaskSource`, `OLTaskMetaFlow`, `OLMatchHighlight`.
  `OLListsParts.swift`: `OLAccentTone` (a list colour made readable, cached),
  `OLListShelfCard`, `OLListNote`, `OLPosterHeader`, `OLGlassBackButton`,
  `OLGlassCircle`, `OLListProgressCard`, `OLListPosterPreview`,
  `OLColourSwatch`, `OLCompactLabelStyle`.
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
