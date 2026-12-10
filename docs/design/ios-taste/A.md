# Session A: Today, Timeline, Activity

The dashboard screens, redesigned with the `ios-taste` skill on the
foundation in [`IOS_TASTE.md`](../IOS_TASTE.md). Phase 0 and Phase 1 for each
screen come first; what changed in code follows each.

## Today

**0.5 s:** a honey-gold ring with a big rounded "2" in it at the top left,
then one heavy card saying what's on now. The day's progress, then the one
thing to do.

**Who.** Someone glancing between meetings or at the start of the day, phone
in one hand, ten seconds to spare. They just came out of a meeting, ticked
something, or a calendar alert brought them here.

**Feel.** Calm and quietly motivated: progress that's honest (one number, one
ring), nothing nagging, and the next step obvious.

**Goals.** Primary: know what to do now and start it (Open Working, Start
working, tick). Secondary: see how far through the day they are; give tasks
with no time a slot (Fit); look over what's overdue, due, tonight, planned and
starred; look back at what's done. Pain points: a long list with no sense of
progress; overdue work lost among the rest; a meeting arriving unnoticed.

**Features → components.**

| Feature | Priority | Component |
| --- | --- | --- |
| How much of today is done | Must | Hero: `OLProgressRing` (gradient) with the count at hero scale inside, "of 13" as its unit; the date and what's left beside it. The one progress signal: the old rail and the done fold's count go. |
| What to do now / next | Must | The Now card's first line set heavy: its role as a module label, the title at title 2, the time left, and a filled primary button (Open Working, Resume, Start working). Later lines stay quiet. |
| Fit, connect a calendar | Should | Notes at the Now card's foot, as before. |
| Today's tasks by group | Must | One card per group (heterogeneous dashboard), the group's label and count inside the card as a module label with a glyph; the tasks stay rows inside it. Overdue's label is red with a warning glyph (shape as well as colour). |
| Done today | Could | The fold under the groups, without a second count, and View Activity. |
| A day all done | Should | The clear state becomes the screen: the full ring with the day's count, "Today is clear" in the serif, and the day's numbers (streak, time focused) as stat figures; a success haptic as the day clears. |
| No tasks at all | Should | A skeleton of the day: the empty ring and ghost rows, then Add a task. |

Mode: Dashboard (`OLScreen(mode: .dashboard)`): figures and cards on the
ground. At accessibility sizes the hero stacks the ring over its words.

## Timeline

**0.5 s:** a tall card of the day's hours, with a solid honey block for the
work under way, teal-edged blocks for meetings and the red now-line; above it
a week whose today stands out by size.

**Who.** The same person, planning: fitting the afternoon around meetings,
or looking ahead at Friday. A minute, not ten seconds; they drag and drop.

**Feel.** In control, efficient: time as space (Calendar), the day's shape
readable before any label.

**Goals.** Primary: see the picked day's shape and place unplanned tasks on
it. Secondary: move a block, tick one, open one; glance at how busy the other
days are. Pain points: telling a meeting (fixed) from a task's slot (movable)
at a glance; a week strip whose days all look alike.

**Features → components.**

| Feature | Priority | Component |
| --- | --- | --- |
| Pick a day, see the week's load | Must | `OLWeekScale`: seven columns; today's date larger, rounded and bold, the days gone by dimmed, the picked one filled; under each date, up to four dots for what's on that day. |
| The day's hours | Must | `OLDayTimeline`: the same grid, drag and VoiceOver as before, with blocks that tell meetings from tasks by shape: a meeting is a teal-tinted block with a solid bar down its leading edge and no checkbox; a task's block keeps its round checkbox. |
| Tasks to plan | Should | The chip row, each chip with a grip glyph that says "drag" without an instruction line (the skill: no instruction headers). |

Mode: Dashboard.

## Activity

**0.5 s:** a big "81" beside a grid of honey squares, a week a column for
twelve weeks, each with its count; then the picked day's list.

**Who.** Someone at the end of the day or week, curious or wanting a lift:
"am I getting things done?", or looking for what they did on Tuesday, or
taking back the last change.

**Feel.** Motivated, with a sense of rhythm: a number to be proud of and a
trend to keep.

**Goals.** Primary: see how much got done and the trend. Secondary: open a
day's completions; undo the latest change. Pain point: counts as grey text
that say nothing about rhythm.

**Features → components.**

| Feature | Priority | Component |
| --- | --- | --- |
| How much got done | Must | Hero card: `OLHeroMetric` for the twelve weeks' total, the streak as a stat beside it, both in ink. |
| The trend, and picking a day | Must | `OLActivityHeatmap`, the Mac's heatmap: a column a week, its days down it, each shaded by its band with its count written in it, months over it, weekdays beside it, the bands named under it. The picked day has an ink ring, today an ink dot (apart by shape, and each says so to VoiceOver). A tap picks the day; each day is its own VoiceOver button. |
| What happened that day | Must | The picked day's card of rows, its count as a small stat in the header. |
| Recent changes, Undo | Should | The card of change rows as before. |
| Nothing done yet | Could | The empty grid, and a line under it: "Nothing done yet. Each task you complete shades its day." |

Mode: Dashboard.

## What changed

### Today

- **Hero** (`TodayHero`, `OLDayRing`): the progress rail and its "2 of 13
  done" line became the gradient ring with the count at hero scale inside and
  "of 13" as its unit; beside it the date, "11 to go" and, in red with a
  glyph, how many are overdue. The ring keeps `today.progress` and reads "2 of
  13 done". Skill: hierarchy through scale; show data, don't list it.
- **Now card** (`OLNowLead`): its first line is the next thing to do, set
  heaviest after the hero: a module label ("Now · Working") with a glyph, the
  title at title 2, its time as a rounded figure in the accent, and Open
  Working / Resume / Start working as the screen's one filled primary button.
  Lines after it stay as they were. Skill: one primary action per screen;
  button hierarchy.
- **Sections** (`OLSectionCard`): each of Overdue, Due today, Planned, Tonight
  and Starred is a card with its label, glyph and count inside, the rows a
  level down in it. Skill: cards for heterogeneous content, rows for lists.
- **Done today**: the fold names its rows without a second count (the ring
  has it). Skill: one progress signal; restraint.
- **Clear** (`TodayClear`): the full ring with the day's count, "Today is
  clear" in the serif, the streak and the time focused today as figures in a
  card, and Look at tomorrow as an outline button; a success haptic as the day
  clears. Skill: celebration moments; the screen becomes the content.
- **No tasks** (`TodaySkeleton`): the empty ring beside the date and ghost
  rows, then Add a task. Skill: empty states show structure.
- Dashboard mode.

### Timeline

- **Week** (`OLWeekScale`): today's column says "Today" over a larger,
  rounded, bold date; days gone by are quieter; up to four dots under each
  date count what's on it (meetings, planned slots, tasks due). VoiceOver
  hears the count as the day's value. Skill: hierarchy through scale; inline
  data.
- **Blocks** (`OLDayTimeline`, `OLDayBlock`): a meeting is a teal-tinted
  block with a solid bar down its leading edge and no checkbox; a task keeps
  its card and round checkbox. Bar against circle tells them apart without
  colour. Skill: Differentiate Without Color; time as visual space.
- **To plan**: each chip carries a grip glyph; the instruction line above the
  row is gone. Skill: restraint (no instruction headers).
- Dashboard mode.

### Activity

- **Hero card** (round 3): the twelve weeks' count and the streak, both in
  ink (round 2 set the count in the accent and the streak in ink, two colours
  for two figures of one kind), and `OLActivityHeatmap` under them on the
  phone, beside them on a wide card (an iPad), at the Mac's 30 pt day. It
  replaces round 2's daily bars (`OLDailyBars`), which read as a barcode and
  drew the data differently from the Mac's heatmap. A day's count is written
  in it in ink, or on the two strongest bands white (light) or the page's
  near-black (dark): 4.5:1 or more on every band in every appearance. The
  grid keeps its size at every text size (its labels to extra large), with
  the Large Content Viewer on each day; the picked day below says it in full.
- **The picked day**: its count as a small stat in the group's header.
- With nothing done, the empty grid and a line saying how it fills.
- Dashboard mode.

### Round 3: the dock, the tray, Select, the iPad's columns

- **Dock** (`OLDock`): one accent. The tab on show draws its symbol and word
  in `OL.accentText` on `OL.selectionWash` whichever tab it is, the others in
  the secondary ink; the Inbox's count is `OL.accent` with white digits, as
  the iPad's and Mac's sidebars draw it. Round 2 drew each tab in its
  screen's colour and the badge in the teal highlight. The tabs keep their
  size at every text size, with the Large Content Viewer on each.
- **Tray** (`OLTrayView`): drawn in the other appearance's colours, so it
  stands off any page: the warm dark with white words over a light page, the
  paper with ink over a dark one, where the dark tray sank among the cards.
  A hairline in the tray's own line colour holds its edge (stronger with
  Increase Contrast); the shadow stays the page's.
- **Select** (`SelectMode`): subtasks stay indented under their task, as on
  the list page. A subtask whose task isn't open to pick steps out to the
  nearest one that is.
- **Today beside its hours** (iPad, `PadToday`): with the schedule column on
  show, Today drops its Timeline button, which would open the hours already
  beside it.
- **Work on a wide iPad**: "Planned today" sits on the line "Work" does, the
  two columns' headings on one baseline.
- **The Now card's lists** (`OLNowLead`, and `OLNowCardLine` for Next): a
  session's list is marked by its glyph, as task rows mark it (round 3's
  fix 16, session C): its emoji, or its symbol in its readable colour, the
  Inbox's tray; no longer a colour dot.
- **Minutes**: "50 min left" and "in 50 min" count from the clock's minute
  (`PhoneWork.clockMinutes`), so the work's end and the next start, a few
  seconds apart, can't read a minute apart on one card.

### Round 4: one header for Today, a quieter heatmap, one Work card

- **One header for Today** (`OLDayHeader`, fix 11): Today's list and its
  hours draw the same header, as the Inbox and Lists set theirs: the serif
  title in the top bar with the List/Calendar toggle and the gear at its
  trailing edge, and the day under the title. The toggle replaces the list's
  calendar button (its calendar half keeps `today.timeline`) and stays in
  one place when the view switches; the Timeline gains the gear. The hero
  drops its date (the header has it) and keeps what's left and what's late.
  Work takes the same header. On the iPad, the hours beside Today's list
  (`.companion`) draw no date of their own, so the day is printed once
  (fix 15).
- **Fit into calendar** (fix 9): the Now card's note button and the
  Timeline's header action, which was "4 to plan", carry the Mac's name for
  the action; VoiceOver's hint keeps the count.
- **Tasks to plan wrap** (fix 15): the chips wrap onto two rows at most,
  inside the column, instead of a sideways rail that ran off the screen's
  edge. Past two rows a "+2" chip ends the second and shows the rest, and
  "Less" folds them again.
- **Heatmap** (fix 6, with the Mac's session F): no day writes its count. A
  day with nothing done is a hairline outline, so the first fill is the first
  task, in every appearance; a day still to come isn't drawn. The legend is
  each band's swatch with its counts beside it ("0 1 2–3 4–6 7+"), no words
  on a band. The count is in each day's VoiceOver label, the picked day's
  card below, and the Large Content Viewer. At the accessibility text sizes
  it draws the last six weeks at up to 48 pt a day, its labels growing to
  AX2.
- **One Work card** (fix 12): the work in hand (Today's Now card down to its
  first line and Open Working) with the minutes worked today and the day's
  strip at its foot, under a hairline: "Worked today 40 min · Since 10:00",
  the running line without the title the card shows. With nothing in hand
  the minutes are the card alone, at stat size. The strip is 14 pt, not a
  sliver. The sessions' group is "Sessions", as the Mac names it.
- **Dock** (fix 17): the tabs' words scale with the text size, caption 2,
  up to AX1 (20 pt), the largest at which the four fit the 64 pt bar on a
  375 pt iPhone; past it the Large Content Viewer shows each tab large.

### Round 5: the day in Work, a raised now in dark, Fit once

- **Work fills a wide iPad** (fix 5): under the work in hand, the left
  column's height is the day: "Worked today 40 min · Since 10:00" over the
  hours from 07:00 to 21:00 (earlier or later for work or a slot outside
  them) on Today's timeline grid (`OLDayColumn`). Each session is a flat
  segment down a rail beside the hours, and the day's slots are the
  timeline's blocks beside the rail, done, under way and to come, with the
  now-line across both; a key under the minutes names the rail "Worked" and
  a block "Planned". A slot opens its task, the one under way Working. Planned
  today and Sessions stay on the right. The hours share out the column's
  height; a window under 640 pt, or the accessibility sizes, keep the phone's
  strip under the work and scroll. The phone's Work is as it was.
- **The strip is a chart** (fix 17, with the Mac's session F): each session a
  flat, square-cut segment on a bar only 3 pt round, 12 pt tall, and now a
  1 pt ink hairline a little past its edges. Nothing round to read as a knob.
- **Now in dark** (fix 7, with the Mac): work under way is the raised fill
  (`OL.raised`) with ink words and a 3 pt ink rule down its leading edge, not
  the light mode's solid ink, which in dark was a white slab. Light is as it
  was.
- **Fit into calendar once a screen** (fix 11): beside Today's list, whose
  Now card has the pill, the Timeline's header counts instead ("4 to plan").
  Where the Timeline stands alone (the phone, the iPad's whole-window
  timeline) no card offers it, so its header holds the same pill rather than
  the text it had; at the accessibility sizes the pill goes under the header.
- **The timeline ends cleanly** (fix 13): on the phone the hours' card runs
  on under the dock, where the dock's fade takes them, so no block is cut at
  the card's edge and no band is left empty above the dock; the scroll keeps
  the last hour clear of the fade. With no dock (iPad) the card is as tall as
  the whole hours it holds, so the hour at its top and the one at its foot
  show whole.
- **AX sizes** (fix 10): "Open Working" (and Resume, Start working) is the
  card's full width at the accessibility sizes. The dock's Inbox count sits
  beside the tray, its left edge 2 pt past the symbol and its middle on the
  symbol's top, so it covers the symbol at no size.
- **Overdue, calmly**: Today's Overdue section is a section like the others,
  its words in the section's ink and only its symbol red (the rows' chips say
  how late), and its header on the same fill as its rows, not a band.
- **Today in the heatmap** (K1): the picked day keeps its ink ring; today is
  an ink dot in the middle of its day (the page's colour on the darkest
  bands), so the two read apart by shape.

## New components (to promote)

| Component | File | What |
| --- | --- | --- |
| `OLDayRing` | `OpenlistiOS/Design/OLTodayParts.swift` | A ring with a hero figure inside, scaled with Dynamic Type; its own skeleton at 0 |
| `OLNowLead` | same | The Now card's heavy first line |
| `OLSectionCard` | same | A card of rows with its module label and count inside |
| `OLDayFigure` | same | A centred stat for a row of figures |
| `OLTightLabel` | same | A label style with the glyph close to its words |
| `OLWeekScale` | `OpenlistiOS/Design/OLTimelineParts.swift` | The week strip as a scale, with each day's load |
| `OLDayTimeline`, `OLDayBlock` | same | `OLTimeline` with meetings drawn apart by shape |
| `OLActivityHeatmap` | `OpenlistiOS/Design/OLActivityParts.swift` | The Mac's twelve-week heatmap, which picks a day; six weeks at the accessibility sizes |
| `OLDayHeader` | `OpenlistiOS/Design/OLTodayParts.swift` | A tab's day header: the title in the top bar, its buttons, the day under it |
| `OLDayColumn`, `OLDayColumnKey` | `OpenlistiOS/Design/OLWorkParts.swift` | The day's hours filling a height: sessions down a rail, slots as the timeline's blocks, and their key |

## For the foundation

`PhoneTaskSwipe` paints the mode's card (`\.olSurfaceMode`'s `card`) under
every task row, and `OLSectionCard` now fills itself with the same, so a
section's header and its rows are one surface on either mode (round 5; it
filled `OL.surface`, which drew the header as a band of its own on a
dashboard).

## Tests changed

- `PaperAppearanceUITests`: Today's count is the ring's value now, not a
  line of text, so the seeding check waits for `today.progress`'s value and
  the XXXL check measures the ring (over 150 pt) instead of the old caption.
- `ScreensUITests.testTodayClears` and `CaptureGalleryUITests.test03_today_clear`:
  the tick-every-task loop taps a row that is on the page and not under the
  tray, putting the tray away or scrolling first; with the hero and the heavy
  Now card the last rows sit lower, where UI tests' lingering tray covered
  them.

- `ScreensUITests.testQuickAddUsesTheTimelinesDayUnlessTheTitleNamesAnotherDay`
  (round 4): the tasks to plan now wrap onto two rows behind a "+N" chip,
  so the test shows them all (`plan.more`) before looking for the task it
  added to Friday's.

- `ScreensUITests.testTimelineDragToPlan` (round 5): the hours' card runs on
  under the dock now, so the drops are measured against the hours in sight
  (down to 56 pt above the dock's bar, where its fade begins) rather than the
  card's whole height, which put the first drop in the edge that scrolls the
  grid and the second under the dock.

## Follow-ups after merge

- On a wide iPad (session E's `OLPadColumn`), Timeline at `.companion` drops
  its "Today" header and view toggle, and Today at `.primary` its Timeline
  button (round 3).
