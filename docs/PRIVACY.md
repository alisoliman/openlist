# Privacy policy

Updated 26 December 2026. This policy covers Openlist for Mac, iPhone and iPad,
maintained by Ali Soliman.

Openlist stores your library on your devices and in your own iCloud. You can
choose to share tasks with an AI service. Openlist has no hosted server,
advertising, analytics or tracking. The developer can't see your library.

## What Openlist stores

Your tasks, lists, notes, labels, attachments, history and work sessions are stored on
your device, along with your settings. Widgets read a small local copy of your tasks
and agenda.

- **iCloud:** if sync is available, your library, including Trash and history, syncs
  through a private database in your Apple Account. Apple runs iCloud under
  [its own privacy policy](https://www.apple.com/legal/privacy/).
- **Backups:** on days you use it, the Mac app keeps a copy of your library in its own
  folder, and keeps the newest 14. You can turn this off in **Settings › Data and sync**.
  Openlist doesn't encrypt backups.
- **Spotlight and Siri:** open tasks are indexed on the device so you can search for
  them. You can turn this off in Settings, which empties the index.
- **Changes on two devices:** each task records which kind of device last changed its
  title, day, deadline or note, and when. Until your change has synced, your device keeps
  a copy of that version, for up to 14 days. If another device's change replaces it
  first, your version is kept for three days so you can choose. Openlist clears copies
  past their time when it runs.

Apple may collect crash and diagnostic data, depending on your device's settings.
Openlist adds no crash reporting of its own.

## Permissions

Openlist asks for a permission when you first use the feature that needs it. You can say
no, change your mind in your device's settings, and keep using everything else.

| Permission | Why |
| --- | --- |
| Microphone | To hear tasks you say and, on the Mac, meetings you choose to record. Speech is turned into text on your device. Openlist doesn't save the audio |
| Calendars | To show your events and plan around them. Openlist never adds, changes or deletes events |
| Notifications | For reminders, deadlines and planned work. They can show a task's title on your screen |
| Browser automation (Mac) | When you open Quick capture over a supported browser, it adds the front page's title and address to the task, so you can find it again. Press **⌥** to leave it out. macOS asks once for each browser |
| Input Monitoring (Mac) | Only if you turn on **Hold fn to talk**. Openlist watches the fn key and doesn't record other keys |

Text heard by voice capture is kept only as the tasks you add. A recorded meeting's
transcript is saved with its notes in your library until you delete it. Apple's speech
models may be downloaded from Apple the first time you use a language.

## AI features

Suggested steps, spoken tasks, answers in Ask Openlist and meeting notes use Apple
Intelligence on your device.

### ChatGPT handoff (beta)

Handoff starts off on each device. When you choose **Continue with ChatGPT**,
OpenAI signs you in through a browser and asks for permission to use your plan.
Openlist saves your account and workspace registration, email if supplied,
sign-in tokens and model choice in this device's Keychain. It asks OpenAI
which models are available to that account.

Choosing **Suggest** sends just the task title to OpenAI. Choosing
**Plan with ChatGPT** also sends the words you typed into the request
box. The separate automatic suggestions setting sends the title of each new task
you add on that device to ChatGPT, even when it turns out there is nothing
to suggest. Web captures, shared or imported tasks and tasks from agents
are skipped. On Mac it skips lists with a project folder if **Suggest project
work** is also on. Title checks start off. Turning them on doesn't scan
your existing tasks.
Suggestions use your ChatGPT allowance. Turn off automatic suggestions to stop
queued checks. Openlist waits for you to send any proposed work.

When you send work, the request includes the title, instructions, answers
and, only if you include it, that task's note. OpenAI also receives the
requested action and model for direct requests. Attachments, calendar events,
labels and other tasks stay out of the request. Web research can send search
queries to search providers. On Mac, choosing **Codex draft** passes the request and a
temporary access token to OpenAI's signed local agent in an isolated session.
[OpenAI's privacy policy](https://openai.com/policies/privacy-policy/) covers
how OpenAI handles your data.

Asking ChatGPT for a change sends the task title, original instructions,
answers, changes you requested and the visible draft, including your
edits. If you shortlisted options or unchecked steps, only the selected
content and surrounding context are included. Openlist leaves out the task
note field on follow-ups. The draft itself may repeat details from the
original note. Research can trigger a new search. One previous version
stays in the encrypted local workspace until you save or discard the result.

On Mac, **My dot** enables a separate private queue. You can use it without
granting Openlist access to your ChatGPT plan. If you later add a plan to
that workspace, your dot and local drafts stay with that account and signing
out disconnects both. Clients with
its local token can read assignments sent to **My dot**, ask questions and
return drafts. The queue has no tools to browse or change your library.
Sending an update makes your sent messages and the dot’s own last draft
available with the request. Your edits to that draft, step selection and
unsent messages stay on this Mac. The next pickup uses a new ID. The old
one closes, but a dot may already have read the earlier request.
The pickup message you can paste in chat includes an ID and instructions.
The separate client configuration contains a private token. Keep that
configuration out of chat and remove it from clients you stop using.
Access you grant a dot through other apps or the general MCP server is separate.

**Automatic pickup** is optional. ChatGPT Desktop helps create a private Site
in your account with a plugin that only reports connection status and
publishes a handoff event. When you send a task or an update to My dot,
Openlist sends a random handoff ID to that Site. It signs an event with that
ID and a timestamp for ChatGPT. The Site stores one subscription with an
encrypted callback address and signing key. It receives no task titles,
notes, answers or drafts. Your dot reads the assigned content from Openlist
through a local task on your connected Mac. It can return a draft for review.

The setup helper stages Site access in this Mac’s Keychain. Confirm the
hostname in Openlist to activate it. The local MCP client uses a separate
queue token in the owner-only ChatGPT Desktop configuration. A human or
process with that token can claim any waiting request in the queue.
Openlist only contacts the Site to check the connection on request or send
an assignment, with bounded retries. ChatGPT can renew its subscription
with the Site while your Mac sleeps. Disconnect or sign out to remove the
saved Site connection and invalidate this queue’s token. Revoke unused
subscriptions, plugins and Site access in ChatGPT separately.

Openlist stores pending handoffs, answers, unsaved drafts and the last 20
saved handoffs in an encrypted file on this device. The key stays in
Keychain. These drafts stay out of library sync, exports and backups. You can
clear recent handoffs without removing anything from the library. While Undo
is available, it can keep the reviewed draft in memory so you can reopen
it without another request. Clearing recent handoffs or signing out releases
those copies.
Optional system alerts contain a general status and an opaque ID. Changes you
accept become part of the library and can sync and appear in backups.

Stopping a request can't recall data already sent. To sign out, open the
account menu in Settings. Switching accounts clears pending work on this
device. Turning off handoff signs out all connected accounts here. Openlist
removes their tokens and asks OpenAI to revoke access. Account labels and
registration IDs stay in Keychain so you can sign back in to the same workspace.

### Local MCP server

On the Mac, you can choose to connect an AI client through Openlist's local server. It's
off by default. A connected client can read your whole library, including the web
addresses saved with tasks, and the titles and times of events in calendars you've
connected. It can change your library only if you allow that. What the client does with
what it reads, including sending it to its own provider, is covered by that client's
policy. The tasks it changes are listed on this Mac until you keep or undo them.

**Share task events** starts off. If you enable it, a client with your library
token can subscribe to changes in task history, task creation, completion or overdue dates. Subscribers
receive a task ID, event type, time and delivery identifiers. A local stream stays
on this Mac. Webhooks go to verified HTTPS callbacks on ChatGPT or OpenAI domains.
Openlist encrypts callback addresses and signing keys on this Mac using a key
derived from the library token. Turning off event sharing or the server removes
the subscriptions. [More about task events](MCP-EVENTS.md)

### Coding agents on Mac

On the Mac, you can also [hand a task to Claude Code, Codex or T3 Code](HANDOFFS.md). That's
in beta and off by default. The default harness and enabled choices stay on
this Mac. Opening the provider app for sign-in sends no task. The agent gets
a handed-off task's title, note, subtasks, link and files,
and for a subtask the title of the task it's part of. It gets nothing else from Openlist. What
it does with them, including sending them to its own provider, is covered by its policy. If you
turn on **Suggest project work**, the agent you choose reads titles, notes and subtasks
from eligible open tasks in lists with a folder, up to 20 per day. Files stay out of that
check. ChatGPT title checks and project suggestions have independent settings.
Optional coding agent alerts include a general status, the agent's name or a
count, and an opaque assignment ID. They leave out task text and agent replies.

What an agent is doing, what it brings back, the folders you choose and T3 Code's sign-in stay
on this Mac. Its steps are deleted when you're done with the task. So is the copy of the task
it read, in the `.openlist` folder in your home folder. If you finish a task before an agent in
its own window reports, Openlist waits up to a week for its result.

## Keeping and deleting

- Deleting a task or list moves it to Trash, where it stays until you erase it.
- Erasing doesn't remove history that mentions the task's title. On the Mac,
  **Settings › Data and sync › Clear All Activity History…** clears Activity, each
  task's history and what agents brought back for tasks you've finished. The calendar's
  record of finished and timed work keeps titles until you choose **Delete Everything…**.
- **Delete Everything…**, in the same place, removes your whole library, on your other
  synced devices too. If iCloud is still downloading, let it finish first. What arrives
  later isn't removed.
- Deletions sync, but another device can keep its own copy of a file it showed, and another
  Mac keeps AI changes waiting for review. Choosing **Delete Everything…** on that Mac, or
  removing the app from that iPhone or iPad, clears them.
- Backups are separate, the daily ones on your Mac included. So are files you've exported
  and the [recovery files](LIBRARY_BACKUP.md#return-to-your-original-library) kept when you
  restore a backup. Delete them yourself.
- Removing the app from an iPhone or iPad deletes its data there, but not what's in
  iCloud. To delete that, use your Apple Account's
  [iCloud storage settings](https://support.apple.com/en-us/108922).

## Questions

Ask in [GitHub Issues](https://github.com/alisoliman/openlist/issues). Issues are
public, so leave out personal tasks and files. What you post there is covered by
[GitHub's privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

To report a security problem, use [the private process](../SECURITY.md). If this policy
changes, the date at the top changes too, and the
[file's history](https://github.com/alisoliman/openlist/commits/main/docs/PRIVACY.md)
shows how.
