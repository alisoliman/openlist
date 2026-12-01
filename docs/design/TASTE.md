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
| Timeline | The day as a column of hours, the work on now in solid ink |
| Inbox | One black Triage button over the captures waiting |
| Lists | A grid of list cards, each with its glyph |
| List page | The list's glyph and serif name over its tasks |
| Task detail | The title beside its checkbox, then When, Priority, List, Labels |
| Working | A ring with the minutes left at its centre |
| Activity | Two large figures over twelve weeks of grey squares |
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
- Colour: the ink is the accent. Colour means something or isn't there: overdue
  and destructive red, done green, priority, the star, and each list's or
  label's own colour on its glyph.

**Hierarchy through scale.** The screen's subject is the largest thing on it.
Working's minutes sit in a ring; Activity's streak and count are figures at
34 pt on the iPhone and 27 pt on the Mac, not a grey line.

**Show data.** Progress is a ring or a bar, a count is a figure, a sentence
only says what a number means. The Mac's work card draws its recorded time
against the estimate as well as saying it.

**Restraint.** No label that repeats what the screen already says (a triage
card no longer says TRIAGE), no subtitle that describes the page instead of
stating a fact about it. Ask what is lost if an element goes; if nothing, it
goes.

**Copy.** From the taste skill's `copy.md` and `copy-tells.md`:
- Buttons are a verb and what it acts on: Open timer, not Working….
- Headings and states name things plainly: Nothing on now, Not started.
  No question as a heading, no stock line (Ready when you are).
- Subtitles carry facts: counts, dates, a span, a rule that matters
  (Trash: 3 items · kept until you erase them).
- No slop words, exclamation marks or em-dash runs; sentence case.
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
figures as one line.

## The pass

1. Capture every iPhone route (`OpenlistOpenRoute`, `OpenlistFixtureNow`
   `2026-09-23T10:40:00`, CONTRIBUTING.md) in light, dark and an accessibility
   text size; render the widgets with `Tools/render-widgets.sh`.
2. Write or check each screen's 0.5-second line against its capture.
3. Run `Tools/copy-lint.py` and `Tools/run-type-scale-checks.sh`.
4. Fix, capture again, compare, then run the affected tests.
