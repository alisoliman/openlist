# Openlist 2030: implementation plan

The owner's Claude Design canvas "Openlist 2030" (created 2026-12-05) is the
spec. Its 58 artboards are in `source/` (`canvas.json` has their titles, sizes
and the three notes quoted below). Render them with `./render.sh` (PNGs in
`build/design-2030/`) and read the `.dc.html` for exact values: every size,
colour, radius and string is inline. Where an artboard and this plan disagree,
the artboard wins, except where this plan records a decision.

The canvas replaces the "Linear" dark/lavender look from #107 and the
ios-taste rounds before it. Implement it completely, on iPhone, iPad, Mac,
widgets and the Live Activity, in light and dark.

## The canvas's three notes (verbatim)

**Changing a date.** Before: select task → Schedule popover → Due tab → pick →
Done. Now: tap the date on any row. A small panel opens with a type box (it
shows what it understood), Today / Tomorrow / Next week / Someday, two weeks
of days with busy dots, and optional times. One tap on a day sets it and
closes; Undo appears below. Mac keys: D opens it, 1–7 picks the next days, ⌫
clears. iPhone: same panel as a bottom sheet.

**Simpler, everywhere.**
- Three places: Today, Lists, Calendar. Inbox is a special list: first in
  Lists, can't be renamed or deleted, opens as a document with "File 3
  tasks". Today links to it as "3 to file".
- Activity opens from the Today ring.
- One + adds wherever you are.
- One flag, no priority levels.
- Dates are days; type "3pm" for a time. Someday replaces No date.
- Glass only on things that float.
- Mac schedule slides in when needed (⌥⌘S or drag).
- Pinch to zoom the calendar.
- Settings that follow the system are gone.

**From Things 3 and Superlist.**
- When vs deadline: the date panel plans the day; a separate Deadline row is
  the only thing that turns red.
- Tonight: a quiet section at the end of Today.
- Drag the + to the exact spot, onto Inbox, or a list's left edge for a heading.
- Pull down anywhere to search; no search buttons.
- Calendar events sit at the top of Today; Calendar opens as 7 days.
- Swipe right = date, swipe left = select.
- Finishing a task: spring, haptic, 5 s undo, slide away.
- Meeting notes and suggested steps run on device.
- Tasks keep a link to where they came from (Linear, Slack, mail).

## Owner constraints that still hold

- No gold, honey, ochre or cream. Ink (#111214 light / #F4F4F6 dark) is the
  only accent; colour comes from a list's own colour and red for deadlines.
  #107's lavender (#5E6AD2) is removed everywhere, the Inbox's colour included.
- Times and timers: SF with tabular digits (`.monospacedDigit()`), never SF Mono.
- Taste calls the canvas doesn't settle are shown to the owner, not shipped.

Decisions this plan makes where the canvas changes an earlier call:
- **Toggles**: the canvas draws standard switches (Settings, Flag and labels).
  Use the system `Toggle` (switch style, ink tint; the Flagged switch is red),
  replacing `OLPillToggle`.
- **List icons**: the canvas draws each list as a progress ring in the list's
  colour (`Ring icons for lists` is one of its own tasks), and List
  appearance offers ten symbols (folder, note, bolt, cloud, palette, key,
  code, hand, bell, flag). The ring is the default; a picked symbol replaces
  it, in the list colour. Emoji stay in the data (sync) but are no longer
  drawn or offered. The Inbox draws the tray symbol in ink on a faint well.
- **App icon** (`Openlist.icon`): the Today ring, so the Home Screen, tab bar
  and widgets share one mark, drawn as `AppIcon` (item 58) draws it. The Dev
  icon adds a blue wedge and a DEV capsule.

## Tokens

Light (every artboard):
| role | value |
|---|---|
| ground (page) | `#EEECE9`, with two faint white radial lights (`rgba(255,255,255,.16–.2)`, top-right and bottom-left) |
| ink (primary text, primary buttons, selected chips, ticks) | `#111214` |
| secondary text | `#63656B` |
| tertiary text, open checkbox ring | `#9A9CA2` (ring 1.5 px) |
| icons in bars | `#4A4C52`; strong secondary text `#3A3C42` |
| hairline | `rgba(17,18,20,.06)` (rows `.07`) |
| well (chips, fields, quiet buttons) | `rgba(17,18,20,.05)`; selected/pressed `.10–.12` |
| card | `#FFFFFF` or `rgba(255,255,255,.55–.85)` on the ground; sidebar `rgba(255,255,255,.55)` |
| raised shadow | `0 1px 2px rgba(17,18,20,.04–.05), 0 10–20px 30–50px rgba(30,30,60,.07–.12)` |
| glass (floating only: dock, toolbars, panels, toasts) | `rgba(255,255,255,.66)`, blur 30 saturate 1.7, 1 px `rgba(255,255,255,.8)` rim, inner top highlight |
| deadline / destructive | `#C2362F`, wash `rgba(194,54,47,.08)` |
| synced | `#1F8F6A` |
| toast | `#111214` pill, white text, round undo button `rgba(255,255,255,.14)` |
| scrim behind sheets | `rgba(17,18,20,.2–.25)` over a blurred page |

Dark (`PhoneTodayDark`, `PhoneFocus`, `MacFocus`, Live Activity): ground
`#000000`, text `#F4F4F6`, secondary `#A1A3AA`, tertiary/ring `#6B6E76`,
hairline `rgba(255,255,255,.07)`, well `rgba(255,255,255,.07–.08)`, dock
`rgba(28,28,30,.92)` with `rgba(255,255,255,.06)` rim, selected tab
outlined in the ink at .55 (owner's change; the artboard's well was
`rgba(255,255,255,.18)`), primary button `#F4F4F6` with `#111214` glyph,
deadline `#FF8A80`, panels `#0E0F12`. Derive the remaining dark roles from
these, keeping the same contrast steps.

List colours (`ListAccent`, same in light and dark; order of the List
appearance swatches): graphite `#6E6A73`, red `#E5484D`, orange `#F07A3A`,
amber `#E2A336`, green `#1FA38A`, teal `#1BA1B5`, blue `#2E8BD9`, indigo
`#5B5BF0`, violet `#8E5BE0`, pink `#D9488F`, brown `#8A6E4B`. Calendar events
use their calendar's colour as a 3 px left bar (e.g. `#F07A3A`), busy time as
striped `rgba(17,18,20,.05)` blocks.

Type (SF Pro; Inter in the HTML is only a fallback):
- iPhone: large title 34/700/−0.025em; sheet and card titles 20–22/700;
  task row 16/400 (17 on Today's hero text 17/700); meta 13 (600 for
  eyebrows such as "Next · 14:00 · 90 min"); captions 12.
- Mac: page title 40/700/−0.025em; row 15/400 (Today) or 14; sidebar 13
  (600 selected); section labels 12/600 `#63656B`; meta 12; key caps 11/600.
- Times: tabular digits. Timers (18:42): thin/light display weight, tabular.

Shapes: iPhone cards 22–24, sheets 30 top corners with a 36×5 grabber,
chips/pills fully round (height 32–44), dock 30–32 tall-radius capsule, the
+ is a 60 pt ink circle. Mac: sidebar 22 radius inset 16 from the window,
rows 9–10, panels 16–18, buttons 10, key caps 5.

Motion: see "Motion and micro-interactions" below. In short: buttons press to 0.96 scale (100 ms); panels and sheets spring in;
the toast slides up; completion per `PhoneComplete` (below). Reduce Motion
swaps movement for fades.

## Motion and micro-interactions

Motion is part of the spec, not polish: a screen isn't done until its
interactions move as below. The artboards show motion as storyboards
(`PhoneComplete` steps 1–4, `PhoneMagicPlus`, `PhoneLongPress`,
`PhoneSwipeDate`, `PhoneSelect`, `PhoneVoice`) and in the prototypes'
scripts and CSS (`OneClickDate`, `MacInbox`: `button:active` scale .96 over
100 ms, hover wells `rgba(17,18,20,.06)`, filled buttons `brightness(.94)`
on hover, toasts for 4 s). Each milestone ships the motion of the surfaces it
builds and checks it on the running app: a screen recording or frame
sequence per item (keep them in `build/motion/`), and again with Reduce
Motion on.

Rules everywhere:
- Springs, not curves: `.snappy` (~0.3 s) for state changes, `.smooth`
  (~0.35 s) for sheets and panels, `.bouncy` only for the completion tick and
  the lifted +. Linear only for timers and progress.
- Press: every custom tappable scales to 0.96 (100 ms) and back, through one
  shared button style. Mac adds hover wells (120 ms ease; dark `.07` white)
  on rows, icon buttons and sidebar items, and filled buttons dim to .94.
- Haptics (iOS `sensoryFeedback`): light impact on completing; selection on
  chip, tile, segment and swipe thresholds; success on filing and "File
  all"; rigid on picking up the +, soft on dropping it; warning on Trash.
  Mac: trackpad alignment feedback when a calendar drag snaps to a slot.
- Numbers roll (`contentTransition(.numericText())`): counts ("3 to file",
  "3 selected", "4 done", streaks, progress dashes), timers, the date chip's
  label when it changes. Progress rings animate their trim, including the
  Today tab's ring.
- Symbols animate where it means something (`symbolEffect`): mic while
  listening, flag on toggle, play/pause replace, ✦ appearing.
- Lists never jump: insertions and removals move and fade; a row that moves
  section (filed, re-dated, completed) travels there when it stays on
  screen; filtering and grouping animate.
- Toasts rise 12 pt and fade in on a spring, leave by fading down; Undo
  brings the row back to where it was, animated.
- Panels grow from what opened them (the Mac date panel from its chip, the
  long-press menu from the row); ⌘K and Quick capture scale from 0.98 and
  fade in under 200 ms; the Mac schedule rail slides in from the trailing
  edge; selection wells (dock, sidebar, ⌘K results) slide between items.
- Reduce Motion swaps movement and scale for short cross-fades (≤ 200 ms)
  and drops bounce; haptics stay. Animate transforms and opacity, not
  layout, so it holds 120 Hz.

Per surface:
- iPhone dock: the selected well slides between tabs; the Today ring fills
  as tasks finish.
- The + (`PhoneMagicPlus`): press, then hold to lift (scale 1.08, shadow
  `0 22 40 rgba(17,18,20,.35)`); it follows the finger, rows part to show
  where the task will go, dropping settles it there and opens New task in
  place; letting go elsewhere springs it home.
- Finishing (`PhoneComplete`): the ring fills and the tick springs in with
  a light haptic and a soft click; the row stays dimmed for 5 s with an undo
  countdown on its ring (tap to undo, reversing the animation); then it
  slides right (70 pt, fading to .35) and collapses into "Done today", whose
  count rolls. Mac: the same tick and fade, with ⌘Z.
- Swipes: the row follows the finger with rubber-banding; the date (right)
  or select (left) glyph scales in, with a selection haptic, past the
  threshold; letting go opens the date sheet or enters select mode, where
  the select bar replaces the dock from below and dragging down the right
  edge selects row by row with a tick each.
- Long press (`PhoneLongPress`): the row lifts (slight scale, shadow, the
  rest dims and blurs) and the menu springs out from it.
- Pull-down search: the field stretches in as you pull, with a haptic at
  the threshold; letting go focuses it.
- Date sheet and panel: a tap presses, ticks, closes and the row's label
  rolls to the new value (or the row moves); the "understood" line updates
  as you type with a cross-fade; 1–7 and arrow keys move a sliding
  highlight on Mac.
- Filing (`PhoneInbox`, `MacInbox`): the filed card leaves toward its list
  and the next one comes in; progress dashes fill; chips cross-fade when
  changed; "File all as suggested" files them one after another; the
  empty state fades in. Mac: the selected capture expands into its card
  (height animates) and selection moves to the next.
- Capture and ⌘K: tokens get their wash as they're recognised; suggestions
  and results update without jumping; the attachment chip slides in and ×
  collapses it; the ✓ fills when there's something to add.
- Voice and meetings: the waveform follows the real input level; heard
  words turn from grey to ink as they're understood; the preview card grows
  as steps appear; the recording dot pulses and the elapsed time rolls;
  "Summarising" shows progress; action items arrive one by one.
- Suggested steps (`PhoneDraft`): steps arrive staggered (fade and rise);
  ✓ turns the dashed ring solid; × collapses the row.
- Focus: the ring timer drains continuously, the current pomodoro dot
  fills, digits roll, Pause/Play replace each other; opening Focus zooms
  from the Up next block or row.
- Morning card: drops in from the top; "Move all to today" moves the titles
  into Today.
- Calendars: pinch zooms continuously between days and hours (no cut); on
  Mac a dragged task shows "Drop · 11:00" snapping to 15 minutes, and Plan
  places the unplanned tasks into free time one after another.
- Activity: the heatmap fades in by week the first time; hovering a day on
  Mac shows its count.
- Agent review: accepting or undoing a change animates its row away or back.
- Widgets and Live Activity: counts roll between timeline entries, the
  timer is a live `Text(timerInterval:)`, interactive buttons tick with the
  widget's transition, the Dynamic Island expands between its states.

## Information architecture

### iPhone
- Floating dock: one capsule with three tabs as icons only (Today = the
  progress ring, Lists, Calendar), the selected tab ringed in an ink outline
  (at .55) across its share of the dock, 6 pt in from every edge so the end
  tabs' rings sit concentric with the capsule (owner's call, `OLDock`); a separate
  60 pt ink **+** to its right. The Work tab is gone; Inbox is no longer a tab.
- **+**: tap opens New task (`PhoneCapture`) for the place you're in (Today →
  today, a list → that list, Calendar → the day). Hold to speak
  (`PhoneVoice`). Drag it (`PhoneMagicPlus`): an insertion line follows the
  finger between rows; let go to add there; onto "Drop for Inbox" to add to
  Inbox; on a list's left edge for a heading.
- Pull down anywhere (Today, Lists, a list, Calendar) to search
  (`PhoneSearch`): field + Cancel at the top, All/Open/Done/Notes filters,
  matches highlighted in bold.
- Settings opens as a sheet from Today's ⋯ menu. Lists and Calendar draw no
  ⋯ (their artboards have only +): Search is the pull-down, Select a left
  swipe or the page title's VoiceOver actions.
- Activity opens from the Today ring (the tab icon, long-press or the ring
  in Today's header if present) and from Settings.
- Focus is a full-screen dark page from Up next's ▶ or a task's ▶.

### Mac
- Inset sidebar (`Main`): traffic lights + Hide sidebar; Search ⌘K field;
  Today (with its ring) and Calendar; "Lists" header with +; Inbox first with
  its count, then lists with rings; footer: Settings, Trash, sync cloud.
- Main column: page title and, at its right, only the + (⌘N), as
  `MacNewTask` and `MacTodayDark` draw it. `Main`'s floating toolbar (Filter,
  Group by list, Show schedule ⌥⌘S, ⋯) is gone (owner, 2026-12-10): those
  commands live in the View menu with their keys, and in ⌘K. New tasks open in place
  (`MacNewTask`): the page header's + (⌘N) or Space opens a new-task row where
  you are. `Main`'s bottom composer ("New task, or ask Openlist…") is gone
  (owner, 2026-12-10); Ask Openlist moves to ⌘K, which offers "Ask Openlist"
  for a typed question.
- Task details (`MacTask`) float as a card on the right of the page the task
  is on; the open row is white, ringed in ink and set in from the left.
- Voice (`MacVoice`): a black listening pill at the bottom of the screen and a
  "Heard so far" card over any app. ⌃⇧⌥Space starts it as before; holding fn
  to talk is an opt-in Settings switch that asks for Input Monitoring only
  when turned on (owner, 2026-12-10). The pill says how to stop the way it
  started ("release fn to stop" or the shortcut).
- Schedule panel slides in from the right on ⌥⌘S or a drag (Calendar's
  "Not planned yet" is the full version).
- ⌘K opens Search and commands (`MacCommand`).
- Quick capture from any app (`MacCapture`, ⌃Space).

### iPad
`Pad`: sidebar like the Mac's (no traffic lights) + Today in the main
column, ⋯ top right, ink + bottom right. Other pages follow the iPhone pages
in the main column.

## Model

All new fields are optional or defaulted so CloudKit and older libraries
keep working; library backups, export, MCP and the widget snapshot carry
them.

- **When** stays `Block.dueDate` (+ `includesTime`): the day you plan to do
  it. A when-date in the past is not red; Today shows it (morning prompt
  below) and its chip says "Yesterday"/the day in secondary ink.
- **Deadline**: new `Block.deadline: Date?` (a day). Drawn with the flag
  glyph, always red ("Due today", "Due Mon", as MacList draws a future one
  in red on its red wash). The only red in a row.
- **Someday**: new `Block.isSomeday: Bool`. Setting it clears `dueDate`;
  setting a day clears it. Lists' "Someday" chip lists them.
- **Tonight**: new `Block.isEvening: Bool`: the evening of its `dueDate`
  ("Tonight · After 18:00"). Today ends with a quiet Tonight section.
- **Flag**: one flag. `isStarred` is the flag; a task with a priority reads
  as flagged; clearing the flag clears both. Priority disappears from every
  UI (rows, detail, menus, filters, widgets, MCP keeps accepting it as flag).
  A flag on a row without a deadline is drawn in the secondary ink (its
  button in the ink): no artboard draws one, and red stays for deadlines,
  the only red in a row (decided in select and drag's review, 2026-12-11).
  The rest of priority went in the sweep (2026-12-11): a list's Sort by
  Priority is Flagged first (flagged tasks, an old priority among them, on
  top, the rest in their order; the stored value is the same, so a saved
  Priority sort opens this way), the planner and a shared due date order by
  the flag, the `!` token washes in the ink like the other tokens, and
  "not urgent", "no rush" or "low priority" said by voice leave a task
  unflagged.
- **Source**: new `Block.sourceData` (`TaskSource`: kind — shareSheet, voice,
  quickCapture, safari/browser, linear, slack, mail, meeting, agent — plus
  optional title and URL). Shown as "Share sheet · 2 h ago" in Inbox, as a
  link chip ("Linear · OPS-142") in task detail, and attached by Mac quick
  capture ("From Safari …").
- **Repeat**: `Recurrence.anchor` already covers "Next one counts from: The
  schedule / When I finish". Add `isPaused`. Moving one occurrence of a
  repeating task asks `PhoneRepeatMove`'s question (Just this time / Repeat on
  <day> from now on / Cancel).
- **Agent changes** (Mac): a local, unsynced log of what an MCP agent
  changed (added, moved, edited, completed), with what's needed to undo each.
  Today shows `MacAgentReview`'s banner and per-row "Claude" badge + undo.
- **Lists**: Inbox is the system list (`isSystemInbox`): first, can't be
  renamed, deleted, moved or archived.

## Screens and acceptance

Each line is done when the app matches the artboard (layout, sizes, words,
states) in light and dark, at AX text sizes without clipping, with
VoiceOver labels as the artboard's `aria-label`s, and the interaction works
on device.

### iPhone (390×844 artboards)
1. `PhoneToday` — Today: ⋯ (View options: group, show done, show events,
   settings), 34 pt title, calendar events of the day as `10:30  Coffee
   Habits with Manar` lines with the calendar's 3 px bar (owner's change: a
   day of more than four folds to what's on now and the next three, with
   "5 more · 3 earlier" opening the rest in place; Show events and Settings
   › Events on Today hide them), "3 to file" pill → Inbox, Up
   next block (eyebrow `Next · 14:00 · 90 min`, 17/700 title, ▶ in a 44 pt
   well → Focus), rows (open ring 22, title 16, trailing time or red
   deadline), Tonight section (moon + "Tonight"), "Done today" fold.
2. `PhoneSwipeDate` — Date sheet (swipe right on a row or tap its date):
   title + current label, Today/Tonight/Tomorrow/Someday tiles, 2-week grid
   with busy dots (1–3 dots from that day's tasks and events), Deadline row
   (a mode of the same panel, as `OneClickDate` draws it: on, the tiles and
   the grid set the deadline, typed days reach further, "none" clears it),
   type field "Type a date or time" that shows what it understood, repeat and
   reminder buttons. One tap sets and closes; toast with Undo.
3. `PhoneInbox` — Filing card (Inbox's "File 3 tasks", Today's "3 to file"):
   progress dashes (1 of 3), card with source eyebrow, title, note,
   "Suggested" list + day chips (tap to change), Snooze / Tap to change /
   File; "File all as suggested" (✦) top right.
4. `PhoneLists` — Lists: + new list; Inbox card first ("3 to file"); 2-column
   tiles with ring + name; Someday and Done chips.
5. `PhoneList` — A list: back, share, ⋯; ring + title; summary; headings;
   rows with secondary dates; "Archived · OpenRay 0.8 · 6 tasks" fold; notes
   (documents) as cards.
6. `PhoneInboxList` — Inbox document: tray icon title, ink "File 3 tasks"
   button, rows with source meta, notes card.
7. `PhoneTask` — Task: ⌄ close, ⋯; ring checkbox + 30 pt title; property
   chips (date, list, labels, source link, Flagged, +); note; steps with
   "Add a step"; footer "Created Tuesday", Trash, ▶ Focus.
8. `PhoneFocus` — Focus (dark): minimise ⌄, title, ring timer 18:42 "then a
   5-min break", pomodoro dots (2 of 4), Stop / Pause / Skip, current step
   card "Outline the three pillars · Step 4 of 5" with its checkbox.
9. `PhoneCalendar` — Calendar: + new time block, title, "Next 7 days · pinch
   for hours", day sections (Today Sat 5 …) with events (time + bar) and
   tasks; pinch zooms into the hour timeline.
10. `PhoneCapture` — New task sheet over the keyboard: title with inline
    tokens (`mon 9am` date, `@Ho` list completion), understood date line,
    list suggestions, toolbar (date, list, label, flag, note), mic, ink ✓.
11. `PhoneVoice` — Voice: Listening + waveform, live transcript (understood
    part in ink, rest grey), parsed preview card (task with list chip and
    steps), note card, stop, "Add task, 3 steps and note".
12. `PhoneSearch` — Pull-down search (see IA).
13. `PhoneActivity` — Activity: back, title, "6-day streak", ink heatmap,
    "Search finished tasks", day card "4 done" with times.
14. `PhoneSettings` — Settings sheet: Appearance, Swipe actions; Notifications,
    App icon badge, Working hours, Labels, Auto-save voice tasks; iCloud,
    Spotlight and Siri, Export as Markdown, Backups, Trash; footer "Openlist
    2030 · open source". Drop settings that only mirror the system.
15. `PhoneTrash` — Trash: "Kept for 30 days", rows with kind · list · when and
    a restore button, ⋯ (Empty Trash).
16. `PhoneLabels` — Flag and labels sheet: Flagged switch (red), label chips
    (selected ink with ✓), New label.
17. `PhoneRepeat` — Repeat and remind sheet: Repeat/Remind segments;
    Never/Every day/Weekdays/Every week (chosen days)/Every month (on the
    5th); weekday dots; Next one counts from (The schedule/When I finish);
    "Next: Monday 7 December. You can tick it off early." + Pause.
18. `PhoneListStyle` — List appearance sheet: cover with ring + name and
    change-cover button, 11 colour swatches, 10 symbols, Move / Template /
    delete.
19. `PhoneTodayDark` — Dark appearance of Today.
20. `PhoneMagicPlus` — Drag + to place (see IA).
21. `PhoneSelect` — Swipe left selects; tap others; drag down the right
    edge to select many; "3 selected" + Done; bottom bar complete, date,
    move, flag, delete.
22. `PhoneComplete` — Finishing: tap → tick springs in with a light haptic
    and soft click → row stays dimmed with a 5 s undo ring (tap to undo) →
    slides away into "Done today". Reduce Motion: fades, no slide.
23. `PhoneLongPress` — Long press: lifted row, menu with Today/Tonight/
    Tmrw/More tiles, Move to list…, Flag, Start focus, Copy link, Move to
    Trash (red).
24. `PhoneMorning` — First open of a day with yesterday's leftovers: card
    "Good morning. 3 left from yesterday." with their titles, Move all to
    today / One by one.
25. `PhoneDraft` — Suggested steps for a new list or task title, made on
    device: dashed rings, × and ✓ per step, Keep all / Dismiss, "Suggested
    from the title · on this iPhone".
26. `PhoneRepeatMove` — Moving a repeating task (see Model).
27. `Pad` — iPad Today (see IA).

### Mac (1440×900 unless noted)
28. `Main` — Today with the date panel open on a row: a hovered row keeps
    its time and shows Change date, Flag and ⋯ as icon buttons; the open
    row is white with an ink date chip.
29. `OneClickDate` — The date panel's behaviour (prototype; read its script):
    type box parses `fri 3pm`, `tomorrow`, `next week`, `tonight`,
    `someday`, weekday names; preview line with ↵; quick tiles; 14-day grid
    with busy dots; Deadline row; repeat/reminder; "Type "3pm" for a time ·
    esc". Enter or a tap applies and closes; toast "Moved to Fri 11 · 15:00"
    with Undo for 4 s. Keys: D opens, 1–7 next days, ⌫ clears, esc closes.
30. `MacInbox` — Inbox (prototype; read its script): selected capture
    expands into a white card with the suggestion button (✦ Home · Mon 7 ↵)
    and other lists keyed 1–9, snooze (moon) and trash; "File all as
    suggested"; "Everything's filed" empty state; key legend (↑↓ move, ↵ file
    as suggested, 1–9 file into, D date, S snooze); toast with Undo.
31. `MacList` — A list: ring + 40 pt title, summary, headings, expanded task
    card (date chip, red deadline chip, note, steps), slash menu (Task [],
    Heading #, Image, File), archived fold, notes card with task count;
    toolbar share/link/⋯.
32. `MacFocus` — Focus (dark, full window): ring timer, pomodoro dots, Stop/
    Pause (Space)/Skip, list eyebrow + title, steps checklist; Shrink to menu
    bar.
33. `MacCapture` — Quick capture panel over any app: tokens (@Travel list in
    its colour wash, `today` date), dictate, "From Safari" page attachment
    (×), list and date chips, ↵ add / ⇧↵ add and open; hint bar (⌥ attaches
    the page you're on, @ list, # label, ! flag, paste lines for many tasks).
34. `MacCommand` — ⌘K: search field + esc, Tasks / Notes / With the selected
    task (Change date D, Plan for today P, Move to list… L).
35. `MacCalendar` — Week grid (Mon–Sun, 09:00–17:00), events, striped busy,
    tasks as blocks, now line, drop target ("Drop · 11:00"), "Pinch to
    zoom", ‹ ›; right rail "Free until 14:00" suggestion with Start 45 min,
    "Not planned yet" with estimates and Plan (place everything in free time).
36. `MacActivity` — 12-week heatmap with counts, "Last 12 weeks · 6-day
    streak", Fewer/More legend; day card with search.
37. `MacSettings` (1040×720) — General (Appearance Light/Dark/Auto, Quick
    capture ⌃Space, Voice capture ⌃⇧⌥Space, Save spoken tasks without
    review, Show in menu bar, Show tasks in Spotlight and Siri), Hours,
    Notifications, Labels, Agents, Data and sync.
38. `MacMeeting` — Meeting notes: recorded on this Mac, filed in Inbox;
    Summary, Action items (with dates and a File button), Your notes,
    Transcript.
39. `MacAgentReview` — Agent changes on Today (see Model).
40. `Widgets` (1440×1040) — Today (ring + Next), Up next (with list),
    Quick add (+ and mic), Activity (heatmap + streak), List, Agenda (day
    with events and "No time yet"), Live Activity (Pomodoro 2 of 4 · 18:42),
    Dynamic Island, "Say tasks" control.

Added to the canvas on 2026-12-10 (the owner's three screens for what the Mac
still drew the old way):

41. `MacTask` — Task details: a floating card (460 wide, radius 24, white
    .92 glass, rim, raised shadow) beside the list. Breadcrumb (list ring ·
    list › heading), Open in new window, ⋯, Close (esc); 24 pt ring + 26/700
    title; property chips (date, red deadline, labels, source link, + "Repeat,
    reminder, label…"); note in 15/1.6 `#3A3C42`; "Steps · 1 of 3" with Add a
    step; attachment cards with Attach a file; History (a fold, open) with
    dated lines such as "Moved to tomorrow by Claude"; footer "⌘↵ complete ·
    D date · ⌫ delete", Move to Trash, ink ▶ Focus. The open row in the list
    is white, ringed 1.5 pt in ink, 600 weight, set in 28 pt.
42. `MacNewTask` — New task in place: a white card row (radius 16, raised
    shadow) where you are, 17/500 title whose recognised tokens (`fri 10am`,
    `#home`) turn secondary with a dotted underline; chips for what they
    set (date "Fri 11 · 10:00", list in its colour); Flag (!), Deadline,
    Repeat, Add a note (⌘↓), Say it instead (fn); "↵ add, next · ⇧↵ add,
    open". The header's + (⌘N) and a hint line at the bottom: "Space or ⌘N
    opens a row where you are · ⌃Space captures from any app · paste lines
    for many tasks".
43. `MacVoice` — Voice over any app: menu bar mic with a dot while
    listening; "Heard so far" card (560 wide, radius 24) listing each task as
    it's understood with its chips (list, red deadline, date), the line still
    being heard in secondary with a caret; "Say "make that Friday" to fix the
    last one", ↵ add all, esc discard; below it the black pill (52 tall): live
    waveform, elapsed 0:14, "release fn to stop", Stop.

Added on 2026-12-10, later (states, system surfaces and first runs):

44. `MacTodayDark` — Today in dark on the Mac: black ground, sidebar
    `rgba(255,255,255,.05)`, the + well `rgba(255,255,255,.08)`; "3 in Inbox to file" as
    a full-width row (40 tall, radius 12, `rgba(255,255,255,.06)`, tray glyph
    and ›) in place of the pill, on light too; Up next as a plain row with a
    36 pt `#F4F4F6` ▶; deadline `#FF8A80`; Tonight with the moon; "Done
    today" fold. Check every Mac page's dark against these values.
45. `MacNotify` — Mac notifications: a task's reminder "Call the landlord
    about the boiler · Home · 10:00" with ink **Done** and **Later ▾**
    (In 1 hour 11:00, This evening 19:00, Tomorrow Sat, Pick a day…); a
    deadline's morning notice "Due Sunday: Renew passport · Travel · not
    planned yet". Decided: This evening is 18:00, Tonight's hour
    (`Tonight.hour`), not the artboard's 19:00, and a reminder going off
    from 18:00 on doesn't offer it; deadline notices come at 09:00
    (`MorningNotice.hour`, a dateless day's reminder hour), two mornings
    before the deadline. macOS draws the buttons its own way (Done, the rest
    in its action menu) with titles fixed at registration, so the menu can't
    show each snooze's time.
46. `MacMenuBar` — The menu bar item is the Today ring, filling through the
    day; during Focus the time left shows beside it. Its panel: ring +
    "Today", share/open (Open Openlist ⌘O), the Up next block with ▶, today's
    rows with checkboxes and times, "+ New task ⌃Space".
47. `MacDragSelect` — Select and drag: ⌘-click or ⇧-click selects (rows in a
    grey well: ink at .10, white .12 in dark, a step past the pointer's
    hover well so the two never read as one); dragging lifts a white card of the first task with the count
    badge; a list under it in the sidebar is outlined in ink as the drop
    target; drop on a list moves, on a Calendar day plans. A floating bar
    "3 selected" with Date (D), Move (L), Flag (!), Delete (⌫) and esc; the
    hint line at the bottom.
48. `MacStates` — When things don't work, same words on iPhone (as sheets):
    Microphone off ("Openlist can't hear you", Type instead / Open
    Settings); Calendar not allowed yet (empty state, Allow calendar);
    Offline (a quiet line under the list: "Offline. Changes are saved here
    and sync when you're back."); Sync conflict, rare ("Changed on two
    devices", both versions with device and time, Keep both / Keep
    selected). SwiftData's CloudKit sync keeps the last write, so conflicts
    are detected from the store's history (an edit here overwritten by
    another device's edit to the same task within one sync) and the losing
    version is kept for the sheet. Decided: the Calendar is never locked
    while access isn't given; its week (Mac) or days (iPhone) show the tasks
    as always, with a compact Allow card where events would be (the
    Calendar's rail on the Mac, above the days on iPhone, Today's schedule
    and events), and the full state only where there's nothing else to
    show. Keep selected is dimmed (and off) until a version is picked.
    Which device and when come from two new optional, synced Block fields,
    `lastEditDevice` and `lastEditAt` (library backups carry them): a
    CloudKit schema change, so the development schema must be deployed to
    Production before a release (CONTRIBUTING's production schema gate).
49. `PhoneWelcome` — First launch: the ring, "Just today.", the three lines,
    Start. The "Bring tasks from Reminders or Things" link is not built
    (owner, 2026-12-10: no import).
50. `PhoneAllDone` — Today with everything done: the full ring, "All done",
    "Tomorrow has 4 tasks.", Look at tomorrow, "Done today · 7".
51. `PhoneEmptyList` — An empty list: the dashed-ring "New task" row and
    "Nothing here yet. / Tap the row, or hold + and say it."
52. `PhoneNotify` — A held notification: Done, In 1 hour, This evening,
    Tomorrow. This evening is 18:00, as on the Mac (item 45).
53. `PhoneLive` — Focus on the Lock Screen: ring, "Focus" with the round
    dots, title, 18:42, Pause / Done. Decided: the ring is the Today ring,
    filled as far as Today's tasks are done (the app updates the activity
    when that changes), here and in the island. iOS 27 draws the card on its
    glass, which lets the wallpaper through, so the card paints its own fill
    at .9 over it (the light card then reads as the artboard's
    `rgba(245,245,247,.82)`), and follows the app's appearance, which the
    app sends in the activity's state.
54. `PhoneIsland` — Focus in the Dynamic Island: expanded ("Focus · round 2
    of 4", title, 18:42, Pause / Done) and compact (ring · 18:42).
55. `PhoneNewList` — New list sheet over the keyboard: the ring in the
    chosen colour + name, ink ✓, eight colour rings, "Sections, icon and
    sharing live in list options later." Decided: the artboard's last two
    rings (a light grey and the ink) aren't list colours, so graphite stands
    for the grey and violet for the ink, which is the Inbox's.
56. `PhoneLargeText` — Today at the largest text size: titles wrap, the
    list or time moves under the title, hairlines between rows.
57. `PhoneShare` — Share from any app: "Add to Openlist" with ×, the page
    title as the task, its URL in a field, Inbox and Someday chips, ink Add.
    Decided: the card sits on the sheet iOS gives share extensions (the host
    presents them as a page sheet whatever the extension asks), so the page
    it was shared from doesn't show around it as the artboard draws.
58. `AppIcon` — The Today ring about two thirds full (62%): on a 1024 canvas
    the ring's outer radius is 268 and inner 232, the wedge's radius 208;
    light `#FFFFFF`→`#ECEAE6` at 160°, dark `#1C1D20`→`#000`, tinted
    `#3A3B40`→`#1C1D20` with a `#C9CBD1` glyph. Replaces #110's 40% wedge.

The new iPhone artboards draw the dock's selected tab as a grey well; the
owner's outlined well stays.

Once these are built, remove what they replace: the old inspector, the
composer and any other code of earlier implementations left unused (owner,
2026-12-10). Each workstream removed what it replaced, and a last sweep
across the whole app (`2030/sweep`) removed what was left.

## Workflow

- Items 1–40 were built on the integration branch `openlist-2030` and
  shipped in #108–#110 (v0.15.0). Items 41–58 are built on
  `openlist-2030-mac`, cut from `main` after that release: each workstream
  (task details, new task in place, voice, the Live Activity and icon, the
  iPhone's first runs, the menu bar and notifications, the states, select
  and drag with the dark pass) works on its own `2030/<name>` branch in its
  own worktree, cut from the integration branch, and merges it in before
  handing back. A last sweep (`2030/sweep`) removes what the workstreams left
  unused and runs every check; then one PR from `openlist-2030-mac`.
- One iPhone simulator only: iPhone 18 Pro Max
  `7A9CA008-D5E2-4C8B-990C-0271E4F3C902`. Take the lock for every use of it
  (`until mkdir /tmp/openlist-2030-sim.lock 2>/dev/null; do sleep 20; done`,
  noting `stat -f %SB` of the lock and checking it still matches before each
  simulator command, as another session may have taken it over), release it
  with `rmdir` after each use, and pass `OPENLIST_IOS_UDID=<that id>` to
  `Tools/run-ios-checks.sh` so it doesn't create a simulator. Build with
  `-destination 'generic/platform=iOS Simulator'`, which needs no lock.
  Don't create or delete simulators. iPad checks: shut the iPhone down first
  and boot one of the existing iPads, then shut it down again. The
  simulator's Lock Screen poster cache
  (`data/Library/Application Support/PRBPosterExtensionDataStore`) grows
  fast; past 2 GB, clear it with the simulator shut down, under the lock.
- The Mac app: sessions share one Openlist Dev, so take
  `/tmp/openlist-mac-app.lock` (`until mkdir … ; do sleep 15; done`) before
  launching any copy of it, and `rmdir` it after each capture. Give each
  review capture a fresh `OpenlistReviewSession` id; Debug and Dev builds
  pin the clock to `ReviewClock`.
- Disk is shared and tight: keep one DerivedData per platform and delete
  your build products when done.
- Keep the repo's checks green for what you touch (`Tools/check.sh`, the
  `Tools/run-*-checks.sh` for touched areas, `Tools/run-ios-checks.sh`).
  Update tests and checks that encode the old design.
- Each finished milestone is reviewed by Gemini 4 Neon (earlier ones by
  GitHub Copilot too) against this plan and the artboards before it merges.
