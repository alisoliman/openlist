//
//  MenuBarView.swift
//  openlist
//

import SwiftData
import SwiftUI

/// The menu bar popover: capture a task and glance at what is due.
struct MenuBarView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" && !$0.isCompleted })
    private var openTasks: [Block]

    @Query(filter: TaskList.availablePredicate)
    private var activeLists: [TaskList]

    var body: some View {
        let style = env.workbench.style
        let due = dueTasks
        VStack(alignment: .leading, spacing: 0) {
            if let focus = env.workbench.focus {
                focusRow(focus)
                hairline
            }
            captureRow
            meetingRow
            hairline

            if due.isEmpty {
                nothingDue(style)
            } else {
                // A plain stack, not a ScrollView: inside a MenuBarExtra window
                // a ScrollView has no intrinsic height and collapses to zero,
                // which hid this whole section. The row count is capped instead,
                // and shared so each group with tasks keeps its heading.
                let overdue = due.filter(Self.isOverdue)
                let today = due.filter { !Self.isOverdue($0) }
                let shown = Self.share(Self.rowLimit, overdue.count, today.count)
                VStack(alignment: .leading, spacing: 1) {
                    section("Overdue", tasks: overdue, showing: shown.first)
                    section("Due today", tasks: today, showing: shown.second)
                }
                .padding(6)
            }

            hairline
            footer
        }
        .frame(width: 320)
        .background(NX.card)
        .environment(\.nextStyle, style)
        .tint(style.controlTint)
    }

    /// Focus shrunk to the menu bar: its task and clock, Pause, and the
    /// way back to the full window.
    private func focusRow(_ focus: NXFocus) -> some View {
        let workbench = env.workbench
        let title = env.store.block(id: focus.taskID)?.displayTitle ?? "Focus"
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: NXType.body, weight: .semibold)).foregroundStyle(NX.ink).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let clock = focus.clock(at: context.now)
                    Text("\(Pomodoro.clock(clock.remaining(at: context.now))) · \(clock.phase == .focus ? "round \(clock.round) of \(Pomodoro.rounds)" : "break")")
                        .font(.system(size: NXType.callout).monospacedDigit())
                        .foregroundStyle(NX.textSecondary)
                        .contentTransition(NXMotion.number(workbench.style))
                }
            }
            Spacer(minLength: 4)
            Button { workbench.toggleFocusPause() } label: {
                Image(systemName: focus.isRunning ? "pause.fill" : "play.fill").font(.system(size: NXGlyph.chip))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(NXIconButtonStyle(size: 28, radius: 8))
            .help(focus.isRunning ? "Pause" : "Resume")
            .accessibilityLabel(focus.isRunning ? "Pause" : "Resume")
            Button {
                workbench.expandFocus()
                openWindow(id: WindowID.main)
                NSApp.activate(ignoringOtherApps: true)
                dismiss()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: NXGlyph.chip))
            }
            .buttonStyle(NXIconButtonStyle(size: 28, radius: 8))
            .help("Open Focus")
            .accessibilityLabel("Open Focus")
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 8))
        .accessibilityElement(children: .contain)
    }

    /// Record meeting, or the one recording and Stop.
    private var meetingRow: some View {
        let meeting = env.workbench.meeting
        return Button {
            if meeting.isActive { meeting.stop() } else { meeting.start() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: meeting.isActive ? "stop.circle" : "waveform")
                    .font(.system(size: NXType.body))
                    .foregroundStyle(meeting.isActive ? NX.deadline : NX.textSecondary)
                    .frame(width: 15)
                if case let .recording(since) = meeting.phase {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("Stop recording · " + Pomodoro.clock(max(0, context.now.timeIntervalSince(since)).rounded(.down)))
                            .font(.system(size: NXType.body).monospacedDigit())
                    }
                } else {
                    Text(meeting.phase == .summarising ? "Summarising the meeting…" : meeting.isActive ? "Stop recording" : "Record meeting")
                        .font(.system(size: NXType.body))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.035), radius: 9,
                                        padding: EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 10),
                                        foreground: NX.ink, hoverForeground: NX.ink))
        .disabled(meeting.phase == .summarising)
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    /// The design's add row (`NXAddRow`), opening Quick Add.
    private var captureRow: some View {
        Button {
            // Before the popover goes, so the card can wait for it to let go of the keyboard.
            QuickCapturePanel.shared.showFromMenuBar(closing: NSApp.currentEvent?.window)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .strokeBorder(NX.ink(0.24), style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2]))
                    .frame(width: 15, height: 15)
                Text("New task…").font(.system(size: NXType.body))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.035), radius: 9,
                                        padding: EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 10),
                                        foreground: NX.textQuaternary, hoverForeground: NX.textTertiary))
        // Named as File ▸ Quick Add…, which it opens. The key only while it
        // opens capture from any app: off, or held by another app, it would
        // promise a key that does nothing.
        .help(QuickCaptureHotKey.shared.isRegistered ? "Quick Add (⌃Space)" : "Quick Add")
        .padding(6)
    }

    /// A small-caps heading with the design's group count, the first
    /// `showing` rows, and the widgets' line for the rest; nothing without tasks.
    @ViewBuilder
    private func section(_ title: String, tasks: [Block], showing: Int) -> some View {
        if !tasks.isEmpty {
            HStack(spacing: 6) {
                NXCapsTitle(text: title)
                Text("\(tasks.count)")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .monospacedDigit()
                Spacer(minLength: 0)
            }
            .padding(EdgeInsets(top: 6, leading: 8, bottom: 4, trailing: 8))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(tasks.prefix(showing))) { task in
                MenuBarTaskRow(block: task)
            }
            if tasks.count > showing {
                // In line with the row titles, past the checkbox.
                Text("+\(tasks.count - showing) more")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .padding(EdgeInsets(top: 3, leading: 32, bottom: 4, trailing: 8))
            }
        }
    }

    /// The widgets' empty state, in the Today widget's words: a green tick
    /// over the serif "All clear".
    private func nothingDue(_ style: NextStyle) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.system(size: NXType.headline, weight: .bold))
                .foregroundStyle(NX.greenText)
                .frame(width: 30, height: 30)
                .background(NX.green.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            Text("All clear")
                .font(style.serifTitles ? NX.serif(21) : .system(size: NXType.headline, weight: .semibold))
                .foregroundStyle(NX.ink)
            Text("Nothing due or overdue today")
                .font(.system(size: NXType.caption, weight: .medium))
                .foregroundStyle(NX.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button("Open Openlist") {
                openWindow(id: WindowID.main)
                NSApp.activate(ignoringOtherApps: true)
            }
            .font(.system(size: NXType.callout, weight: .medium))
            .buttonStyle(NXHoverButtonStyle(radius: 6, padding: EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6),
                                            foreground: NX.textSecondary, hoverForeground: NX.ink))

            Spacer()

            Text("\(InboxPolicy(lists: activeLists).openCount(openTasks)) Inbox · \(activeOpenTasks.count) open")
                .font(.system(size: NXType.caption, weight: .medium))
                .foregroundStyle(NX.textTertiary)
                .monospacedDigit()

            Button {
                ApplicationQuit.request()
            } label: {
                Image(systemName: "power").font(.system(size: NXType.caption, weight: .semibold))
            }
            .buttonStyle(NXHoverButtonStyle(radius: 6, padding: EdgeInsets(top: 5, leading: 5, bottom: 5, trailing: 5),
                                            foreground: NX.ink(0.45), hoverForeground: NX.ink))
            .help("Quit Openlist (⌘Q)")
            .accessibilityLabel("Quit Openlist")
        }
        .padding(6)
    }

    private var hairline: some View {
        NXHairline(NX.border)
    }

    private var activeOpenTasks: [Block] {
        ActiveTaskPolicy(lists: activeLists).tasks(in: openTasks)
    }

    /// Rows the popover shows at most.
    private static let rowLimit = 8

    /// Half of `limit` for each group, a group with fewer tasks lending the
    /// rest to the other.
    private static func share(_ limit: Int, _ first: Int, _ second: Int) -> (first: Int, second: Int) {
        let shownFirst = min(first, limit - min(second, limit / 2))
        return (shownFirst, min(second, limit - shownFirst))
    }

    /// Overdue and due-today work, soonest first.
    private var dueTasks: [Block] {
        activeOpenTasks
            .filter(\.isDueOnOrBeforeToday)
            .sorted { ($0.dueDate ?? .distantPast) < ($1.dueDate ?? .distantPast) }
    }

    /// Due on an earlier day, as the design's Overdue group; a time already
    /// past today stays under Today, as it does on the rows.
    private static func isOverdue(_ task: Block) -> Bool {
        task.dueDate.map { NXFormat.dayOffset($0) < 0 } ?? false
    }
}

/// A compact task row inside the menu bar popover, like the details card's
/// subtask rows, with the time and due chips rows show and the rows' density.
struct MenuBarTaskRow: View {
    let block: Block

    @Environment(AppEnvironment.self) private var env
    @Environment(\.openWindow) private var openWindow
    @Environment(\.nextStyle) private var style
    @State private var hovering = false

    var body: some View {
        // SwiftUI may update this row after a saved deletion, before its
        // parent removes it. Never read persisted fields on that old model.
        if block.modelContext != nil, !block.isDeleted { row }
    }

    private var row: some View {
        // Through the window's own completion, as a row's tick: the dwell,
        // in which a second click takes it back, running work paused, and
        // Undo after.
        let closing = env.workbench.closing[block.id]
        return HStack(spacing: 9) {
            NXCheckbox(filled: block.isCompleted || closing != nil, closing: closing, priority: block.priority,
                       title: block.displayTitle, size: 15) {
                // Made outside the window, as a widget's tick, it leaves the
                // window's selection as it was.
                if closing != nil { env.workbench.cancelClosing([block.id]) }
                else { env.workbench.complete([block.id], clearsSelection: false) }
            }

            // The rest of the row opens the task, a button Tab reaches with
            // Keyboard navigation on.
            Button(action: open) {
                HStack(spacing: 9) {
                    Text(block.displayTitle)
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 6) {
                        ForEach(dueChips) { NXChip(chip: $0) }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(block.displayTitle)")
        }
        .padding(.vertical, style.rowVerticalPadding)
        .padding(.horizontal, 8)
        .background(hovering ? NX.ink(0.04) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    /// The rows' own priority meter and due chip (`NXRowChips`): the
    /// meter is where an open task's priority shows, as its ring doesn't;
    /// the due chip is its day and time in one, and only an earlier day
    /// reads as late.
    private var dueChips: [NXChipModel] {
        NXRowChips.chips(for: block, options: NXRowOptions(showList: false),
                         library: NextLibrary(lists: [], sections: [], labels: [], tasks: []), workbench: env.workbench)
            .filter { ["priority", "due"].contains($0.id) }
    }

    /// As a search hit opens a task: on its list's screen, the Inbox's being
    /// triage, focused and in its details, over a window cleared for it.
    private func open() {
        openWindow(id: WindowID.main)
        NSApp.activate(ignoringOtherApps: true)
        env.prepareForArrival()
        let workbench = env.workbench
        let id = block.id
        if let list = env.store.list(id: block.listID) { workbench.go(workbench.route(for: list)) }
        // Once the new screen is up, so it scrolls to the row.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { workbench.inspect(id) }
    }
}
