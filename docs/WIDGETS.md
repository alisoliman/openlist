# Widgets

Openlist's widgets follow the Openlist 2030 `Widgets` artboard
(`docs/design/openlist-2030/source/Widgets.dc.html`): "Home Screen, desktop and
Lock Screen. Same ring, same quiet type." One set of views in
`OpenlistWidget/` is compiled into the Mac's extension (macOS 27 or later) and
the iPhone's (`OpenlistiOSWidget`, iOS 27 or later); the iPhone adds the Lock
Screen sizes, the Focus Live Activity and the Say tasks control. Launch the app
before adding a widget. The kinds keep their identifiers, so placed widgets
upgrade in place. The Mac's Summary widget, which the artboard doesn't have,
is gone: WidgetKit can't keep a kind out of the gallery and still draw placed
ones, so a Summary left on a desktop reads as unavailable until it's removed.

| Widget | Kind | Mac | iPhone | Shows |
|---|---|---|---|---|
| Today | `OpenlistToday` | S · M · L | S · M · L · circular | The day's ring, "Next · 14:00" and the next thing; M adds the day's open tasks, L is Today with Tonight and done today |
| Up next | `OpenlistUpNext` | S · M | S · M · rectangular · inline | The ring and Next with ▶ (Start, then Pause or Resume), beside the day's open tasks |
| Quick add | `OpenlistQuickAdd` | S · M | S · M | A + well (New task) and an ink mic (New task listening); M adds "3 to file" and the newest captures |
| Activity | `OpenlistActivity` | S · M | S · M | The last 30 days (M: 70) in the ink's five strengths, and the streak |
| List | `OpenlistLists` | S · M · L | S · M · L | A chosen list's ring and name over its tasks (configurable, optionally with done ones) |
| Agenda | `OpenlistAgenda` | L · XL | L | Today's meetings (in their calendar's colour) and planned tasks with the now line, and "No time yet"; XL is the week |

The Live Activity (`WorkLiveActivity`) follows the `PhoneLive` and
`PhoneIsland` artboards. On the Lock Screen it's a light card: the Today ring,
"Focus" with the four rounds as dots (filled up to the one on now), the task,
the round's time left in semibold tabular figures, and Pause beside an ink
Done. Paused, or on a break, Pause becomes Resume (on a break it ends the break
early), "Focus" becomes "Paused" or "Break", and the timer holds or counts the
break. The Dynamic Island shows the ring and the timer compact, the ring
minimal, and expanded the same card in white on black, headed "Focus · round 2
of 4". The ring is the Today ring the dock's tab and the app icon wear, filled as
far as Today's tasks are done; the app updates the activity when that
changes. Say tasks (`OpenlistSayTasks`) is a control for
Control Center, the menu bar, the Lock Screen and the Action button.

## Behavior

- **Ticking off.** A checkbox is a toggle that runs `ToggleTaskIntent`. The
  system draws it ticked the moment it is tapped, the ink disc springing in,
  and dims the row beside it while the intent runs in the app; the row slides
  away with the reload that follows. A tick queued for the app (see the
  fallback queue below) draws the row ticked and dimmed until the app applies
  it. The tick goes through the window's own completion, so the tray
  reports it, the change log lists it and Undo takes it back, as for a tick in
  the window, and the task's open subtasks close with it. Actions carry the
  task's occurrence, so a stale tap never completes the next occurrence of a
  repeat. In medium and large widgets, tapping a row's title opens the task.
- **Work.** Start, Pause, Resume and Done drive the same session as the toolbar's
  work notch, through the same actions as its buttons. The clock ticks by itself
  through the system's live stopwatch text. Start never opens the Work panel, and
  records whatever the plan says, as Start in the app does; one that fails to save
  says so in the app's tray. A widget never switches what you are recording: a
  Start while other work runs is ignored. Every work button names the session it
  was drawn for, so a stale widget cannot pause or finish different work.
- **Links.** Widgets open `openlist://widget/…` routes (`openlist-dev://` in Dev
  builds): capture (optionally into a list, or due today from the Today widget),
  Inbox, Triage, Today, Calendar, Activity, a task, or a list. The app claims these
  before item-link handling. Screen links wait until the library and main window
  are ready, so a cold launch lands on the link's screen, then bring Openlist
  forward. Calendar opens on today's range, whichever range it was left on; Triage
  shows the Inbox as triage for that visit, and Inbox follows this Mac's choice.
  A task or list link lands as an item link does: a task opens on its list with
  its row focused and its details card open, and the folded parents and done lines
  on its path show for the visit, since widgets list subtasks and completed
  tasks the page may be hiding. Quick Add opens the floating Quick Add card over
  the app you are in, on the widget's list, without waiting for the main window.
  macOS may make Openlist the active app as it opens the widget's link, and show
  its window behind the card; the card then gives focus back to the app you were
  in, and hides Openlist again if it was hidden, when it closes. With VoiceOver
  on, Openlist becomes active on purpose, so VoiceOver can read the card.
- **Counts.** Late goes by day, as on the app's Today screen: a task is overdue
  once its due day has passed, so a timed task whose time has passed today is
  still due today. Large Today keeps two of its rows for work due today when
  there is that much (three of five overdue at most), and the app publishes
  each group's rows separately, so a long backlog never pushes the day's own
  work out. Done today counts what the app's Today screen does: tasks completed
  today. A reopen or Undo takes one away, and a repeat that rolls forward is
  open again. Activity counts the completions that still stand, repeats
  included, like the Activity screen: an Undo or a reopen takes one back. The
  Inbox count is the Inbox badge's: a subtask goes with the open task above it,
  and one under done tasks only counts on its own. A List widget's rows follow
  the list's page, sorted by its Sort within each run of tasks between headings.
- **Look.** A white surface (the iPhone's dark card, #1C1D20, in dark), ink
  words (#111214, #F4F4F6), the tertiary grey's open rings, tabular figures,
  and a list's colour only in its ring; red only for a deadline (and the
  Agenda's now line). Widgets follow the system's appearance unless the app is
  set to Light or Dark.
- **Rendering modes.** Every widget is drawn for light, dark, the desktop's
  in-background (vibrant) mode and the iPhone's tinted and clear Home Screens,
  which all collapse colour to greys of white. The day's and lists' rings, the
  ticks and the darker heatmap cells are the accentable parts.
- **Motion.** Between timeline entries a ticked row slides right and fades,
  the ring's pie sweeps to its new fill, counts roll (`numericText`) and ▶
  swaps its symbol. A tapped ring ticks with a spring at once. With Reduce
  Motion all of these are short cross-fades. Timers are live
  (`Text(timerInterval:)`, `ProgressView(timerInterval:)`).
- **Text size.** Every word scales with Dynamic Type from the artboard's sizes
  at the default (`widgetFont`, `WidgetType`), rows grow with it, and widgets,
  the Lock Screen sizes and the Live Activity clamp at Extra Large, the
  largest their layouts hold; there Today's and Up next's medium sizes show
  a row fewer, and Today's and the List's large sizes two fewer.
- **Focus.** `Pomodoro` (`Shared/Pomodoro.swift`) reads Focus's round from the
  time the work session recorded: 25-minute rounds, a 5-minute break after a
  pause for one (pause reason "Break", which the snapshot carries as the work's
  `breakSince`), four rounds. The pause that counts is the work's last one,
  the session that ended last (`lastPause`), on every device. After a break
  the next round waits, held at 25:00 (or at what was left of a round the
  break cut short), until the work resumes. Up next's eyebrow counts the round (or the
  break) down while it runs, and Today's and Up next's timelines have an entry
  as each round ends (a round's recorded time is read to the millisecond, so
  an entry at its end lands on the next round). The Live Activity carries it,
  goes stale when a round or a break runs out so the next clock takes over,
  and is updated only when the task, the phase, the round or the pause
  changes, when a round it showed has run out (once a round, so its stale
  date moves on), or when its clock is a minute off. On a break its ring shows ▶, which ends the break and resumes the work.
  The Mac's Focus (`NXFocus`) reads the same pomodoro from the same work
  (`WidgetSnapshot.Work.pomodoro(at:)`), so Focus opened ten minutes into
  the work has 15:00 of round one left, as the widgets do. Its breaks are
  pauses for one: a round's end or Skip to break pauses the work with
  "Break", and the break running out, Skip break or Play sets it going
  again. A break taken before round one's end counts as one (round 0,
  "Break · then 1 of 4"), and the round it cut short goes on after it from
  where it stopped. Focus reads the work again whenever it changes, another
  device's sessions included; a break's end resumes the work only while the
  break is still the last pause and no session is open, and a round's end
  the Mac slept through is left to the calendar. After the fourth round the
  Mac pauses the work and Focus shows the fourth run, as `Pomodoro` does.
- **Say tasks.** The control opens capture listening. While a capture takes
  words in (preparing or listening, not while it confirms the last ones), the
  app records it in the App Group (`SayTasksState`), fresh at every step, and
  reloads the control when it flips, which draws the waveform and
  "Listening". Quitting clears it, and so does the iPhone going to the
  background, where Openlist never listens; one never ended lapses after ten
  minutes.
- **List configuration.** The List widget's Edit Widget sheet offers every active
  list, with its path for nested lists, and a Show completed switch. An unset (or
  since removed) list falls back to the first list after the Inbox.

## How it works

The widget never opens the SwiftData store. There are three channels between the
app and the extension:

1. **Snapshot** (`Shared/WidgetSnapshot.swift`). `WidgetSnapshotPublisher` builds a
   JSON snapshot from the store, the calendar coordinator and settings, and writes
   it to the App Group. It holds today's rows and counts, the Inbox, every active
   list with its open and completed rows, the week's agenda (meetings and planned
   blocks, the meetings read for the whole week, before today included, and read
   again whenever the calendars reload: on an EventKit change, and on the
   calendar coordinator's refresh at least every five minutes while the app
   runs), the work session in absolute times (so heartbeats don't change it),
   the activity window, and tomorrow's rows so the widgets can start the next day
   even when the app hasn't run since midnight. A sorted list's order reads its
   whole document, and is kept until the list's tasks, the blocks above them,
   its top-level blocks or its Sort change. The publisher skips unchanged
   snapshots and reloads only the widget kinds a change affects. It refreshes
   after saves, when the calendar's plan or work session changes
   (`CalendarCoordinator.onWidgetStateChange`), and when the accent, serif titles,
   the first weekday or the calendars reload. Changes to the plan alone are
   throttled while the app is in the background, so a moving block doesn't spend
   WidgetKit's reload budget.
2. **Intents** (`Shared/WidgetIntents.swift`). The intents are compiled into both
   targets with `allowedExecutionTargets = .main`. The system performs them in the
   app, launching it in the background if needed. `WidgetCommandProcessor`
   validates each command, applies it through the `Workbench`'s actions
   (`WidgetTaskActions`), the ones the window's rows and work controls use, and
   rewrites the snapshot before the intent returns.
3. **Fallback queue** (`Shared/WidgetCommand.swift`). If an intent is ever
   performed in the extension, the command goes into a coordinated App Group file,
   a Darwin notification wakes the app, and every widget reloads to draw it. The
   app drains the queue on launch, on activation and on that notification. The
   widget draws queued commands over the snapshot. A newer tap on the same task
   supersedes an older one. Start, Pause and Resume older than two minutes are
   dropped rather than replayed, and the widget stops drawing them at the same
   moment; ticks, unticks and Done wait up to six hours. At launch the app also
   moves onto the queue any taps an earlier build's widget left in its own
   `widget-actions` folder, and removes the folder.

Time-driven changes are timeline entries prepared in advance. Inbox ages
advance, Today and Up next move on at each start and end of the day's plan and
each of Focus's round ends (their clocks are live, so no minute steps), and the
Agenda's now line moves every quarter hour, all without the app running. Tasks turn late at the reload a
minute past midnight, when the widgets also start the new day from the rows the
app published for tomorrow.

Widgets set every word in SF; the app's Serif titles setting no longer
reaches them.

## Verification

- `Tools/run-widget-checks.sh`: snapshot coding and tolerant decoding, links,
  command queue, pending-command overlay, the Up Next state machine, agenda and
  heatmap layout, wording, and timeline dates.
- `Tools/run-widget-snapshot-checks.sh`: the publisher against a real store and
  calendar coordinator.
- `Tools/run-widget-action-checks.sh`: every command, stale taps, the queue and its
  Darwin signal, an earlier build's queue, and link routing on cold launch. It
  drives the processor through a stand-in for the `Workbench`'s actions.
- `Tools/run-widget-workbench-checks.sh`: the processor through the app's own
  `Workbench`: a tick's subtasks, date, change log, tray and Undo, the window's
  completion dwell, and the work controls. It builds the whole app target, so it
  is the slowest suite to compile.
- `Tools/render-widgets.sh [kind…]` draws every widget, state and mode (light,
  dark, dimmed, tinted, clear) to `build/widget-renders`, on the artboard's
  ground. It renders at the artboard's sizes (an iPhone Pro Max's: 170, 364 ×
  170, 364 × 382), for comparison with it, and at the sizes this Mac's widget
  host reports (small 164 pt, medium 344 × 164), to catch truncation, and each
  in light at an accessibility text size (`-ax-light`), which the widgets clamp
  to Extra Large. `live` draws the Live Activity, the Dynamic Island's states,
  the Lock Screen sizes and the Say tasks control's states.

## Departures from the design

Where WidgetKit, or the app, sets other terms than the design:

- Only a row's circle ticks the task, so a tap elsewhere can't tick one the
  widget can't undo. While a tick's intent runs, the system dims the row beside
  its circle (`invalidatableContent`); a tick queued for the app dims its row
  itself.
- A small widget can only open its own link, so a small List's rows open the
  list, not the task; their rings still tick.
- The artboard's title for the planned block is "Engineering excellence
  proposal" in the Agenda and "Excellence proposal" elsewhere; the sample day
  uses one title.
- iOS 27 draws a Lock Screen Live Activity on its glass, which lets the
  wallpaper through, and hands it a dark colour scheme in either appearance.
  So the card paints its own fill at .9 over the glass (the light card reads
  as the artboard's, its #63656B secondary at 4.8:1 over a dark wallpaper),
  and the app sends the appearance in the activity's state: its own if set,
  else the system's. The card follows a change while the app runs; switched
  while it's away, the card catches up the next time the app runs (opening,
  or a button on the card). In dark it takes the island's colours (#F4F4F6
  type, a white Done).
- The expanded island sits its whole card, ring, words and timer, under the
  camera, where the artboard runs the first row past it; the regions beside
  the camera are too narrow for the task beside its ring.
- A tick queued while Openlist is quit stays drawn closing until the app applies
  it, where the design's row settles out after its dwell; the counts already
  show it. A task published done and reopened in the widget goes after the
  list's open rows until the app publishes the list's own order, and leaves the
  Agenda, as a reopened task leaves the calendar.
- Start, Pause and Resume that reach the app over two minutes after the tap are
  dropped, where the design's always act; a queued tick and its untick cancel
  out.
- A List widget whose chosen list is gone shows the first list after the Inbox,
  as an unconfigured one does, or the Inbox when that is the only list. With no
  lists at all it reads "No lists yet"; the design always has a list.
- Quick Add counts an Inbox capture's first hour in five-minute steps ("now",
  "15m"), where the design's ages start at "2h".
- Activity counts every completion that still stands, a repeat's too, as
  the Activity screen does, while the day's ring counts the tasks sitting
  done today, as the app's Today does.
  A repeat finished today counts in the first and not the second, where the
  design has one count.

## Remaining validation limits

Ad-hoc Dev builds cannot share the App Group, so their widgets show the Open
Openlist prompt; use `Tools/build-dev.sh --signed` to exercise real data.
Verify interactive controls, live timers, and font rendering in the desktop
widget host; rendered previews alone do not exercise these paths.

Before a release, check on real hosts what only the renders cover:

- the Say tasks control in Control Center, the Lock Screen and the menu bar,
  and its listening state;
- the Mac's widgets on the desktop, in full colour and dimmed;
- the iPhone's tinted and clear Home Screens, which the harness only
  approximates.

The Live Activity (Lock Screen card running, paused and on a break, compact and
expanded island) is driven on the simulator by `WidgetsUITests`.
