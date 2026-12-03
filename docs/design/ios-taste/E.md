# Session E: app shell, iPad layout, widgets, Live Activity

The `ios-taste` skill applied to the chrome every screen sits in, the iPad's
larger canvas, the Home and Lock Screen widgets and the work Live Activity.
Each section starts with the skill's Phase 0 (what the eye takes in the first
half-second, before a word is read) and Phase 1 (who, what they feel, the
goal, features, components), then what changed.

## iPhone dock and the +

**0.5 s:** a frosted capsule floating low over the page, one tab lit in its
own colour, and a solid honey + beside it.

- **Who:** someone thumbing between Today and the Inbox between meetings,
  often one-handed; they look at the dock only to confirm where they are.
- **Feel:** efficient and calm. The dock is chrome: it should recede until
  needed, then answer instantly.
- **Goal:** know where you are, go somewhere else in one tap, add a task in
  one tap (hold to speak).
- **Features:** four places (must), the Inbox's count (must: it is the one
  thing waiting), the + (must), voice by holding the + (should).
- **Components:** a Liquid Glass capsule (material, not a painted fill), the
  tab on show in its screen's identity colour (Health's domain colour), the
  + as the screen's only filled primary action (button hierarchy: one filled
  primary), the Inbox count in the highlight badge.

## iPad workspace

**0.5 s:** a warm sidebar of places and lists down the left, the place on
show lit in its own colour; on Today, the day's tasks and the day's hours
side by side.

- **Who:** someone at a desk or on the sofa with the iPad in landscape,
  planning the day or working through a list; more time per visit than on
  the phone, and both hands free.
- **Feel:** in control, with the whole day in view: confident, not busy.
- **Goal:** see the day (tasks and time together) and move between lists
  without losing the place.
- **Features:** the sidebar (places, then the person's lists with their own
  colours) is a must; Today's tasks beside its schedule is a should (it is
  what the extra width is for); a reading column that stops at a comfortable
  measure on every other page is a must.
- **Information architecture:** the sidebar replaces the dock; the + and
  voice stay in the detail's bar. One primary action per page: the bar's +.
- **Components:** a native `NavigationSplitView` sidebar list (Utility mode:
  rows for a homogeneous collection), each place's glyph in its identity
  colour, the selected row a capsule in the place's colour, lists wearing
  their own `ListAccent`; a composition container in `PadWorkspace` that sets
  Today and the Timeline side by side when the detail is wide enough, instead
  of one 760 pt column floating in a wide window.

## Notices and the tray

**0.5 s:** a soft red card under the status bar when something failed; a
dark slab above the dock that drains as Undo's time runs out.

- **Who/feel:** someone who just did something and wants to know it worked,
  or that something didn't. Calm, never alarming.
- **Components:** unchanged in shape (the foundation restyled both); the
  notice keeps its danger-soft card and the tray its `OL.tray` slab.

## Library failure

**0.5 s:** the shape of a library (ghost rows) under a calm card with a
warning glyph and one filled honey Try again.

- **Who:** someone who opened Openlist and found it can't read their lists.
  Worried their tasks are gone.
- **Feel:** reassured. The screen must say plainly that nothing is lost and
  what to do next.
- **Goal:** get back in (Try again), and if that fails, know the next step.
- **Features:** what happened (must), Try again (must, the one primary),
  reassurance that the lists are untouched (must), the next step if it keeps
  failing (should).
- **Components:** the DNA's skeleton empty state (structure, not "no data"),
  a glyph disc in `dangerSoft`, the serif title, `olPrimaryButton(block:)`
  for Try again; the advice in `muted`.

## Widgets

### Today, small

**0.5 s:** a gold ring part-way round, the serif Today, and the next thing's
time in honey.

- **Who:** someone glancing at the Home Screen between apps. Under a second.
- **Feel:** motivated: the day is moving.
- **Goal:** how far through the day am I, and what's next.
- **Components:** a gradient ring (the brand's amber → honey → gold) for
  progress, the done count as a rounded figure, the next block's time in
  `accentText`.

### Today, medium

**0.5 s:** the ring and two rounded figures on the left, four tasks to tick
on the right.

- **Goal:** tick the next task without opening the app.
- **Components:** the ring with the done figure, "open" and "overdue" as
  rounded figures with small labels (overdue in danger only when there is
  one), interactive checkboxes and rows that open the task.

### Inbox, small

**0.5 s:** one large copper number and a honey Capture capsule.

- **Goal:** how much is waiting, and capture another in one tap.
- **Components:** a hero figure in the Inbox's identity colour, "to triage"
  as its label, the capsule as the one filled action.

### Lock Screen: Today ring, Up next

**0.5 s:** a ring closing round "2/12"; the next time and title in two
lines.

- **Constraints:** the Lock Screen draws accessories in vibrant mode (one
  luminance, the wallpaper behind), so colour can't carry anything; shapes,
  weight and the system gauge carry it. Rounded figures for the count and
  the time.

## Live Activity

**0.5 s:** a gradient ring closing round a stopwatch, the minutes left in
big rounded digits, and two capsules: Pause and Done.

- **Who:** someone mid-task who glances at the Lock Screen or the Dynamic
  Island to see how long is left, and pauses or finishes without unlocking.
- **Feel:** focused. Nothing moves but the countdown.
- **Goal:** time left at a glance; Pause or Done in one tap.
- **Components:** the palette's own dark ground (no hand-picked hex), the
  timer in the hero type (SF Rounded, tabular), progress as a ring around the
  work's glyph rather than a bar, Done the filled primary in the success
  green with dark words, Pause the secondary in a well.

## What changed

| Screen | Change | Rule |
| --- | --- | --- |
| Dock | The tab on show sits on a wash of its own colour (`OLCollectionColor.wash`), its glyph and label in that colour's words; the + stays the one filled honey action | Character (Health's colour per domain), one accent filled |
| iPad sidebar | Native 44 pt rows on a warm tone (canvas halfway to a well) instead of the system grey; each place's glyph in its identity colour (Find takes the spare straw), the row on show in its wash with a filled glyph and semibold name (selection without colour); the Inbox's count in the dock's badge; each list's open count in rounded figures; lists' selection in a wash of the list's own colour | Card vs row grammar, colour as maths, show data |
| iPad toolbar | Say tasks in its own glass, the + filled honey (`.glassProminent`): one primary action | Button hierarchy |
| iPad Today | At 881 pt of detail or more (11-inch landscape and up), Today's list and the Timeline side by side with a hairline between (`PadToday`); Today's Timeline button still opens the timeline full width and its switch comes back | The screen composed for its canvas, not a stretched phone |
| Library failure | Ghost rows of a library under a danger disc, the serif title, "Your lists are untouched." first, the error, one filled Try again, the advice whispered; scrolls at accessibility sizes | Skeleton empty state, button hierarchy, restraint |
| Today widget | Small: a gradient ring with the sun in Today's gold, the serif Today, "2 of 12 done" with the count rounded, the next block's time in honey. Medium: weekday in gold, the ring beside "10 open" and "1 overdue" as rounded figures (overdue red only when there is one), the rows to tick | Show data (ring), hierarchy through scale, rounded figures |
| Inbox widget | The count at 44 pt rounded bold, "Inbox" and its tray in copper, Capture a full-width honey capsule | Hero number, one filled action |
| Lock Screen | The ring's figure rounded; the gauge takes the brand gradient where a full-colour accessory is drawn; Up next leads with the time as a rounded figure | Legible in vibrant mode by size and weight, not colour |
| Live Activity | The palette's dark `ground` (not `0x151417`), Increase Contrast honoured; progress as the brand's gradient ring round the stopwatch (live on the activity's clock, still and grey while paused) instead of a bar; the timer in SF Rounded semibold; the list line shown; Done the filled primary with its words the green darkened (5.5:1; white was 2.2:1) | Palette tokens, ring for progress, hero timer, contrast |

## New components (to promote later)

- `OpenlistiOS/Design/OLShell.swift`: `OLColorPair.wash(_:)`, `OLColorPair.listWash(_:)`, `OLColorPair.mix(_:_:_:)`, `OLCollectionColor.wash`. The selection wash; `OpenlistiOSTests/ShellTests.swift` holds its contrast.
- `OpenlistiOS/App/PadWorkspace.swift`: `PadToday` (the two-column Today) and `OLPadColumn` with `\.olPadColumn` (`.full`, `.primary`, `.companion`).
- `OpenlistiOSWidget/WidgetRing.swift`: `WidgetRing` (the gradient ring for widgets, accent-only in tinted and vibrant modes) and `Font.widgetFigure(_:weight:)`.

## For the screens' sessions

- Timeline (session A): at `olPadColumn == .companion`, drop `OLHeader("Today")`, the eyebrow and the list/calendar `OLViewToggle`; the left column already says them.
- Today (session A): at `olPadColumn == .primary`, hide the Timeline button (`today.timeline`); the timeline is beside it.
- List page (session C): on a regular-width window, the list's poster could sit beside its document (poster column left, rows right) instead of above it; it needs a size-class branch in `ListPageScreen`.
- Every screen: `OLScreen` caps the column at `OLMetrics.paperWidth` (760); on an iPad in landscape that leaves about 95 pt either side, which a dashboard could fill with an `OLCardGrid` of two columns.

## Verification

- `Tools/run-ios-core-checks.sh`: all three iOS targets type-check in Debug, Dev and Release.
- `Tools/run-widget-checks.sh` (633 passed) and `Tools/run-widget-snapshot-checks.sh` (164 passed). `Tools/render-widgets.sh` draws the Mac's widgets, which this session didn't change; the iPhone's widgets and Live Activity were checked in the simulator through `WidgetsUITests` (OCR of the rendered gallery, the Lock Screen gallery and the Live Activity's buttons).
- UI tests on throwaway iOS 27.2 simulators: `IPadShellUITests` 6/6, `ShellUITests` 5/5, `WidgetsUITests` 3/3 (and the gallery again in dark), `CaptureGalleryUITests` for the captures below; unit tests `ShellTests` 4/4 and `DesignTokenTests` 16/16.
- Captures: iPad landscape and portrait (`01 08 13 15 18 21`, landscape `23`), iPhone `01` in light, dark, Increase Contrast and AX3, `23` in light, dark and AX3.
