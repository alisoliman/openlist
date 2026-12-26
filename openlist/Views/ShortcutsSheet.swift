//
//  ShortcutsSheet.swift
//  openlist
//

import SwiftUI

/// ⌘/ — the full keyboard reference: the Next single keys first, then
/// writing in a list, formatting and the menu commands. A window of its own
/// beside the main one, so a key can be tried while its line is read.
struct ShortcutsSheet: View {
    @Environment(AppEnvironment.self) private var env

    struct Shortcut: Identifiable {
        var id: String { keys + action }
        var keys: String
        var action: String
        /// Read only while Settings reads dates from typed text.
        var readsDates = false
        var spokenKeys: String?
        var spoken: String { "\(action), \(spokenKeys ?? keys)" }
    }

    /// Also shown in the Inbox header, including when there are no captures.
    static let inboxShortcuts = [
        Shortcut(keys: "⌘N", action: "New task", spokenKeys: "Command N"),
        Shortcut(keys: "↑  ↓", action: "Move between captures", spokenKeys: "up and down arrows"),
        Shortcut(keys: "↩", action: "File as suggested", spokenKeys: "Return"),
        Shortcut(keys: "1–9", action: "File into a numbered list", spokenKeys: "1 through 9"),
        Shortcut(keys: "D", action: "Change the date"),
        Shortcut(keys: "S", action: "Snooze until tomorrow"),
        Shortcut(keys: "⇧S", action: "Snooze until next week", spokenKeys: "Shift S"),
        Shortcut(keys: "⌫", action: "Move to Trash", spokenKeys: "Delete"),
    ]

    private struct Group: Identifiable {
        var id: String { title }
        var title: String
        var shortcuts: [Shortcut]
    }

    /// The keys the app handles today: the Next key map (NextKeys), the list
    /// document's line keys (OutlineEditor), and the menus.
    private var groups: [Group] { [
        Group(title: "Everywhere", shortcuts: [
            Shortcut(keys: "⌘N  N", action: "New task: a row where you are, or Quick capture where there's none"),
            Shortcut(keys: "⌘K  /  ⌘F", action: "Search, run a command or go somewhere, or ask Openlist"),
            Shortcut(keys: "↑ ↓  ↩", action: "In ⌘K, choose a row and run it"),
            Shortcut(keys: "G then " + AppRoute.goKeys.map { $0.key.uppercased() }.joined(separator: " "),
                     action: "Go to " + Self.places(AppRoute.goKeys.map(\.route))),
            Shortcut(keys: "⌘Z  ⇧⌘Z", action: "Undo, redo the latest change"),
            Shortcut(keys: "⌘1–⌘\(AppRoute.numbered.count)", action: Self.places(AppRoute.numbered)),
            Shortcut(keys: "⌥⌘S", action: "Show or hide Today's schedule"),
            Shortcut(keys: "⌘[  ⌘]", action: "Back, forward"),
            Shortcut(keys: "⌘\\", action: "Hide or show the sidebar"),
            Shortcut(keys: "⌥⌘I", action: "Show or hide the details"),
            Shortcut(keys: "⌘,", action: "Settings"),
            Shortcut(keys: "⌘/", action: "Show or hide this list of shortcuts"),
        ]),
        Group(title: "Rows", shortcuts: [
            Shortcut(keys: "J K  ↑ ↓", action: "Move focus"),
            Shortcut(keys: "⇧J ⇧K  ⇧↑ ⇧↓", action: "Extend the selection"),
            Shortcut(keys: "⌘ click", action: "Add or remove a row from the selection"),
            Shortcut(keys: "⇧ click", action: "Select the rows from the focused one to it"),
            Shortcut(keys: "X", action: "Select or deselect the focused row"),
            Shortcut(keys: "⌘A", action: "Select every visible row"),
            Shortcut(keys: "↩", action: "Open details; again, write in the task"),
            Shortcut(keys: "⇧↩", action: "Write the task's note in its details"),
            Shortcut(keys: "E", action: NXCommandAction.done.title()),
            Shortcut(keys: "T  M", action: "Set for today, tomorrow"),
            Shortcut(keys: "P", action: "\(NXCommandAction.planToday.title()), or take it off today"),
            Shortcut(keys: "F  !", action: "Flag or unflag"),
            Shortcut(keys: "L", action: "Move the rows to a list"),
        ] + (env.handoffs.isOn ? [
            Shortcut(keys: "H", action: "Hand the rows to an agent, or write to the one that has it"),
            Shortcut(keys: "⇧H", action: "Hand off, and say how", spokenKeys: "Shift H"),
        ] : []) + [
            Shortcut(keys: "↩", action: "In the Inbox, file as suggested"),
            Shortcut(keys: "1–9", action: "In the Inbox, file into a numbered list"),
            Shortcut(keys: "S  ⇧S", action: "In the Inbox, snooze the selected rows until tomorrow, next week"),
            Shortcut(keys: "D", action: "Change the date: type, or 1–7 for the next days, arrows and ↩, ⌫ clears, D or Esc closes"),
            Shortcut(keys: "⌫", action: "Move to Trash"),
            Shortcut(keys: "⇥  ⇧⇥", action: "Nest or lift the rows, in a list"),
            Shortcut(keys: "←  →", action: "Fold or unfold a task's subtasks, in a list"),
            Shortcut(keys: "Esc", action: "Collapse or close details, clear selection or focus, leave Settings"),
        ]),
        Group(title: "Inbox", shortcuts: Self.inboxShortcuts),
        Group(title: "Calendar and Focus", shortcuts: [
            Shortcut(keys: "⌘+  ⌘−  pinch", action: "Zoom the Calendar's hours in or out"),
            Shortcut(keys: "Space", action: "In Focus, pause or go on"),
            Shortcut(keys: "Esc", action: "Shrink Focus to the menu bar"),
        ]),
        Group(title: "New task row", shortcuts: [
            Shortcut(keys: "Space  ⌘N", action: "Open a row under the focused row, or at the top"),
            Shortcut(keys: "↩", action: "Add, and open the next row"),
            Shortcut(keys: "⇧↩", action: "Add, and open the task"),
            Shortcut(keys: "⌘↓  ⌘↑", action: "Write a note, and back to the title"),
            Shortcut(keys: "⌘V", action: "Paste lines as a task each"),
            Shortcut(keys: "⇧⌘V", action: "Paste lines as one"),
            Shortcut(keys: "Esc", action: "Close the row; what's written waits for the next"),
            Shortcut(keys: "friday 6pm", action: "Day and time", readsDates: true),
            Shortcut(keys: "every monday", action: "Repeat", readsDates: true),
            Shortcut(keys: "#word", action: "A label of that name, else the list of that name"),
            Shortcut(keys: "@list", action: "Add to a list"),
            Shortcut(keys: "!", action: "Flag"),
            Shortcut(keys: "~15m", action: "Estimate"),
        ]),
        Group(title: "Today and lists, from the menus", shortcuts: [
            Shortcut(keys: "View menu", action: "Show completed tasks; group Today by list, show only flagged, show done today"),
            Shortcut(keys: "Task menu", action: "Fit Today into Calendar, move late tasks to today, deadline, Focus"),
            Shortcut(keys: "List menu", action: "Share, sort, completed tasks, icon & colour, description, cover"),
        ]),
        // Quick capture's card and the window's voice capture read the same words
        // as the new task row.
        Group(title: "Quick capture and voice", shortcuts: [
            Shortcut(keys: "↩", action: "Add"),
            Shortcut(keys: "⇧↩", action: "Add, and open the task"),
            Shortcut(keys: "⇥ ⇧⇥", action: "Change destination"),
            Shortcut(keys: "↑ ↓  ⇥", action: "Choose a suggested list or label, and take it"),
            Shortcut(keys: "⌥↩", action: "Write a note, and back to the title"),
            Shortcut(keys: "⌘V", action: "Paste lines as a task each"),
            Shortcut(keys: "⇧⌘V", action: "Paste lines as one"),
            Shortcut(keys: "⌥", action: "In Quick capture, attach the browser's page, or take it off"),
            Shortcut(keys: "⌘Z", action: "Undo what was just added"),
            Shortcut(keys: "Esc", action: "Close capture; the draft waits for the next"),
            Shortcut(keys: "⌃Space", action: QuickCaptureHotKey.capturesFromAnyApp(env.settings) ? "Quick capture from anywhere"
                     : env.settings.quickCaptureHotKeyEnabled
                        ? (QuickCaptureHotKey.shared.failure == .taken ? "Quick capture from anywhere (taken by another app; see Settings)"
                                                                        : "Quick capture from anywhere (unavailable; see Settings)")
                     : "Quick capture from anywhere (off in Settings)"),
            Shortcut(keys: "⌥⌘R", action: "Say tasks, or stop listening"),
            Shortcut(keys: env.settings.voiceCaptureShortcut.display,
                     action: "Say tasks from anywhere (opt-in in Settings)"),
            Shortcut(keys: "Hold fn", action: "Say tasks from anywhere, until let go (opt-in in Settings)"),
            Shortcut(keys: "↩  Esc", action: "On the voice card, add every task, or discard them"),
        ]),
        // Only the design's prefixes turn a line as it's typed, and a line
        // keeps its text as typed: dates and labels are read in capture.
        Group(title: "Writing in a list", shortcuts: [
            Shortcut(keys: "#  ##", action: "Heading, subheading"),
            Shortcut(keys: "-  *", action: "Bullet"),
            Shortcut(keys: "[ ]", action: "Task"),
            Shortcut(keys: ">", action: "Text"),
            Shortcut(keys: "/", action: "Turn into"),
            Shortcut(keys: "/ then a name", action: "Subheading, bullet, text, heading 3, numbered, quote, code, divider"),
            Shortcut(keys: "↩", action: "New line below"),
            Shortcut(keys: "↩", action: "On an empty line: out a level, or a task"),
            Shortcut(keys: "⇥", action: "Subtask"),
            Shortcut(keys: "⇧⇥", action: "Out a level"),
            Shortcut(keys: "⇧↩", action: "A task's note; in code, a line break"),
            Shortcut(keys: "⌫", action: "At the start: text, or out a level"),
            Shortcut(keys: "⌫", action: "On an empty line: remove it"),
            Shortcut(keys: "↑ ↓", action: "Line above, below"),
            Shortcut(keys: "⌥⌘]  ⌥⌘[", action: "Indent, outdent the line"),
            Shortcut(keys: "⌥⌘↑  ⌥⌘↓", action: "Move the line up, down"),
            Shortcut(keys: "Esc", action: "Stop writing; a task keeps the focus"),
        ]),
        Group(title: "Formatting", shortcuts: [
            Shortcut(keys: "⌘B", action: "Bold"),
            Shortcut(keys: "⌘I", action: "Italic"),
            Shortcut(keys: "⇧⌘X", action: "Strikethrough"),
            Shortcut(keys: "⌘L", action: "Add link"),
            Shortcut(keys: "**bold**", action: "Bold inline"),
            Shortcut(keys: "*italic*", action: "Italic inline"),
            Shortcut(keys: "~~strike~~", action: "Strikethrough inline"),
            Shortcut(keys: "`code`", action: "Inline code"),
        ]),
        Group(title: "Task menu", shortcuts: [
            Shortcut(keys: "⌘D", action: "Mark as done, or reopen"),
            Shortcut(keys: "⌘↩", action: "Open details; on the task they show, mark as done or reopen"),
            Shortcut(keys: "⇧⌘↩", action: "Open the task in a window of its own"),
            Shortcut(keys: "⇧⌘T  ⇧⌘M", action: "Set for today, tomorrow"),
            Shortcut(keys: "⇧⌘D", action: NXCommandAction.changeDate.title()),
            Shortcut(keys: "⌥⇧⌘D", action: NXCommandAction.clearDate.title()),
            Shortcut(keys: "⇧⌘L", action: "Add label"),
            Shortcut(keys: "⌥⇧⌘L", action: "Clear labels"),
        ]),
        // The details card and a task's own window.
        Group(title: "Task details", shortcuts: [
            Shortcut(keys: "⇥  ⇧⇥", action: "From the title to the note, and back"),
            Shortcut(keys: "⌘↩", action: "Finish the note; with no text being written, mark as done or reopen"),
            Shortcut(keys: "⇧⌘7  ⇧⌘8  ⇧⌘9", action: "In the note, a numbered list, bullets, a checklist"),
            Shortcut(keys: "D", action: "Change the date"),
            Shortcut(keys: "⌫", action: "Move to Trash"),
            Shortcut(keys: "Esc", action: "Stop writing; again, close the details"),
        ]),
        Group(title: "Creating", shortcuts: [
            Shortcut(keys: "⇧⌘N", action: "New list"),
            Shortcut(keys: "⌥⌘N", action: "New section"),
            Shortcut(keys: "⇧⌘E", action: "Export list as Markdown"),
        ]),
    ] }

    /// Use the sidebar names in shortcut order.
    private static func places(_ routes: [AppRoute]) -> String {
        routes.map(NXPlaces.title).joined(separator: ", ")
    }

    var body: some View {
        let style = env.workbench.style
        VStack(spacing: 0) {
            // Under the window's own title. As in the design, the single keys
            // stand down while a line or field has the caret.
            Text("Single keys work when you’re not writing. Esc stops writing.")
                .font(.system(size: NXType.callout))
                .foregroundStyle(NX.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.top, 14)
                .padding(.bottom, 14)
                .overlay(alignment: .bottom) { NXHairline(NX.border) }

            ScrollView {
                // Each group starts at the top of its row, rather than centred
                // beside a longer one with a gap above it.
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: 22, alignment: .top)],
                    alignment: .leading,
                    spacing: 22
                ) {
                    ForEach(groups) { group in
                        VStack(alignment: .leading, spacing: 2) {
                            NXCapsTitle(text: group.title)
                                .padding(.bottom, 6)

                            ForEach(group.shortcuts.filter { !$0.readsDates || env.settings.parsesNaturalLanguageDates }) { shortcut in
                                HStack(spacing: 8) {
                                    Text(shortcut.action)
                                        .font(.system(size: NXType.body))
                                        .foregroundStyle(NX.textSecondary)
                                    Spacer(minLength: 8)
                                    // The design's key hints: monospaced, on a faint key cap,
                                    // line-height 1 inside 2/5 padding.
                                    NXKey(shortcut.keys)
                                        .foregroundStyle(NX.ink)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2 + (NXType.micro - NX.lineHeight(NXType.micro)) / 2)
                                        .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                                .padding(.vertical, 2)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(shortcut.spoken)
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(group.title)
                    }
                }
                .padding(22)
            }
        }
        .frame(minWidth: 640, idealWidth: 820, maxWidth: 900, minHeight: 420, idealHeight: 640, maxHeight: 760)
        .background(NX.card)
        // A window of its own, outside the Next shell's style.
        .environment(\.nextStyle, style)
    }
}
