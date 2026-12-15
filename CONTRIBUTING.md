# Contributing to Openlist

Bug reports and focused pull requests are welcome. For substantial changes,
open an issue first to discuss the user journey and scope.

## Build and check

Use macOS 27 or later and Xcode 27. CI and release builds run on GitHub's
`xcode-27` Apple Silicon image and select its latest Xcode, verifying that it is version 27. This image
currently provides a preview toolchain; each run logs the actual Xcode, Swift,
and host architecture. The app's minimum macOS target is 27.0.
Clone the repository, then run:

```sh
./Tools/check.sh
./Tools/build-release.sh 0.1.0 1
```

This produces an unsigned Apple Silicon app in `build/release/DerivedData/Build/Products/Release/openlist.app`
without an Apple account. It verifies compilation and bundle metadata; use a
signed build to run the sandboxed app and widget reliably.

For local development, run:

```sh
./Tools/build-dev.sh --open
```

This builds **Openlist Dev.app**, with a blue **DEV** badge, bundle identifier
`solimanali.openlist.dev`, and a separate `openlist-dev` executable. Production
Openlist can stay installed and running. The script builds and ad-hoc signs
without Apple credentials, then verifies the app, widget, helper, icon,
entitlements, and storage isolation. The app is at
`build/dev/DerivedData/Build/Products/Dev/Openlist Dev.app`; later launches can use
`open "build/dev/DerivedData/Build/Products/Dev/Openlist Dev.app"`.

Xcode's **Openlist Dev** scheme uses the same `Dev` configuration. The existing
`openlist` scheme also uses `Dev` for Run, Test, and Analyze; its Profile and
Archive actions retain `Release`. Both development routes use separate
preferences and local data, and disable iCloud. They do not seed disposable
review fixtures or import production tasks. Ad-hoc Dev data lives in its private
sandbox under `Library/Application Support/Openlist Dev`, with `Store` and
`Openlist/Media` subdirectories. Its preferences suite is
`solimanali.openlist.dev`; its MCP Keychain identity is also separate. MCP stays
off initially; enabling it uses port **45874** and the client configuration key
`openlist-dev`, leaving production's **45873** / `openlist` entry separate.
Development's global quick-capture shortcut is off initially so opening Dev
does not take production's shortcut. You can enable it in Dev settings.
The separate global voice shortcut is opt-in in every build, initially
Control-Shift-Option-Space, and can be changed in Settings; so is Hold fn to
talk, which asks for Input Monitoring only when turned on. Review fixtures never
register either real global shortcut or the fn monitor, even if their saved
settings enable them.
`OPENLIST_DEV_CHECKS=1 ./Tools/run-mcp-checks.sh` verifies the development MCP
defaults and exported client names through the actual local listener and helper.

To exercise the development widget with shared data, choose your signing team
in Xcode or use `./Tools/build-dev.sh --signed --open`. These signed builds use
the distinct `Y5UE64R7TQ.solimanali.openlist.dev` App Group. Credential-free
ad-hoc builds omit App Group entitlements and keep widget data private to its
own process; they cannot share the app's task snapshot. Neither route touches
the production App Group. The signed group and private sandbox are separate
development stores; changing signing modes does not migrate data between them.

The explicit `Debug` configuration remains available for provisioned iCloud
integration work described below. It retains the production identity, so use
isolated review fixtures for that work. Forks should use their own bundle IDs,
signing team, and matching App Groups in `Shared/AppGroup.swift` and the
production/development entitlements. Committed identifiers are public app
identities, not credentials.

### Developing iCloud sync

The main app needs the iCloud/CloudKit and Push Notifications capabilities, an
associated `iCloud.solimanali.openlist` container, and an authorized development
provisioning profile. Xcode can update development provisioning when the signed-in
developer has permission (`xcodebuild -allowProvisioningUpdates`). Forks must
also change the container identifier in `Config/openlist.entitlements` and
`openlist/Services/ICloudConfiguration.swift`. Do not add CloudKit to the
widget; it reads the snapshot and only appends to the App Group command queue.

Debug signatures select CloudKit `Development` and APNs `development`; Release
signatures select `Production` and `production`. Native macOS uses the
`com.apple.developer.aps-environment` entitlement, not iOS's `aps-environment`
or `UIBackgroundModes`. Unsigned builds and `OpenlistReviewSession` fixtures
always disable CloudKit, even on a Mac signed in to iCloud.

Run `./Tools/run-sync-checks.sh` for offline migration and synchronization
regressions, and `./Tools/run-sync-conflict-checks.sh` for sync conflicts
(`openlist/Services/SyncConflicts.swift`): two simulated devices' stores, with
CloudKit's import played by a context authored as
`NSCloudKitMirroringDelegate.import`. SwiftData's CloudKit sync keeps the
last write; an import that writes over an edit this device hasn't exported yet
is found in the store's persistent history, and the overwritten version kept
on this device for the "Changed on two devices" sheet. It compares the title,
day, deadline and note (not the flag, labels or repeat). History keeps no old
values and records no exports, so each save that's written notes what it wrote
(a failed save notes nothing), export events say when it has gone up, and
history is read at once on each import or remote change, and again before an
export clears anything. An expired token reads on from now; the log is keyed
by the store's identity, so a restored library starts afresh; `Block.lastEditDevice` and `lastEditAt` (optional,
synced, a schema change under the gate below) say which device wrote the
version that came in. A real two-device check stays manual (step 3 of the gate). For real service verification, use
`Tools/run-cloud-sync-checks.sh /path/to/Debug/openlist.app --account-only`,
then `--connection`, `--initialize-schema` and `--run`. These commands require a matching
development signing identity in the Keychain, use only synthetic data and
temporary stores, and refuse Production. If a live check cannot confirm cloud
cleanup, it reports the synthetic IDs and retains its isolated databases for
diagnosis. Once connectivity returns, `--cleanup /path/to/OpenlistCloudCheck-UUID`
removes only that fixture and verifies its cloud deletion; do not reset the
user's cloud database.

Before publishing, initialize the complete development schema, deploy it to
Production in CloudKit Console, and configure the Developer ID provisioning
profile described in [release maintenance](#releases). Compiling or
notarizing an app does not establish that its container or schema is usable.

Run `./Tools/check.sh` before submitting. Add regression checks when changing
logic, persistence, exports or editing behaviour. For voice capture, also run
`./Tools/run-voice-audio-checks.sh`, which plays recordings through the real
speech model and Apple Intelligence (see [voice capture](docs/VOICE_CAPTURE.md)). For UI changes, exercise the
actual native app and explain what you verified. Keep new colours, type and
controls to [the design review](docs/APPLE_DESIGN_REVIEW.md#keeping-it-this-way)'s rules:
an Increase Contrast value for every colour, nothing below the platform's minimum
text and target sizes, nothing said by colour alone, and motion that Reduce motion
can turn off. See `Tools/screenshot.sh` for
window-scoped capture. Keep fixtures separate from your personal lists.

For a design review, `Tools/capture-screens.sh <out-dir> [ios|mac|all]` takes
every screen of the iPhone (light, dark, AX3 text, dark with Increase
Contrast), iPad (landscape, portrait) and Mac (light, dark) apps in one run,
on fixtures, and writes `<out-dir>/<variant>/NN-screen.png` with an
`index.json` naming each file and any screen it couldn't reach, with why. iOS
runs `OpenlistiOSUITests/CaptureGalleryUITests` (skipped unless
`OPENLIST_CAPTURE=1`) on throwaway simulators; the Mac opens each screen of a
disposable review copy of Openlist Dev with its `OpenlistOpenRoute` launch
variable (Debug and Dev review sessions only: `today`, `inbox`, `work`, `calendar`,
`tasks`, `lists`, `activity`, `trash`, `settings` (the Settings window), `list:<title>`,
`task:<title>`, `card:<title>` (its list with the task open into its card),
`nested:<title>` (that list with a child list and an archived one made in it),
`details` (MacTask's list with its task's details card open;
`details:closed` with the card closed), `search:<query>`, `actions`,
`new-task:[<row title>|]<typed>` for Today's new-task row under that row (at
the top with none) with the words typed into it, "↵" or "⇧↵" at the end
adding, `quick-add[:<typed>]`,
`today-schedule`, `all-done[:last|hide-done|flagged]` for Today with every task on it done (or
all but the last, to tick, or with Show Done Today off or only the flagged), `empty-list[:<name>]` for a list just made with
nothing in it, `date:<task title>[|<typed>]` for the date panel open on a
row, `move:<task title>|<typed>` for a move and its toast, `calendar-free` for
the Calendar with no work under way, `focus:<task title>[|<m:ss>]` for Focus with its work recorded to 31:18
(6:18 into round two) or to `<m:ss>`,
`agent-review` for an agent's changes on Today, `conflict` for Today offering
"Changed on two devices" (MacStates), `menubar[:focus]` for the
menu bar's Today panel open under its item ([MacMenuBar](docs/MENU_BAR.md);
`:focus` with Focus on Draft Q3 OKRs shrunk there, its time left beside the
ring), `voice[:fn|shortcut|window|review|added|denied|settings]`
for the voice card and pill (MacVoice: listening on the artboard's tasks as held
fn, the voice shortcut or ⌥⌘R over the window, waiting for ↵, the toast, a
denied microphone, or Settings with Hold fn to talk on, whose
`OpenlistFnHoldStatus=denied` shows Input Monitoring denied; `OpenlistVoiceFixture` says other tasks, a last line starting
`~` is still being said, and `OpenlistVoiceFixturePace` says them a word at a
time; `denied` is "Openlist can't hear you"), `steps:<task title>` and
`new-list:<name>` for suggested steps, `meeting[:inbox]` for a meeting's notes
or the Inbox card, and `meeting-recording`, `meeting-summarising` or `meeting-denied` (the
microphone off) for the recording indicator; `OpenlistReviewMeetings` = `week` in the copy's
Info.plist gives the Calendar a week of meetings and striped busy time, and
`NO` no calendar, for "See your events next to your tasks"; the launch
variable `OpenlistReviewOffline=1` shows the Offline line under the lists, and
`OpenlistReviewBrowserPage=Safari|<title>|<URL>` is the page ⌥ attaches to
Quick capture, with no browser or Automation prompt),
so it needs Screen Recording but no keystrokes or Accessibility. To record
motion, `OpenlistReviewScript` plays steps into the same review copy, such as
`wait 5; key j; key d; key right; key 3; key cmd+z`, `click 89,181`,
`move x,y`, `hold x,y` (a click held a third of a second), `type <words>` (a
key at a time), `quick <words>` (Quick capture's panel, typed into),
`hover <task title>`, `toggle <task title>`, `open <task title>` and `close` for its
details card, `detach <task title>` for its task window, `window <task title>`
(`window main` back) to send what follows to that window, `undo` and `redo`
as Edit ▸ Undo sends them, `undo-state` for each window's Undo and Redo
written to `openlist-undo-state.txt` in the app's temporary folder,
`closewindow`, `key space`, `zoom <hour height>`
for the Calendar, `drop <task title>|<weekday, 0 Monday>|<HH:mm>` to hold a task
over the Calendar (`drop off` ends it), `voice stop|add|esc|undo|window`, `voice hover <row>`
and `voice drop <row>` for the voice card, `pane <name>` for a Settings pane,
`voice type` for Openlist can't hear you's Type instead, `offline on|off`
for the Offline line coming and going,
`new [<row title>|]<typed>` for the page's new-task row typed into, `row
<typed>` for more typed into it, `paste <line>/<line>` for lines pasted into
it, `pastetext <line>/<line>` for lines pasted into the field being
written as Edit ▸ Paste does, `newtask date|deadline|say` for the open
row's date panel or its Say it instead, `pick`, `select` and `extend <task
title>` for a click, ⌘-click or ⇧-click on its row, `lift x,y|<list
title>` or `lift x,y|day:<n>` to hold the selected rows up as a drag lifts
them, over a sidebar list or the Calendar day n days from today (`lift off`
lets go), `land` to drop them there, `bardate` for the select bar's
Date panel, `donefold` to open or close Today's Done today fold,
`rows-state` for the rows the page publishes, the selection and the focus
written to `openlist-rows-state.txt` in the app's temporary folder, or
`menubar open|close|add|field|esc`, `menubar type <words>` and `menubar
state <label>` for the menu bar's panel, its New task given the keyboard,
typed into and added, Esc pressed in it, and whether it's open noted in
`menubar-state.txt` in the app's temporary folder
(`openlist/Services/ReviewScript.swift`). Status items' windows can't be
captured, so `OpenlistReviewMenuBarFrames=1` has a review session write the
menu bar item as drawn, each time it's drawn, into `menubar-item/` in the
app's temporary folder. Both apps
open on the same library and moment: the Mac's review sample
(`openlist/Services/SampleData.swift`) is the iPhone fixture's
(`OpenlistiOS/Fixtures/PhoneFixture.swift`), so change them together, and
`OpenlistFixtureNow=2026-09-23T10:40:00` pins either app's review session to
that Wednesday morning (on the Mac, through `ReviewClock`).

Describe the problem, resulting behaviour and validation in each PR. Keep changes
focused and avoid unrelated formatting. Contributions are licensed under the
repository's MIT license. Be respectful and constructive in discussions.

The app links the local `OpenlistMCP` Swift package; Xcode and the check scripts
resolve its pinned dependencies automatically. Keep `Package.resolved` and the
Xcode workspace's package resolution consistent. For MCP changes, run
`./Tools/run-mcp-checks.sh` and `./Tools/run-mcp-helper-checks.sh`.
After dependency updates, refresh bundled license notices using
`./Tools/update-mcp-notices.sh .build/checkouts`. See the
[README](README.md#ai-clients-through-mcp) for MCP setup and privacy details.
`OPENLIST_SWIFT_BUILD_SYSTEM=native ./Tools/run-mcp-checks.sh` also exercises
the classic SwiftPM backend used by older supported toolchains. To check the
actual release launcher, set `OPENLIST_MCP_HELPER` to its absolute bundle path
when running that script.

Release-verifier regressions run through the script's own shebang, macOS's
`/bin/bash`, and any distinct Bash installed on `PATH`. Keep release gates
explicitly fail-closed: do not rely on `set -e` to reject metadata mismatches,
especially when a `[[ ... ]]` condition contains command substitution.

### iPhone and iPad

The iOS 27 app `OpenlistiOS`, its widget extension `OpenlistiOSWidget`, its
share extension `OpenlistiOSShare` and their test bundles (`OpenlistiOSTests`,
Swift Testing, hosted by the app; `OpenlistiOSUITests`, XCUITest) share the Mac
project. `python3 Tools/add-ios-targets.py` adds any of these targets a project
is missing. The app syncs with the Mac through the same CloudKit container.
It runs in portrait on iPhone. On iPad, one resizable Openlist window supports
all four orientations and owns its navigation and undo history.

```sh
./Tools/run-ios-core-checks.sh   # part of check.sh: type-checks both iOS targets, no simulator
./Tools/run-ios-checks.sh        # unsigned build, unit and UI tests on a throwaway simulator
```

`run-ios-checks.sh` needs the iOS 27 simulator runtime
(`xcodebuild -downloadPlatform iOS`). It creates an iPhone 18 Pro simulator
by default. Set `OPENLIST_IOS_PART=ipad` to exercise the iPad shell on an
11-inch iPad Pro, or set `OPENLIST_IOS_DEVICE_TYPE` to pick another model.
The script deletes its simulator afterwards, verifies the built bundles and
leaves its logs and `Tests.xcresult` in `build/ios`. CI runs three iPhone
partitions (`OPENLIST_IOS_PART=1/3` to `3/3`) and one iPad partition.
It builds with `CODE_SIGNING_ALLOWED=NO` and an empty
`ICLOUD_CONTAINER_ENVIRONMENT`, so the app runs local-only.

CI runs only what a change needs, as `Tools/ci-scope.py` decides from the files
it touches (`python3 Tools/ci-scope.py --files <path>...` shows its choice).
Documentation needs nothing. A Mac change skips the `ios` jobs, and the
release build too when only check suites changed. An iOS change runs only the
check suites that compile iOS files, and a test change only the `ios` part that
runs it. `check` runs only the suites whose scripts name a changed file (all of
them when no suite names it). `./Tools/check.sh <suite>...` runs named suites
locally. A manual run of the CI workflow with no inputs runs everything.

On a merge, CI looks up the most recent run for the same repository's PR head.
The run name records the synthetic merge commit that Actions checked out. CI
checks that commit's tree and both parents against the merged source, previous
main and PR head. For up to 24 hours it can reuse completed, successful jobs
from that run. If only iPad failed, only iPad needs to run again. Missing
evidence, a changed tree, a different base or an API error falls back to the
normal file selection. The scope log links to the run used as evidence.

For a failed UI test, copy the `ios_test` selector from the log into **CI →
Run workflow** on the branch under investigation. You can also run it locally.

```sh
OPENLIST_IOS_TEST=IPadShellUITests/testDraggingARowOntoTodayAndACalendarDay ./Tools/run-ios-checks.sh
```

This builds the test bundles, picks the matching simulator family and checks
that exactly the requested method ran. Diagnostics never count as a passing
partition. After a fix, use the normal PR run to verify the affected partition.
Avoid rerunning an entire workflow to investigate a single case.

The iOS app compiles the same Model, Store and service sources as
the Mac, listed in `Tools/iOS/shared-sources.txt`; its own replacements for
Mac-only pieces live in `OpenlistiOS/Platform/`. To share another file, add a
line there and run `python3 Tools/add-ios-targets.py`, which writes the list
into the project's exception sets; don't tick target membership in Xcode's File
inspector. `run-ios-core-checks.sh` fails while the project and the list
disagree, when a Mac UI file from `openlist/Next`, `Views` or `Editor` joins
iOS (only the Foundation-only models it names may, such as `TodaySchedule` and
`CalendarOverlapLayout`, which both platforms' Today and calendar draw), or
when a `Model` file is missing (both apps must build the same CloudKit
schema), then type-checks what the project compiles in Debug, Dev and Release.
Keep platform differences in shared files behind `#if os(macOS)` in place, and
never add iOS-only files to `openlist/` or `Shared/`: code the iOS app and
widget share goes in `SharediOS/`, which also holds the privacy manifest both
bundles carry. Logic both apps' screens need (Today's set, the Inbox queue, the
task query language, capture, list page rows, the phone's compact wording)
lives in UI-free shared files the Mac views call, not in the views;
`./Tools/run-shared-logic-checks.sh` covers it. Both devices read and write
`Block.richData`: after changing `RichTextCodec` or either platform's
`NXEditor`, run `./Tools/make-rich-text-fixtures.sh` (it needs the iOS 27
simulator runtime) and commit the regenerated
`Tools/RichTextParityChecks/Fixtures`, which
`./Tools/run-rich-text-parity-checks.sh` decodes on the Mac.

The **OpenlistiOS** scheme runs, tests and analyzes `Debug` and profiles and
archives `Release`. Its test action launches the host app in the review session
`HostedTests`, and every UI test starts the app with its own
`OpenlistReviewSession` launch variable (Debug builds only), so tests get an
isolated store, media and defaults, with iCloud and system notifications off.
**Openlist iOS Dev** uses `Dev` throughout: `solimanali.openlist.ios.dev`
("Openlist Dev"), the `group.solimanali.openlist.dev` App Group, the
`openlist-dev` URL scheme and no iCloud.

| | App | Widget | Share extension |
|---|---|---|---|
| Debug, Release | `solimanali.openlist.ios` | `solimanali.openlist.ios.widget` | `solimanali.openlist.ios.share` |
| Dev | `solimanali.openlist.ios.dev` | `solimanali.openlist.ios.dev.widget` | `solimanali.openlist.ios.dev.share` |

A review session's first launch seeds the library the iPhone mockups show
(`OpenlistiOS/Fixtures/PhoneFixture.swift`), never outside one. First launch
(`PhoneWelcome`) shows once on a library with nothing in it but the Inbox, so
never on the fixture unless `OpenlistOpenRoute` is `welcome`. Debug builds
also read these launch variables in a review session, for UI tests and
screenshots (`xcrun simctl launch` passes them as `SIMCTL_CHILD_<name>`):

| Variable | Effect |
|---|---|
| `OpenlistFixtureNow` | Pins the app's clock (`AppClock`) to an ISO 8601 moment; `2026-09-23T10:40:00` is the mockups' |
| `OpenlistOpenRoute` | Opens a screen at launch: `today`, `calendar`, `timeline` (the Calendar's hours), `inbox`, `lists`, `settings`, `trash`, `capture`, `voice` (Capture, listening), `working`, `triage`, `triage:undated` (its No date pass), `welcome` (First launch, over the fixture), `all-done[:last]` (Today with its tasks done, or all but the last), `activity`, `find:#travel`, `list:<title>`, `task:<title>`, `conflict` (Today offering "Changed on two devices") |
| `OpenlistReviewOffline` | `1` shows the Offline line under the lists, as when sync can't reach the network |
| `OpenlistMicrophone` | `off` stands in for a microphone turned down: Voice shows "Openlist can't hear you" |
| `OpenlistShowTray` | Shows its text in the tray, with Undo |
| `OpenlistTraysStay=1` | Keeps the tray's messages up until they're dismissed, for screenshots |
| `OpenlistMorning=1` | Lets the morning card (`PhoneMorning`) greet a review session, which it otherwise never does (also `-OpenlistMorning 1`) |
| `OpenlistBusyDay=1` | Adds nine more meetings, 08:00 to 18:30, for Today's folded events |
| `OpenlistStepSuggestions` | Suggested steps, `\|`-separated (`_` for a space), standing in for Apple Intelligence (also a launch argument) |
| `OpenlistDocumentFixture=1`, `OpenlistInboxHierarchyFixture=1` | Add to a first launch's fixture two list documents with headings, notes and subtasks, or subtasks under an Inbox capture |
| `OpenlistReviewMeetings` | The review calendar: `NO` leaves no calendar connected, `none` gives a connected calendar with nothing on it; otherwise the fixture's meetings |
| `OpenlistCaptureText` | Types its text into the Capture sheet |
| `OpenlistVoiceRecording` | A recording's path, which voice capture listens to in place of the microphone (the Mac's Dev and Debug builds too) |
| `OpenlistVoiceFixture` | Offline voice UX fixture: shows Listening until Done/Return, then reads each newline-separated task without a microphone, permission prompt or model; a last line starting `~` is still being said (Debug/Dev review sessions only) |
| `OpenlistComponentGallery=1` | Opens the design components' gallery (`OpenlistGalleryPage` 0–4 shows one part); Settings links to it too |
| `OpenlistLibraryFailure` | Opens no library and shows the failure screen with its text as the reason, as a library that can't be read does |
| `OpenlistReviewNotify` | Posts that task's reminder, or with `deadline:` before the title its deadline's morning notice, a few seconds after launch, as the app words it, asking for notification permission first (also read from the app's Info.plist for a simulator copy); the only notification a review session posts. `NotificationCaptureUITests` holds it to show its buttons (with `OPENLIST_CAPTURE=1`) |
| `OpenlistRestoresPlace=1` | Puts back the place the scene saved, as release builds do after the system ends the app in the background (review sessions otherwise start where their launch variables say) |

The app's code is in `OpenlistiOS/`: `App/` (entry, `PhoneEnvironment`,
navigation, the actions coordinator and tray), `Design/` (the `OL` components;
the colour tokens are in `SharediOS/OLTokens.swift` for the widget too),
`Features/<Feature>/`, `Platform/` and `Fixtures/`. Screens act on tasks through
`PhoneActions`, which keeps the Mac's completion dwell and Undo, and read the
time from `env.clock`, never `.now`.

Screens read the library from `\.phoneLibrary`, the Mac's `NextLibrary` built
once a render from the root's queries (`App/PhoneLibrary.swift`), and word rows
through `PhoneTaskRow`. What's worked on now (Today's Up next, Working, the
timeline's working block and the Live Activity) is `PhoneWork`, read from the
calendar coordinator. The rest of the day's schedule, what's on now and next,
meetings included, comes from the Mac's `TodaySchedule` through
`Features/Today/PhoneSchedule.swift`, which Today's Up next and the
Timeline both read. The widget extension draws Today, Inbox and Up next from
the published snapshot with the Mac widgets' model, and the work Live Activity
from `SharediOS/WorkActivity.swift`, which the app starts, updates and ends
(`App/PhoneLiveActivity.swift`); its buttons are the widgets' intents, run in
the app. A review session's calendar is a fixture holding the mockups' Design
sync meeting and a morning standup, and its Live Activity counts on the
system clock. Review sessions
keep the widget snapshot out of the App Group, so placed widgets there show
their placeholder and the gallery its sample.

iOS App Groups carry the `group.` prefix, so the iPhone uses
`group.solimanali.openlist` where the Mac keeps its team-prefixed group; the two
never share files, only the CloudKit container `iCloud.solimanali.openlist`.
iOS Debug syncs with Mac Debug in the CloudKit Development environment, iOS
Release (TestFlight) with the notarized Mac Release in Production, and neither
Dev build syncs. Model changes therefore pass the
[production schema gate](#required-production-schema-gate) before either
platform ships. `ICLOUD_CONTAINER_ENVIRONMENT` fills both the iCloud
environment entitlement and the Info.plist key `OpenlistICloudEnvironment`,
which the app reads before it opens CloudKit, because iOS offers no API to read
the process's entitlements and an unentitled `CKContainer` crashes. Keep the
two driven by that one variable.

Signing is automatic with team `Y5UE64R7TQ`. Simulator builds sign to run
locally and need no provisioning profile. Device builds need explicit App IDs
for the app (iCloud with the CloudKit container, Push Notifications and App
Groups), the widget and the share extension (App Groups each), and the `group.solimanali.openlist` group
registered on the team; Xcode, or `xcodebuild -allowProvisioningUpdates`, sets
these up for a developer allowed to change the team's identifiers. iOS uses the
`aps-environment` entitlement and `UIBackgroundModes: remote-notification`.
Give the widget and the share extension the App Group only, never CloudKit or
push: the share extension only appends to `shared-captures.json` there
(`SharediOS/SharedCaptures.swift`), which the app files on activation. The iOS entitlements
(`Config/OpenlistiOS*.entitlements`) never go through
`Tools/prepare-release-signing.py`, which signs only the Mac app; iOS
distribution is not automated yet.

### App icon

The default app icon is `openlist/Openlist.icon`, an editable Icon Composer
document that draws the 2030 `AppIcon` artboard: the Today ring the app draws
for Today's tab and each list (`OLProgressGlyph`), about two thirds full. On
the 1024 canvas the ring's outer radius is 268 and its inner 232, and the 62%
wedge, from twelve o'clock clockwise, reaches 208 with its corners rounded 8;
each is an SVG layer of its own. The background runs #FFFFFF to #ECEAE6 at
160° under an ink (#111214) glyph; dark runs #1C1D20 to #000 under #F4F4F6, and
tinted #3A3B40 to #1C1D20 under #C9CBD1. Open it in Icon Composer to adjust
the artwork, background, and glass effects. Keep the layers as filled
outlines: `actool` fills stroked SVG circles. Icon Composer draws one artwork
at every size, so at 16 points the ring and wedge read as one disc with a
notch, where the artboard holds the ring at 1.5 points and drops the wedge. Both Debug and
Release select `Openlist` as their app icon; Xcode compiles its default,
dark, tinted and clear appearances. Local `Dev` selects
`openlist/OpenlistDev.icon`, which turns the wedge blue and adds a separate
**DEV** capsule and label over the ring's foot. To check a change, render
each appearance with `ictool` (inside Icon Composer.app), for example
`ictool openlist/Openlist.icon --export-image --output-file out.png --platform
iOS --rendition Dark --width 1024 --height 1024 --scale 1`, at 1024 and down
to 16.

## Releases

Release binaries and notes belong on
[GitHub Releases](https://github.com/alisoliman/openlist/releases), not in the
repository. The release workflow publishes `vX.Y.Z` tags whose commits are on
`main`, after checks, signing and notarization. Notes are generated by GitHub
and can be edited on the release page.

Fetch `origin/main` immediately before tagging. For a joint release, start
the iOS archive and the Mac release independently once the source is ready.
The tag workflow uses the same PR evidence as CI to cover all regression
suites. It runs every suite the PR didn't pass, or all suites when it cannot
verify that run. It always builds the versioned Mac app and widget from the
tag, then signs, notarizes and verifies them before publication. No PR build
artifact is imported into the signing job. The Mac jobs overlap large builds
with independent fixtures on the same runner. To use the same two-worker
mode locally, run `OPENLIST_CHECK_JOBS=2 ./Tools/check.sh`. The local default
remains serial.

### Prepare and resume an iOS release

Use the local App Store Connect team key configured in
`~/.config/openlist/release/config.json` (`key_path`, `key_id`, `issuer_id`).
For example, to prepare version 1.8 build 14, then recheck it before upload,
run the following commands with the intended version and unused build number.

```sh
python3 Tools/prepare-ios-release.py 1.8 14
python3 Tools/prepare-ios-release.py 1.8 14 --check
```

The helper fetches main, builds from committed files, exports the signed IPA
and validates it with Apple. Rerun the same command after an interruption.
The archive, export, logs and validation receipt live under
`~/Library/Application Support/OpenlistRelease`, keyed by version, build and
Git tree. Preserve this directory during cleanup. To start during CI, pass
`--candidate <reviewed-commit-sha>` to the preparation command. After merge,
run `--check` with the same version and build. It fetches main and verifies
the previously validated IPA's SHA-256. A changed tree requires preparing
the new source. A merge with identical files can reuse the candidate.

If export reports a cloud signing permission error for the team key, sign
in to Xcode with an account authorized to sign for the Openlist team. Rerun
the preparation command with `--xcode-export`. This reuses the verified archive
and uses the Xcode account for export only. The team key still handles Apple
validation. Run the usual `--check` before upload.

Preparation performs no upload or App Store changes. Check for an existing
upload of that build before starting another transfer. Verify processing and
TestFlight access in App Store Connect separately from the review submission
and public availability. If an earlier version is awaiting manual release,
decide how to handle its approval before changing its state. Keep the
[production schema gate](#required-production-schema-gate) for model changes.

Required signing and notarization secrets are named in
`.github/workflows/release.yml`. Keep their values and local signing material
outside source control.

### iCloud distribution provisioning

The app's CloudKit and push capabilities require an original Apple-issued
**Developer ID** provisioning profile for team `Y5UE64R7TQ` and the explicit
macOS App ID `solimanali.openlist`. Use its actual App ID prefix, which may
differ from the Team ID. Associate `iCloud.solimanali.openlist` with that App ID,
enable CloudKit and Push Notifications, and select the Developer ID Application
certificate used for release signing when generating the profile.

The profile must authorize that container, `CloudKit`, the `Production` iCloud
environment, and native macOS
`com.apple.developer.aps-environment=production`. Development, ad hoc, Mac App
Store, and wildcard profiles are not valid substitutes. Regenerate the profile
after changing capabilities, container associations, or signing certificates,
and replace it before expiry.

Store the original `.provisionprofile` as the base64-encoded
`MACOS_APP_PROVISION_PROFILE_BASE64` Actions secret. Local packaging uses its
private path in `APP_PROVISION_PROFILE`. Never commit the original or decoded
profile, signing keys, resolved signing artifacts, or access tokens.

`Tools/prepare-release-signing.py` validates the profile's App ID/prefix, team,
validity, macOS all-devices distribution properties, and capabilities. It embeds
the original profile and resolves the source environment placeholders into a
separate production entitlements file. After signing, it verifies the app's
extracted entitlements and public signing certificate against the profile.
This is a preflight, not a replacement for Apple's profile trust, signature,
notarization, or runtime checks.

The existing App Group and sandbox permissions are retained, including the
network server permission needed by opt-in localhost MCP access. The native MCP
launcher is signed before the widget and app. Neither the launcher nor the
widget receives CloudKit or push entitlements.

See Apple's [supported macOS capabilities](https://developer.apple.com/help/account/reference/supported-capabilities-macos)
and [TN3125: Provisioning Profiles](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles).

### Required production schema gate

Before the first iCloud release and after each model/schema change:

1. Build and provision a development-signed app with the current model. Run the
   opt-in `--account-only`, `--connection`, `--initialize-schema`, and `--run`
   modes of `Tools/run-cloud-sync-checks.sh` described above. The initializer
   uses the complete SwiftData model; account access or a single record type
   is not evidence of schema readiness. Stop on errors or missing fixture
   cleanup confirmation. Use `--resume` or `--cleanup` with the reported
   diagnostic directory when needed. Low battery can postpone native transfers
   even while charging, so allow battery recovery on AC power.
2. Review all record types, fields, and required indexes in CloudKit Console
   and [deploy the development schema to Production](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema).
   Schema deployment does not copy development records into Production.
3. Test a correctly profiled Release build on two physical Macs signed into the
   same Apple Account. Verify creation, edits, deletion, media, offline/reconnect
   behaviour, and widget updates using disposable records. Follow
   [TN3164's synchronization diagnostics](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer)
   for native import/export failures.

Record completion in the release checklist. CI does not register Apple
resources, deploy schemas, or access cloud accounts. Offline tests and a
development-container round trip do not verify Production readiness or
cross-device push delivery. Never initialize the schema in a production build.

### Local release packaging

```sh
./Tools/check.sh
./Tools/build-release.sh 0.1.0 1
SIGNING_IDENTITY='Developer ID Application: Ali Soliman (Y5UE64R7TQ)' \
APP_PROVISION_PROFILE='/path/to/private/Openlist-DeveloperID.provisionprofile' \
NOTARY_PROFILE='your-notarytool-profile' \
  ./Tools/package-release.sh 0.1.0 1
```

Alternatively, provide `NOTARY_KEY_PATH`, `NOTARY_KEY_ID`, and `NOTARY_ISSUER_ID`.
Packaging validates the app, widget, native helper, and notices; signs the
components; notarizes and staples the app and DMG; and verifies Gatekeeper
acceptance before generating downloadable packages and checksums.
Downloads are written to `dist/`, with intermediate files under `build/release/`.
Forks must update the identity-policy constants in
`Tools/prepare-release-signing.py` as well as their app identifiers and entitlements.

Run `./Tools/run-signing-checks.sh` for the focused offline signing fixtures.
They use synthetic profiles and certificate bytes with mocked CMS decoding,
never a Keychain or real signing material. Check a fresh extraction with
`codesign --verify --deep --strict`, `xcrun stapler validate`, and
`spctl --assess --type execute` before launch.

### Trash persistence

Run `Tools/run-trash-checks.sh` for deletion/restart/restore, independent subtree
ownership, Undo, shared media erasure, and injected and actual read-only save
failures. Its migration matrix uses the persisted pre-Trash Block/TaskList
schema and verifies private-copy restore plus cold Return without changing the
retained original. `Tools/run-inbox-checks.sh` retains the pre-membership matrix.
Trash adds optional `trashID` and `trashMetadataData` to Block and TaskList;
these are CloudKit schema changes subject to the production schema gate above.
Local tests and ad-hoc Dev builds do not verify cloud delivery or Production.

### List covers

`Tools/run-list-cover-checks.sh` exercises bounded local image import, independent
list/template copy ownership, Markdown assets, Trash recovery, cold relaunch, and
injected plus actual read-only save failures. It also runs the persisted pre-cover
nine-model migration matrix: restore reads a private copy and a later Return
preserves the retained original database, WAL, and external payload bytes.

List covers add optional `coverFilename`, externally stored `coverData`,
`coverMetadataData`, and `coverPresentationRaw` fields to TaskList. These are
CloudKit schema changes subject to the production schema gate above. Logical
backup format 4 added cover assets and presentation; current exports use format 5
(see docs/LIBRARY_BACKUP.md) and formats 1–4 remain readable. Compilation and local
fixtures do not verify cloud delivery or the Production schema.

### Nested document persistence

Run `Tools/run-nested-list-checks.sh` for child document ownership, moves, inherited
archive, subtree copy/export, Trash restoration, late-sync retention, and the
exact pre-nesting nine-model private migration and cold Return matrix.
`TaskList.parentListID` is an additive CloudKit schema change covered by the
production schema gate above.
