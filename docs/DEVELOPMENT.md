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

Local builds share compiled code between checkouts through
`~/Library/Caches/openlist-build`, about 3 GB. `OPENLIST_BUILD_CACHE=off` turns that
off; delete the folder only while nothing is building. To see source lines in LLDB, run
`settings set target.source-map /^openlist <your checkout>`.

`./Tools/build-release.sh 0.1.0 1` makes an unsigned Release build, which checks that
it compiles and that its metadata is right. CI makes the same build without the
optimiser; release tags use it.

Builds leave a gigabyte or more in each checkout. `python3 Tools/clean-builds.py` shows
how much, here and in the other worktrees. With `--delete` it removes `.build` and the
scripts' `DerivedData` folders from this checkout, and keeps everything else in `build/`.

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
./Tools/check-changed.sh                  # the suites your change needs
./Tools/check.sh                          # every Mac suite
./Tools/check.sh capture shared-logic     # the suites you name
OPENLIST_CHECK_JOBS=2 ./Tools/check.sh    # two at a time
./Tools/check.sh --build 0.1.0 1          # include the unsigned Mac build and verification
```

Each suite is a script, `Tools/run-<name>-checks.sh`, that compiles the real sources
with a small program and exits on the first failure. They use temporary stores and
never open your library. Some guard rules rather than behaviour: `type-scale` rejects
literal font sizes on the Mac, and `ios-core` type-checks the iPhone app without a
simulator.

Run related suites in one invocation to share compilation. The five Workbench
suites compile the app once, and the migration suites share a reader. Each suite
still runs in a separate process with its own fixtures. The shared test binaries are
private to that invocation. With `--build`, the unsigned build can run alongside
the smaller suites. Set `OPENLIST_CHECK_JOBS=1` to run them in sequence.

Most suites that check the store link one compiled copy of it (`Tools/CoreChecks`),
kept in the temporary folder for later runs and other checkouts. A file they all need
goes in `Tools/CoreChecks/build.sh`, and in the `reminder-store`, `mcp` and
`voice-audio` scripts, which compile their own copy.

A few need more than the default setup:

| Script | Needs |
| --- | --- |
| `run-voice-audio-checks.sh` | The speech model and Apple Intelligence. Plays recordings through both |
| `run-cloud-sync-checks.sh` | A development-signed build and an iCloud account ([below](#icloud-sync)) |
| `run-handoff-live-checks.sh` | Claude Code, Codex or T3 Code, signed in. Hands each small tasks and uses a little of your plan |
| `make-rich-text-fixtures.sh` | The iOS simulator. Rewrites the fixtures `rich-text-parity` reads |

CI runs only what a change needs, as `Tools/ci-scope.py` decides from the files it
touches. `check-changed.sh` runs the same suites for what you've changed since your
branch left `origin/main`, committed or not. With `--list` it only shows them. It never
runs the iOS tests or a release build, and says when your change needs them. To ask
about other files, run
`python3 Tools/ci-scope.py --files openlist/Services/DateParser.swift`. After a merge,
CI can reuse passing jobs from the pull request when the merged files are identical.
If matching checks are still running, the Linux job waits up to 15 minutes
before requesting Macs for any unfinished work.
Run the CI workflow by hand with no inputs to request all suites. A build alone
cannot count as a passing simulator run.

Release scripts are tested against macOS's `/bin/bash` 3.2. Don't rely on `set -e` to
catch a mismatch inside `[[ … ]]`; fail explicitly. The scripts CI relies on have tests
that need no Mac: `python3 -B -m unittest discover -s Tools/PipelineTests`.

### Good tests to keep

These checks caught mistakes in development or CI. If you combine tests, keep a
way to reproduce each failure.

| Check | What went wrong |
| --- | --- |
| `rich-text-parity` stored point sizes | Inline code saved on iPhone reopened at a different size on Mac. Keep the older iPhone archive for the read and edit checks on both platforms. |
| `mac-workflow` task history dates | Formatting ignored the supplied calendar. Keep US month order and the Pacific midnight boundary too. |
| `mcp` notices and `mcp-helper` package pins | A dependency update left notices or Xcode's lockfile stale. |
| `ios-core` SDK type checks | A shared change broke the iPad task column. |
| `ReviewFollowUpTests.fileAllDatesOnlyWhatItMoved` | File All offered Undo even when it skipped every task. |
| `CaptureTriageUITests.testFileAllThenCaptureInTheEmptyInbox` | The empty Inbox hid the Add button's accessibility identifier. |
| `IPadShellUITests.testSelectingPutsTheSelectBarInThePlusPlace` | The keyboard moved the selection bar when a menu opened. |
| `NavigationTests.numberedKeysKeepEachPlace` | Switching tabs by keyboard erased the saved stack. Check both returning to a place and deliberately selecting it again. |
| `IPadShellUITests.testListShortcutOpensTaskDetailAndKeepsCaptureInThatList` | A single simulated ⌘4 delivered two commands. The second lost the selected list, open task and capture destination. |
| The row drags in `IPadShellUITests` and `PadWorkspaceTests.droppingRowsMovesOrDatesThem` | A swipe could take a held row before the drag started. Verify list membership and the task’s date after dropping on Today or a calendar day. |
| `ListsTasksUITests.testUpcomingJumpsToDatesWithoutFiltering` | Jumping to a date made Tomorrow inaccessible. The compact bar also exposed two Jump buttons. Check there is exactly one and that it works. |
| Right swipes in `TaskSwipeUITests` and `InteractionUITests` | A recognised swipe sometimes failed to open the date sheet, including on an archived list. |

Related regression guards cover the release of a swipe on its original page
(`InteractionLogicTests`), separate date and deadline edits (`DateSheetPathsTests`
and `TaskDueMenuUITests`), and moving a Someday task to Today and undoing it
(`today`). Keep the saved-place cases in `NavigationTests` when tabs change.
Users still have drafts from older versions. `ShellUITests.testTabsCaptureAndSettings`
checks direct tab access, and `NavigationUITests.testThePlaceComesBackAfterTheSystemEndsTheApp`
restores an actual background scene.

## iPhone and iPad

Open the **Openlist iOS Dev** scheme and run it on an iOS 27 simulator. Like Openlist Dev
on the Mac, it keeps its own data and never uses iCloud. If you have no simulator,
install one with `xcodebuild -downloadPlatform iOS`.

The **OpenlistiOS** scheme is for the tests and for signed builds with iCloud.

```sh
./Tools/run-ios-core-checks.sh              # type-check both targets, no simulator
./Tools/run-ios-checks.sh                   # build, unit and UI tests on an iPhone
OPENLIST_IOS_PART=ipad ./Tools/run-ios-checks.sh
OPENLIST_IOS_TEST="unit TaskSwipeUITests ShellUITests/testTabsCaptureAndSettings" ./Tools/run-ios-checks.sh
```

`OPENLIST_IOS_TEST` runs only the tests you name, on the device they need: UI test
classes, `Class/testMethod`, and `unit` for the unit tests. When tests fail, in a full run
too, the script prints the command that repeats only those.

`run-ios-checks.sh` makes a simulator, deletes it afterwards and leaves its logs and
`Tests.xcresult` in `build/ios`. Set `OPENLIST_IOS_DEVICE_TYPE` to pick another model.
If the simulator fails to boot or loses its connection before any suite starts,
the script can try one fresh device using the same build. It saves startup results in
`Startup.xcresult` and leaves a caller's `OPENLIST_IOS_UDID` alone.
It does the same if no test starts within 15 minutes, or 20 on CI
(`OPENLIST_IOS_START_LIMIT` changes that, in seconds). A test that takes ten minutes
is stopped and fails the run, without a second try. Without a part, the unit tests run
first, into `Units.xcresult`, and the UI tests only if they pass.
To repeat tests on the same revision, run the script with `--build-for-testing`
once, then use `--test-without-building` with each `OPENLIST_IOS_PART`
(`1/3`, `2/3`, `3/3` or `ipad`). Rebuild after changing source or tests.
The script skips optional review pictures and their animation delays. It keeps
failure diagnostics and checks the pixels in widget tests. Run in Xcode for
review attachments or set `TEST_RUNNER_OPENLIST_SHOTS_DIR` to an export folder.

Scripts that use a simulator wait for each other, across checkouts too, and start only
with 5 GB of disk free and, on a Mac with less than 32 GB of memory, no other simulator
booted. A script of your own can join in with `source Tools/ios-simulator.sh` and
`take_simulator_turn || exit 1`.

CI checks the app and extensions before sharing one build across multiple test jobs.
When only one job needs to run and it uses only UI tests, CI builds with a temporary
scheme that omits the unit test bundle.
On the [affected runner image](https://github.com/actions/runner-images/issues/15553)
the default run stops after the iOS build and warns that the simulators didn't run.
To exercise them on iOS 27.2, select `try_simulators` in a manual CI run.
Use `ios_test` to diagnose one UI test by `Class/testMethod`. These focused
runs also use iOS 27.2. The normal simulator lane still targets iOS 27.0.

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

With iCloud enabled, continuous typing saves at least every two seconds while
the app is responsive. When you edit a title, the store compares the task
with its state at the first keystroke and applies the local changes to the
latest saved row. This keeps an incoming note, due date, completion or move
to Trash. Two edits to the same field can still conflict.

**When sync refreshes.** Core Data announces this app's own saves as remote changes too.
`OutsideWrites` reads in the history who wrote. If it wasn't the `Store`, what's on screen
reads again at once, as an edit saves the whole line, and reminders, the calendar and the
widgets half a second later. The `Store`'s own saves have already done all that.

The widgets never use iCloud. They read a snapshot the app writes to the App Group and
queue commands for the app to run.

## MCP server

The app links the `OpenlistMCP` package in this repository, built on the official Swift
SDK and SwiftNIO. Tools are defined in `openlist/Services/MCPTools.swift`.
The [task event catalog](MCP-EVENTS.md) uses the same authenticated listener.
`MCPTaskEvents` observes committed activity and schedules the nearest subscribed
deadline. `MCPEventStream` sends notifications on a single HTTP response.

```sh
./Tools/run-mcp-checks.sh
./Tools/run-mcp-helper-checks.sh
OPENLIST_DEV_CHECKS=1 ./Tools/run-mcp-checks.sh    # the Dev build's port and names
```

Keep the versions and revisions in `Package.resolved` and the Xcode workspace's copy
(`openlist.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`) the same.
Dependabot updates only the first, and CI stops until you copy the pins. After updating
a dependency, refresh the bundled licences with
`./Tools/update-mcp-notices.sh .build/checkouts`.

## Handing tasks to agents

The Mac shows a single queue for [ChatGPT and Dots](CHATGPT.md) and
[coding agents](HANDOFFS.md). `NextAgents.swift` builds rows from both
stores without copying tasks into a common database. A title check leaves
the task in place. A sent job leaves Today until the result or a question
comes back. `Store.connectHandoffs` checks eligibility at capture and before
sending. Linked lists with project suggestions skip automatic title checks.

`./Tools/check.sh chatgpt handoff` exercises these flows with local fixtures.
The handoff suite uses the same compiled app as the other Workbench suites
and has its own temporary library, helper and stand-in server.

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
OPENLIST_CAPTURE_SCREENS="03 20 21 22" OPENLIST_CAPTURE_MAC_MEETINGS=crowded \
  OPENLIST_CAPTURE_MAC_WIDTH=990 Tools/capture-screens.sh build/calendar mac
```

It photographs each screen in light and dark, plus larger text and Increase Contrast
on iPhone, and writes `index.json` naming each file. The Mac needs Screen Recording
permission for your terminal. The last example captures Calendar in Week, Day and
Agenda, then Today with its schedule open. Set the Mac window width in points
(default 1280). The meetings sample accepts `week`, `crowded`, `long` and `none`.

### Launch variables

Both platforms:

| Variable | Effect |
| --- | --- |
| `OpenlistFixtureNow` | Pins the clock. `2026-09-23T10:40:00` is the sample's moment |
| `OpenlistOpenRoute` | Opens a screen, such as `today`, `calendar`, `inbox`, `lists`, `list:<title>`, `task:<title>`, `settings`. On the Mac, also `calendar:agenda`, `calendar:day` and `today:schedule` |
| `OpenlistReviewMeetings` | `NO` for no calendar connected. `crowded` includes overlapping and busy-only events. On the Mac, `week` fills the week. Use the Info.plist key on the Mac |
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

The Mac's routes are listed in `AppEnvironment.swift`, where it reads
`OpenlistOpenRoute`.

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
