# Notifications

Get a reminder at a task's scheduled time or a warning before a deadline. Mac also offers alerts for planned work.

Open **Settings › Notifications** on each device. On Mac, choose **Allow Notifications** or **Open Notification Settings…**. On iPhone or iPad, tap **Notifications** again to grant permission or open system settings.

## Set a reminder

Timed tasks alert you automatically. A date alone gives no alert. To choose another time, open the task and select the bell or **+ › Reminder**.

- On Mac, choose **At the time**, **10 minutes before**, **1 hour before** or **1 day before**. For a day without a time, these count from 09:00. You can also set a custom day and time without a due date.
- On iPhone and iPad, give the task a day first. For a timed task, choose its time, 15 minutes before, an hour before or the day before. Otherwise, choose 09:00 or 18:00 that day, or 18:00 the day before.

A custom reminder replaces the automatic one. To go back to a timed task’s automatic alert, choose **Remove Reminder** on Mac or **At the time** on iPhone and iPad. For a task without a time, **None** turns the reminder off. Moving a timed task to another time keeps the reminder's offset. Clearing the day also clears the reminder.

## Act on a reminder

The alert shows the task title, list and any planned day or time. Open it to see the task. For actions, use the Mac alert menu or hold the mobile notification.

| Action | Result |
| --- | --- |
| **Done** | Completes the task immediately. |
| **In 1 hour** | Reminds you an hour from now, to the minute. |
| **This evening** | Reminds you at 18:00. Available for reminders before 18:00. Respond at or after 18:00 to snooze for an hour. |
| **Tomorrow** | Reminds you tomorrow at the original reminder's clock time. |
| **Pick a day…** (Mac) | Opens the task's date panel. |

**Done** and snoozes work in the background and support **Undo**. They ignore completed or deleted tasks and repeats that have moved on. Snoozing past the task's day moves it to the new day, keeping its time or evening setting. Only that occurrence of a repeat moves. The next one goes back to its usual reminder time.

## Deadlines and planned work

A deadline gets one notice at 09:00 two days beforehand. If that time has passed, Openlist uses the next 09:00 up to and including the deadline day. For a Friday deadline set on Wednesday afternoon, expect Thursday morning. After 09:00 Friday there's no notice. Open it to see the task and its plan. There are no action buttons.

Changing the deadline schedules a new notice if a morning remains. Completing or deleting the task or archiving its list cancels pending alerts.

Mac work alerts are off by default. Enable **Settings › Notifications › Notify me about planned work**. While Openlist is in the background, a block's start offers **Start focus**, **Done** and **In 15 minutes**. The last choice silences the alert for 15 minutes without moving the block. When you approach your estimate, the alert offers **Done**. Click either alert to open the slot in **Calendar**.

## If an alert is missing

Check system notification settings and Focus. Openlist keeps your reminders if scheduling fails. Under **Notifications**, choose **Retry Future Reminders** on Mac or tap **Reminders** on iPhone or iPad. Expired reminders never replay. On iPhone and iPad, Openlist schedules up to 56 reminders and eight deadline notices at once. Later ones wait for space.

## For contributors

`Store+Tasks.swift` reads the library before reconciling requests. `DeadlineNotices` records accepted times, skips unauthorized passes and cancels superseded requests during restore. Mobile actions refresh widgets and the Live Activity, then wait up to four seconds for scheduling. Review sessions suppress normal delivery. Debug builds can explicitly post a test alert with `OpenlistReviewNotify`.
