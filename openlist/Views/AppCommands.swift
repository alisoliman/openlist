//
//  AppCommands.swift
//  openlist
//

import SwiftData
import SwiftUI

/// Context-aware macOS commands; capture is available from every screen.
struct AppCommands: Commands {
    let env: AppEnvironment

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some Commands {
        // Installed here, which SwiftUI builds as the app starts, whether or
        // not a window opens: a reminder or nudge clicked in a session whose
        // window never appeared opens it, and the palette opens Keyboard
        // Shortcuts.
        let _ = installOpeners()
        // Each Task item reads the same targets, so resolve them once per update:
        // a single target on its own, more in one fetch, for the titles.
        let targets = taskTargetIDs
        let single = singleTask(among: targets)
        let tasks = targets.count == 1 ? (single.map { [$0] } ?? []) : fetchTasks(targets)
        // The words, keys and enabled states the Task and View items share
        // with ⌘K (`NXCommandAction`, `NXAppCommand`). A done task has no
        // date to change: the date items are off when every target is done,
        // as the date panel refuses them.
        let state = NXCommandState(env: env, targets: tasks)
        // What acts on the window stands down under a sheet, New Task… with
        // it, so nothing changes behind the question the sheet asks.
        let waits = env.mainWindowHasSheet

        // Openlist ▸ Settings… opens the Settings window.
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { showSettings() }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(waits)
        }
        // File ▸ replaces the template "New Window" with task and list creation.
        CommandGroup(replacing: .newItem) {
            command(.newTask, state, inWindow: true)
                .disabled(env.mainWindowHasSheet)

            // Open capture takes ⌥⌘R itself, to stop listening. Not ⌥⌘V, the
            // system's Paste Style (Keyboards › Standard keyboard shortcuts).
            Button("New Tasks by Voice…") { inMainWindow { env.presentVoiceCapture() } }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(env.mainWindowHasSheet)

            // A meeting recorded on this Mac, made into notes in the Inbox (MacMeeting).
            command(.recordMeeting, state)

            command(.newList, state, inWindow: true)
                .disabled(waits)

            Button("New Section") { inMainWindow { env.workbench.createSection() } }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(waits)

            Divider()

            // Held by another app, ⌃Space opens that app's feature even over
            // Openlist, so the menu doesn't promise it, as the menu bar's key
            // cap doesn't. Off, it still opens Quick Capture from here.
            Button("Quick Capture…") { QuickCapturePanel.shared.show() }
                .keyboardShortcut(QuickCaptureHotKey.shared.failure == .taken
                    ? nil : KeyboardShortcut(.space, modifiers: [.control]))
        }

        // The list on show, only while the main window is key, as Task and
        // Format are: closed, it would export a list no one can see, and
        // its tray would go unseen.
        CommandGroup(after: .newItem) {
            Divider()
            Button("Export List as Markdown…") { exportCurrentList() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!env.isMainWindowKey || waits || shownListID == nil)
            // Trash's Hold to Empty Trash, for the keyboard, asking first as
            // a click on it does. Off with nothing in Trash.
            Button("Empty Trash…") { inMainWindow { env.confirmsEmptyingTrash = true } }
                .disabled(waits || !hasTrash)
        }

        // Edit ▸ find.
        CommandGroup(after: .textEditing) {
            Divider()
            // ⌘K, as the sidebar's Search field says: search and every
            // command. ⌘F still finds too, and ⇧⌘K opens it as well.
            Button("Search") { inMainWindow { env.navigator.isSearchOpen = true } }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(waits)
            // Settings › General no longer has it (MacSettings): beside the
            // text system's own Substitutions, as it changes what's typed.
            Toggle("Read Dates as You Type", isOn: Bindable(env.settings).parsesNaturalLanguageDates)
        }

        // Format ▸ inline styling. These actions travel the responder chain to
        // the focused block editor, which implements the selectors itself.
        // They style selected text, so they're on only while a line in the
        // main window has some (SwiftUI's items skip AppKit's validation).
        let formats = env.isMainWindowKey && InlineFormatting.shared.hasSelection
        CommandMenu("Format") {
            Button("Bold") { sendToResponder("toggleBold:") }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(!formats)
            Button("Italic") { sendToResponder("toggleItalic:") }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(!formats)
            Button("Strikethrough") { sendToResponder("toggleStrikethrough:") }
                .keyboardShortcut("x", modifiers: [.command, .shift])
                .disabled(!formats)
            // No key equivalent: ⌘E is the system's Use Selection for Find,
            // and the usual stand-in, ⇧⌘C, shows the Colors window
            // (Keyboards › Standard keyboard shortcuts). Backticks typed
            // around the words make code too.
            Button("Inline Code") { sendToResponder("toggleInlineCode:") }
                .disabled(!formats)
            Button("Add Link…") { sendToResponder("promptForLink:") }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(!formats)

            Divider()

            Button("Indent") { env.send(.indent) }
                .keyboardShortcut("]", modifiers: [.command, .option])
                .disabled(!hasDocumentContext || !hasBlockSelection)
            Button("Outdent") { env.send(.outdent) }
                .keyboardShortcut("[", modifiers: [.command, .option])
                .disabled(!hasDocumentContext || !hasBlockSelection)
            Button("Move Up") { env.send(.moveUp) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(!hasDocumentContext || !hasBlockSelection)
            Button("Move Down") { env.send(.moveDown) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(!hasDocumentContext || !hasBlockSelection)
        }

        // Task ▸ everything that acts on the current targets, named as ⌘K
        // and the row menu name it. Items that open one task's details need
        // exactly one; the rest take every target. The design's single keys
        // (E, T, M, P, F, D) stay off the menu, since a menu key equivalent
        // would fire while typing; ⌘K and ⌘/ show them. The keys here carry
        // ⌘ for the same reason: AppKit matches them before the text view,
        // and ⌃T, ⌃D or ⌃L would take its transpose, delete forward and
        // centre-the-line keys from the line being written.
        CommandMenu("Task") {
            taskItem(.done, state) { env.send(.toggleCompletion) }
            // ⌘↩ finishes a note being written in the list document or the
            // details, as the design's does. A disabled item leaves the key
            // to the note, where an enabled one would take it first. On the
            // task the details card shows, ⌘↩ completes it (`NextKeyHandler`).
            taskItem(.openDetails, state) { env.send(.openDetails) }
                .disabled(env.workbench.isWritingDetailsNote)
            // The note is written in the details: ⇧↩ from a row or a line
            // being written, which can't be a key here, as a menu would take
            // it from every text field.
            Button(single.map { $0.note.isEmpty } ?? true ? "Add Note" : "Edit Note") {
                if let single { env.workbench.writeNote(single.id) }
            }
                .disabled(single == nil || env.workbench.isWritingDetailsNote)
            // The task the details show, or the one target, in a window of its own.
            Button(NXCommandAction.openInWindow.menuTitle(state)) {
                if let id = env.workbench.inspectedTaskID ?? single?.id { env.workbench.openInWindow(id) }
            }
                .keyboardShortcut(NXCommandAction.openInWindow.menuShortcut)
                .disabled(!env.isMainWindowKey || (env.workbench.inspectedTaskID == nil && single == nil))

            Divider()

            // When it's for, then the deadline: "Due" is only ever a deadline.
            taskItem(.today, state) { env.send(.setDueToday) }
            taskItem(.tonight, state) { act { env.workbench.scheduleTonight($0) } }
            taskItem(.tomorrow, state) { act { env.workbench.schedule($0, offset: 1) } }
            taskItem(.someday, state) { act { NXCommandPanel.perform(.someday, on: $0, env: env) } }
            taskItem(.changeDate, state) { env.send(.pickDueDate) }
            taskItem(.clearDate, state) { env.send(.clearDueDate) }
            taskItem(.deadline, state) { act { NXCommandPanel.perform(.deadline, on: $0, env: env) } }

            Divider()

            // Both skip completed tasks, so they're off when every target is done.
            taskItem(.planToday, state) { act { env.workbench.plan($0) } }
            taskItem(.findSlot, state) { act { env.workbench.fit($0) } }
            // Today's own, as its toolbar's ⋯ had them: every task Today holds.
            Button("Fit Today into Calendar") { inMainWindow { env.workbench.fitToday() } }
                .disabled(waits)
            Button("Move Late Tasks to Today") { inMainWindow { env.workbench.moveLateToToday() } }
                .disabled(waits)

            Divider()

            // The work under way, as Focus and the menu bar's panel do it:
            // Start Focus starts the target (switching from any other), and
            // the rest act on the work in hand, a failure in the tray.
            taskItem(.startFocus, state) { act { env.workbench.openFocus(on: $0[0]) } }
            Button(env.workbench.isWorkPaused ? "Resume" : "Pause") { env.workbench.toggleWorkPause() }
                .disabled(waits || env.workbench.workTask == nil)
            Button("Stop") { env.workbench.stopWork() }
                .disabled(waits || env.workbench.workTask == nil)
            Button("Complete Current Task") { env.workbench.finishWork() }
                .disabled(waits || env.workbench.workTask == nil)

            if env.showsAgents {
                Divider()
                taskItem(.handOff, state) { act { env.handOffSelection($0) } }
                if env.handoffs.isOn {
                    taskItem(.handOffHow, state) { act { env.handOffSelection($0, choosing: true) } }
                }
            }

            Divider()

            // As the row menu's, for the inspected task too, whose row may be
            // on no screen: the keyboard's way to them with no pointer.
            Button("Copy Link") { act { env.copyLink(to: .task($0[0])) } }
                .disabled(single == nil)
            Button("Copy Text") { act { env.workbench.copyText($0[0]) } }
                .disabled(single == nil)
            Button("Copy Content and Subtasks") { act { env.workbench.copyContent($0[0]) } }
                .disabled(single == nil)

            Divider()

            Button("Add Label…") { env.send(.pickLabel) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(single == nil)
            Button("Clear Labels") { env.send(.clearLabels) }
                .keyboardShortcut("l", modifiers: [.command, .option, .shift])
                .disabled(targets.isEmpty)
            // F flags a row, the one flag; there is no menu key, as ⇧⌘S is
            // the system's Save As (Keyboards › Standard keyboard shortcuts).
            taskItem(.flag, state) { env.send(.toggleStar) }
            Menu("Move To") {
                // The lists the window last drew, only while there is something to move.
                if !targets.isEmpty {
                    ForEach(env.workbench.drawnLibrary.lists, id: \.id) { list in
                        NXListMenuButton(list: list) { act { env.workbench.move($0, to: list.id) } }
                    }
                }
            }
            .disabled(targets.isEmpty)

            Divider()

            Button("Duplicate") { act { env.workbench.duplicate($0[0]) } }
                .disabled(single == nil)
            Button("Use as Template…") { act { env.templateCopyRequest = TemplateCopyRequest(source: .task($0[0])) } }
                .disabled(single == nil)

            Divider()

            // Deliberately no key equivalent: AppKit matches menu shortcuts
            // before the text view sees the event, so ⌘⌫ here would delete the
            // task instead of the line the user was editing.
            Button(NXCommandAction.trash.menuTitle(state), role: .destructive) { env.send(.deleteSelection) }
                .disabled(!NXCommandAction.trash.isEnabled(state))
        }

        // List ▸ the list on show's own commands, the same and in the same
        // order as its "…" menu and a right-click on it elsewhere: the menu
        // bar holds every command, even those offered elsewhere too (The
        // menu bar › App-specific menus). Only while the main window is key,
        // as Export List is. With no list on show the menu stays, its
        // commands dimmed, so it still says what it holds (Menus › Labels).
        // Rename is the page's own, in place in its header, so it isn't here.
        CommandMenu("List") {
            if let list = env.store.list(id: shownListID) {
                NXListMenu(list: list, surface: .page)
                    .environment(env)
                    .environment(\.nextLibrary, env.workbench.drawnLibrary)
                    .disabled(!env.isMainWindowKey || waits)
            } else {
                NXListMenuUnavailable()
            }
        }

        // View ▸ what's shown, then the places in shortcut order, ⌘1–⌘5
        // as the routes number them (`AppRoute.numbered`).
        CommandGroup(before: .sidebar) {
            // Lists and Today show what's done in place, or not; Settings ›
            // General no longer has it (MacSettings).
            toggle(.showCompleted, state)
            Divider()
            // Today's view, as its toolbar had it: off Today, they go there
            // to show what they changed, as ⌘K's do.
            toggle(.groupTodayByList, state)
                .disabled(waits)
            toggle(.showOnlyFlagged, state)
                .disabled(waits)
            toggle(.showDoneToday, state)
                .disabled(waits)
            Divider()
            ForEach(AppRoute.numbered, id: \.self) { route in
                Button(NXPlaces.title(route)) { inMainWindow { env.workbench.goToPlace(route) } }
                    .keyboardShortcut(KeyEquivalent(Character(String(route.commandNumber ?? 0))), modifiers: .command)
                    .disabled(waits)
            }
            Button("Activity") { inMainWindow { env.workbench.go(.activity) } }
                .disabled(waits)
            // Every change saved, which Activity's page no longer draws.
            command(.changes, state, inWindow: true)
                .disabled(waits)
            Button("Trash") { inMainWindow { env.workbench.go(.trash) } }
                .disabled(waits)
            Divider()

            Button("Back") { inMainWindow { env.navigator.goBack() } }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(waits || !env.navigator.canGoBack)
            Button("Forward") { inMainWindow { env.navigator.goForward() } }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(waits || !env.navigator.canGoForward)

            Divider()

            Button(env.workbench.showsSidebar ? "Hide Sidebar" : "Show Sidebar") { inMainWindow { env.workbench.toggleSidebar() } }
                .keyboardShortcut("\\", modifiers: .command)
                .disabled(waits)
            // Today's schedule slides in from the right on its own spring,
            // and out again.
            command(.schedule, state, inWindow: true)
                .disabled(waits)
            // The details card beside the screen, on the key the system gives
            // an inspector (Keyboards › Standard keyboard shortcuts). Closed,
            // they open on the one target, as Task ▸ Open Details does.
            let showsDetails = env.workbench.inspectedTaskID != nil
            Button(showsDetails ? "Hide Details" : "Show Details") {
                if env.workbench.inspectedTaskID == nil { env.send(.openDetails) } else { inMainWindow { env.navigator.closeTask() } }
            }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(showsDetails ? waits : single == nil || env.workbench.isWritingDetailsNote)

            Divider()

            // The Calendar's range, stepped as its header's arrows and Today
            // step it, while it's on show.
            let onCalendar = !waits && env.navigator.route == .calendar
            Picker("Calendar View", selection: Bindable(env.workbench).calendarDisplay) {
                ForEach(CalendarDisplay.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .disabled(!onCalendar)
            let calendarDay = env.workbench.calendarDisplay == .day
            Button(calendarDay ? "Previous Day" : "Previous Week") { inMainWindow { env.workbench.stepCalendar(by: -1) } }
                .disabled(!onCalendar)
            Button(calendarDay ? "Next Day" : "Next Week") { inMainWindow { env.workbench.stepCalendar(by: 1) } }
                .disabled(!onCalendar)
            Button("Jump to Today") { inMainWindow { env.workbench.selectCalendarDate(.now, now: .now) } }
                .disabled(!onCalendar || env.workbench.calendarAnchor == nil)
            // The Calendar's hours, as a pinch zooms them.
            Button("Zoom In") { env.workbench.zoomCalendar(by: 1) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(!onCalendar || env.workbench.calendarDisplay == .agenda || env.workbench.calendarHourHeight >= NXCal.hourHeights.upperBound)
            Button("Zoom Out") { env.workbench.zoomCalendar(by: -1) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!onCalendar || env.workbench.calendarDisplay == .agenda || env.workbench.calendarHourHeight <= NXCal.hourHeights.lowerBound)

            Divider()

            Button("Expand All") { env.send(.expandAll) }
                .disabled(!hasDocumentContext || waits)
            Button("Collapse All") { env.send(.collapseAll) }
                .disabled(!hasDocumentContext || waits)

            Divider()
        }

        // A reference to keep beside the window, which ⌘/ shows and hides.
        CommandGroup(replacing: .help) {
            Button(NXAppCommand.shortcuts.menuTitle(state)) {
                if env.isShowingShortcuts { dismissWindow(id: WindowID.shortcuts) } else { openWindow(id: WindowID.shortcuts) }
            }
            .keyboardShortcut(NXAppCommand.shortcuts.menuShortcut)

            Divider()
            Link("Openlist Guides", destination: ProjectLinks.guides)
            Link("What’s New", destination: ProjectLinks.releases)
            Link("Report a Problem", destination: ProjectLinks.newIssue)
            Divider()
            Link("Privacy Policy", destination: ProjectLinks.privacy)
            Link("Source Code", destination: ProjectLinks.repository)
        }
    }

    /// The main window's opener, for a reminder or nudge clicked with the
    /// window closed, and Keyboard Shortcuts', for the palette.
    private func installOpeners() {
        env.openMainWindow = { [openWindow] in openWindow(id: WindowID.main) }
        env.showShortcuts = { [openWindow] in openWindow(id: WindowID.shortcuts) }
        env.workbench.openTaskWindow = { [openWindow] in openWindow(id: WindowID.task, value: $0) }
    }

    /// What the Task menu acts on, only while the main window is key: the
    /// tasks the commands it sends would reach. The Next screens run them on
    /// the workbench targets (selection, focused row, inspected task), as
    /// `RootView.handleGlobalCommand` does; a list document on its own, the
    /// line being written first.
    private var taskTargetIDs: [UUID] {
        guard env.isMainWindowKey, !env.navigator.isSearchOpen, !env.mainWindowHasSheet else { return [] }
        guard let active = env.activeDocument else { return env.workbench.targetIDs }
        // Only the document that claimed them runs the commands.
        guard let document = env.workbench.document, document.document == active else { return [] }
        return document.commandTaskIDs
    }

    /// The only target, when it is a task.
    private func singleTask(among ids: [UUID]) -> Block? {
        guard ids.count == 1, let task = env.store.block(id: ids[0]), task.isTask else { return nil }
        return task
    }

    /// A task's action, as ⌘K names, keys and enables it.
    private func taskItem(_ action: NXCommandAction, _ state: NXCommandState, run: @escaping () -> Void) -> some View {
        Button(action.menuTitle(state), action: run)
            .keyboardShortcut(action.menuShortcut)
            .disabled(!action.isEnabled(state))
            .help(action.help ?? "")
    }

    /// An app command, as ⌘K names and keys it; `inWindow` runs it in the
    /// main window, opening it again if it was closed.
    private func command(_ command: NXAppCommand, _ state: NXCommandState, inWindow: Bool = false) -> some View {
        Button(command.menuTitle(state)) {
            if inWindow { inMainWindow { command.run(env: env) } } else { command.run(env: env) }
        }
        .keyboardShortcut(command.menuShortcut)
    }

    /// One of ⌘K's toggles, ticked while on.
    private func toggle(_ command: NXAppCommand, _ state: NXCommandState) -> some View {
        Toggle(command.menuTitle(state), isOn: Binding(get: { command.isOn(state) ?? false },
                                                       set: { _ in inMainWindow { command.run(env: env) } }))
    }

    /// The target tasks in one fetch.
    private func fetchTasks(_ ids: [UUID]) -> [Block] {
        guard !ids.isEmpty else { return [] }
        let descriptor = FetchDescriptor<Block>(predicate: #Predicate { ids.contains($0.id) && $0.trashID == nil })
        return ((try? env.store.context.fetch(descriptor)) ?? []).filter(\.isTask)
    }

    /// Runs a Workbench action on the targets as they are when the item is
    /// chosen, after the list document's line being written, as its own step:
    /// the order a command the document receives runs in.
    private func act(_ body: ([UUID]) -> Void) {
        env.workbench.document?.commitLine()
        let ids = env.workbench.tasks(taskTargetIDs).map(\.id)
        guard !ids.isEmpty else { return }
        body(ids)
    }

    private var hasBlockSelection: Bool {
        guard !env.navigator.isSearchOpen else { return false }
        if env.navigator.selection.count == 1, env.navigator.selection.contains(where: { env.store.block(id: $0) != nil }) {
            return true
        }
        // The list document's rows are focused and selected on the workbench.
        return !env.workbench.targetIDs.isEmpty
    }

    /// A list document on show in the main window, only while it is key, as
    /// Task and Format's styles are: closed, no document is left to take the
    /// command, though it stays the active one.
    private var hasDocumentContext: Bool {
        env.isMainWindowKey && env.activeDocument != nil && env.navigator.documentOwnsEditorCommands
    }

    /// Whether anything is in Trash, a trashed task or list, read in a count
    /// that stops at the first.
    private var hasTrash: Bool {
        var blocks = FetchDescriptor<Block>(predicate: #Predicate { $0.trashID != nil })
        blocks.fetchLimit = 1
        var lists = FetchDescriptor<TaskList>(predicate: #Predicate { $0.trashID != nil })
        lists.fetchLimit = 1
        let context = env.store.context
        return ((try? context.fetchCount(blocks)) ?? 0) + ((try? context.fetchCount(lists)) ?? 0) > 0
    }

    // MARK: - Actions

    /// Dispatches a formatting action down the responder chain to whichever
    /// block editor currently has focus.
    private func sendToResponder(_ selectorName: String) {
        NSApp.sendAction(Selector((selectorName)), to: nil, from: nil)
    }

    /// The Settings window. With the main window key, NextKeyMonitor takes
    /// ⌘, before the menu does.
    private func showSettings() {
        inMainWindow { env.workbench.go(.settings) }
    }

    /// Runs `body` in the main window, opening it again if it was closed, and
    /// brings Openlist forward: what these items show is that window's, and
    /// would otherwise wait unseen until it opened again.
    private func inMainWindow(_ body: () -> Void) {
        openWindow(id: WindowID.main)
        body()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The list on show: a list's page, or the Inbox as triage or as its
    /// document, which is routed as `.inbox`.
    private var shownListID: UUID? {
        env.navigator.route == .inbox ? env.navigator.inboxListID : env.navigator.route.listID
    }

    private func exportCurrentList() {
        guard
            let listID = shownListID,
            let list = env.store.list(id: listID)
        else { return }
        env.workbench.exportMarkdown(list)
    }
}
