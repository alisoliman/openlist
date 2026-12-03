# Session D: Task detail, Working, Work, Select, Settings, Trash

The ios-taste skill's Phase 0 and Phase 1 for each screen, written before the
code. Phase 2 follows `docs/design/IOS_TASTE.md`: its tokens, modes and
components, nothing picked by hand.

## Task detail

```swift
// 0.5s: The list's colour washing the top, a glass disc with its emoji, and
// the task's name in large bold type; under it a grid of small cards.
```

- **Who.** Someone who tapped a task on Today or in a list, between two other
  things. They came to change one fact (when, where, how urgent), jot a note,
  tick a subtask, or start on it. Under ten seconds, usually.
- **Feel.** Efficient and calm, and the task should feel like a thing of its
  own rather than a record in a form: the Contacts poster, at the list's
  colour.
- **Goals.** Primary: change a property in one tap. Secondary: start working,
  complete it, add subtasks, read what happened to it. Pain point: a form of
  identical grey rows where the fact you want (is it late?) reads like the
  rest.
- **Features → screen.** Must: title, the facts as tappable cards, Start
  working. Should: note, subtasks with progress, Plan for today and its
  estimate. Could: history (a step away, previewed by its first fact).
- **Components.** Poster band (`OLPosterBackground`) behind the top, fading
  into the utility canvas; a glass monogram (`OLGlassMonogram`) holding the
  list's emoji; the list's name as a glass chip that moves the task (the list
  is the poster, so it isn't repeated as a card); the title at large-title
  bold beside its checkbox. Properties as module cards (Weather's anatomy:
  label, value, a small visualisation): When (full width, toned late or
  today), Priority (a three-bar meter, its count of bars the cue without
  colour), Labels (their dots and names). Plan card: Plan for today as an
  `OLPillToggle`, the estimate's slider. Subtasks: a ring of done over total
  beside the count. History: a card with its first fact, Created … ago. Start
  working stays the one primary, in the dock's place; Trash beside it in ink,
  set apart by position.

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
- **Components.** Utility mode. An identity header: the app's icon, drawn from
  its own vector layers, its name in the serif, version and how sync stands in
  one line. Groups by intent, each with its tile colour from the analogous
  collection (Health's colour per domain), in hue order down the page so
  neighbours stay in key: Tasks (copper), Swipe actions (amber),
  Notifications (gold), Motion (straw), Calendar (olive). Brick stays out
  (beside danger's red). Library and About stay grey: places and the app's
  own pages, not settings.
  Binary settings are `OLPillToggle`s (the skill's swap for a Toggle in a
  section).

## Trash

```swift
// 0.5s: A large count of what's in Trash over one bar split by age, then the
// items with Restore beside each, and Empty Trash alone at the bottom.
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
  rows with Restore as a small honey capsule (the screen's primary act, one
  per row) and the hold-to-erase × after it; Empty Trash isolated by position,
  32 pt below in its own place, keeping the danger capsule the foundation
  reserves for it. Empty: `OLSkeletonState(.rows)`, ghost rows under "Trash
  is empty".

## New parts, for promotion

In `OpenlistiOS/Design/`, named for this session's areas:

| File | Part | Use |
| --- | --- | --- |
| `OLDetailParts.swift` | `OLPropertyCard` | A fact as a module card (label, large value) inside a `Button` or `Menu` label |
| | `OLCardPair` | Two cards at one height, stacked at accessibility sizes |
| | `OLPosterBackButton` | `OLBackButton` in ink, for a poster (honey words miss 4.5:1 on its tones) |
| | `OLPriorityMeter` | Priority as three rising bars, the count its non-colour cue |
| | `OLTimelineNode` | One change on a vertical timeline: glyph node, rule, sentence, time |
| | `OLFont.propertyValue`, `OLFont.posterTitle` | 20 semibold; 34 bold |
| `OLUtilityParts.swift` | `OLAppMark` | The app icon drawn from `Openlist.icon`'s own layers |
| | `OLTintTile`, `OLTintedSettingsRow` | A settings tile in a collection colour (ink glyph), and the row that takes it |
| | `View.olPillActivation(isOn:)` | Points an `OLPillToggle`'s activation at the part that flips it, so VoiceOver and UI tests' taps toggle it |
| | `OLSelectBar` | The bulk bar with hierarchy: one filled primary, glyph moves, the destructive one after a rule |
| `OLWorkParts.swift` | `OLDayStrip` | A day's hours as a track with recorded spans and a now tick |

`OLPillToggle` itself should probably adopt `olPillActivation`: without it an
automated tap lands between Off and On.
