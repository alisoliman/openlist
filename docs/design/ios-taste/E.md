# Session E: app shell, iPad layout, widgets, Live Activity

The `ios-taste` skill applied to the chrome every screen sits in, the iPad's
larger canvas, the Home and Lock Screen widgets and the work Live Activity.
Each section starts with the skill's Phase 0 (what the eye takes in the first
half-second, before a word is read) and Phase 1 (who, what they feel, the
goal, features, components), then what changed.

## iPhone dock and the +

**0.5 s:** a frosted capsule floating low over the page, one tab lit in
honey, and a solid honey + beside it.

- **Who:** someone thumbing between Today and the Inbox between meetings,
  often one-handed; they look at the dock only to confirm where they are.
- **Feel:** efficient and calm. The dock is chrome: it should recede until
  needed, then answer instantly.
- **Goal:** know where you are, go somewhere else in one tap, add a task in
  one tap (hold to speak).
- **Features:** four places (must), the Inbox's count (must: it is the one
  thing waiting), the + (must), voice by holding the + (should).
- **Components:** a Liquid Glass capsule (material, not a painted fill), the
  tab on show on the shell's one honey selection wash (`OL.selectionWash`)
  with its glyph and label in its screen's identity colour (Health's domain
  colour, kept in the glyph rather than the wash, so the selection reads the
  same on every tab), the + as the screen's only filled primary action
  (button hierarchy: one filled primary), the Inbox count in the highlight
  badge.
- **The page under it:** every scrolling page (`OLScreen`) fades its rows
  into the page colour over the 48 pt above the dock's top, solid under the
  dock, so nothing rests half legible under the glass or peeks between the
  bar and the +; the dock's room is its height plus 16 pt, so the last card
  comes to rest clear of the fade. Round 4 tried 24 pt, for Task detail's
  Add subtask resting half faded above Start working in the iPad's column:
  it didn't help there (the row rests at the bar's top edge, under the bar,
  whatever the fade), and on the iPhone it let a row's words run hard into
  the dock's edge, so the fade stays 48 pt.

## iPad workspace

**0.5 s:** a warm sidebar of places and lists down the left, the place on
show lit in honey; on Today, the day's tasks and the day's hours side by
side; a task opened beside the list it's in.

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
  voice stay in the detail's bar, as its primary actions at the trailing
  edge. One primary action per page: the bar's +, filled in ink in every
  state (round 5: it no longer steps back to plain glass beside a task's
  Start working) and dimmed only while it can't be used. Round 4: the bar holds
  only the system's sidebar button, the mic and the +, on every page; a
  page's own buttons sit in the page by its title (a list's Select and ⋯
  on its title row, as the Inbox's select button sits; a task column's
  × ☆ ⋯ on its own top row), rather than a ✓ ⋯ capsule joining the bar's
  row, which made four floating controls over the page (critique fix 22).
- **Portrait (round 3):** a landscape window keeps the sidebar beside the
  page (`.balanced`); a portrait one gives the page the whole width
  (`.prominentDetail`): the sidebar starts hidden and comes in over the
  page from the bar's sidebar button or a swipe from the edge, and goes once
  a place is picked (or reached by a link or a key). Turned, the window
  takes its new shape's default. The system's own `.automatic` style pushed
  the page aside rather than covering it, and kept a hidden sidebar hidden
  after turning to landscape, so the workspace picks the style from the
  window's shape itself; a split view keeps its style for its life, so a
  turn builds it again from the navigator's stacks. The pinned sidebar
  took 301 of an 11-inch iPad's 834 pt and left the page a phone's column
  with its lower half empty.
- **Task column:** where the page and the column can each keep a phone's
  390 pt (781 pt of detail or more: any iPad but a mini in landscape or
  portrait, the sidebar over the page in portrait), a task opens in a column
  beside the page it came from, as the Mac's inspector does, and the page
  beside it stays usable. The column is 420 pt, or half the detail where
  that's less: an 11-inch iPad in portrait (834 pt) holds the page and the
  task as halves, as it holds Today's tasks and hours (round 4, critique
  fix 1: the task pushed over the page there before, leaving the lower half
  of a phone's layout empty on a tall canvas). Its way back is a ×
  (VoiceOver's escape closes it too); its History opens inside the column,
  with a back link to the task; picking another row replaces the task
  rather than stacking it; opening anything else (Find from a label,
  another list) goes on the page and closes the column. Narrower (an iPad
  mini in portrait, Split View), the task pushes over the page as on the
  phone: two columns there would leave neither a phone's measure. It is
  the same route stack either way (`PhoneNavigator.taskColumn`), so links,
  state restoration and rotation land the same. The column is laid out in
  the stack's top page (`PadTaskColumnHost`): the split view hosts the
  detail's stack itself and keeps only what's inside it up to date, so
  neither a view around the stack nor `.inspector` works there.
- **Components:** a native `NavigationSplitView` sidebar list (Utility mode:
  rows for a homogeneous collection), each place's glyph in its identity
  colour, the selected place a capsule in the one honey selection wash,
  lists wearing their own `ListAccent` and selected in their own colour's
  wash (the person's colour, not the app's); a composition container in
  `PadWorkspace` that sets
  Today and the Timeline side by side when the detail is wide enough, instead
  of one 760 pt column floating in a wide window. Round 3: 811 pt is wide
  enough (a phone's 390 for the tasks, the hairline, 420 for the hours), so
  an iPad in portrait has both, as halves of its width; wider, the hours
  keep 420 and the tasks take the rest. The Inbox's count is the dock's
  honey badge (`OL.accent`, `OL.onAccent` digits), not the split
  complement's teal: one accent.

## Notices and the tray

**0.5 s:** a soft red card under the status bar when something failed; a
dark slab above the dock that drains as Undo's time runs out.

- **Who/feel:** someone who just did something and wants to know it worked,
  or that something didn't. Calm, never alarming.
- **Components:** unchanged in shape (the foundation restyled both); the
  notice keeps its danger-soft card and the tray its slab.
- **Placement on iPad:** the tray hangs from the window, over the detail
  beside the sidebar, and sits over the column it acts on: over the page
  beside a task column (which is what's left when a trashed task's column
  closes), over Today's tasks when the Timeline is beside them, 12 pt above
  a page's own bar (Select's, Task detail's) or else 32 pt above the edge.

- **Capture's popover (round 4, critique fix 3):** it hangs below the
  bar's +, its arrow's point 8 pt clear of the +'s glass, so it no longer
  covers the + and the mic. The anchor is still the window's, so ⌘N, Say
  tasks and a link open it whatever page is on show, but placed from where
  the + is in the window, read through UIKit (`PadCaptureAnchor`: in a bar
  item SwiftUI's `.global` is the item's own host's, which hung the popover
  from the sidebar button).

## Controls

- **Picked segment (round 4, critique fix 16):** the picked part of a
  segmented control, view picker, view toggle or Off | On pill
  (`OLPickedPart`) is `raised` with a soft shadow in light; in dark, where
  the shadow doesn't show and the raised fill read as a muddy patch on the
  well, it also takes a 1 pt `lineStrong` hairline, Increase Contrast's
  edge drawn finer (1.5 pt there, in both appearances).

- **Off | On pill (`OLPillToggle`):** the picked part is raised out of the
  track with its word in bold ink, whichever it is, the segmented pickers'
  one picked look, rather than white for Off and filled bronze for On, which
  read as two kinds of selection. Locked (disabled), it no longer fades to
  40%: the picked part is drawn as an outline on the track with its word
  still in ink, so it says what's set and that it can't be changed.
- **Back links (`OLBackButton`):** the previous page's title, cut at a word
  with an ellipsis when it's longer than 20 characters ("Write interview…"),
  never a bare "Back"; VoiceOver hears the whole title.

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
| Dock | The tab on show sits on the one honey selection wash (`OL.selectionWash`; round 2: was a wash of each place's colour), its glyph and label in its colour's words; the + stays the one filled honey action | One selection language, character kept in the glyph, one accent filled |
| iPad sidebar | Native 44 pt rows on a warm tone (canvas halfway to a well) instead of the system grey; each place's glyph in its identity colour (Find takes the spare straw), the row on show in its wash with a filled glyph and semibold name (selection without colour); the Inbox's count in the dock's badge; each list's open count in rounded figures; lists' selection in a wash of the list's own colour | Card vs row grammar, colour as maths, show data |
| iPad toolbar | Say tasks in its own glass, the + filled honey (`.glassProminent`): one primary action; round 2: both are the bar's primary actions, after a page's own buttons in one row | Button hierarchy, one toolbar row |
| iPad task detail | Round 2: a 420 pt column beside the page it came from at 841 pt of detail or more, × to close, History inside, another row replaces it; narrower it pushes | List and detail side by side, as the Mac's inspector |
| Scrolling pages | Round 2: rows fade into the page over 48 pt above the dock, the dock's room plus 16 pt | Nothing parked half legible under the glass |
| Off/On pill, back links | Round 2: one picked look, readable when locked; the previous title cut at a word, never "Back" | One selection grammar, wayfinding |
| iPad portrait | Round 3: the sidebar starts hidden and comes in over the page (its button, an edge swipe), going once a place is picked; the page gets the whole width; landscape unchanged | Split view's portrait default; the canvas for the content |
| iPad Today | Round 3: two columns from 811 pt of detail (an iPad in portrait, as halves); before, 881 | The screen composed for its canvas |
| iPad sidebar badge | Round 3: the Inbox's count in honey (`OL.accent`, white digits), as the dock's and the Mac's | One accent |
| Selection wash | Round 3: derived in `derive_tokens.py` (`OL.Pair.selection`): the app's own wash (40% light, 20% dark, through a utility card) of the collection's gold; `EBE1C2` / `463F2C` (Increase Contrast dark `3F392A`) for the hand-picked `EEDFC0` / `4A3F2C`, ΔE76 2.0 and 2.1; the words on it 4.7–4.8:1, 7.2–8.1:1 with Increase Contrast | No token picked by hand |
| iPhone task History | Round 3: no dock, as its task's page has none, so the dock doesn't come and go between the two (`PhoneNavigator.showsDock`) | One rule for a task's pages |
| iPad Today | At 881 pt of detail or more (11-inch landscape and up), Today's list and the Timeline side by side with a hairline between (`PadToday`); Today's Timeline button still opens the timeline full width and its switch comes back | The screen composed for its canvas, not a stretched phone |
| iPad task column | Round 4: in portrait too, wherever the page and the column each keep a phone's 390 pt (781 pt of detail); 420 pt, or half the detail where that's less (an 11-inch iPad in portrait: halves); History inside it | List and detail side by side; the canvas for the content |
| iPad toolbar | Round 4: only the sidebar button, the mic and the +, on every page; a list's Select and ⋯ move to its title row (session C) | One floating pair; a page's controls in the page |
| iPad Capture popover | Round 4: hangs under the +, its arrow 8 pt clear of the +'s glass, placed from where the + is in the window | A popover points at what opened it and covers nothing of it |
| Picked segment | Round 4: in dark, a 1 pt `lineStrong` hairline round the raised part (1.5 pt with Increase Contrast, as before) | Selection legible without relying on a fill step |
| Pushed pages (iPhone) | Round 5: once the page scrolls, a compact bar comes up under the status bar (`OLCompactBar`, in `OLScreen`): the way back as a chevron and the top bar's own buttons (Select, ⋯, Done) as soon as the top bar would go under it, then the title inline in 17 pt semibold once the serif title is more than half under it, on the system's bar material with a hairline, so nothing smears under the status bar. At rest the page is as it was. (The system's hard scroll edge was tried and dropped: it drew a band over the list page's wash at rest.) The title comes from `OLTitle` at a page's size or `olScreenTitle(_:)`, the way back from `OLBackButton`; while the bar is up the covered back link and buttons leave VoiceOver (and the UI tests) the bar's, so each identifier is one element. The bar holds at xxxLarge, as system bars do, its chevron offering the Large Content Viewer. Not on the iPad workspace, whose system bar is already pinned | A navigation bar's large-to-inline title; no content under the status bar |
| iPad toolbar | Round 5: the + stays filled ink (`.glassProminent`) whatever the page shows, dimmed only when disabled | One primary action, one look |
| iPad sidebar | Round 5: each list's emoji on a 28 pt neutral tile (`OL.surface`, a hairline with Increase Contrast), as its card and page show it; the places' glyphs line up with the tiles | Emoji on neutral tiles (owner's O1) |
| Hours | Round 5: `OLFont.hour` (was `monoHour`, SF Mono) is SF with tabular digits; `mono` is for code alone | Two typefaces, not three (owner's O3) |
| Library failure | Ghost rows of a library under a danger disc, the serif title, "Your lists are untouched." first, the error, one filled Try again, the advice whispered; scrolls at accessibility sizes | Skeleton empty state, button hierarchy, restraint |
| Today widget | Small: a gradient ring with the sun in Today's gold, the serif Today, "2 of 12 done" with the count rounded, the next block's time in honey. Medium: weekday in gold, the ring beside "10 open" and "1 overdue" as rounded figures (overdue red only when there is one), the rows to tick | Show data (ring), hierarchy through scale, rounded figures |
| Inbox widget | The count at 44 pt rounded bold, "Inbox" and its tray in copper, Capture a full-width honey capsule | Hero number, one filled action |
| Lock Screen | The ring's figure rounded; the gauge takes the brand gradient where a full-colour accessory is drawn; Up next leads with the time as a rounded figure | Legible in vibrant mode by size and weight, not colour |
| Live Activity | The palette's dark `ground` (not `0x151417`), Increase Contrast honoured; progress as the brand's gradient ring round the stopwatch (live on the activity's clock, still and grey while paused) instead of a bar; the timer in SF Rounded semibold; the list line shown; Done the filled primary with its words the green darkened (5.5:1; white was 2.2:1) | Palette tokens, ring for progress, hero timer, contrast |

## New components (to promote later)

- `OpenlistiOS/Design/OLShell.swift`: `OL.selectionWash` (round 3: `OL.Pair.selection` in `SharediOS/OLTokens.swift`, derived; was `OLColorPair.selection`, light `EEDFC0`, dark `4A3F2C`; every place colour's words, the accent's words and `muted` at 4.6–4.8:1, 7.2–7.4:1 with Increase Contrast), `OLColorPair.wash(_:)`, `OLColorPair.listWash(_:)`, `OLColorPair.mix(_:_:_:)`, `OLCollectionColor.wash` (now the selection wash). `OpenlistiOSTests/ShellTests.swift` holds their contrast.
- `OpenlistiOS/App/PadWorkspace.swift` (round 2): `PadTaskColumnHost`, `PadTaskColumn`, `PadTrayHost`; `PhoneNavigator.taskColumn(for:)`, `mainPath(for:)`, `closeTaskColumn()`; `\.olOpenTaskID` and `OLSidebarTopBar.closesColumn` in `OLScreen.swift`.
- `OpenlistiOS/App/PadWorkspace.swift`: `PadToday` (the two-column Today) and `OLPadColumn` with `\.olPadColumn` (`.full`, `.primary`, `.companion`).
- `OpenlistiOSWidget/WidgetRing.swift`: `WidgetRing` (the gradient ring for widgets, accent-only in tinted and vibrant modes) and `Font.widgetFigure(_:weight:)`.

## For the screens' sessions

- Timeline (session A): at `olPadColumn == .companion`, drop `OLHeader("Today")`, the eyebrow and the list/calendar `OLViewToggle`; the left column already says them.
- Today (session A): at `olPadColumn == .primary`, hide the Timeline button (`today.timeline`); the timeline is beside it.
- List page (session C): on a regular-width window, the list's poster could sit beside its document (poster column left, rows right) instead of above it; it needs a size-class branch in `ListPageScreen`.
- Every screen: `OLScreen` caps the column at `OLMetrics.paperWidth` (760); on an iPad in landscape that leaves about 95 pt either side, which a dashboard could fill with an `OLCardGrid` of two columns.

- Task detail (session D), round 5: put `.olScreenTitle(task.displayTitle)` on the title field (`titleField(done:)` in `TaskDetailScreen.swift`), so its compact bar names the task once the title is more than half under it; without it the bar shows only the chevron, once the top bar has scrolled away.
- Timeline and Work (session A), round 5: `OLFont.monoHour` is now SF with tabular digits; switch `OLCalendarViews.swift` and `OLWorkParts.swift` to its new name, `OLFont.hour`, and the alias can go.

- Rows (sessions A, B, C), round 2: read `\.olOpenTaskID` and, when it is the row's task, draw `OL.selectionWash` behind the row and add `.isSelected`, so the row whose task is open in the iPad's task column shows selected.

## Verification

- `Tools/run-ios-core-checks.sh`: all three iOS targets type-check in Debug, Dev and Release.
- `Tools/run-widget-checks.sh` (633 passed) and `Tools/run-widget-snapshot-checks.sh` (164 passed). `Tools/render-widgets.sh` draws the Mac's widgets, which this session didn't change; the iPhone's widgets and Live Activity were checked in the simulator through `WidgetsUITests` (OCR of the rendered gallery, the Lock Screen gallery and the Live Activity's buttons).
- Round 3: `IPadShellUITests` 7/7 (new: `testPortraitKeepsTheSidebarOverThePageUntilAskedFor`), `NavigationUITests` 7/7 but `testThePlaceComesBackAfterTheSystemEndsTheApp`, which fails after the unit tests in one run on the base commit too and passes alone, `ShellUITests` 5/5, `OpenlistiOSTests` 222/222. Every dock page scrolled to its end (iPhone light, dark, AX3, Increase Contrast) leaves its last row clear of the dock (fix 6: nothing to fix).
- UI tests on throwaway iOS 27.2 simulators: `IPadShellUITests` 6/6, `ShellUITests` 5/5, `WidgetsUITests` 3/3 (and the gallery again in dark), `CaptureGalleryUITests` for the captures below; unit tests `ShellTests` 4/4 and `DesignTokenTests` 16/16.
- Captures: iPad landscape and portrait (`01 08 13 15 18 21`, landscape `23`), iPhone `01` in light, dark, Increase Contrast and AX3, `23` in light, dark and AX3.
- Round 5: the whole iPhone suite (`Tools/run-ios-checks.sh`, iOS 27.2) 331 passed, and its iPad part (`OPENLIST_IOS_PART=ipad`) 9 passed. A first run with a compact bar that carried only the chevron and title failed four (`NavigationUITests.testPlanHoursPushesInsideSettings`, `PaperAppearanceUITests.testDarkAppearanceAndReduceMotionActions`, `ScreensUITests.testListPageFoldAndSelect`, `ShellUITests.testTabsCaptureAndSettings`): the bar covered Settings' Done and a list's Select. The bar now carries the top bar's buttons. Captures: iPhone `01 04 15 18 21 26 31 33 34 35` in light, dark, AX3 and Increase Contrast; iPad `01 06 13 17 18 31` in landscape and portrait.
