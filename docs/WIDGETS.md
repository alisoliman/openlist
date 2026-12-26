# Widgets

See what's next, add a task or start work from your Mac desktop, iPhone or iPad. Open Openlist once, then find **Openlist** in the widget gallery and choose a widget and size. Widgets require macOS, iOS or iPadOS 27 or later.

## Choose a widget

| Widget | Sizes | What you can do |
| --- | --- | --- |
| **Today** | Small, medium, large | Check your progress and next task. Tap the background to open **Today**. The large size adds work controls, **Tonight** and a count of tasks done today. |
| **Up next** | Small, medium | Start, pause or resume work. Tap the background to open the featured task, or **Today** if there's none. |
| **Quick capture** | Small, medium | Tap **+** to [type a task](CAPTURE.md) or the microphone to [say it](VOICE_CAPTURE.md). Both start in Inbox. |
| **List** | Small, medium, large | Track one list. Tap its name to open it. |
| **Agenda** | Large on all devices, extra large on Mac | See today's schedule or, at extra large, the week. Tap the background for **Calendar** or **This week** for **Upcoming** with filters cleared. |
| **Activity** | Small, medium | See your streak and [completed work](ACTIVITY_HEATMAP.md) over 30 days, or 70 days and today's count at medium size. |

Tap a task's circle to complete it or reopen it. Completing a parent finishes its open subtasks too. The row dims while the change saves. Use **Undo** in Openlist to reverse it. A tap on an old occurrence of a repeat can't complete the next one.

Tap a task title beside a checkbox to open details. On a small **List** widget the title opens the list. On Mac, Openlist reveals folded or hidden completed rows along the way for that visit.

## Read the day

**Today** and **Up next** show running or paused work first, then the current or next planned task block, then the first open task for the day. Medium widgets show up to four more tasks. Large **Today** has six more rows, including the **Tonight** heading when needed.

Overdue tasks come first, followed by today's schedule, untimed tasks and evening tasks. A long backlog can fill the daytime rows. A task due at 10:00 today becomes overdue tomorrow. A deadline appears in red in place of the time or overdue date.

The ring fills as you finish tasks. Its total includes tasks still marked done today plus open work overdue, due or planned for today. A flag alone doesn't put a task on the ring. A repeat that rolls forward is open again, so its completion counts in **Activity** only. Reopening or undoing a completion takes it out of the count.

**Agenda** shows meetings in their calendar colors, planned blocks and tasks with a time today but no block. It favors upcoming events when space runs short. **No time yet** shows up to two other tasks, or eight with an empty schedule. Evening tasks stay out of that section. The weekly view shows up to five events per day and a count of the rest.

## Choose a list

Open **Edit Widget** on a **List** widget and choose **List**. Nested lists show their paths. Turn on **Show completed** to include finished tasks after open ones, newest completion first. It's off by default.

Small, medium and large show up to three, six and nine tasks. Subtasks can appear even when folded in the app. Sorting applies within groups of tasks between headings or other text. If you haven't picked a list or it disappears, the widget uses the first available list outside Inbox, then Inbox, then **No lists yet**.

## Capture and file

Medium **Quick capture** shows up to three recent captures. Tap that column to open [Inbox](INBOX.md). Ages advance in five-minute steps for the first hour. The count excludes meeting notes, snoozed tasks and subtasks under an open task. It can include tasks you skipped for this session.

On Mac, Quick capture floats over your current app. macOS may bring Openlist forward, and Openlist activates for VoiceOver. Closing the card returns focus when possible and hides Openlist again if it was hidden.

Add the **Say tasks** control to Control Center, the Mac menu bar or a supported device's Lock Screen or Action button. **Listening** appears during setup and dictation. It clears when listening ends, when Openlist quits or when the mobile app goes into the background. Openlist doesn't listen in the background on iPhone or iPad.

## Start work

Tap ▶ to start recording time without opening a window. If another task is running, pause it first. These controls share the session with Openlist, Focus and the [Mac menu bar](MENU_BAR.md).

Focus counts four 25-minute rounds. Time already recorded counts toward the round. A regular pause holds the clock. A break counts down five minutes. **Resume** ends a break early and keeps any time left in a partly finished round.

A widget alone won't pause work at a round boundary or restart it after a break. With Focus open on Mac, Openlist pauses for breaks and resumes if the break is still the latest pause and no other work has started. After round four it pauses. A round end missed during sleep follows the calendar's rules.

## Use the Lock Screen

Choose circular **Today** for the ring, or rectangular or inline **Up next** for a title and time. While you work, **Up next** can look ahead to the following task or meeting. The system can hide sensitive titles when locked.

With Live Activities enabled on iPhone, starting work puts the task, Today ring, round dots and countdown on the Lock Screen. Tap the card for Focus, **Pause** or **Resume** to control the clock, or **Done** to complete the task. Paused work stays visible. Planning a task alone won't start a Live Activity.

On supported iPhones the Dynamic Island shows the ring alone or with the timer. Expand it for the task, round and controls.

## Appearance and refresh

Widgets follow Openlist's appearance or the system if you haven't picked one. Desktop dimming and tinted or clear Home Screens can change the colors. The Live Activity picks up appearance changes the next time Openlist runs. Reduce Motion shortens animations and fades rows. Text scales up to Extra Large. At that size medium **Today** and **Up next** fit one fewer row, and large **Today** and **List** fit two fewer.

Clocks run live. Other changes depend on system refreshes. The app supplies tomorrow's tasks in advance. If **Today** or **Up next** asks you to open Openlist, launch it to refresh the data. This can happen after two calendar days without an update.

## For contributors

- `WidgetSnapshotPublisher` writes JSON to the App Group. The extension never opens the library. The snapshot includes task titles, active lists and paths, completed rows, Inbox, today and tomorrow, the week's meetings and blocks, work times, activity and display settings. `WidgetCalendarBridge` refreshes meetings on week or calendar changes. EventKit reports calendar changes, and the coordinator also looks every five minutes in case one went unreported. A look that finds nothing new refreshes no widget. Saves, plan, work and settings changes reload affected kinds only. Unchanged snapshots are skipped and background reloads for plan changes alone are limited to one every 15 minutes.
- `WidgetLink` uses `openlist://widget/` or `openlist-dev://widget/`. On Mac, screen links wait for the store and window. Capture needs only the store. The routers also support capture into a list, capture for today and triage. Check the actual widget views for exposed links.
- `WidgetCommandProcessor` checks the task, occurrence and work state, runs app actions and republishes. Intents normally run in the app. The extension fallback queues commands in the App Group and overlays them until the app drains them on launch, activation or a Darwin notification. Newer conflicting taps win. Start, Pause and Resume expire after two minutes. Completion, reopening and Done can wait six hours. A pending reopen appears after open rows and leaves Agenda until refreshed.
- `TimelineSchedule` plans up to 120 entries for the ages on medium **Quick capture**, command expiry, due times on **Today**, block and round boundaries and Agenda's quarter-hour line. It requests a reload at 00:01 or earlier if the timeline runs out. `PhoneLiveActivity` tracks the occurrence, clock drift, phase, title, ring and appearance. `SayTasksState` expires after ten minutes.
- Use `Tools/build-dev.sh --signed` for real App Group data. See `Tools/run-widget-checks.sh` and the snapshot, action and workbench suites. `Tools/render-widgets.sh` covers sizes and modes. Pass `live` for Lock Screen views, controls and Live Activities. Use `WidgetsUITests` and check buttons, live clocks, text, dimming and tint on real hosts.
