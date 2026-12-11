# Openlist interface design

Openlist uses the Linear design brief for its Mac, iPhone, iPad and widget interfaces. New installations open on a near-black canvas. Use the same visual roles in each native layout.

| Role | Dark appearance |
| --- | --- |
| Window or page background | `#08090A` |
| Card or sidebar | `#0F1011` |
| Hairline separator | `#23252A` |
| Primary text | `#F7F8F8` |
| Disabled or nontext detail | `#62666D` |
| Primary action or focus | `#5E6AD2` |

Use a brighter gray for secondary text and a lighter lavender for small accent text on dark surfaces. A white label sits on the lavender action fill. The control's shape, label, checkmark or progress length should communicate its state. Keep user-selected list colors, glyphs and photographs.

Use system sans for display and body text and system mono for technical values. Set display text at medium weight with slightly tighter tracking. Choose sizes for the native layout and support Dynamic Type on iPhone and iPad. Full-color widgets use the app’s appearance preference. Tinted and vibrant widgets use the host’s rendering mode.

Group content on flat panels with subtle borders, 4-point spacing increments and 6-, 12- or 22-point corners where geometry allows. Use short eased feedback for presses and selection. Honor Reduce Motion, Increase Contrast, native keyboard focus and the 44-point mobile touch target.

The current native implementations are `openlist/Next/NextTheme.swift`, `SharediOS/OLTokens.swift` and `OpenlistWidget/Design/WidgetStyle.swift`.

## Earlier design reviews

The following rubric records earlier rounds of the Openlist design. It explains the screen structure and the historical appearance of their fixtures.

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
| Timeline | The day as a column of hours, the work on now in the ink |
| Inbox | A count to triage and one ink Triage button over the captures waiting |
| Lists | A grid of list cards, each with its glyph |
| List page | The list's glyph and serif name over its tasks |
| Task detail | The title beside its checkbox, then When, Priority, List, Labels |
| Working | A ring with the minutes left at its centre |
| Activity | The count done in the ink over twelve weeks of squares in the ink's steps |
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
- Colour: one palette on every platform, ink on neutral grounds
  (`SharediOS/OLPalette.swift`, derived into `OL` in
  `SharediOS/OLTokens.swift`; `docs/design/IOS_TASTE.md` has the table). The
  grounds are white and Apple's system greys in light mode (on iPhone and
  iPad every page the grouped #F2F2F7 under white cards, from round 5; on
  the Mac a white page under #F5F5F7 cards; wells #E5E5EA) and a neutral
  near-black in dark (#0E0E10 under #1C1C1E, #2C2C2E and #3A3A3C). The accent is the ink itself,
  near-black #1D1D1F in light and near-white #F5F5F7 in dark, black and
  white with Increase Contrast: primary buttons, the +, selection, rings,
  hero figures, the star, switches and the heatmap all draw in it, with the
  page's colour for words on its fill. No gold, honey, ochre, amber or cream
  anywhere. The Mac copies the numbers into `NX`
  (`openlist/Next/NextTheme.swift`) rather than importing iOS code (a
  white page, sidebar the iPad's sidebar tone, cards #F5F5F7 and the
  inspector the grouped grey, `OL.card` in dark), and its default accent is Neutral, the ink, with grey
  selection; a hue (Violet, Blue, Green, Orange) stays a choice in Settings ▸
  Appearance. The Honey accent is retired: a device on it moves to Neutral
  once. Every value keeps its light, dark and Increase Contrast forms: 4.5:1
  for words (7:1 with Increase Contrast) and 3:1 for rings and symbols on
  the paper, cards and the sidebar.
- Places have no colour of their own: the iPad sidebar's and the dock's
  glyphs and words are the ink (`PhoneTab.identity`, six neutral steps), the
  Mac's sidebar glyphs the secondary ink (`NXPlaceColor`, one neutral for
  every place), and a page's tile a quiet well. Places select with one
  neutral wash, whichever is on show (`OL.selectionWash` on the iPhone's
  dock and the iPad's sidebar; the ink's grey, `NextStyle.placeSelection`, in
  the Mac's sidebar), as a system sidebar keeps one selection colour, a
  list's row too. A count that asks for attention,
  the Inbox's to triage, is the accent's badge on every platform:
  `OL.accent` with `OL.onAccent` digits (the Mac's `NextStyle.accent` and
  `onAccent`).
- Colour is left to what means something: overdue and destructive red, done
  green, and each list's or label's own colour, on its progress fill, its
  dot and a faint wash at the top of its card (`NXListTone.wash`, derived as
  the phone's `OLListTint`: the same ΔE from the card for every colour, and
  in dark kept at the card's lightness so it never turns muddy). All words
  are ink: a list card's title and open count, a list's chip (its emoji says
  which), eyebrows. A list's emoji sits on a neutral tile, the phone's well
  (`NXListTile`, `NX.tile`, `OL.sunken`'s values), on its card and its
  page's header, never a tile in its colour, and Icon & Colour rings the
  chosen emoji in the ink. Red is lateness and destruction alone, and a late
  chip is red words and symbol on the chips' neutral fill, saying how late
  as the phone does ("3d late", the day itself under the pointer). Priority
  is ink, as on the phone: SF Symbols' `flag.fill` with its level's word
  ("High") on rows, the triage card and the inspector (`NXPriorityFlag`), a
  checkbox's ring its open ring whatever the priority, a typed `!high` and
  its chip in the ink. What drew in amber (a paused timer, time past its
  estimate, a warning) is grey now, its words saying what's wrong. A
  calendar's meetings are grey.
- The sample libraries keep the swatch the honey accent ruled out: no list
  or label wears the amber, and Reading is teal on both (`SampleData`,
  `PhoneFixture`; `FixtureTests` and TaskHistoryChecks hold them to one
  library). Every swatch stays a choice people can make.
- On-states read at full strength in both appearances. The Mac's switches
  are all `NXSwitch`: On with the Neutral accent is the ink's track under a
  paper knob, as a primary button is, so in dark mode a white track and a
  dark knob, 9:1 off Off's grey where systemGray's 3.3:1 read as Off; a hue
  keeps its track under a white knob. A switch held on by something else
  (Plan for today on a task due today) wears a lock on its knob and its
  track a step dimmer, on and unavailable, still 3:1 off Off. A search match is the ink on `NX.matchWash`, a grey that stands
  off the card and the row on show in both appearances.
- Meetings are boxes: a grey fill and a hairline edge on Today's schedule
  and the Calendar, a gone-by one too, so a short one in a lane beside a
  task's card reads as a meeting, not a label.
- Work under way on a schedule (Today's, the Calendar's, Work's day) is the
  accent's fill in light mode. In dark, with the Neutral accent, it's the
  raised fill (`NX.surface`) with ink words and a 3 pt ink rule down its
  leading edge (`NXSessionLook.raised`), never a white slab.

**Hierarchy through scale.** The screen's subject is the largest thing on it.
Working's minutes sit in a ring; Activity's count is a figure in SF Rounded
in the ink (34 pt on both), not a grey line. The Mac's Today carries the
phone's ring with the done count at its centre, Work its live timer (the
day's total is a line over the day's hours, so the same minutes don't lead
twice), and each list card its open count in the ink (`NXType.display`,
`NX.rounded`).

**One map.** The places both platforms have keep one name and order:
Today, Inbox, Lists, Work. The Mac's sidebar then adds its own (Calendar,
Tasks, Activity); ⌘1 to ⌘7 follow the sidebar.

**Show data.** Progress is a ring or a bar, a count is a figure, a sentence
only says what a number means. The Mac's work card draws its recorded time
against the estimate as well as saying it.
- Work is one card on every platform: the work in hand, its timer and
  controls. The iPhone draws Worked today's total with the day as a strip
  under it (from 07:00, or the first work, to 21:00, or the hour after the
  last): flat segments and a hairline for now, nothing that looks like a
  slider. Where there's height, a wide iPad and the Mac, the strip grows
  into the day's hours: Worked today's total over a column from 07:00 to
  21:00, the work recorded as flat segments down a rail, the day's slots
  beside it and the now line across both. The Mac sets it full height
  beside the card, Planned today and Sessions, as Today sets its schedule.
- The Calendar's Not planned yet has one Fit All into Calendar at its top;
  a card's own Find a Slot shows under the pointer and on the card picked.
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
  names them under the pointer and to VoiceOver. The details card shows
  them all.
- Metadata is drawn one way on every page: filled chips, on Today, Tasks,
  a list and the triage card alike.
- A due day and time are one chip, as the phone's: "Fri 25, 18:00", or the
  time alone today. A time wears the clock and a day the calendar; the
  bell is a reminder's alone.
- Today's schedule is 320 pt wide, so a session's title keeps to one line
  with its start trailing; overlapping items share the width in equal
  lanes. On the Calendar, a block too short for its title on one line
  takes two where the time below it is free, never over what comes next.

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
- The Mac's toolbar has one New Task control on every page: the accent's pill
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
numbers: times, timers, hour labels and counters are SF with
`.monospacedDigit()`, never SF Mono, which only code and keycaps keep; `@ScaledMetric` for the iPhone's custom sizes; haptics only for state
changes. A shape that can't hold accessibility text sizes gives way to a
linear layout, as Working's ring does to its bar. VoiceOver reads a group of
figures as one line. A row's metadata line under its title (Trash's "From
Q3 planning · deleted 3 h ago") is 12 pt in the secondary ink, never 11 pt
in the tertiary.

## The pass

1. Capture every iPhone route (`OpenlistOpenRoute`, `OpenlistFixtureNow`
   `2026-09-23T10:40:00`, CONTRIBUTING.md) in light, dark and an accessibility
   text size; render the widgets with `Tools/render-widgets.sh`.
2. Write or check each screen's 0.5-second line against its capture.
3. Run `Tools/copy-lint.py` and `Tools/run-type-scale-checks.sh`.
4. Fix, capture again, compare, then run the affected tests.
