# Voice capture

Say tasks instead of typing them. Capture listens with the system's on-device
speech model, and Apple Intelligence reads what was said into separate tasks,
each filed into the list it names with its day, time, repeat, labels, flag,
deadline and estimate. Nothing said leaves the device.

## Where to start it

| | Mac | iPhone |
|---|---|---|
| From any app | hold **fn** (🌐), opt-in; the voice shortcut, opt-in, initially **⌃⇧⌥Space** | — |
| In Openlist | ⌥⌘R or File ▸ **New Tasks by Voice…**, the toolbar mic, the new-task row's **Say it instead** (for the row's list and day), Quick capture's mic | touch and hold the dock's **+**; the mic beside the Capture field |
| Control | **Say Tasks** in Control Center or the menu bar | **Say Tasks** in Control Center, on the Lock Screen or the Action button |
| Siri and Shortcuts | "Add tasks in Openlist", "Say tasks in Openlist" | the same |

## On the Mac: the voice card

Every Mac route shows the same thing (MacVoice): a black pill near the bottom
of the screen, and above it the **Heard so far** card, floating over whatever
app is in front. From Openlist's own window (⌥⌘R, File ▸ New Tasks by Voice…,
a mic in the window) they sit at the bottom of the window instead, and file
into the page on show: a list's tasks into it, Today's due today, a label
screen's with its label. From another app they file into Inbox.

- **The pill**: a waveform that follows the microphone's level, the time
  listening, how to stop the way it started ("release fn to stop",
  "⌃⇧⌥Space to stop", "⌥⌘R to stop", or "pause to stop" from a button,
  the control or Siri) and **Stop**. While Apple Intelligence reads what
  was said, it says so; while the speech model downloads, its progress.
- **The card**: each task as a row as soon as its sentence is finished,
  with chips for its day, its list (in its colour; Inbox has none), a red
  deadline, labels and the flag. The sentence still being said is under
  them, in the secondary ink with a caret. Hovering a row shows **×** to
  leave it out.
- **Keys**: **↵** adds every row (while listening, once what was said is
  read); **esc** discards; ⌘Z undoes what ↵ added. The card collapses into
  a toast, "Added 2 tasks", with Undo, for four seconds.
- **Saying more**: over rows waiting for ↵, the same fn hold or key listens
  again, keeping the rows and where they go, and what's said joins them.
- **The menu bar** shows a pulsing dot and a mic while it listens; a click
  stops.

### With the microphone off

When Openlist isn't allowed the microphone (turned down, or restricted),
every route shows **Openlist can't hear you** in the card's place, with no
pill: "Microphone access is off. Speech stays on this Mac either way."
(MacStates; on iPhone it's a sheet, "…on this iPhone…", in Voice's place).
**Type instead** opens the typed field of where voice was started, aimed at
the same list and day: Quick capture from another app, the shortcut, fn,
Siri, the control, the menu bar and Quick capture's own mic; the window's
new-task row from ⌥⌘R, a mic in the window and the row's **Say it
instead**. On iPhone it opens New task for the same place, or goes back to
the field Capture's mic was pressed in. **Open Settings** opens System
Settings › Privacy & Security › Microphone (on iPhone, Openlist's page in
Settings). A microphone turned down at the first prompt shows the same, and
so does **Record Meeting**'s indicator, with Open Settings.

Listening stops when you pause (1.3 seconds once every word has settled),
when you press Stop or the key again, let go of fn, or after 90 seconds;
escape cancels. A hold of fn doesn't stop at a pause, only when it's let go
or at 90 seconds. The first use of a language fetches its speech model.

On iPhone, the voice screen shows the words as they're heard, settled words
in ink and the ones still being made out paler. A tap on **+** still opens an
empty typed draft with the keyboard; opening it saves nothing. A hold starts
listening without waiting for release. Lifting your finger neither stops
recording nor opens another draft. Press feedback, haptics (when enabled), and
**Listening…** indicate readiness. VoiceOver can use the **Say tasks** action
on **+** without performing a hold. The dock tabs retain their Large Content
Viewer; **+** deliberately uses its hold for direct listening instead of a
competing large-preview gesture. An explicit **Say Tasks** route also starts
listening in an already-open typed sheet, without replacing its request, list
or draft. Repeating it while voice is active does not stop or restart
recording.

## Hold fn to talk (Mac)

In Settings › General, beside the voice shortcut, turn on **Hold fn to talk**.
It is **off by default**. Holding fn (🌐) for about a third of a second with
nothing else pressed starts listening in any app; letting go stops, and the
rows wait for ↵, or are saved at once with **Save spoken tasks without
review**. A quick tap, or fn as part of a shortcut (fn-arrow, fn-F5, ⌃fn),
is left to macOS.

To see fn held in other apps, Openlist needs macOS's **Input Monitoring**
permission, which it asks for only when the switch is turned on. It uses a
listen-only event tap that looks only at fn and never changes or swallows a
key. If the permission is denied, the setting says so and opens Privacy &
Security ▸ Input Monitoring. If Keyboard settings' **Press 🌐 key to** does
something, a hold may do that too: set it to **Do Nothing**. ⌃⇧⌥Space works
without the permission. Debug/Dev **review fixtures never install the fn
monitor**, as they never register the global shortcuts.

## Global Mac voice shortcut

In Settings, turn on **Voice capture**'s shortcut. It is **off by default in
every build**. Its initial combination is **Control-Shift-Option-Space (⌃⇧⌥Space)**.
Click the shortcut to record another combination; Escape or **Cancel
Recording** keeps the old one. The choice and enable/disable switch are saved
on this Mac. Recording a combination does not enable the shortcut by itself.
Switching away from the recorder's window cancels recording and restores both
global shortcuts. Existing saved combinations are not replaced by new defaults.

While Openlist is running, the enabled shortcut opens the voice card listening
over the current app, rather than requesting the main window. Pressed again
while listening, it stops; over rows waiting for ↵, it listens for more.

Use at least two modifiers (Control, Option, Shift or Command) with a letter,
number, punctuation key, Space, or function key. Bare typing keys and single
modifiers are rejected. **Control-Space (⌃Space)** remains typed Quick Add,
and **Option-Command-R (⌥⌘R)** remains the in-app voice control; both are reserved.
An invalid combination gets feedback without replacing your saved shortcut.
Enabled macOS symbolic hotkeys (read through `CopySymbolicHotKeys`) and
Openlist's menu key equivalents are checked before recording or registration.
The app does not change system shortcuts. The default is checked too; if it
conflicts with this Mac's configuration, choose another combination.
If another app has registered the chosen global combination, Settings reports
the conflict instead of claiming it works. Choose another, or free it in that
app and toggle the switch off and on to retry. Other apps' ordinary, local
shortcuts cannot all be detected, so choose a combination you do not use there.

Both global shortcuts use the existing Carbon hotkey registration, not global
key monitoring; no permission is requested for them. Debug/Dev **review
fixtures never register real global hotkeys**, regardless of saved settings.

## After voice capture

Both apps' Settings offer it: **Save spoken tasks without review** on the Mac,
**After voice capture** on the iPhone.

- **Review before saving** is the default, also used for missing or invalid
  preferences. The Mac's rows, or the iPhone's cards, wait for ↵ or Add.
- **Save automatically** saves the recognized task or tasks once listening
  finishes, using the same destinations, dates, labels, store transactions,
  feedback and Undo as an explicit Add.

This preference is per device, not synced. It doesn't change Siri's **Add
Tasks** direct-save behavior. The choice is captured when listening starts;
changing it or showing a view again cannot unexpectedly trigger a save.
↵ while the Mac listens adds what's read either way.

On the Mac, the toast that replaces the card keeps Undo (also ⌘Z) for four
seconds, with or without a main window. Speech over rows already waiting
always stays for review. A failed or partial save leaves **only the unsaved
tasks** on the card with why, for ↵ to try again. There is no automatic retry,
and successful tasks remain undoable without appearing again in the retry
batch.

Escape, no speech, and permission failure never save. Cancellation invalidates
late recognition/interpretation callbacks. The Mac's card stays over other
apps while it listens and while rows wait; only Stop, the key, ↵ or esc end
it. On iPhone, leaving the active scene while listening or already
interpreting retains the result for review, even with automatic saving
enabled, rather than saving behind the app and starting an unseen Undo timer.
Explicit Done while the app stays active still follows the save preference.
Becoming inactive during preparation (including the first microphone
permission prompt) does not cancel startup; entering the background does.
Explicit Cancel always wins over an unfinished completion.

## What it does with what you say

Each task is a row on the Mac's card (on iPhone, the voice screen's preview),
with what it read, filed into the list it named; ↵ (or **Add 3** on the iPhone)
adds them all, with one Undo. The × on a row leaves it out, and Escape puts
them all away.
"Remind me to call the bank tomorrow at 9, and buy oat milk on my personal
list. Oh, and book flights for the Japan trip next Tuesday, it's urgent, tag it
travel" is three tasks: the bank tomorrow at 09:00, oat milk on **Personal**,
and flights on **Japan trip**, Tuesday, flagged, labelled travel.

While the Mac listens, each finished sentence becomes a row as it's said,
read by the rules below; a sentence that only says more about a task ("It's
for the Travel list, due Sunday the 28th") is the task before it's. Once
listening stops, Apple Intelligence reads it all where it can, splitting
tasks said in one breath, and a row read the same keeps its place.

What's read from the words said:

- **List**: "to my Kyoto trip list", "on the work list"; after *add* or *put*,
  a list's name at the end ("add call grandma to Family"); and a list's name of
  more than one word anywhere ("book flights for the Japan trip"). A one-word
  name alone is part of the task ("drive to work"). A task naming no list goes
  where the capture is aimed; one naming a list archived since goes there too.
- **Day, time and repeat**: everything typed capture reads, plus spoken forms:
  "the 3rd of October", "5 o'clock", "at 230". A spoken "at 1" to "at 6" is in
  the afternoon, where a typed "at 5" is 5am.
- **Labels**: "tag it travel", "tagged travel", "hashtag errands", "with the
  errands label". A second label after *and* counts when it's one of yours.
- **Flag**: "high priority", "it's urgent", "important" on its own,
  "ASAP". There are no priority levels: "low priority", "not urgent" and "no
  rush" are taken out of the title too, and leave the task unflagged; said
  after a task ("actually, not urgent"), they take its flag away.
- **Estimate**: "it takes 15 minutes", "about 2 hours", "an hour and a half".
  "In 15 minutes" is when, not how long.
- **Deadline**: "due Sunday the 28th of February", "it's due tomorrow", "the
  deadline is Friday": the red deadline, apart from the day it's planned for.
  "By Friday" stays its day.
- **Corrections** of the last task said: "make that Friday", "make that
  tomorrow", "actually Friday" move it; "move that to Home" files it; "make
  it urgent" flags it; "scratch that" and "delete that" drop it. A sentence
  that says anything else ("make that cake for Friday") is a task.
- **Filler**: "remind me to", "I need to", "um", "please" go.

A capture opened on Today makes undated tasks due today, and one opened on a
label adds that label, as typed capture does.

## How it's built

UI-free files shared by both apps:

- `VoiceListener` runs `SpeechAnalyzer` with `SpeechTranscriber`, or
  `DictationTranscriber` where the device can't run it, fed by the microphone
  through `CaptureInputSequenceProvider`, or a recording through
  `AnalyzerInputConverter`. It biases recognition towards your list and label
  names. A `.held` run stops only when told (fn let go) or at 90 seconds.
- `VoiceTaskInterpreter` asks the on-device Foundation Models language model
  to split the transcript into to-dos, each with a title and the words said
  about it (`@Generable HeardTasks`).
- `SpokenCapture` reads everything else from the words themselves, so the
  model can't invent a list, a label or a date: a title the speaker never said
  (such as the instructions' own example) is dropped; each task owns the words
  up to the next one, so "…next Tuesday. It's urgent." is Tuesday's; and a part
  that only says how long, how urgent or where is the task before it's, even if
  the model made it a task. Days and times go through typed capture's
  `DateParser`. In a language `DateParser` doesn't read, the model's English
  day and time are used instead.
- `SpokenCorrection` reads corrections and deadlines from the words, and
  takes corrections out of what was said before the model reads it
  (`parts(of:)`): the interpreter reads each run of tasks and makes each
  correction to the last task read before it. `SpokenReading` reads what's
  been said a finished sentence at a time, for the Mac's rows while it listens.
- `VoiceCapture` runs the two for the Mac's card and the iPhone's voice screen.
  `VoiceCaptureSession` gates each recording's completion once, snapshots the
  save/review choice, and rejects cancelled or superseded callbacks.
  `Store.saveSpokenTasks` files the tasks, each as its own capture.

On the Mac, `NXVoiceDraft` (`openlist/Next/NextVoiceDraft.swift`) is the card's
state: the rows, the words still being said, how it started, where the tasks
go, saving and Undo. `NextVoice.swift` draws the card, the pill and the toast;
`VoicePanel` floats them in a non-activating panel over any app, takes ↵, esc
and ⌘Z, and shows the menu bar's dot and mic. `FnHoldMonitor` is the opt-in fn
hold, with its state machine `FnHoldGesture`.

Without Apple Intelligence (off, not ready, or not on this device or
language), the Mac reads a task a sentence, as its rows showed them while
listening; the iPhone reads everything said as one task, and says how to turn
Apple Intelligence on where it can.

Siri's **Add Tasks** (`AddTasksIntent`) reads what you say to Siri through the
same interpreter and filing, and says back what it added; **Say Tasks** opens
voice capture listening. "Add a task to ‹list› in Openlist" knows your lists.

## Privacy

The microphone is on only while the card shows it listening, and on the Mac
the menu bar shows its dot and mic. Hold fn to talk's Input Monitoring is
used only to see fn go down and up. Transcription and
Apple Intelligence run on device; the Mac app's sandbox adds
`com.apple.security.device.audio-input`, and both apps ask for the microphone
the first time you listen. No audio or transcript is stored.

## Checks

`./Tools/run-voice-checks.sh` (part of `check.sh`) checks reading and filing
with no microphone or model: transcripts as the speech model writes them, a
model's split grounded in what was said, corrections and deadlines, the Mac's
sentence-at-a-time reading, and tasks filed into their lists. It also
exercises preference persistence/fallback, one-shot completion and late
cancellation, scene-departure review during listening and understanding,
permission-prompt preparation versus background cancellation, tap/hold
exclusivity, the fn hold's state machine, and shortcut
validation/registration/routing through an injected backend that cannot
register real global hotkeys.

`./Tools/run-widget-workbench-checks.sh` checks the Mac's voice card through
the app's own Workbench (`NXVoiceDraft`): rows while listening, stopping the
way it started, review and ↵, saving without review, corrections, ×, saying
more, Escape, Undo with and without a main window, partial failures and the
chips. `./Tools/run-capture-checks.sh` retains the store's atomic capture and
real read-only save failure checks. `./Tools/run-ios-checks.sh` includes
`VoiceCaptureUITests` for tap/hold/release, keyboard focus, save/review,
cancellation, retained text, Undo and settings persistence. Native tests still
require a configured Xcode and iOS 27 simulator; direct compiler checks are
not a replacement for a native build or UI test run.

`./Tools/run-voice-audio-checks.sh` runs recordings end to end through the
real speech model and Apple Intelligence into a library with lists, and checks
where each task lands and what it carries. It needs macOS 27 and fetches the
speech model on first use, so it isn't part of `check.sh`. Recordings are made
with `say`; set `OPENLIST_VOICE_RECORDINGS` to a folder of your own, named as
the scenarios, to try real voices.

In a Debug or Dev review session, `OpenlistVoiceRecording` names a recording
voice capture listens to in place of the microphone, for the simulator, UI
tests and screenshots. On the Mac the recording must be inside the app's
sandbox container.

For deterministic UI/lifecycle checks, **OpenlistVoiceFixture** instead supplies
newline-separated tasks. It stays listening until Done/Return, then uses the
normal completion and saving paths without microphone access, model downloads,
or Apple Intelligence. On the Mac, a last line starting with `~` is still
being said, as the card's caret line shows it, the level moves as if spoken,
and `OpenlistVoiceFixturePace` (seconds a word) says the lines a word at a
time, for recordings. These
are honored only inside a Debug/Dev review session, and test UX and
lifecycle, not recognition quality. On the Mac, `OpenlistOpenRoute=voice[:fn|shortcut|window|review|added|denied|settings]`
opens the card on the artboard's tasks (`denied`: Openlist can't hear you),
and `OpenlistReviewScript`'s `voice stop|add|esc|undo|window|type|hover
<row>|drop <row>` steps drive it (CONTRIBUTING.md). On iPhone,
`OpenlistMicrophone=off` stands in for a microphone turned down.
