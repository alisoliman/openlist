# Taste rubric

How the two taste skills in `.claude/skills/` apply to Openlist, a native app.
`ios-taste` (pproenca/dot-skills) leads: it is written for SwiftUI. The
`design-taste-frontend` skill (Leonxlnx/taste-skill) builds marketing websites,
so only its rules about copy, one system and motion carry over; its web kit,
browser checker, photographs, shaders and hero sections do not apply. The
Apple interaction and Emil Kowalski skills still decide navigation, states and
motion details.

## Who and what

Someone between commitments, glancing at the phone or a corner of the Mac, who
wants the next thing done and the rest out of the way. The feeling is calm and
focused. That makes Openlist a utility (`ios-taste`'s Contacts mode, lists and
rows), with two dashboard moments where figures lead: Working and Activity.

## The 0.5-second test

What each iPhone screen shows before a word is read. A capture that doesn't
match its line is the thing to fix.

| Screen | First half-second |
| --- | --- |
| Today | A serif Today over the week, the Now card, then the day's tasks |
| Timeline | The day as a column of hours, the work on now in the honey |
| Inbox | A count to triage and one honey Triage button over the captures waiting |
| Lists | A grid of list cards, each with its glyph |
| List page | The list's glyph and serif name over its tasks |
| Task detail | The title beside its checkbox, then When, Priority, List, Labels |
| Working | A ring with the minutes left at its centre |
| Activity | The count done in honey over twelve weeks of bars (honey squares on the Mac) |
| Triage | One card: the task, where it goes and when |
| Find | A search field with token chips over the hits |
| Settings, Trash | A grouped list |
| Capture | A sheet with a text field over the keyboard |

## Rules

**One system.**
- Type: the iPhone's roles are `OLFont` (Dynamic Type); the Mac's are `NXType`
  (micro 10, caption 11, callout 12, body 13, headline 15, title 17, largeTitle
  22, with display and timer sizes). No Mac UI text is a literal size or under
  10 pt; `Tools/run-type-scale-checks.sh` holds that in `check.sh`. Shapes'
  symbols take `NXGlyph`; editor-matched rows take `NXEditor`'s sizes.
- Colour: one palette on every platform, the ios-taste generator's seed-38
  honey (`SharediOS/OLPalette.swift`, derived into `OL` in
  `SharediOS/OLTokens.swift`; `docs/design/IOS_TASTE.md` has the table). The
  Mac copies its numbers into `NX` (`openlist/Next/NextTheme.swift`) rather
  than importing iOS code: warm paper surfaces (page `OL.ground`, sidebar the
  iPad's sidebar tone, cards and inspector `OL.card`), and the Honey accent
  (`OL.accent` under white words, `OL.accentText` for words and figures,
  `OL.star` for rings, bars and dots, `OL.accentSoft` for selection and
  chosen options). Honey is the Mac's default; Neutral, the ink, stays a
  choice in Settings ▸ Appearance. Every value keeps its light, dark and
  Increase Contrast forms: 4.5:1 for words (7:1 with Increase Contrast) and
  3:1 for rings and symbols on the paper, cards and the sidebar.
- Places wear the iPad sidebar's collection colours (`NXPlaceColor`, the
  phone's `PhoneTab.identity`): Today gold, Inbox copper, Lists olive, Work
  amber, and the Mac's own places take the colour of the phone's place that
  holds them (Activity Today's, Tasks Lists', Calendar straw). A place's
  glyph wears its colour in the sidebar and on its page's tile. Places
  select with one honey wash, whichever is on show (`OL.selectionWash`,
  `NX.selectionWash`: the iPhone's dock, the iPad's sidebar, the Mac's
  sidebar), as a system sidebar keeps one selection colour; a list's row
  keeps its own colour's wash. A count that asks for attention, the Inbox's
  to triage, is the one accent's badge on every platform: `OL.accent` with
  `OL.onAccent` digits (the Mac's `NextStyle.accent` and `onAccent`), not a
  second hue.
- One accent means the honey is the app's alone: no list or label of the
  sample libraries wears the amber, which reads as it. Reading is teal on
  both (`SampleData`, `PhoneFixture`; `FixtureTests` and TaskHistoryChecks
  hold them to one library). The amber stays a swatch people can choose.
- Colour that means something keeps it: overdue and destructive red, done
  green, the star, and each list's or label's own colour, on its glyph, its
  chip (`NXListTone`), its card's figure and progress, and its selected row.
  Red is lateness and destruction alone. Priority is ink: the meter's bars
  in the secondary ink, as many filled as it's urgent (`NX.priority`), a
  checkbox's ring its open ring whatever the priority, a typed `!high` and
  its chip in the ink.
- On-states read at full strength in both appearances. A switch's track is
  the accent as a mark (`NextStyle.switchTint`, `OL.star`), the bright
  ochre in dark mode rather than the darker fill for words; a switch held on
  by something else (Plan for today on a task due today) keeps its colour
  and wears a lock on its knob instead of dimming. A search match is the
  ink on `NX.matchWash`, a honey that stands off the card and the row on
  show in both appearances.
- Meetings are boxes: a grey fill and a hairline edge on Today's schedule
  and the Calendar, a gone-by one too, so a short one in a lane beside a
  task's card reads as a meeting, not a label.

**Hierarchy through scale.** The screen's subject is the largest thing on it.
Working's minutes sit in a ring; Activity's count is a figure in SF Rounded
in the honey (34 pt on both), not a grey line. The Mac's Today carries the
phone's ring with the done count at its centre, Work its live timer (the
day's total is a line in the card's footer, so the same minutes don't lead
twice), and each list card its open count in the list's colour (`NXType.hero`,
`NX.rounded`).

**One map.** The places both platforms have keep one name and order:
Today, Inbox, Lists, Work. The Mac's sidebar then adds its own (Calendar,
Tasks, Activity); ⌘1 to ⌘7 follow the sidebar.

**Show data.** Progress is a ring or a bar, a count is a figure, a sentence
only says what a number means. The Mac's work card draws its recorded time
against the estimate as well as saying it.
- Work is one card on both platforms: the work in hand, its timer and
  controls on top, and Worked today's total with the day drawn as a strip
  (from 07:00, or the first work, to 21:00, or the hour after the last) in
  its footer; the sessions are listed beside it.
- Activity's heatmap is a picture, not a table: no count is written in a
  day (it's under the pointer, in the day's panel once picked, and in
  VoiceOver's words), a day with none recorded is outlined rather than
  filled, so the first fill is one task, and days still to come aren't
  drawn. The legend is each band's swatch with its counts beside it, in the
  secondary ink, no words on the fills.

**Restraint.** No label that repeats what the screen already says (a triage
card no longer says TRIAGE), no subtitle that describes the page instead of
stating a fact about it. Ask what is lost if an element goes; if nothing, it
goes.
- A row doesn't repeat its group's heading: on Today, Due today's and
  Tonight's rows show a time but no day, Starred's no star. Overdue keeps
  each row's day, which says how late it is.
- A Mac row shows at most three chips, when it's due (or was done), its
  list, priority and star first; the rest fold into one "+N" chip that
  names them under the pointer and to VoiceOver. The inspector shows them
  all.
- Metadata is drawn one way on every page: filled chips, on Today, Tasks,
  a list and the triage card alike.
- A due day and time are one chip, as the phone's: "Fri 25, 18:00", or the
  time alone today. A time wears the clock and a day the calendar; the
  bell is a reminder's alone.
- A block on Today's schedule too short for its title on one line takes
  two, drawn on into the free time below it, never over what comes next.

**Copy.** From the taste skill's `copy.md` and `copy-tells.md`:
- Buttons are a verb and what it acts on: Open timer, not Working….
- Headings and states name things plainly: Nothing on now, Not started.
  No question as a heading, no stock line (Ready when you are).
- Subtitles carry facts: counts, dates, a span, a rule that matters
  (Trash: 3 items · kept until you erase them).
- No slop words, exclamation marks or em-dash runs; sentence case for
  headings, labels, states, tooltips and VoiceOver's words.
- The Mac's buttons and menu items take Title Case, the macOS convention:
  Move All to Today, Fit into Calendar, Find a Slot, Stop Working, Show All
  Open Tasks (articles, conjunctions and prepositions of four letters or
  fewer stay lower case inside a title). The iPhone and iPad keep sentence
  case for theirs.
- One word per action on every platform; only the capitalisation changes.
  The triage card's are Move to, Trash and Done (Move to Weekend in Kyoto
  as its primary button), Work's total is Worked today, and Today's is Fit
  into Calendar (Fit into calendar on the phone).
- The Mac's toolbar has one New Task control on every page: the honey pill
  with a + alone, named under the pointer (New Task (N)) and to VoiceOver,
  as Actions and voice capture beside it are symbols alone.
- A name quoted in a line (Activity's changes, the tray) is whole; the line
  cuts it to the room it has, the quoted name first, so the words around
  it stay ("“Reply to Kasuga about the t…” done"), never at a fixed length
  while the row has room.
- `Tools/copy-lint.py` runs the skill's linter over every string the apps
  show. Its known false hits: Keychain's literal "Unlock", the `!priority`
  syntax, and the mockups' fixture names (Priya, Maya), which tests pin.

**Motion.** One ease-out for interface steps, no overshoot outside the opt-in
lively checkbox, nothing moving because the page scrolled, Reduce Motion
honoured. Animate only the value that changed, in its own transaction, so a
layout settling never drags a part with it (`OLProgressRing`).

**Craft and access.** Tabular digits and numeric text transitions on changing
numbers; `@ScaledMetric` for the iPhone's custom sizes; haptics only for state
changes. A shape that can't hold accessibility text sizes gives way to a
linear layout, as Working's ring does to its bar. VoiceOver reads a group of
figures as one line. A row's metadata line under its title (Trash's "From
Q3 planning · deleted 3 h ago") is 12 pt in the secondary ink, never 11 pt
in the tertiary, and a list's tile in dark mode is the list's colour at
35%, so a dark emoji on it still reads.

## The pass

1. Capture every iPhone route (`OpenlistOpenRoute`, `OpenlistFixtureNow`
   `2026-09-23T10:40:00`, CONTRIBUTING.md) in light, dark and an accessibility
   text size; render the widgets with `Tools/render-widgets.sh`.
2. Write or check each screen's 0.5-second line against its capture.
3. Run `Tools/copy-lint.py` and `Tools/run-type-scale-checks.sh`.
4. Fix, capture again, compare, then run the affected tests.
