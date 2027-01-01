<p align="center">
  <img src="docs/images/icon.png" width="112" height="112" alt="">
</p>

<h1 align="center">Openlist</h1>

<p align="center">
  A calm, open-source task app for Mac, iPhone and iPad.<br>
  See what matters today, keep notes beside your tasks, and own your data.
</p>

<p align="center">
  <a href="https://github.com/alisoliman/openlist/releases/latest"><b>Download for Mac</b></a>
  &nbsp;·&nbsp; <a href="https://apps.apple.com/app/openlist-tasks-notes/id6818274937"><b>Get it for iPhone and iPad</b></a>
  &nbsp;·&nbsp; <a href="docs/README.md">Guides</a>
  &nbsp;·&nbsp; <a href="CONTRIBUTING.md">Contribute</a>
  <br>
  <sub>Free. Needs macOS 27 on a Mac with Apple silicon, or iOS or iPadOS 27.</sub>
</p>

<p align="center">
  <a href="https://github.com/alisoliman/openlist/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/alisoliman/openlist?label=release&color=111214"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/github/license/alisoliman/openlist?color=111214"></a>
</p>

![Openlist's Today page on the Mac, showing an event, the task in hand and the day's other tasks](docs/images/mac-today.png)

Openlist works offline without an account or subscription. Your library lives on
your device and can sync through your own iCloud. Openlist has no analytics.

## What it does

**Start with today.** Today shows your events, what's next and what's left.
Everything else waits in its list, in Upcoming, or in Someday.

**Capture from anywhere.** Press **⌃Space** in any app and type
"Book flights friday 6pm". Openlist reads the day and time as you type, and **@**
picks one of your lists. Paste ten lines to add ten tasks.

**Say it instead.** Speak a few tasks at once and they're split, dated and filed
on your device by Apple Intelligence. Say "make that Friday" to fix the last one.

**Plan real time.** Drag tasks onto a calendar beside your meetings, then focus on
one with a timer. Openlist reads your calendars and never edits them.

**Write as you plan.** A list is a document: headings, notes, images and files sit
beside nested tasks.

**Hand off a task (beta).** Ask for research, a checklist or a draft. On Mac
you can also send work to a dot or give a coding agent a project. Follow it
in [Agents](#hand-off-a-task-beta) until it's your turn again.

**Connect your AI client.** Openlist has a built-in [MCP](https://modelcontextprotocol.io)
server, so assistants can read and update your tasks. It's off until you turn it
on, and the tasks an assistant changes wait on Today for you to keep or undo.

<table>
  <tr>
    <td width="50%"><img src="docs/images/mac-capture.png" alt="Quick capture with a typed task, its day, time and list recognised"></td>
    <td width="50%"><img src="docs/images/mac-calendar.png" alt="A week in Calendar with meetings and planned tasks"></td>
  </tr>
  <tr>
    <td align="center">Quick capture</td>
    <td align="center">Calendar</td>
  </tr>
</table>

![Today, adding a task and Focus on iPhone](docs/images/iphone.png)

<p align="center">The iPhone and iPad app is on the <a href="https://apps.apple.com/app/openlist-tasks-notes/id6818274937">App Store</a>.</p>

There are also [widgets](docs/WIDGETS.md) for the desktop and Home Screen, a
[menu bar panel](docs/MENU_BAR.md), repeating tasks, reminders, templates, labels,
Markdown export, daily backups and a Trash you can restore from. Almost everything
has a keyboard shortcut: press **⌘/** to see them.

## Install

**Mac:** download the DMG from
[the latest release](https://github.com/alisoliman/openlist/releases/latest), open
it and drag Openlist to Applications. You need a Mac with Apple silicon and
macOS 27 or later. Releases are signed and notarized by Apple.

**iPhone and iPad:** get
[Openlist from the App Store](https://apps.apple.com/app/openlist-tasks-notes/id6818274937).
It runs on iOS and iPadOS 27 or later. Sign in to the same Apple Account on your
devices to sync your library.

To update the Mac app, download the new release and replace the app. Your library
stays where it is.

## Your data

- Your library lives on your device. Openlist has no hosted server and collects
  nothing about you. Optional handoffs and suggestions share work with the provider you choose.
- iCloud sync uses a private database in your own Apple Account.
- Voice capture, on-device suggestions and meeting notes run on your device.
- You can leave at any time: export every list as Markdown, or save a complete
  backup.

Read the [privacy policy](docs/PRIVACY.md) for every permission and what it's for.

## Hand off a task (beta)

Open a task and choose **More › Ask ChatGPT… › Continue with ChatGPT**.
You return to the task with nothing sent. Type what you need or choose
**Suggest** to share just the title. On your next task, choose **Ask…**.
Turn on **Suggest help on new tasks** if you want ChatGPT to check new
titles as you capture them.

For “Find hotels in Auckland”, choose guests and dates in the task. Start
the search when ready. Bookmark the stays you want to keep, ask for a
change or save your selection and its sources to the task note. You can
undo the addition. Nothing is booked.
[Try this with sample tasks in the offline Mac preview.](docs/CHATGPT.md#check-without-an-account)

Click **Agents** in the sidebar for running work, questions and results.
Press **H** to return to work on a task. With multiple agents enabled,
choose a **Default agent** in Settings. Saved projects keep their own choice.

![Agents on Mac with three assignments in progress and an optional hotel search](docs/images/mac-agents.png)

On iPhone and iPad, follow the work in **Handoffs**. To reconnect,
use **Settings** on iPhone and iPad or **Settings › Agents** on Mac.

[ChatGPT](docs/CHATGPT.md) uses your eligible plan or credits. You can
[manage usage](https://chatgpt.com/settings/usage). Research can send
queries to search providers. On Mac you can enable **Codex draft** to
use this account without project access.

**My dot on Mac** works without a separate plan sign-in in Openlist. Open
**Settings › Agents › My dot · Beta** and choose **Connect…**. With
[automatic pickup](docs/CHATGPT.md#automatic-pickup), your private ChatGPT
Site passes along a handoff ID. Your dot picks up the request on this Mac
and returns a draft beside the task. This connection is experimental.
[Manual pickup](docs/CHATGPT.md#on-demand-pickup) also works without a Site.

**For project work on Mac**

Under **Settings › Agents › Coding agents**, enable **Claude Code**, **Codex project** or **T3 Code**.
Press **⇧H** on a task to choose the agent and project folder. Follow
progress at the foot of the sidebar. The task comes back to Today when the
agent needs your input or finishes.

[Set up a coding agent](docs/HANDOFFS.md) · [Read what each option shares](docs/PRIVACY.md#chatgpt-handoff-beta)

## AI clients through MCP

1. Open **Settings › Agents › Local MCP server** and turn on **Enable MCP server**.
2. Select your **Client**, choose **Copy Configuration** and add it to that client’s MCP settings.
3. Keep Openlist open while the client uses it.

Clients can read your lists and the events in calendars you've connected. They can't
change anything until you turn on **Allow changes without asking**. The server accepts connections
from your Mac alone and requires a private token, which is in the configuration you
copy, so keep that file private. Your client may send what it reads to its own model
provider.

To receive changes as they happen, enable **Share task events**. An MCP client
can follow changes in one list or across the library, or just listen for new, completed or overdue tasks.
The event contains a task ID. The client can use its existing read access for
details. [Event setup and examples](docs/MCP-EVENTS.md)

## Build from source

You need macOS 27 and Xcode 27. No Apple developer account is required.

```sh
git clone https://github.com/alisoliman/openlist.git
cd openlist
./Tools/build-dev.sh --open
```

This opens **Openlist Dev**, which has its own data and settings, so it can run
beside your installed copy.

## Contributing

Bug reports, ideas and pull requests are welcome. Start with
[CONTRIBUTING.md](CONTRIBUTING.md), or read [how Openlist is designed](docs/DESIGN.md)
and [how it's built](docs/DEVELOPMENT.md). Please report security problems
[privately](SECURITY.md).

## License

[MIT](LICENSE) © Ali Soliman. The Mac app includes
[open-source components](openlist/ThirdPartyNotices.txt) under their own licences.
Openlist is an independent project inspired by
personal task managers including Superlist and Things. It isn't affiliated with or
endorsed by either.
