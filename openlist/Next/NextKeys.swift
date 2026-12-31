//
//  NextKeys.swift
//  openlist
//
//  One keyboard handler for the main window. Menu shortcuts stay with
//  AppCommands; this covers the overlays and the single-key map.
//

import AppKit
import SwiftUI

/// Installs the key monitor for the window it lives in.
struct NextKeyMonitorHost: NSViewRepresentable {
    @Environment(AppEnvironment.self) private var env
    let library: NextLibrary
    let overlays: NXOverlayState

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.view = view
        context.coordinator.install()
        overlays.host = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.env = env
        context.coordinator.library = library
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: NextKeyHandler) {
        coordinator.uninstall()
    }

    func makeCoordinator() -> NextKeyHandler { NextKeyHandler(env: env, library: library, overlays: overlays) }
}

@MainActor
final class NextKeyHandler {
    var env: AppEnvironment
    var library: NextLibrary
    let overlays: NXOverlayState
    weak var view: NSView?
    private var monitor: Any?
    private var clickMonitor: Any?
    private var backgroundObservers: [NSObjectProtocol] = []
    /// Keys pressed while a document, note or reply takes focus, in order.
    private var heldKeys: [NSEvent] = []
    private var heldReply: HandoffCenter.ReplyRequest?
    /// Whether an action key with nothing to act on has said how to focus a row.
    private var hintedFocus = false

    init(env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) {
        self.env = env
        self.library = library
        self.overlays = overlays
    }

    func install() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let handled = MainActor.assumeIsolated { self.handle(event) }
            return handled ? nil : event
        }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            guard let self else { return event }
            let stepped = MainActor.assumeIsolated {
                self.cancelPendingShortcuts()
                if event.type == .leftMouseDown { self.releaseForeignFocus(for: event) }
                return event.type == .otherMouseDown && self.stepHistory(for: event)
            }
            return stepped ? nil : event
        }
        // A menu or a switch to another window can take the keyboard
        // somewhere this monitor no longer sees.
        let ends: @Sendable (Notification) -> Void = { [weak self] note in
            let window = (note.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self else { return }
                if let window, window != self.view?.window.map(ObjectIdentifier.init) { return }
                self.cancelPendingShortcuts()
            }
        }
        backgroundObservers = [
            NotificationCenter.default.addObserver(forName: NSPopover.willShowNotification, object: nil, queue: .main) { [weak self] note in
                guard let popover = note.object as? NSPopover else { return }
                MainActor.assumeIsolated {
                    self?.cancelPendingShortcuts()
                    self?.env.workbench.presentedPopover = popover
                }
            },
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main, using: ends),
            NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: ends),
            NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.cancelPendingShortcuts()
                }
            },
        ]
    }

    func uninstall() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        backgroundObservers.forEach(NotificationCenter.default.removeObserver)
        monitor = nil
        clickMonitor = nil
        backgroundObservers = []
    }

    private enum Key {
        static let enter: UInt16 = 36, keypadEnter: UInt16 = 76, tab: UInt16 = 48, escape: UInt16 = 53, space: UInt16 = 49
        static let delete: UInt16 = 51, forwardDelete: UInt16 = 117
        static let left: UInt16 = 123, right: UInt16 = 124, down: UInt16 = 125, up: UInt16 = 126
    }

    // MARK: Dispatch

    /// True when the event was handled and should not travel further.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window = view?.window, event.window === window, window.attachedSheet == nil,
              NSApp.modalWindow == nil, env.workbench.presentedPopover?.isShown != true else { return false }
        let workbench = env.workbench
        let navigator = env.navigator
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.keyCode
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let responder = window.firstResponder
        let isEditingText = responder is NSText || responder is NSTextView
        let isComposing = (responder as? NSTextInputClient)?.hasMarkedText() == true
        let isEnter = key == Key.enter || key == Key.keypadEnter

        // A line change, Edit Note, ⇧↩ or H can move the keyboard.
        // Keep the first letters out of the old field and the single-key map.
        if !flags.contains(.command), !heldKeys.isEmpty || isAwaitingKeyboard(in: window) {
            heldKeys.append(event)
            if heldKeys.count == 1 {
                heldReply = pendingReply
                releaseHeldKeys(in: window, since: .now, reply: heldReply)
            }
            return true
        }

        // Focus over the window: Space presses Pause, unless one of its
        // controls has the keyboard and takes Space itself; Esc shrinks it to
        // the menu bar; Tab, Return and the arrows reach its controls; the
        // rows' single keys wait behind it.
        if let focus = workbench.focus, !focus.shrunk, !flags.contains(.command) {
            if key == Key.tab || isEnter || [Key.left, Key.right, Key.up, Key.down].contains(key) { return false }
            if key == Key.space && flags.isEmpty {
                guard !workbench.focusControlHasKeyboard else { return false }
                if !event.isARepeat {
                    workbench.focusSpacePressed = true
                    workbench.toggleFocusPause()
                    workbench.after(110, key: "focusSpace") { $0.focusSpacePressed = false }
                }
            } else if key == Key.escape {
                workbench.shrinkFocus()
            }
            return true
        }

        // What hangs from a task being handed off: Return goes on, 1–4 answer, Esc lets it go.
        if NXHandoffKeys.handle(event, env: env) { return true }

        // "Changed on two devices" over the window takes its keys first.
        if env.syncConflicts.offered != nil, !flags.contains(.command) { return NXConflictKeys.handle(key, env: env) }

        // The date panel takes its keys first: Esc closes it; with its type
        // box idle, 1–7 pick the next days, ⌫ clears and a letter starts typing.
        if let panel = workbench.datePanel, NXDatePanelAnchor.shows(panel.anchor, inTaskWindowOf: nil) {
            return Self.handleDatePanel(event, workbench: workbench, editing: isEditingText)
        }

        // ⇧⌘K, the Actions palette's key before ⌘K took its commands, opens
        // ⌘K too, and closes it.
        if flags == [.command, .shift] && chars == "k" {
            navigator.isSearchOpen.toggle()
            return true
        }
        // ⌘F, Search's key before ⌘K took it, still finds.
        if flags == .command && chars == "f" && !isEditingText {
            navigator.isSearchOpen = true
            return true
        }

        // A G chord only waits for a plain key; anything else lets it go,
        // and Esc lets it go before it closes anything else.
        if workbench.gPressedAt != nil {
            if !(flags.isEmpty || flags == .shift) || isEditingText || navigator.isSearchOpen {
                workbench.endGoChord()
            } else if key == Key.escape {
                let pending = workbench.awaitsGoKey
                workbench.endGoChord()
                if pending { return true }
            }
        }

        // The Settings window, wherever focus is and over ⌘K.
        if flags == .command && chars == "," {
            overlays.willNavigate()
            workbench.go(.settings)
            return true
        }

        if navigator.isSearchOpen {
            guard !isComposing else { return false }
            // Openlist's answer under the field: Esc puts it away first, and
            // Return, with the results gone, waits for something typed.
            if workbench.ask.isShown {
                if key == Key.escape && flags.isEmpty {
                    workbench.ask.dismiss()
                    return true
                }
                if isEnter { return true }
            }
            return handleCommand(key)
        }

        if key == Key.escape, flags.isEmpty, workbench.showsUpcomingOutline {
            workbench.showsUpcomingOutline = false
            return true
        }

        // Undo while a list document line is being written: once the line's
        // edit has changed more than its text, Undo takes the whole edit back.
        if flags == .command, chars == "z", isEditingText { workbench.document?.prepareForUndo() }

        // The new-task row's title or note (MacNewTask): ↵ adds and opens
        // the next row, ⇧↵ adds and opens the task, esc closes it, ⌘↓ and
        // ⌘↑ go to the note and back, and lines pasted add a task each.
        if isEditingText, !isComposing, workbench.shownNewTask != nil, let field = workbench.newTaskDraft.field,
           let handled = handleNewTask(event, field: field, key: key, flags: flags, chars: chars, responder: responder) {
            return handled
        }

        // Every other text field and the document editor keep their keys.
        if isEditingText { return false }
        // So do controls and views outside the shell's own hosting view, such
        // as pickers and date fields.
        if isForeign(responder) { return false }

        // ⌘↩ completes the task the details card shows, or reopens it, as
        // its footer says, while its row or the card has the keys.
        if flags == .command, isEnter, workbench.selection.isEmpty, let open = workbench.inspectedTaskID,
           workbench.detailsHaveKeys || workbench.focusID == nil || workbench.focusID == open {
            // On one an agent brought back, the details go on to the next.
            if env.handoffs.item(open) != nil { env.handoffs.complete(open) } else { workbench.toggleCompletion([open]) }
            return true
        }

        if flags == .command {
            switch chars {
            // The View menu may still have the history from before ⌘K opened a page.
            case "[":
                navigator.goBack()
                return true
            case "]":
                navigator.goForward()
                return true
            case "z":
                workbench.undoLast()
                return true
            case "a":
                // Not while File all is filing the captures it would select.
                if navigator.route == .inbox, workbench.isFilingAllCaptures { return true }
                guard !workbench.visibleIDs.isEmpty else { return false }
                workbench.selectAllVisible()
                announce(selectedCount)
                return true
            default:
                return false
            }
        }
        guard flags.isEmpty || flags == .shift else { return false }
        // A held key repeats only the keys that move. An action repeated would
        // act again on whatever the last left focused, as a held Backspace
        // would trash the inspected task once its empty line had gone.
        if event.isARepeat, Self.unrepeated.contains(key) || Self.actionKeys.contains(chars) || chars == "/" || Int(chars) != nil {
            return true
        }
        return handleSingleKey(key: key, chars: chars, shift: flags == .shift)
    }

    /// The same shortcuts belong to the date panel in either window.
    /// Returning false passes a key to the focused control, never to the row.
    static func handleDatePanel(_ event: NSEvent, workbench: Workbench, editing: Bool) -> Bool {
        let key = event.keyCode
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        // The schedule editor owns its text fields and calendar. Escape goes
        // back one level. A digit here never schedules the underlying task.
        if workbench.datePanel?.schedule != nil {
            guard key == Key.escape else { return false }
            workbench.datePanel?.schedule = nil
            return true
        }
        if key == Key.escape {
            workbench.closeDatePanel()
            return true
        }
        if flags.contains(.command) || editing || key == Key.tab { return false }
        if key == Key.space && focusesControl() { return false }
        if workbench.datePanel?.timeDraft != nil {
            if key == Key.enter || key == Key.keypadEnter {
                workbench.applyDatePanelHighlight()
                return true
            }
            return false
        }
        let chars = event.charactersIgnoringModifiers ?? ""
        if event.isARepeat && ![Key.left, Key.right, Key.up, Key.down].contains(key) { return true }
        if let digit = Int(chars), (1...7).contains(digit), flags.isEmpty {
            workbench.pickDatePanelDay(digit)
            return true
        }
        if key == Key.delete || key == Key.forwardDelete {
            workbench.clearDatePanel()
            return true
        }
        // D again closes it, as it opened it.
        if chars.lowercased() == "d", flags.isEmpty || flags == .shift {
            workbench.closeDatePanel()
            return true
        }
        switch key {
        case Key.left: workbench.moveDatePanelHighlight(by: -1); return true
        case Key.right: workbench.moveDatePanelHighlight(by: 1); return true
        case Key.up: workbench.moveDatePanelHighlight(by: -7); return true
        case Key.down: workbench.moveDatePanelHighlight(by: 7); return true
        case Key.enter, Key.keypadEnter: workbench.applyDatePanelHighlight(); return true
        default: break
        }
        // A letter, a digit past 7 or a colon starts the type box off.
        if let typed = event.characters, !typed.isEmpty,
           typed.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == ":" || $0 == " " }) {
            workbench.datePanelSeed = NXDatePanelSeed(text: typed)
            return true
        }
        // Nothing else reaches the rows behind it.
        return true
    }

    /// Whether VoiceOver and Full Keyboard Access's focus is on a control
    /// Space presses: a button, checkbox, pop-up or menu button, radio
    /// button or disclosure.
    static func focusesControl() -> Bool {
        guard let element = NSApp.accessibilityFocusedUIElement as? NSAccessibilityProtocol else { return false }
        let pressed: Set<NSAccessibility.Role> = [.button, .checkBox, .popUpButton, .menuButton, .radioButton,
                                                  .disclosureTriangle]
        return pressed.contains(element.accessibilityRole() ?? .unknown)
    }

    /// Lines pasted as one: each line's words, a space between.
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Keys whose repeats the single-key map ignores.
    private static let unrepeated: Set<UInt16> = [Key.delete, Key.forwardDelete, Key.enter, Key.keypadEnter,
                                                  Key.space, Key.tab, Key.escape]

    /// H can open the details and their message field in the same keystroke.
    private var pendingReply: HandoffCenter.ReplyRequest? {
        guard let request = env.handoffs.replyRequest, request.recent, isCurrentReply(request) else { return nil }
        return request
    }

    private func isCurrentReply(_ request: HandoffCenter.ReplyRequest) -> Bool {
        guard let task = env.workbench.inspectedTaskID else { return false }
        switch request.field {
        case .request(let id):
            return task == id && env.chatGPT.connected && !env.handoffs.hasDraft(id) && env.handoffs.live[id] == nil
        case .assignment(let id):
            return env.handoffs.live[task]?.id == id || env.chatGPT.handoffs[task]?.id == id
        }
    }

    /// A click, menu or window change supersedes the shortcut. Never let a
    /// delayed focus request take the keyboard back or replay into a new field.
    private func cancelPendingShortcuts() {
        if env.workbench.gPressedAt != nil { env.workbench.endGoChord() }
        if let pending = env.handoffs.replyRequest {
            if case .request(let id) = pending.field, env.workbench.handoffRequest == id {
                env.workbench.handoffRequest = nil
            }
            env.handoffs.replyRequest = nil
        }
        if heldReply != nil {
            heldReply = nil
            heldKeys.removeAll()
        }
    }

    /// Whether an editor is about to take the keyboard.
    private func isAwaitingKeyboard(in window: NSWindow) -> Bool {
        let workbench = env.workbench
        if pendingReply != nil || workbench.document?.isMovingCaret == true { return true }
        guard let requested = workbench.noteWritingRequestedAt, !Self.isWritingNote(in: window) else { return false }
        return Date.now.timeIntervalSince(requested) < 0.4
    }

    /// The details' note has the keyboard.
    private static func isWritingNote(in window: NSWindow) -> Bool {
        (window.firstResponder as? NXTaskTextView)?.role == .note
    }

    private func handleCommand(_ key: UInt16) -> Bool {
        let workbench = env.workbench
        overlays.pendingSearchOpen = nil
        switch key {
        case Key.down, Key.up, Key.enter, Key.keypadEnter:
            let items = NXCommandPanel.items(env: env, library: library, overlays: overlays)
            let current = NXCommandPanel.highlighted(in: items, choice: workbench.searchChoice)
            if key == Key.down || key == Key.up {
                guard !items.isEmpty else { return true }
                let index = current.flatMap { items.firstIndex(of: $0) } ?? -1
                let next = max(0, min(items.count - 1, index + (key == Key.down ? 1 : -1)))
                workbench.searchChoice = items[next].id
            } else if workbench.searchChoice == nil, !workbench.commandPicksList,
                      NXSearch.isAnswering(overlays.search, workbench: workbench) {
                overlays.pendingSearchOpen = NXSearch.options(workbench)
            } else if let current {
                NXCommandPanel.run(current, env: env, library: library, overlays: overlays)
            }
            return true
        case Key.escape:
            env.navigator.isSearchOpen = false
            return true
        case Key.tab:
            return true
        default:
            return false
        }
    }

    /// Deliver held keys only to the editor they were meant for. If it
    /// never takes focus, let them go without running page shortcuts.
    private func releaseHeldKeys(in window: NSWindow, since start: Date, reply: HandoffCenter.ReplyRequest?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self, weak window] in
            guard let self, self.heldReply == reply else { return }
            guard let window else { self.heldKeys = []; self.heldReply = nil; return }
            let document = self.env.workbench.document
            let waiting = self.isAwaitingKeyboard(in: window)
                || (reply != nil && self.env.handoffs.writingReply == reply?.field && !(window.firstResponder is NSText))
            if waiting, reply?.recent ?? (Date.now.timeIntervalSince(start) < 0.4) {
                self.releaseHeldKeys(in: window, since: start, reply: reply)
                return
            }
            if document?.isMovingCaret == true { document?.requestFocus(nil) }
            let keys = self.heldKeys
            self.heldKeys = []
            self.heldReply = nil
            if let reply {
                guard !waiting, self.isCurrentReply(reply), self.env.handoffs.writingReply == reply.field,
                      window.attachedSheet == nil, NSApp.modalWindow == nil,
                      let editor = window.firstResponder as? NSText else { return }
                for key in keys where window.firstResponder === editor { window.sendEvent(key) }
                return
            }
            let landed = !waiting && (Self.isWritingNote(in: window)
                || document.map { $0.focus.blockID != nil && !$0.isMovingCaret } == true)
            guard landed else { return }
            // Straight to the window, past this monitor: each key reaches the
            // line or note that now has the keyboard.
            for key in keys where !self.handle(key) { window.sendEvent(key) }
        }
    }

    /// A view other than the shell's hosting view (or the window) has the keys.
    private func isForeign(_ responder: NSResponder?) -> Bool {
        guard let focused = responder as? NSView, let host = view else { return false }
        return !host.isDescendant(of: focused)
    }

    /// Clicking a Next row doesn't move the first responder, so a control that
    /// had it (a picker, a date field) would keep the keys from the rows. A
    /// click anywhere outside it hands them back to the shell; a click on
    /// another control or field still lets that one take focus. Text fields
    /// keep AppKit's own behaviour.
    private func releaseForeignFocus(for event: NSEvent) {
        guard let window = view?.window, event.window === window,
              let focused = window.firstResponder as? NSView, !(focused is NSText), isForeign(focused),
              !focused.bounds.contains(focused.convert(event.locationInWindow, from: nil)) else { return }
        window.makeFirstResponder(nil)
    }

    /// A mouse's back and forward buttons step through the history, as ⌘[
    /// and ⌘] do, and stand down where those do: under a sheet.
    private func stepHistory(for event: NSEvent) -> Bool {
        guard event.buttonNumber == 3 || event.buttonNumber == 4, let window = view?.window, event.window === window,
              window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
        if event.buttonNumber == 3 {
            if env.navigator.canGoBack { env.navigator.goBack() }
        } else if env.navigator.canGoForward {
            env.navigator.goForward()
        }
        return true
    }

    // MARK: Single keys

    private func handleSingleKey(key: UInt16, chars: String, shift: Bool) -> Bool {
        let workbench = env.workbench
        let navigator = env.navigator

        // A key typed while G waits finishes the chord, and never reaches the
        // action keys: G then E or D is a slip, not Done or Trash. G again
        // keeps waiting, the hint up if it was.
        if workbench.gPressedAt != nil {
            let pending = workbench.awaitsGoKey
            if pending && chars == "g" { return true }
            workbench.endGoChord()
            if pending {
                if let route = AppRoute.route(goKey: chars) { workbench.goToPlace(route) }
                return true
            }
        }

        // The Inbox's keys (MacInbox): ↑↓ move between captures, ↵ files the
        // open one as suggested, 1–9 into the other lists it numbers, D
        // changes its date, S snoozes it and ⌫ trashes it. Shift doesn't
        // stop them. The Inbox shown as its document has none.
        if navigator.route == .inbox, !navigator.documentOwnsEditorCommands,
           workbench.selection.isEmpty || workbench.isFilingAllCaptures || Int(chars) != nil
               || (!shift && (key == Key.enter || key == Key.keypadEnter)),
           let handled = handleInboxKey(key: key, chars: chars, shift: shift) {
            return handled
        }

        // The design's keys land even with nothing to act on: they do nothing,
        // quietly, rather than reach AppKit and beep. Only ↑/↓ pass through.
        switch key {
        case Key.down, Key.up:
            // Nothing on screen publishes rows: let the event reach the screen.
            guard !workbench.visibleIDs.isEmpty else { return false }
            workbench.moveFocus(by: key == Key.down ? 1 : -1, extending: shift)
            announceFocus()
            return true
        case Key.enter, Key.keypadEnter:
            // ⇧↩ writes the focused task's note, in its details.
            if shift, workbench.selection.isEmpty, let id = workbench.focusID, env.store.block(id: id)?.isTask == true {
                workbench.writeNote(id)
                return true
            }
            // A list document's heading or text, left with Escape, has no
            // details: Return writes it again.
            if workbench.focusID == nil, workbench.selection.isEmpty, workbench.document?.resumeEditing() == true { return true }
            // A row already open in the details is written in: in its line in
            // the list on show, else in the details' title.
            if let id = workbench.focusID, id == navigator.openTaskID, workbench.selection.isEmpty {
                if let document = workbench.document, document.shows(id) {
                    document.edit(id)
                } else {
                    NXTaskFields.writeShownTitle()
                }
                return true
            }
            if let id = workbench.focusID ?? workbench.targetIDs.first { workbench.inspect(id) }
            return true
        case Key.left, Key.right:
            // ← folds away the lines under the focused row in a list, and →
            // shows them, as an outline's arrows do. Elsewhere they go on to
            // the screen.
            guard let id = workbench.focusID, let document = workbench.document, document.shows(id) else { return false }
            document.setFolded(id, key == Key.left)
            return true
        case Key.tab where workbench.document != nil && (workbench.focusID != nil || !workbench.selection.isEmpty):
            // Tab and ⇧Tab nest and lift the focused rows, as they do the line
            // being written. With none, Tab moves through the window's controls.
            workbench.document?.indent(workbench.targetIDs, outdent: shift)
            return true
        case Key.space:
            // A control Full Keyboard Access has focused takes Space itself.
            if NSApp.isFullKeyboardAccessEnabled, Self.focusesControl() { return false }
            // A new-task row where you are (MacNewTask): under the focused
            // row, or at the top of the page; never a second while one is
            // open, whose buttons keep the keyboard. A page with no tasks to
            // add among leaves Space to nothing.
            if !shift, workbench.shownNewTask == nil, workbench.newTaskPlace() != nil {
                workbench.newTask()
                return true
            }
            return !NSApp.isFullKeyboardAccessEnabled
        case Key.escape:
            // The new-task row closes first, then a list page's open card.
            if workbench.shownNewTask != nil {
                workbench.closeNewTask()
            } else if workbench.expandedTaskID != nil {
                withAnimation(NXMotion.state(workbench.style)) { workbench.expandedTaskID = nil }
            }
            // The select bar's esc clears the selection, before the details card closes.
            else if !workbench.selection.isEmpty {
                workbench.clearSelection()
                announce("Selection cleared")
            }
            else if workbench.inspectedTaskID != nil { navigator.closeTask() }
            // With nothing else to let go, a line a search hit or link
            // revealed ends in place, as the design's search leaves nothing behind.
            else if workbench.focusID == nil, navigator.contentReveal != nil { navigator.finishReveal() }
            // Settings is a page of its own: Esc leaves it for where it was
            // opened from, or Today.
            else if navigator.route == .settings {
                if navigator.canGoBack { navigator.goBack() } else { workbench.go(.today) }
            }
            else { workbench.focusID = nil }
            return true
        default:
            break
        }

        // An open question's answers, by number, as the Inbox's lists.
        if let number = Int(chars), let open = workbench.inspectedTaskID, env.handoffs.answer(open, number) { return true }

        switch chars {
        case "j", "k":
            // After the page's last row they go on into Agents, and back.
            if !shift, NXHandoffKeys.move(by: chars == "j" ? 1 : -1, env: env) { announceFocus(); return true }
            workbench.moveFocus(by: chars == "j" ? 1 : -1, extending: shift)
            announceFocus()
            return true
        case "x":
            if let id = workbench.focusID {
                workbench.toggleSelection(id)
                announce((workbench.selection.contains(id) ? "Selected" : "Deselected") + ", \(selectedCount)")
            } else {
                hintFocus()
            }
            return true
        default:
            if openGlobal(chars) { return true }
        }

        // Shift doesn't stop an action key, as in the design; other
        // ⇧-letters pass through. With no target to act on, the first says
        // how to focus one.
        let ids = workbench.targetIDs
        let isTrash = key == Key.delete || key == Key.forwardDelete
        if ids.isEmpty, isTrash || Self.rowActions.contains(chars), chars != "h" || env.showsAgents {
            hintFocus()
            return true
        }
        if isTrash {
            workbench.trash(ids)
            return true
        }
        // A date key on done tasks alone says why it does nothing.
        if ["t", "m", "d"].contains(chars), workbench.refusesDates(ids) { return true }
        switch chars {
        case "e": workbench.complete(ids)
        case "t": workbench.schedule(ids, offset: 0)
        case "m": workbench.schedule(ids, offset: 1)
        // F, or the select bar's !, flags them.
        case "f", "!": workbench.star(ids)
        case "p": workbench.plan(ids)
        // H hands them to an agent; with Shift it says how first.
        case "h" where env.showsAgents: env.handOffSelection(ids, choosing: shift)
        // L moves them, in ⌘K's Move to list….
        case "l": workbench.pickListToMove()
        // D changes the date, in the date panel by the focused row; ⌫ trashes.
        case "d":
            // From the details card's date chip while the card has the keys,
            // or its task's row isn't on the page.
            if let open = workbench.inspectedTaskID, ids == [open],
               workbench.detailsHaveKeys || !workbench.visibleIDs.contains(open) {
                workbench.openDatePanel(ids, anchor: NXDatePanelAnchor.details(open), byKey: true, hangsFromRow: false)
                return true
            }
            let anchor = workbench.focusID.flatMap { ids.contains($0) ? $0 : nil } ?? ids[0]
            workbench.openDatePanel(ids, anchor: NXDatePanelAnchor.row(anchor), byKey: true)
        // On the Inbox, snoozed until tomorrow, or with ⇧ until next week:
        // elsewhere a task's day or plan already says when it's for.
        case "s":
            guard navigator.route == .inbox else { return true }
            if ids.isEmpty { hintFocus() } else { workbench.snooze(ids, until: Workbench.snoozeDays()[shift ? 2 : 0].day) }
        default: return false
        }
        return true
    }

    /// Whether a key on the Inbox acts on its captures: moving between
    /// them, filing, snoozing, dating, trashing, finishing or selecting.
    static func inboxActsOnCaptures(key: UInt16, chars: String) -> Bool {
        [Key.up, Key.down, Key.enter, Key.keypadEnter, Key.delete, Key.forwardDelete, Key.space].contains(key)
            || Int(chars).map { (0...9).contains($0) } == true
            || ["j", "k", "e", "x", "d", "s", "t", "m", "f", "!", "p", "l"].contains(chars)
    }

    /// A key on the Inbox, or nil to let it go on as on any screen.
    private func handleInboxKey(key: UInt16, chars: String, shift: Bool) -> Bool? {
        let workbench = env.workbench
        // File all is filing them: the keys that act on captures wait for it;
        // G, N, / and Esc still work.
        if workbench.isFilingAllCaptures { return Self.inboxActsOnCaptures(key: key, chars: chars) ? true : nil }
        let captures = workbench.inboxCaptures(library).filter { workbench.inboxLeaving[$0.id] == nil }
        let open = workbench.focusID.flatMap { id in captures.first { $0.id == id } }
        switch (key, chars) {
        // ⇧↑ and ⇧↓ select a run of captures, as rows elsewhere; the
        // selection's keys take it from there.
        case (Key.down, _) where shift, (Key.up, _) where shift:
            workbench.moveFocus(by: key == Key.down ? 1 : -1, extending: true)
            announceFocus()
            return true
        // ⇧↩ writes the open capture's note, as on any row.
        case (Key.enter, _) where shift, (Key.keypadEnter, _) where shift:
            if let open { workbench.writeNote(open.id) }
            return true
        case (Key.down, _), (Key.up, _), (_, "j"), (_, "k"):
            guard !captures.isEmpty else { return true }
            let down = key == Key.down || chars == "j"
            let ids = captures.map(\.id)
            let index = open.flatMap { ids.firstIndex(of: $0.id) }
            let next = index.map { min(max($0 + (down ? 1 : -1), 0), ids.count - 1) } ?? (down ? 0 : ids.count - 1)
            workbench.focusID = ids[next]
            if env.navigator.openTaskID != nil { env.navigator.openTask(ids[next]) }
            announceFocus()
            return true
        case (Key.enter, _), (Key.keypadEnter, _):
            guard let open = open ?? captures.first(where: { workbench.selection.contains($0.id) }) else {
                if let first = captures.first { workbench.focusID = first.id }
                return true
            }
            // With a selection, each selected capture goes where it's
            // suggested, whatever the open card suggests.
            guard workbench.canFileAsSuggested(open.id, library: library) else { return true }
            workbench.fileAsSuggested(open.id, library: library)
            return true
        case (_, "s"):
            guard let open else { return true }
            workbench.snoozeCapture(open.id, library: library, untilNextWeek: shift)
            return true
        case (_, "d"):
            guard let open else { return true }
            workbench.openDatePanel([open.id], anchor: NXDatePanelAnchor.row(open.id), byKey: true, hangsFromRow: false)
            return true
        case (Key.delete, _), (Key.forwardDelete, _):
            guard let open else { return true }
            workbench.trashCapture(open.id, library: library)
            return true
        default:
            break
        }
        if let digit = Int(chars), (1...9).contains(digit) {
            workbench.fileNumberedCapture(digit, library: library)
            return true
        }
        return nil
    }

    /// A key in the new-task row's fields, or nil to let the field have it.
    private func handleNewTask(_ event: NSEvent, field: NXNewTaskDraft.Field, key: UInt16, flags: NSEvent.ModifierFlags,
                               chars: String, responder: NSResponder?) -> Bool? {
        let workbench = env.workbench
        let draft = workbench.newTaskDraft
        switch key {
        case Key.enter, Key.keypadEnter:
            // ⌥↩ is the note's own new line.
            guard flags.isEmpty || flags == .shift else { return nil }
            workbench.addNewTask(then: flags == .shift ? .details : .another)
            return true
        case Key.escape where flags.isEmpty:
            workbench.closeNewTask()
            return true
        case Key.down where flags == .command, Key.up where flags == .command:
            // ⌘↓ opens the note line and goes to it; ⌘↑ back to the title.
            let toNote = key == Key.down
            guard toNote != (field == .note) else { return true }
            withAnimation(NXMotion.state(workbench.style)) { draft.captureAssist.writesNote = true }
            draft.focusesNote = toNote
            draft.focusRequest += 1
            return true
        default:
            break
        }
        // ⇧⌘V pastes lines into the title as one, as Quick capture's. Any
        // other paste, drop or ⌥↩ is the title's own field editor's to read
        // (`NXNewTaskTitleEditor`): lines add a task each.
        if chars == "v", flags == [.command, .shift], field == .title, let editor = responder as? NSTextView,
           let pasted = NSPasteboard.general.string(forType: .string), CaptureLines.tasks(in: pasted) != nil {
            editor.insertText(Self.oneLine(pasted), replacementRange: editor.selectedRange())
            return true
        }
        return nil
    }

    /// G (then a route key), N and / work on every screen.
    private func openGlobal(_ chars: String) -> Bool {
        let workbench = env.workbench
        switch chars {
        case "g":
            workbench.beginGoChord()
        case "n":
            workbench.newTask()
        case "/":
            env.navigator.isSearchOpen = true
        default:
            return false
        }
        return true
    }

    /// The first action key that finds no row to act on says how to focus
    /// one, on a screen with rows; after that the keys stay quiet.
    private func hintFocus() {
        guard !hintedFocus, !env.workbench.visibleIDs.isEmpty else { return }
        hintedFocus = true
        env.workbench.showTray("Press J or K to focus a task first", icon: "keyboard")
    }

    // MARK: VoiceOver

    /// Says which row J/K or the arrows focused, as the palette says its
    /// highlighted row: VoiceOver's cursor doesn't follow the focus card, so
    /// E, T, M, F, P and D would act on a row it never read out. While rows
    /// are selected, as ⇧J/⇧K select them, it says whether this one is and
    /// how many are.
    private func announceFocus() {
        let workbench = env.workbench
        guard let id = workbench.focusID, let task = env.store.block(id: id) else { return }
        var parts = [task.displayTitle]
        if task.isCompleted || workbench.closing[id] != nil { parts.append("completed") }
        if !workbench.selection.isEmpty {
            parts.append(workbench.selection.contains(id) ? "selected" : "not selected")
            parts.append(selectedCount)
        }
        announce(parts.joined(separator: ", "))
    }

    /// The select bar's count, as VoiceOver reads it there.
    private var selectedCount: String { "\(env.workbench.selectedVisibleIDs.count) selected" }

    /// Spoken at once over the last, so a held J reads only the row it
    /// stops on; only while Openlist is active, as the tray's messages.
    private func announce(_ message: String) {
        guard NSApp.isActive else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// The design's letter keys besides J/K: x, the row actions, N and G.
    private static let actionKeys: Set<String> = ["x", "e", "t", "m", "f", "!", "p", "d", "s", "n", "g", "r", "l", "h"]

    /// The letters that act on the focused, selected or inspected tasks.
    private static let rowActions: Set<String> = ["e", "t", "m", "f", "!", "p", "d", "l", "h"]
}
