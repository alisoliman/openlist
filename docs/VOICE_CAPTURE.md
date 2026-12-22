# Voice capture

Say a task and Openlist can pick out its list, day, time and other details. Try "Call the plumber tomorrow at nine on my Home list. Actually, make that Friday."

## Start listening

- On Mac, press ⌥⌘R or choose **File › New Tasks by Voice…**. You can also choose **Say it instead** in a new-task row or click the microphone in [Quick capture](CAPTURE.md).
- On iPhone and iPad, hold **+**, then **let go in place**. Dragging the iPhone dock's **+** chooses an insertion point. A quick tap opens typed capture. You can also tap the microphone there or use the **Say tasks** VoiceOver action on **+**.
- Use the microphone in the **Quick capture** [widget](WIDGETS.md) or add **Say tasks** to Control Center. The control also works in the Mac menu bar and on supported devices' Lock Screen or Action button.

Allow microphone access when asked. Openlist may need to download the speech model for your language on first use. Wait for the waveform, speak, then pause or press the stop button. You can also press the Mac shortcut that started listening again.

A pause ends listening after about 1.3 seconds once the words are settled, or 2.4 seconds while they're still changing. With no speech, listening stops after 10 seconds. A capture lasts at most 90 seconds. Holding fn on Mac ignores pauses and silence until you release it or reach that limit.

## Review and save

By default, you can review tasks before saving. A list you name takes precedence over the capture destination. If that list becomes unavailable, Openlist falls back to the capture destination. With no list selected, tasks go to [Inbox](INBOX.md). **Today** gives undated tasks today's date. **Upcoming** uses its current filters.

### On Mac

The **Heard so far** card appears near the bottom of the window, or over the active app for global shortcuts. The listening bar shows input level, elapsed time and how to stop. Click the menu bar's microphone to stop. Switching apps leaves the floating card open, including while tasks wait for review.

Each finished sentence can become a row. The words still in progress appear underneath. Openlist may split or combine rows when you stop. Check the list, dates, labels and flag before adding.

- Hover over a row and click × to leave it out. You can also remove a suggested label.
- Press Return to add all rows. While listening, Return stops and saves after interpretation. During interpretation, Return saves the sentence-by-sentence reading immediately.
- Press Esc to discard. To say more while rows are waiting, use the shortcut or hold fn again. Openlist keeps the rows and their destination and waits for review.
- Use **Undo** or ⌘Z in the four-second confirmation, even with no main window open. If only some tasks save, the card keeps just the unsaved rows for another try. Press Return to retry.

Starting in a list uses that list. Starting on a label adds that label. **Say it instead** uses the row's original list and day, including **Tonight** or a calendar day. Your typed draft waits for the next new-task row. Quick capture's microphone uses the card's selected list and its default day. The global shortcut and fn start in Inbox without a date.

### On iPhone and iPad

The transcript shows confirmed words in darker text. Stop and review the cards. Tap a list name to change it or × to remove a task, step or note. Tap the button showing what will be added, such as **Add 2 tasks**. **Listen again** starts a fresh preview. **Cancel** discards the recording. Starting voice capture over a typed draft keeps its list and text. Invoking **Say tasks** again during dictation leaves the recording running.

You can also dictate one task with subtasks and a note. Try dictating the following, including the colon after the title.

> Plan the Vienna trip: book tickets, check the route and pack. Note that Robin wants a window seat.

When the transcript contains that structure, Openlist treats the title, three steps and note as one task even if the speech model found several tasks. Check times like "2:30" in the preview. The first colon can turn the rest of the sentence into steps.

If some tasks can't be saved, the cards left are the ones still waiting. Tap add to try them again.

## Choose a save preference

To skip review, turn on **Settings › General › Save spoken tasks without review** on Mac or **Settings › Auto-save voice tasks** on iPhone or iPad. Each device remembers its own choice. The setting at the start of a recording applies to that recording. Automatic saves also offer **Undo**.

Leaving the mobile app while it's listening or interpreting keeps the result for review. Going into the background during setup cancels startup. The microphone permission prompt alone doesn't cancel it. A cancelled capture, denied permission or silence saves nothing.

## Say the details

| To set | Try saying |
| --- | --- |
| List | "On my Home list" or "add call Robin to Home". A multiword list like "Vienna trip" can match anywhere. "Drive home" keeps "home" in the title. |
| Day, time or repeat | "The 3rd of October", "at two thirty" or "every Monday". Spoken times from one to six default to the afternoon. Say "5 a.m." for morning. Typed "at 5" means 05:00. |
| Deadline | "Due Sunday" or "the deadline is Friday". "By Friday" sets the planned day. |
| Estimate | "It takes 15 minutes" or "about an hour and a half". "In 15 minutes" sets a time. |
| Labels | "Tag it travel", "hashtag errands" or "with the errands label". A second label after "and" works if it already exists. |
| Flag | "It's urgent", "high priority", "important" on its own or "ASAP". "Not urgent", "no rush" and "low priority" leave it unflagged. |

"Remind me to", "I need to" and fillers like "um" can drop out of the title. A follow-up sentence can add details to the preceding task. Correct the last task with "make that Friday", "move that to Home", "make it urgent" or "actually, not urgent". "Scratch that" or "delete that" drops it from the capture. "Make that cake for Friday" remains a task.

Apple Intelligence can split several tasks spoken together. If it's off, unavailable, still downloading or too slow, the Mac uses one task per sentence. Mobile normally treats the words as one task. The interpreter reads the first 2,000 characters, so split longer lists into several captures.

## Use voice from any Mac app

Both options are off by default under **Settings › General**. Openlist must be running.

**Voice capture** opens a menu. Choose **On** for ⌃⇧⌥Space, or **Record Shortcut…** to change the combination. Recording a shortcut leaves the on/off choice unchanged. Press Esc, choose **Cancel Recording** or switch away to keep the previous combination.

Use at least two of Control, Shift, Option and Command with a letter, digit, punctuation key, Space or function key. ⌃Space and ⌥⌘R are reserved. Openlist checks system and menu shortcuts and reports registration conflicts. Choose a different combination or free it in the other app and toggle **On** off and on. Other apps' local shortcuts may still overlap. Neither global keyboard shortcut needs Input Monitoring.

**Hold fn to talk** starts listening after you hold fn (🌐) alone for 0.3 seconds. Release to stop. Quick taps and combinations such as fn-arrow still go to macOS. If holding the globe key also triggers a system action, set **Press 🌐 key to** to **Do Nothing** in Keyboard settings.

Only this option asks for **Input Monitoring**. The monitor observes key events to distinguish a hold from a shortcut. It doesn't change or intercept keystrokes. If denied, allow Openlist under **Privacy & Security › Input Monitoring** or use the voice shortcut.

## Siri and Shortcuts

"Say tasks in Openlist" opens voice capture. "Add tasks in Openlist" or "Add a task to Home in Openlist" uses **Add Tasks**, saves directly and reports what it added. The review preference doesn't apply to that action.

## Privacy and microphone access

Openlist uses the microphone while listening. It transcribes and interprets speech on the device. It uses list and label names to help recognition. Voice capture doesn't keep a recording or a separate transcript. Saved tasks, steps and notes follow your library's sync settings.

If **Openlist can't hear you** appears, choose **Type instead** to return to typed capture or **Open Settings** to allow microphone access. On Mac this opens **Privacy & Security › Microphone**. On iPhone and iPad it opens Openlist's system settings. Other mobile listening errors may offer **Try again** or **Type it instead**.

## For contributors

- `VoiceListener` feeds `SpeechAnalyzer` using `SpeechTranscriber` or `DictationTranscriber`. `VoiceTaskInterpreter` gives the on-device model 15 seconds per split. It filters duplicate and ungrounded titles. `SpokenCapture` reads details from the words, with translated dates as a fallback. `SpokenCorrection` applies corrections in order.
- `VoiceCaptureSession` guards against duplicate and cancelled callbacks. Compare `NXVoiceDraft` and `VoicePanel` on Mac with `VoicePreview` and `SpokenOutline` on mobile. `Store.saveSpokenTasks` saves one task at a time and stops on failure.
- Review sessions disable global shortcuts and the fn monitor. In Debug review sessions use `OpenlistVoiceFixture` for newline-separated tasks, `OpenlistMicrophone=off` for denial or `OpenlistVoiceRecording` for audio accessible to the sandbox. On Mac, a final line starting with `~` represents unfinished speech. `OpenlistVoiceFixturePace` sets seconds per word. See `ReviewScript.swift` for card actions.
- The voice, capture, widget workbench and iOS checks cover reading, filing and interaction. `Tools/run-voice-audio-checks.sh` separately exercises the real models on macOS 27. Set `OPENLIST_VOICE_RECORDINGS` to a directory of recordings named for its scenarios.
