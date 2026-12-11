# Notifications

Openlist's notifications are the ones the 2030 artboards `MacNotify` and
`PhoneNotify` draw: a task's reminder, a deadline's morning notice and, on
the Mac, planned work's nudges. They follow the app's notification
permission (Settings › Notifications); review sessions and unsigned review
builds never post any.

## A task's reminder

A task reminds you at its reminder, or at its time when it has one and no
reminder of its own. The notification is the task's title over its list and
when it's planned, as the day it goes off reads it: "Call the landlord about
the boiler" over "Home · 10:00", "Home · Tomorrow · 10:00" the day before,
"Home · Tonight" for this evening's task, or just "Home"
(`ReminderWording`, `openlist/Model/TaskNotifications.swift`).

Its buttons (`TaskNotificationAction`):

| Button | Mac | iPhone (held) | What it does |
|---|---|---|---|
| **Done** | ink button | first, with a tick | completes the task at once, as a widget's tick does, with Undo |
| **In 1 hour** | Later ▾ | yes | reminds an hour from now, to the minute |
| **This evening** | Later ▾ | yes | reminds at the evening's hour (`Tonight.hour`, 18:00); a reminder that goes off in the evening doesn't offer it |
| **Tomorrow** | Later ▾ | yes | reminds the next day at the clock time it went off at |
| **Pick a day…** | Later ▾ | no | opens Openlist on the task with the date panel open on it |

A snooze moves the reminder, and when it lands on a later day than the task
is planned for, the plan moves to that day too, keeping its time and evening;
a repeating task's occurrence moves just this time, its series kept
(`Store.applySnooze`). Each is one Undo step, and the app's toast says when it
reminds you ("Reminds you today 11:00"). A button on a task that is done,
gone, or a repeat that has moved on to its next occurrence since does nothing
to it. Only a click and Pick a day… bring Openlist forward; Done and the
snoozes leave it where it is. The widgets and the iPhone's Live Activity take the change before a
background launch ends.

macOS draws the buttons its own way: Done, with the rest in the system's
action menu. Their titles are fixed when the app registers them, so the
menu can't show each snooze's time beside it as `MacNotify` does.

## A deadline's morning notice

A task with a deadline gets one notice, at 09:00 (`MorningNotice.hour`, the
hour a day's own reminder goes off) two mornings before its deadline, or
the first morning after that still to come when the deadline is set later,
the deadline's own at the latest: "Due Sunday: Renew passport" over "Travel ·
not planned yet", or the day it's planned for ("Travel · planned for
tomorrow"). It has no buttons; a click opens the task. A notice's morning is
kept once the OS has taken it, and once that morning has gone by it isn't set
again; changing the deadline sets a new one, and a task done, deleted or
archived takes its notice back (`DeadlineNotice`, `DeadlineNotices`). While
notifications are off nothing is kept, so allowing them later still brings
the next morning's notice. On iPhone, which keeps only an app's 64 soonest
notifications, deadline notices keep 8 places and reminders the rest; one past
those 8 is planned again as places free up. Until the library has been read,
no pass sets or takes back a notice. A notification's button run in the
background returns once the OS has the changed reminder and notices, or after
four seconds if the OS stalls (`NotificationService.waitUntilIdle`). A library
restore takes the old notices away, one the OS takes while it begins included.

## Planned work (Mac)

While Openlist is in the background, a planned block's start and work
nearing its estimate post a nudge worded as a reminder: the task's title over
"Home · 14:00 · 90 min", or "Home · estimate almost reached". The start's
buttons are **Start focus** (Focus, full window), **Done** and **In 15
minutes**; the estimate's is **Done**. A click opens the Calendar on the
slot. Settings › Notifications › Notify me about planned work turns them off.
