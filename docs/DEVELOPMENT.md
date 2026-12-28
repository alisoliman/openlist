# Development

How to build Openlist, where things live, and how to check a change.
[CONTRIBUTING.md](../CONTRIBUTING.md) covers how to propose one.

- [Build](#build)
- [Where things live](#where-things-live)
- [Checks](#checks)
- [iPhone and iPad](#iphone-and-ipad)
- [Saved data](#saved-data)
- [iCloud sync](#icloud-sync)
- [MCP server](#mcp-server)
- [Handing tasks to agents](#handing-tasks-to-agents)
- [Review sessions](#review-sessions)
- [App icon](#app-icon)
- [Forks](#forks)

## Build

You need macOS 27 and Xcode 27.

```sh
./Tools/build-dev.sh --open
```

This builds and opens **Openlist Dev** without an Apple account. It has its own
bundle identifier (`solimanali.openlist.dev`), icon badge, data and settings, so it
runs beside an installed Openlist and never touches its library. Its data is in the
app's sandbox under `Library/Application Support/Openlist Dev`.

In Xcode, open `openlist.xcodeproj` and use the **Openlist Dev** scheme. The
`openlist` scheme also runs and tests the Dev build; it profiles and archives
Release.

What differs in Dev:

| | Openlist | Openlist Dev |
| --- | --- | --- |
| iCloud sync | On when signed | Off |
| **⌃Space** quick capture | On | Off until you turn it on in Settings |
| MCP port and client name | 45873, `openlist` | 45874, `openlist-dev` |
| Links | `openlist://` | `openlist-dev://` |

Without a signing team, the app can't share data with its widgets, because App
Groups need one. To work on widgets with real data, use [your own identifiers](#forks)
and run `./Tools/build-dev.sh --signed --open`.

`./Tools/build-release.sh 0.1.0 1` makes an unsigned Release build, which checks that
it compiles and that its metadata is right.

## Where things live

| Folder | What it holds |
| --- | --- |
| `openlist/Model` | The SwiftData models and plain value types |
| `openlist/Services` | The `Store` (every change to the library goes through it), planning, capture, voice, backups, MCP tools |
| `openlist/ChatGPT` | Optional [ChatGPT handoff](CHATGPT.md), shared by the Mac and iOS apps |
| `openlist/Next` | The Mac interface. `Workbench` holds its state and actions |
| `openlist/Editor` | The document editor for lists and notes |
| `openlist/Planning` | Upcoming, shared by all platforms |
| `openlist/Handoffs` | Handing tasks to coding agents ([how it works](#handing-tasks-to-agents)) |
| `openlist/Views` | Menus, Quick capture's panel and older Mac views |
| `OpenlistiOS` | The iPhone and iPad app |
| `OpenlistWidget`, `OpenlistiOSWidget` | Widgets, the Live Activity and controls |
| `OpenlistiOSShare` | The Share sheet extension |
| `Shared` | Code every target uses |
| `SharediOS` | Code the iPhone app, its widgets and its Share extension use |
| `MCPTransport`, `OpenlistMCPHelper` | The local MCP server and the command-line helper clients start |
| `Tools` | Builds, checks and generators |
| `docs/design/artboards` | The design for each screen, cited in comments by name |

Logic both apps need lives in files without interface code, so the Mac and iPhone
agree on what Today holds, how a title is read and how a row is worded.

## Checks

```sh
./Tools/check.sh                          # every Mac suite
./Tools/check.sh capture shared-logic     # the suites you name
OPENLIST_CHECK_JOBS=2 ./Tools/check.sh    # two at a time
```

Each suite is a script, `Tools/run-<name>-checks.sh`, that compiles the real sources
with a small program and exits on the first failure. They use temporary stores and
never open your library. Some guard rules rather than behaviour: `type-scale` rejects
literal font sizes on the Mac, and `ios-core` type-checks the iPhone app without a
simulator.

A few need more than the default setup:

| Script | Needs |
| --- | --- |
| `run-voice-audio-checks.sh` | The speech model and Apple Intelligence. Plays recordings through both |
| `run-cloud-sync-checks.sh` | A development-signed build and an iCloud account ([below](#icloud-sync)) |
| `run-handoff-live-checks.sh` | Claude Code, Codex or T3 Code, signed in. Hands each small tasks and uses a little of your plan |
| `make-rich-text-fixtures.sh` | The iOS simulator. Rewrites the fixtures `rich-text-parity` reads |

CI runs only what a change needs, as `Tools/ci-scope.py` decides from the files it
touches. To see its choice, run
`python3 Tools/ci-scope.py --files openlist/Services/DateParser.swift`. After a merge,
CI reuses passing jobs from the pull request when the merged files are identical. Run
the CI workflow by hand with no inputs to run everything.

Release scripts are tested against macOS's `/bin/bash` 3.2. Don't rely on `set -e` to
catch a mismatch inside `[[ … ]]`; fail explicitly.

## iPhone and iPad

Open the **Openlist iOS Dev** scheme and run it on an iOS 27 simulator. Like Openlist Dev
on the Mac, it keeps its own data and never uses iCloud. If you have no simulator,
install one with `xcodebuild -downloadPlatform iOS`.

The **OpenlistiOS** scheme is for the tests and for signed builds with iCloud.

```sh
./Tools/run-ios-core-checks.sh              # type-check both targets, no simulator
./Tools/run-ios-checks.sh                   # build, unit and UI tests on an iPhone
OPENLIST_IOS_PART=ipad ./Tools/run-ios-checks.sh
OPENLIST_IOS_TEST=IPadShellUITests/testDraggingARowOntoTodayAndACalendarDay ./Tools/run-ios-checks.sh
```

`run-ios-checks.sh` makes a simulator, deletes it afterwards and leaves its logs and
`Tests.xcresult` in `build/ios`. Set `OPENLIST_IOS_DEVICE_TYPE` to pick another model.

**Sharing code with the Mac.** The iPhone app compiles the Mac's models, store and
services. `Tools/iOS/shared-sources.txt` lists them. To share another file, add a line
and run `python3 Tools/add-ios-targets.py`; don't tick target membership in Xcode.
Keep platform differences behind `#if os(macOS)`. Mac interface files stay out of the
list, and every file in `openlist/Model` must be in it, because both apps need the same
iCloud schema.

**How it's organised.** `App/` has the entry point, navigation and `PhoneActions`,
which every screen uses to change tasks. `Design/` has the components, and
`Features/` one folder per screen. Read the time from `env.clock`, never `.now`, so
tests can pin it.

**Running on your own device** needs a signing team and your own identifiers. See
[Forks](#forks). iCloud shares data only between apps signed by the same team, so your
build syncs with your other builds, not with the Mac download or the App Store app.

## Saved data

- Every new field on a model is optional or has a default, so older libraries open and
  iCloud keeps working.
- A new field also belongs in library backups. `run-library-backup-checks.sh` fails if
  one is missing.
- Any change to a model changes the iCloud schema, which has to reach production before
  a release. See [the schema gate](RELEASING.md#icloud-schema).
- Suites with "Legacy" or "Pre" files, such as `PreTrashBlock.swift`, hold older
  versions of the models. They write a real older library and check that today's app
  opens it. Leave them as they are.

| If you change | Run |
| --- | --- |
| Deleting and restoring | `trash`, `bulk-action` |
| Lists inside lists | `nested-list` |
| Covers and attachments | `list-cover`, `export-integration` |
| Copying and templates | `duplication`, `reusable-copy`, `fragment` |
| Rich text | `rich-text-parity`, `editor` |

## iCloud sync

Unsigned builds, Dev builds and review sessions never use iCloud. To work on sync you
need a Debug build signed by a team that owns the container, with the iCloud and Push
Notifications capabilities.

```sh
./Tools/run-sync-checks.sh             # migration and merging, offline
./Tools/run-sync-conflict-checks.sh    # two devices changing the same task, offline
./Tools/run-cloud-sync-checks.sh /path/to/Debug/Openlist.app --account-only
```

The last one talks to iCloud's development environment and refuses production. Run it
with `--account-only`, then `--connection`, `--initialize-schema` and `--run`. It uses
invented data and temporary stores. If it can't confirm it cleaned up, it prints the
folder to pass to `--cleanup`.

**How conflicts work.** iCloud keeps the last write. When an import replaces an edit
this device hadn't sent yet, `SyncConflicts` finds it in the store's history, keeps the
replaced version on this device and offers both. It compares the title, day, deadline
and note.

The widgets never use iCloud. They read a snapshot the app writes to the App Group and
queue commands for the app to run.

## MCP server

The app links the `OpenlistMCP` package in this repository, built on the official Swift
SDK and SwiftNIO. Tools are defined in `openlist/Services/MCPTools.swift`.

```sh
./Tools/run-mcp-checks.sh
./Tools/run-mcp-helper-checks.sh
OPENLIST_DEV_CHECKS=1 ./Tools/run-mcp-checks.sh    # the Dev build's port and names
```

Keep the versions and revisions in `Package.resolved` and the Xcode workspace's copy the
same. After updating a dependency, refresh the bundled licences with
`./Tools/update-mcp-notices.sh .build/checkouts`.

## Handing tasks to agents

[The feature](HANDOFFS.md) is in beta, behind `AppSettings.handsOffTasks`. `HandoffCenter` holds
who has which task. It's a file on the Mac beside `AgentChanges.json`, not in the library, because
a record type can't be taken out of iCloud's schema again.

```text
Claude Code, Codex                      Openlist
  hooks  ─▶ openlist-mcp hook     ─┐
  tools ◀─▶ openlist-mcp handoff ◀─┴─▶ ~/.openlist/handoffs ◀─▶ HandoffCenter
T3 Code  ◀──── its MCP server on 127.0.0.1 ─────────────────▶ T3Client
```

- **The folder** holds the one task a handoff is about and a file for each signal, so agents can
  report while Openlist is closed. `HandoffWire.swift` defines both and is compiled into
  `openlist-mcp` too. The sandbox has an exception for this folder alone. Openlist Dev uses
  `~/.openlist-dev`, and a review session a folder of its own inside it. None of this needs a
  signing team.
- **The plugins** are written by `HandoffPlugins` with this app's own path in them, and hold no code.
- **The states** are a pure function, `Handoff.apply`.
- **Nothing starts at once.** `HandoffCenter.mayGo` is asked again after every wait, so a task that
  was finished, thrown away, taken back or changed by someone else meanwhile never reaches an agent.
- **While it's off,** nothing about it is read or written, on disk or in the Keychain.

```sh
./Tools/run-handoff-checks.sh                               # rules, then end to end with stand-ins
OPENLIST_HANDOFF_SHOTS=build/handoff ./Tools/run-handoff-checks.sh    # with a picture of each step
OPENLIST_HANDOFF_SANDBOX=1 ./Tools/run-handoff-checks.sh    # in Openlist Dev's own sandbox, as CI does
./Tools/run-handoff-live-checks.sh claude codex             # the real agents, on your own plans
./Tools/run-handoff-live-checks.sh t3                       # through the real T3 Code, which you approve
```

The first three drive the app's own window with real keys, the real `openlist-mcp`, events recorded
from Claude Code and Codex, and a server that answers as T3 Code does. They start no agent.

## Review sessions

A review session opens the app on an invented library, with iCloud, notifications and
global shortcuts off. UI tests and screenshots use them. Debug and Dev builds start one
when `OpenlistReviewSession` holds an identifier, made of letters, numbers and hyphens:

- **iPhone and iPad:** set it in the launch environment, as the UI tests do.
- **Mac:** it has to be in the app's Info.plist. A launch variable is ignored, and the
  app would open your own Dev library. `Tools/capture-screens.sh` makes a disposable copy
  of Openlist Dev with the key added and signs it again, so start from that.

Both apps' samples describe the same person and moment, so change them together:
`openlist/Services/SampleData.swift` and `OpenlistiOS/Fixtures/PhoneFixture.swift`.

### Take screenshots

```sh
Tools/capture-screens.sh build/shots           # iPhone, iPad and Mac
Tools/capture-screens.sh build/shots mac
OPENLIST_CAPTURE_SCREENS="today calendar" Tools/capture-screens.sh build/shots mac
```

It photographs each screen in light and dark, plus larger text and Increase Contrast
on iPhone, and writes `index.json` naming each file. The Mac needs Screen Recording
permission for your terminal.

### Launch variables

Both platforms:

| Variable | Effect |
| --- | --- |
| `OpenlistFixtureNow` | Pins the clock. `2026-09-23T10:40:00` is the sample's moment |
| `OpenlistOpenRoute` | Opens a screen, such as `today`, `calendar`, `inbox`, `lists`, `list:<title>`, `task:<title>`, `settings` |
| `OpenlistReviewMeetings` | `NO` for no calendar connected. On the Mac, `week` fills the week. It's an Info.plist key on the Mac |
| `OpenlistReviewOffline=1` | Shows the Offline line |
| `OpenlistReviewSynced=1` | Mac only: shows the sidebar's Synced cloud, for screenshots |
| `OpenlistVoiceFixture` | Tasks to "hear", one a line, without a microphone. A last line starting `~` is still being said |
| `OpenlistVoiceRecording` | A recording to listen to instead of the microphone |
| `OpenlistReviewNotify` | Posts that task's reminder. With `deadline:` first, its deadline notice |

iPhone and iPad (pass them to `simctl launch` with the prefix `SIMCTL_CHILD_`):

| Variable | Effect |
| --- | --- |
| `OpenlistMorning=1` | Shows the morning card |
| `OpenlistBusyDay=1` | Adds nine meetings |
| `OpenlistStepSuggestions` | Suggested steps, split by `\|`, with `_` for a space |
| `OpenlistCaptureText` | Types into New task |
| `OpenlistShowTray`, `OpenlistTraysStay=1` | Shows a toast, and keeps toasts up |
| `OpenlistMicrophone=off` | Voice as if the microphone were denied |
| `OpenlistDocumentFixture=1`, `OpenlistInboxHierarchyFixture=1` | Adds list documents, or subtasks in the Inbox |
| `OpenlistRestoresPlace=1` | Returns to the last place, as Release does |
| `OpenlistLibraryFailure` | Shows the failure screen with this reason |
| `OpenlistComponentGallery=1` | Opens the component gallery |

Mac routes have more forms, such as `focus:<task>`, `voice:review` and
`new-task:<text>`. `AppEnvironment.swift` lists them all where it reads
`OpenlistOpenRoute`.

### Record motion on the Mac

`OpenlistReviewScript` plays steps into a review session without Accessibility access:

```
wait 5; key j; key d; key 3; key cmd+z
```

It can press keys, click, hover, type, drag rows, and drive capture, voice and the menu
bar. `openlist/Services/ReviewScript.swift` documents every step.

## App icon

`openlist/Openlist.icon` is an Icon Composer document: the Today ring, about two thirds
full. The Dev icon adds a blue wedge and a badge. Keep each layer a filled outline,
because the asset compiler fills stroked circles. To check a change, export it at 1024
and down to 16 with Icon Composer's `ictool`.

## Forks

The identifiers in this repository are public names, not credentials. To sign your own
build, replace the team, `Y5UE64R7TQ`, and the `solimanali` in every identifier with your
own. This finds them all:

```sh
git grep -n 'Y5UE64R7TQ\|solimanali'
```

Replace them everywhere at once. The App Groups, the iCloud container, the release scripts
and the checks have to agree with the Xcode project. In `release.yml`, `SIGNING_IDENTITY`
is the full name of a certificate, so replace all of it with yours.

Then register the new identifiers to your team. Device builds need App IDs for the app,
its widget and its Share extension. Only the app gets iCloud and push.
