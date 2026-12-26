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

**Hand off a task (beta).** Ask an agent to research a question with sources,
make a checklist, write a note or draft code. You decide what to keep.
[Connect your ChatGPT plan](#hand-off-a-task-beta) to try it.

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
  nothing about you. Optional handoffs and title suggestions share data with OpenAI.
- iCloud sync uses a private database in your own Apple Account.
- Voice capture, on-device suggestions and meeting notes run on your device.
- You can leave at any time: export every list as Markdown, or save a complete
  backup.

Read the [privacy policy](docs/PRIVACY.md) for every permission and what it's for.

## Hand off a task (beta)

1. In **Settings › Agents** on Mac, turn on **Hand off tasks**. On iPhone or
   iPad, turn on **ChatGPT handoff** in Settings. Choose **Continue with ChatGPT**
   and approve access to your plan in the browser.
2. Open a task and choose **Hand off**. Pick an action yourself or choose
   **Suggest a handoff** to send just the title to ChatGPT. You can also turn on
   **Suggest handoffs on new tasks** to check titles as you add them here.
   Suggestions use your plan and never start the proposed work on their own.
3. For a task like “Find hotels in Auckland”, answer questions about guests,
   dates and preferences. Edit the request, choose who should handle it, then
   send. Your note stays private unless you choose **Include task note**.
4. Open **Handoffs** to follow progress, answer questions or review the draft.
   Keep Openlist running during a request. Optional notifications can tell you
   when a reply arrives. Review the sources, append a note or choose which
   steps or tasks to add. One Undo reverses the addition.

Direct ChatGPT handoffs work on Mac, iPhone and iPad. On Mac you can also
choose a local Codex agent or [connect your dot](docs/CHATGPT.md#connect-a-dot-on-mac).
Handoff starts off. Suggestions and direct requests use your eligible ChatGPT
plan or credits. You can [manage usage in ChatGPT](https://chatgpt.com/settings/usage).
Research can send queries to search providers.
[Read what is shared](docs/PRIVACY.md#chatgpt-handoff-beta).

## AI clients through MCP

1. Open **Settings › Agents** and turn on **Enable MCP server**.
2. Copy the configuration for your client and add it to the client's MCP settings.
3. Keep Openlist open while the client uses it.

Clients can read your lists and the events in calendars you've connected. They can't
change anything until you turn on **Allow changes**. The server accepts connections
from your Mac alone and requires a private token, which is in the configuration you
copy, so keep that file private. Your client may send what it reads to its own model
provider.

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
