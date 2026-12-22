# Activity

Activity shows what you've finished over the last 12 weeks. Each square is a day, and a darker square means more finished tasks.

## Open Activity

- **Mac:** click the ring beside **Today** in the sidebar, choose **Activity** in the **View** menu or **⌘K**, or press **G** then **H**.
- **iPhone:** hold **Today** in the dock, or open **Settings › Activity**.
- **iPad:** hold **Today** in the dock, or open **Settings › Activity**. With the sidebar showing, tap the ring beside **Today**.

## Explore your days

Select a day to see what you finished and when. Select a task to open it. On the Mac, the arrow keys move between days, and a day also lists the work you recorded in [Focus](CALENDAR.md#work-on-a-task).

**Search finished tasks** looks through all 12 weeks. It matches task names, list names or both, as they were when you finished the task. **Today** clears the search and returns to the current day.

The shades mean none, 1, 2–3, 4–6, and 7 or more finished tasks. On the Mac, each square also shows its number. VoiceOver reads the date and number on every device.

Your streak counts days in a row with at least one finished task. Today doesn't break it until the day is over.

The first day of the week follows your **Week starts on** setting. Days follow the device's current time zone.

## What counts

- An ordinary task counts once, however often you finish and reopen it. If you finish it again, it counts on the later day.
- A repeating task counts once for each time it comes round. So does each of its subtasks.
- Undoing a completion or reopening a task removes it from the count. Redo puts it back on its original day.

## When numbers may be low

An empty square means no completion was recorded. It doesn't prove you finished nothing. History can have gaps if you cleared it, used an older version, or iCloud hasn't finished syncing. Entries without enough detail to count safely are left out.

If history can't be read, Activity shows an error instead of an empty chart.

## Keeping and clearing it

Activity stays when you move tasks to Trash, restore them or erase them. It's part of your library, so it syncs if you use iCloud and is included in [library backups](LIBRARY_BACKUP.md). No analytics service is involved.

To clear it, choose **Clear All Activity History…** in **Settings › Data and sync** on the Mac. This also clears Changes and every [task's history](TASK_ACTIVITY.md). Your tasks stay. **Delete Everything…** removes it too.

## For contributors

`ActivityHeatmap` counts saved `ActivityEvent` records. The screens are `NextActivity.swift` and `ActivityScreen.swift`, and the artboards are `MacActivity` and `PhoneActivity`. `ActivityBand` sets the shades for iPhone, iPad and the widget. The Mac has the same steps in `NXHeat.level`, so change both.

Keep these true:

- Count only committed events, read in a fresh context. Never fill gaps from a task's current state or its current repeat rule.
- An ordinary task is identified by its ID. A repeating one also needs its completion cycle. A subtask uses the cycle of its nearest repeating ancestor.
- Remove duplicates across all history before choosing the 12 weeks.
- The first completion that still stands gives the day and title. An undo names the completion it removes. A reopen names its cycle when it has one.
- When a repeat resets its subtasks, those reopen events name no cycle, so the finished cycle still counts.
- A `CompletionRecord` can fill missing details only for its matching event. It never adds a count by itself.
- Entries with missing or conflicting details stay in `unclassifiedCount`. No screen shows that number.
- Bulk changes and their undo use the same cycle details. A failed change rolls those back too.

```sh
./Tools/run-activity-heatmap-checks.sh
```
