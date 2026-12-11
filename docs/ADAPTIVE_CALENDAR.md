# Adaptive calendar

Openlist plans task sessions around available hours and the busy time in connected
macOS calendars. Open **Calendar** in the sidebar or press **⌘5**. It shows seven
days (`MacCalendar`); the arrows in its header (View ▸ **Previous Week** and
**Next Week**) step a week back or on, and **Today** returns to the week around
today. A pinch, or ⌘+ and ⌘−, zooms its hours. Browsing another week does not
change the rolling plan. The current time has a marker, and movement respects
Reduce Motion.

## Put work into the plan

Choose **Plan for Today** in a task’s menu, in its details card’s **⋯** too, choose
**Task → Plan for Today**, or press **P** on a selected row. The calendar draws only work placed on
it: a task picked for today, or due soon, waits under **Not planned yet** until
**Plan** or **Task → Find a Slot** places it (see
[Place a task](#place-a-task-or-move-its-planned-time)). The rolling plan behind
the Work panel’s suggestion and deadline coverage takes in selected tasks and, by
itself, tasks with a deadline inside the next four weeks; it never adds a block to
the calendar. Undated backlog stays unscheduled until selected, deferred to a day,
or placed. A selection that overruns its day carries forward until the task is
completed or deselected.

Planning intent is separate from **Due**, the flag, and reminders. Selecting a task
for today does not manufacture a deadline. Due dates still work as they did
before: a date without a time permits work through the end of that local day; a
date with a time is an exact cutoff. Flagging a task puts it neither on Today
nor on the calendar.

The default estimate is **30 minutes**. Give a task its own **Estimate** from
the **+** in its details card, or its estimate chip once it has one: pick a
length, or type `45`, `45m`, `1h30`, `1.5 hours` or `1:15`, or change the
inherited default in **Settings > Calendar**. **Clear** removes an individual
override, and **Use …** takes the length tasks like it took. An estimate is the expected total active time for
the current occurrence, so previously recorded work reduces its remaining time.

That plan first considers deadlines at risk, then work selected for today,
then other upcoming deadlines. Earlier deadlines break ties, then a priority
kept from an older library's tasks (there are no priority levels to set now),
which also orders tasks selected for today. Flexible work uses available slots,
with overflow moving into later days. Work can split into sessions with a
configurable **25-minute** minimum by default. Short tasks can use shorter slots.
Turn on **Keep Sessions Together** (the details card’s **⋯ › Planning**) to
require one uninterrupted session for the remaining work.

## Today's schedule

**Today** shows the same plan for the day beside its tasks, under **Schedule**:
what's on **now** and **next**, then the rest of the day on its hours with a now
line, from an hour before now to the day's last item. **Earlier today** unfolds
the part of the day already gone. Meetings are quiet grey blocks; planned task
sessions look as they do on the Calendar, cards with the task's checkbox in its
list's colour, and the item under way or next is drawn heavier. Hovering a meeting shows its time,
length, place and calendar. A place that is a link reads as the service it opens, such as
**Microsoft Teams**, **Zoom** or **Google Meet**, or as the link's bare domain. Clicking a session selects its task, as a row click
does, and double-clicking opens it; its menu also has **Remove from Calendar**
and **Show in Calendar**. A session planned now offers **Start**.

When today's tasks have no time yet, a line under the schedule counts them and
fits each into the next free slot, as **Find a Slot** does. Planning shows on the
schedule as it lands. Before Openlist may read the calendar, the schedule shows
**See your events next to your tasks** instead (below).

On a wide window the schedule is a column beside the task groups. On a narrow
window it folds to its now and next lines above the groups, and **Schedule**
unfolds the day's hours. `TodaySchedule` (in `openlist/Views`) picks the day, now and
next out of `CalendarCoordinator.visibleBlocks` and the calendars' busy time; it
never plans.

On the iPhone, **Today** puts what's on now and next in a card above the tasks.
Its chevron folds the card to one line, what's on now or next and when, or that
nothing is, and a tap on that line opens it again. The card stays folded across
launches.

## Available hours and meetings

Each list chooses **Work** or **Personal** under **Hours** in its header's "…" menu,
or in its menu in the sidebar.
Tasks inherit that choice. Calendar settings define separate weekly hours,
breaks, and date-specific overrides for both categories:

| Default | Available hours | Breaks |
| --- | --- | --- |
| Work | Monday–Friday, 09:00–17:00 | 12:00–13:00 |
| Personal | Every day, 18:00–21:00 | None |

Saturday and Sunday have no default work hours. Add multiple available intervals
or breaks to any weekday. An override replaces that date’s weekly hours **and**
breaks; an empty available-hours list means a day off. All hours use the Mac’s
current local time zone. Calendar week display follows Openlist’s existing
**Week starts on** preference. Internally, weekday keys use Foundation’s numbering
(Sunday = 1, Monday = 2, … Saturday = 7).

### Calendar not allowed yet

Until Openlist may read the calendar, wherever its events would show says so
(MacStates): four grey blocks, **See your events next to your tasks**, "Openlist
reads busy time to plan around it. It never edits your calendars." and **Allow
calendar**, which asks for access and then shows the events. The Calendar never
locks: its week (Mac) or days (iPhone) show the tasks as always, with the state
as a card where events would be: at the top of the Calendar's rail on the Mac,
above the days on iPhone, and on Today's schedule (Mac) and Today's events
(iPhone; ⋯'s **Show events** and Settings › **Events on Today** hide it). It
shows in full only where there's nothing else: the Mac's empty Today schedule,
and an iPhone Calendar with nothing on its days, which then drops its subtitle,
its + and Select tasks. Allow calendar opens Privacy & Security › Calendars in
System Settings (on iPhone, Openlist's page in Settings) only if access was
already turned down, or allows writing only (reading needs full access), before
the tap; a no given to the prompt just now is left at that. `ExternalCalendarSource.access`
(allowed, not yet, denied) and `allow()` are the one path both platforms use.
A review session's calendar is the fixture's, so it's allowed; to see the state,
leave the copy with no calendar (Mac: `OpenlistReviewMeetings` = `NO` in its
Info.plist; iPhone: `OpenlistReviewMeetings=NO`).

Settings → Planning's **Connect macOS calendars** does the same and lets you
select calendars from accounts already configured on the Mac. macOS presents its EventKit
**full access** permission because that is the system permission that permits
reading events. Openlist’s adapter only reads calendars and events: it has no
external-event creation, edit, save, or deletion path.

Selected events become fixed busy time, including all-day events. Canceled,
explicitly free, and personally declined events do not block task scheduling.
The adapter refreshes when EventKit reports changes, periodically while the app
runs, or when **Refresh calendars** is selected. Permission and loading problems
are shown rather than represented as a successfully connected calendar.

## Work must be explicitly started

A calendar block is a plan, not a running timer. Click **▶ Focus** in the
task's details card or Today's **Up next**, choose **Task → Start Focus** or
**Work → Start Selected Task**, or use **Start** on the Calendar's **Free until**
card. Starting always records, even outside the list’s
available hours or during a meeting: hours and busy time shape the plan and its
warnings, not whether work may start. Starting another task switches straight away, and the
tray offers Undo. While work records, Today's **Up next**, Focus, the menu bar's
panel and the **Work** menu keep Pause, **Done** and **Stop** within reach on
every page.

Choose **Work → Show Work** to open the Work panel. **Pause** saves the current segment for later resumption; **Stop** saves
it and ends work without completing the task. Suggestions never start a timer
or open the panel automatically.

While a placed slot runs, Today's **Up next** offers one-click **▶**.
A slot that goes by without it stays where it was drawn, marked **carried
forward**, and nothing else on the calendar moves; the task is listed under **Not
planned yet** again once that week is over. Missed time is never logged as work.
The rolling plan moves only the missed task’s remaining work into its next free
gap, for the Work panel’s suggestion, and rates any resulting deadline risk only
inside the planner (see [deadline coverage](#understand-deadline-coverage)).

Recording continues past the estimate. A minute before the working block ends,
it grows to the next quarter hour plus **15 minutes**, clipped to the next fixed
boundary, and the later placements that day move out of its way, each to the next
free quarter hour in its list’s hours. The tray reports each
extension with Undo, which puts the previous blocks back (or, once another change
has replaced them, plans them afresh); work keeps recording, and the block is not
grown again until Redo or the next start. Once the work stops (Pause, Stop or
Done), Undo still puts the slot it grew and the placements it moved back, each
one that is still where the extension left it. An optional
background notification offers **Done** near the estimated finish.
Reaching an estimate never marks a task complete.

Routine moves animate quietly. Background calendar nudges use silent macOS notifications
when notification permission is available, worded as a task's reminder ("Home ·
14:00 · 90 min", with **Start focus**, **Done** and **In 15 minutes**; see
[Notifications](NOTIFICATIONS.md)); Today's Up next and the Work menu
remain available without that permission. Clicking a nudge opens the
main window on the Calendar, again if it was closed, on the slot's day, whichever range
it was stepped to, with the task's details open.

When a meeting or a break leaves the working block no more room, work keeps
recording and the Work panel names what it is running into. The end of available
hours only stops the block growing, as the planner never places work past it. A
placement it runs over with no room left that day stays where it is, beside the
running work. **Defer Work…** (the details card’s **⋯ › Planning**) pauses work, removes that occurrence’s placements, and
chooses the day from which the task is picked for today; nothing puts it back on
the calendar by itself, and **Plan** looks for time from that day. Its deadline
stays unchanged, so deferral can reveal a deadline conflict.
Undo takes a deferral back, placements included; **Clear** ends one, keeping the
task selected for today once its day has come.

Lock, screen sleep, system sleep, and inactive user-session notifications pause
active work and offer **Resume** on return. **Track away from this Mac** is
a per-task exception: elapsed work can continue while locked or asleep, up to the
next meeting, break, pinned time, or the end of available hours, where it pauses
as if the Mac had been left then. Leaving the Mac outside those hours or during
busy time pauses it at once. The block is not grown while away. Resume always
requires an explicit action. Quitting Openlist ends active tracking. After
an interrupted process or restart, an unfinished local session is closed at its
last saved heartbeat and a resume prompt is offered; elapsed time while the app
was absent is not silently recorded as work.

## Place a task or move its planned time

**Not planned yet**, beside the calendar, lists open tasks due soon or picked for
today that have no block. Its **Plan** button, and **Task → Find a Slot**, place
the task in the next free slot around meetings and your hours, as one change with
Undo in the tray. That placement is pinned. In the Work panel, **Later… → Move
planned time…** moves a placed block to another start, as long as it is: its sheet
lists what the new time would overlap on the calendar (**Move anyway** keeps the
overlap), and the move is pinned the same way, one change with Undo in the tray.
None of these changes the task’s due date or picks it for today, so a placed task
shows in Today only when it is due by today or picked for today.

Drag and drop does the same on the grid. Drag a block to another time or day and
it moves there, as long as it is, as **Move planned time…** moves it; drag a task
from **Not planned yet** onto a day and it’s placed there for its estimate, as
**Plan** places it. A dashed outline shows the start and end the drop would take,
snapped to the quarter hour where the block was held. A time already past shows
red and takes nothing. Drop a block on **Not planned yet** to take that slot off
the calendar. Running work and done blocks stay where they are. Each drop is one
change with Undo in the tray.

Pins can conflict with meetings, other pins, active work, availability, breaks,
deadlines, or the **Keep together** choice. A conflicting pin does not count
as safe deadline coverage, which the planner rates without showing. A missed pin
stays on the calendar as **carried forward**, and the task’s details show where
the calendar has it, while the rolling plan replans the unfinished work: the slot
keeps the task in the plan even when it is neither due nor picked for today. A missed
pin is never retrospectively treated as an active session. Active sessions cannot be
moved or pinned while running.

Pins beyond the four-week horizon remain fixed and are rated outside the
plan. A pin crossing the horizon contributes only its in-horizon portion to
coverage; its remaining fixed time is not silently moved into today.

## Understand deadline coverage

The plan covers today and the following 27 local dates. It rates each task’s
coverage from its required and before-deadline minutes. The rating stays inside the
planner, as its sessions do: a task’s details show only where the calendar has it.

| Status | Meaning |
| --- | --- |
| Scheduled | All remaining work has enough conflict-free scheduled time, before its deadline when one exists. |
| Cannot fit before deadline | A deadline within the planning horizon has less safe time than the task needs. Overflow can still be placed after it. |
| Outside planning horizon | The deadline is beyond the rolling plan, or some remaining work cannot be safely placed within its available capacity. The planner's rating tells these cases apart; like the rest of coverage, it isn't shown. |

A task with a distant deadline can be selected for today to schedule it earlier.
Stepping to a later range does not promise that tasks beyond the horizon have
already been planned.

Only a recurring task’s **current occurrence** is scheduled. Completing it records
that occurrence and advances the existing recurrence rule, after which the next
occurrence can enter the plan. A future-dated next occurrence becomes eligible
from tomorrow, unless explicitly selected for today. The calendar does not manufacture additional
future occurrences to forecast every repetition across four weeks.

## Completed work stays on the calendar

Every range retains completed occurrences with a checkmark, muted color, and
strikethrough. Tracked work occupies its actual recorded intervals, including
approved time corrections. Work completed without Start keeps its original
planned slots and says **Time not tracked**. A completion with neither a slot nor
recorded work leaves no block rather than inventing a duration.

Completed blocks do not reserve capacity. Finishing early immediately frees
remaining time, and reused time appears side by side with completion history.
A done block's check reopens its task in the slots the block took, as one Undo
step; a repeat that has moved on stays done.

Completion reports in the tray with **Undo**, for the undo window set in Settings.
**⌘Z** also uses the native window Undo history. Undo restores the unfinished
occurrence and planning choices, retains recorded work, and leaves the timer
paused. Reduce Motion uses a simple fade.

## Work history and duration suggestions

**Calendar History…**, under **⋯ › Planning** in a task's details card, opens recorded sessions and
completion history. Session records retain the task title, occurrence,
start, end, and pause reason. Completion records preserve each occurrence,
including recurring tasks and completed descendants. History remains available
when an ordinary task or list is deleted; **Delete everything…** in
Settings › Data explicitly clears it.

Use **Correct time…** on a finished session to correct its minutes. The original
start and end remain intact; **Restore original duration** removes the correction.
Corrections affect remaining work and future suggestions.

Suggestions use recorded active work from similar **completed** tasks: earlier
occurrences of the same task or titles sharing substantial words. Up to 20 matching
completed occurrences contribute to a median rounded to five minutes. Planned
estimates and unfinished work are not training examples. The estimate popover in a
task's details offers **Use …**, whose help gives its sample count. Suggestions never
change estimates without that approval.

## Local storage and iCloud

| Data | Storage and behavior |
| --- | --- |
| Task selection, deferral, estimate override, keep-together, away-tracking choice, occurrence identity | Additive fields in the existing SwiftData task records. Participate in the existing private CloudKit sync when the build is provisioned. |
| List Work/Personal choice | Additive field on the existing list record, with Work as the migration default. |
| Placements, work sessions, completion records and time corrections | Separate SwiftData models in the existing local store and CloudKit configuration. History uses snapshot fields rather than cascading task relationships. |
| Weekly hours, breaks, overrides, default estimate, minimum session | Per-Mac preferences, consistent with existing app-wide settings. |
| Connected calendar selection and permission, device identity | Per-Mac state. EventKit remains the external source of truth. |
| Generated schedule and fetched external busy events | Derived in memory. No generated EventKit events or remote scheduling service. |

Scheduling works offline using locally available task data. Each Mac derives its
plan from its own hours, connected calendars, and local clock. A session’s device
identity prevents another Mac’s open session from being adopted automatically as
this Mac’s active timer. This does not provide a distributed single-active-session
lock between Macs; simultaneous work and delayed CloudKit imports still require
normal reconciliation and, if necessary, a recorded-time correction.

## Developer invariants

- `AdaptiveScheduler` consumes value types from `CalendarTypes.swift` and returns
  a deterministic plan. It has no SwiftData, UI, EventKit, or wall-clock side effects.
- Fixed busy time and other task sessions share one occupancy timeline even when
  tasks inherit different availability categories. Breaks and date overrides are
  applied before allocation. Local calendar arithmetic must handle DST transitions.
- `CalendarCoordinator` owns this Mac’s active-session clock and replan lifecycle.
  Scheduling a block never starts it. Its 15-second timer checks boundaries and
  overruns, with saved heartbeats during ongoing work.
- `Store+Calendar` owns durable choices and work history. The existing task
  completion/recurrence lifecycle records an occurrence **before** advancing its
  identity, clearing placements, or resetting descendants. Duplicate, reopen, move,
  archive, and deletion paths must preserve these identities appropriately.
- Generated blocks are disposable and never drawn. Save a `SchedulePlacement` only
  for explicit planning (Plan, Find a Slot, Move Planned Time…); the overrun only
  moves saved ones. Conflicting placements do not count toward safe deadline coverage.
- New SwiftData fields have migration defaults; no required external credential or
  calendar permission may block opening an existing local store.
- External calendar access is read-only by implementation, even though the macOS
  EventKit permission is named full access. Do not introduce EventKit write APIs.
- Corrections preserve observed timestamps. Suggestions require a user action before
  calling the estimate setter. Keep current occurrence time separate from historical
  recurring occurrences.

Production paths: `openlist/Services/AdaptiveScheduler.swift`,
`CalendarCoordinator.swift`, `ExternalCalendarSource.swift`, `MacWorkMonitor.swift`,
`Store+Calendar.swift`; model additions are under `openlist/Model`. The Calendar
screen is `openlist/Next/NextCalendar.swift`; the Work panel, history and pickers
are under `openlist/Views`.

## Validation

The focused checks run production code with deterministic or isolated inputs:

```sh
./Tools/run-scheduling-checks.sh
./Tools/run-calendar-persistence-checks.sh
./Tools/run-calendar-runtime-checks.sh
./Tools/run-calendar-layout-checks.sh
./Tools/check.sh
```

| Check | Coverage |
| --- | --- |
| Scheduling | Deadline competition, unscheduled backlog, overflow, minimum-session fragmentation, keep-together, overlapping work/personal hours, breaks/overrides, fixed events, active overruns, pin conflicts, horizon states, and DST. |
| Calendar persistence | Migration from a legacy SQLite fixture, reopen durability, recurrence/descendant history, duplication/deletion behavior, estimates, placements, suggestions, corrections, and explicit reset. |
| Calendar runtime | Explicit start, pause/resume, overrun shifts, fixed boundaries, completion/deferral, lock/away handlers, interruption/restart recovery, and external-source fixtures. |
| Calendar layout | Completed and future blocks sharing time, lanes over the items’ times with recorded work keeping its minimum rendered height, zero-duration markers, dense history, and deterministic lane ordering; Today's schedule: the day's items and holds, now and next, and the hours it draws. |
| Full project checks | The focused calendar suites plus existing logic, editor, duplication, export, lifecycle, visibility, sync, signing, MCP, and helper checks. |

Before the completion-history and nudge refinements, validation on 2026-09-13 passed **984 scheduling assertions**,
**48 persistence checks**, and **76 runtime checks**. Persistence checks include
real read-only SQLite save failures and recovery, alongside legacy migration and
disk reopen. The full project check also passed. The final horizon-pin regression
was followed by another focused scheduling run. Debug and unsigned Release builds
passed, including release bundle validation.

Runtime handler tests do not prove physical Mac lock/sleep notifications; fixture
busy time does not prove live EventKit account permission/import behavior; schema
and local migration tests do not prove multi-Mac CloudKit delivery. Physical
lock/sleep, real connected calendar access, and cross-Mac calendar-history sync
and production CloudKit schema deployment remain integration verification gaps.
