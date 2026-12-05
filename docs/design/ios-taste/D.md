# Session D: Task detail, Working, Work, Select, Settings, Trash

The ios-taste skill's Phase 0 and Phase 1 for each screen, written before the
code. Phase 2 follows `docs/design/IOS_TASTE.md`: its tokens, modes and
components, nothing picked by hand.

## Task detail

```swift
// 0.5s: The task's name in the serif after its checkbox, its list's emoji
// and name in a line under it, and under that a grid of small cards.
```

- **Who.** Someone who tapped a task on Today or in a list, between two other
  things. They came to change one fact (when, where, how urgent), jot a note,
  tick a subtask, or start on it. Under ten seconds, usually.
- **Feel.** Efficient and calm, and the task should feel like a thing of its
  own rather than a record in a form, in the app's one honey palette: the
  list's colour names the list, it doesn't paint the page (round 3: the
  saturated poster diluted the ochre and pushed the first card to mid-screen).
- **Goals.** Primary: change a property in one tap. Secondary: start working,
  complete it, add subtasks, read what happened to it. Pain point: a form of
  identical grey rows where the fact you want (is it late?) reads like the
  rest.
- **Features → screen.** Must: title, the facts as tappable cards, Start
  working. Should: note, subtasks with progress, Plan for today and its
  estimate. Could: history (a step away, previewed by its first fact).
- **Components.** The page's own canvas, the list's colour only as C's
  `OLListWash` at the top (10%, gone 160 pt down). 8 pt under the top bar,
  the task's checkbox and its title in the serif at 36, the list page's size:
  the checkbox is the one glyph that leads the title (round 4 fix 13 took
  away the 56 pt list tile that stood before it; list pages keep theirs).
  Under the title, aligned with its words, the metadata line the Mac's
  inspector has (`mac-light/07`): the list's emoji (the Inbox's tray) and
  its name in secondary words with ⌃⌄, the menu that moves the task, on
  every page, the column's included, a 44 pt target. The way back is the
  `OLBackButton` every pushed page has. In the iPad's task column the star
  sits at the end of the title's first line (the column's corner holds × and
  ⋯ only, round 3 fix 11).
  Properties as module cards (Weather's anatomy: label, value): When (full
  width, toned late or today), Priority (`OLPriorityFlag`, the filled flag in
  ink, before the level's word, "High": the glyph the rows draw, round 4
  fix 8; red is lateness's alone), Labels (their dots and names). A card
  with nothing set says what a tap does, "Add date", "Add priority", "Add
  labels", in the secondary grey at body size (`OLPropertyPrompt`), a step
  under a set value's title 3, so it reads as a place to fill rather than
  a large "None" (round 5 fix 23); VoiceOver still says None. Plan card: Plan for today as an `OLPillToggle`, the
  Settings pill, the only look "on" has (round 4 fix 5); for a task its date
  already puts on Today, that pill set On and disabled (its picked part an
  outline, its word still in ink) after a small grey lock, the reason in the
  line under it. The pill sits beside its words while both fit on a line,
  under them where they don't (the accessibility sizes), never with its
  words broken. Then the estimate's slider. Subtasks: a ring of done over
  total beside the count. History: a card with its first fact, Created …
  ago. Start working stays the one primary, in the dock's place, with
  Trash beside it in ink, set apart by position. The bar is the scroll's
  bottom inset (`safeAreaInset`), so the page's last card comes to rest 56
  pt above it (16 pt and the page's 40 pt foot) at every text size, on
  iPhone and in the iPad's column. It stands on a band of the page's ground
  (`DetailBarGround`): solid from 28 pt above its top to the screen's edge,
  fading out, eased, over the 20 pt above that, so what scrolls under the
  bar is gone before it and nothing shows under or between its buttons, at
  rest or scrolled (round 5 fix 1: the shared dock fade had been anchored to the
  screen's edge, 34 pt below the bar's top, and let History show through).

## Task history

```swift
// 0.5s: A thread of dots down the page, each a change, grouped by day.
```

- **Who.** Someone asking "when did I move this?" or "how long has this been
  open?". Reading, not acting.
- **Feel.** Confident: a clear account.
- **Goal.** Find one change by when it happened. Pain point: a flat log where
  every line looks the same and the days run together.
- **Components.** A timeline: a vertical rule with a node per change, the
  node's glyph saying what kind (tick, calendar, arrow, star); day headings;
  the time in tabular digits; Created as the last node. A sentence per change,
  its detail whispering under it.

## Working (the focus timer)

```swift
// 0.5s: A large gradient ring with one big rounded number in it, and one
// honey disc under it.
```

- **Who.** Someone heads-down on one task, glancing at the phone between
  paragraphs. They want to know how long they've been at it and to pause or
  finish without thinking.
- **Feel.** Calm and focused: nothing moves but the minutes, nothing else
  competes.
- **Goals.** Primary: see time on the task. Secondary: pause or resume, mark
  done, stop. Pain point: controls of equal weight next to each other, where a
  glance-tap lands on Stop.
- **Components.** Dashboard mode (`OL.ground`). The minutes worked as the hero
  in the timer role (rounded, tabular, the largest thing on the screen), its
  unit in small caps; the gradient `OLProgressRing` shows worked against the
  estimate, greyed while paused; one sentence under it with the minutes left
  and the block's times. Controls by hierarchy: Pause as the 72 pt honey disc
  in the middle, Done beside it, Stop the quietest, each named under its disc.
  The task's name and list over the ring, smaller than the number. Next stays
  as one quiet line at the foot.

## Work (the Work tab)

```swift
// 0.5s: A big amber figure of minutes worked today over a strip of the day
// with today's work filled in.
```

- **Who.** Someone opening the Work tab to see where the day stands before
  the timeline.
- **Feel.** Motivated, quietly: the day's effort is visible.
- **Components.** One card at the top: `OLModuleLabel` in the Work identity's
  amber, `OLHeroMetric` (stat scale) of minutes worked today, and a day strip
  (the plan's waking hours as a track, each recorded session a filled span,
  now as a tick): time as visual space, the Calendar DNA's lesson. One
  sentence: how many sessions, and what's running.

## Select mode

```swift
// 0.5s: A big count, honey ticks down the rows picked, and a dark bar with
// one honey Done pill and Trash apart at its end.
```

- **Who.** Someone tidying a list: picking several tasks to finish, push to
  tomorrow or move.
- **Feel.** Efficient: in control of many at once.
- **Goals.** Primary: act on the picked tasks. Pain point: five identical
  white icons where Trash sits beside Mark done.
- **Components.** The count as a stat-scale figure (number and "selected" in
  one line), the list's name under it; rows unchanged (the selected state is
  the honey tick and the highlighted row). The bulk bar keeps the tray slab
  but takes the DNA's hierarchy: Mark done as a filled honey capsule with its
  words, the three moves as icons each named under it (Today, Tomorrow,
  Move), as the dock names its tabs, and Trash last, after a divider. Where
  the row can't hold Mark done's words beside them, Mark done takes a line
  of its own above them.

## Settings

```swift
// 0.5s: The app's own icon and name at the top, then short cards of rows
// with small coloured tiles down the page.
```

- **Who.** Someone who came to change one thing that bugs them (the undo
  window, haptics, swipe shortcuts) and leave.
- **Feel.** Efficient, familiar, trusted.
- **Goals.** Find the one setting fast. Pain point: a long grey list where
  every row looks the same.
- **Components.** Utility mode. The serif large title, "Settings", beside
  Done, as the iPad's Settings page has it (round 3: the phone's sheet had a
  small grey eyebrow). An identity header: the app's icon, drawn from its own
  vector layers, its name in the serif, version and how sync stands in one
  line. Groups by intent. Every row's tile is one tone, the brand's ochre
  glyph on a paper well (`SettingsTile`): round 3 found the run of collection
  colours (copper, amber, gold, straw, olive) read as a rainbow, and the
  Mac's Settings has no tiles at all. Binary settings stay `OLPillToggle`s
  (the owner's decision), the only look "on" has: a state that isn't a
  setting (Calendar access, iCloud sync) is said in the values' grey, as
  Notifications' "Off" is, never in green (round 4 fix 5); only a problem
  takes a colour, red.

## Trash

```swift
// 0.5s: A large count of what's in Trash over one bar split by age, then the
// items with Restore and a red Hold to erase, and Empty Trash alone at the
// bottom.
```

- **Who.** Someone who deleted something by mistake and wants it back; less
  often, someone clearing out.
- **Feel.** Reassured: nothing is gone until they say so.
- **Goals.** Primary: restore one thing. Secondary: erase one, empty all. Pain
  point: not knowing whether Trash empties itself.
- **Data.** Openlist never empties Trash on a timer (`Store+Trash`: "No timer
  or retention period calls it"), so "how long until it's emptied" is stated
  as a fact: kept until you empty Trash. Age is shown as data: a composition
  bar of today, this week and older.
- **Components.** `OLHeroMetric`-style count; `OLCompositionBar` of ages in
  a sequential scale (the ring tone at full, 60% and 30% strength: ages are
  ordered, and the collection's word tones all walk to pale under Increase
  Contrast, where a hue per age stopped telling them apart);
  rows with the Mac's two words (round 3 fix 10: three filled Restore pills
  stacked into a heavy column): Restore as a honey text button, Hold to
  erase in red after it (a tap asks), under the row's words on a phone and
  at its end where the rows are 560 pt or wider; a swipe to the left shows
  Erase on a red well, which asks too, as a full swipe does. Empty Trash
  isolated by position,
  28 pt below in its own place: red words on a soft red capsule, the pale
  red well in light and the deep red well at half strength in dark (round 4
  fix 16: a wash of the light red read as brown there). Empty: `OLSkeletonState(.rows)`, ghost rows under "Trash
  is empty".

## Library failure

Its design is in `E.md` (Library failure). Round 3 (fix 7): at the
accessibility text sizes the ghost rows give their room to the words, leaving
the warning disc alone at a fixed 56 pt and tighter gaps, so Try again and
the advice under it stay on the first screen.

## New parts, for promotion

In `OpenlistiOS/Design/`, named for this session's areas:

| File | Part | Use |
| --- | --- | --- |
| `OLDetailParts.swift` | `OLPropertyCard` | A fact as a module card (label, large value) inside a `Button` or `Menu` label |
| | `OLCardPair` | Two cards at one height, stacked at accessibility sizes |
| | `OLPriorityFlag` | Priority as `flag.fill` in ink at its words' size, before the level's word |
| | `OLTimelineNode` | One change on a vertical timeline: glyph node, rule, sentence, time |
| | `OLFont.propertyValue`, `OLFont.posterTitle` | 20 semibold; the serif at 36, as a list page's name |
| `OLUtilityParts.swift` | `OLAppMark` | The app icon drawn from `Openlist.icon`'s own layers |
| | `OLTintTile`, `OLTintedSettingsRow` | A settings tile in a collection colour (ink glyph), and the row that takes it |
| | `View.olPillActivation(isOn:)` | Points an `OLPillToggle`'s activation at the part that flips it, so VoiceOver and UI tests' taps toggle it |
| | `OLSelectBar` | The bulk bar with hierarchy: one filled primary, glyph moves, the destructive one after a rule |
| `OLWorkParts.swift` | `OLDayStrip` | A day's hours as a track with recorded spans and a now tick |

`OLPillToggle` itself should probably adopt `olPillActivation`: without it an
automated tap lands between Off and On.
