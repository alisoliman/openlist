//
//  NextTaskWindow.swift
//  openlist
//
//  A task's details in a window of their own (MacTask's Open in new window):
//  the card's parts on the card's white, with its own date panel and the
//  card's keys, D, ⌫ and ⌘↩, while it's the key window.
//

import AppKit
import SwiftData
import SwiftUI

struct NXTaskWindow: View {
    @Environment(AppEnvironment.self) private var env
    @Query(filter: TaskList.availablePredicate) private var allLists: [TaskList]
    @Query(filter: #Predicate<SidebarSection> { $0.mergedIntoID == nil }) private var sections: [SidebarSection]
    @Query private var labels: [TaskLabel]
    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" }) private var tasks: [Block]
    let taskID: UUID?

    var body: some View {
        let library = NextLibrary(lists: allLists.filter { !$0.waitsInInbox }, sections: sections, labels: labels, tasks: tasks)
        let style = env.workbench.style
        let task = taskID.flatMap { env.store.block(id: $0) }.flatMap { $0.isTask && $0.trashID == nil ? $0 : nil }
        Group {
            if let task {
                NXTaskDetails(task: task, place: .window)
                    .padding(.top, 16)
                    .padding(.bottom, 20)
                    .padding(.horizontal, NXDetailsMetrics.side)
                    .overlay { NXDatePanelLayer(taskWindowID: task.id) }
                    .navigationTitle(task.displayTitle)
            } else {
                NXCentredEmpty(icon: "checklist", title: "This task is gone",
                               detail: "It was moved to Trash or deleted. Close this window, or open the task again from its list.")
                    .padding(40)
                    .navigationTitle("Task")
            }
        }
        .frame(minWidth: 420, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity, alignment: .top)
        // Its keys and its share of the one Undo, whether the task is there
        // or already in Trash as the window's restored.
        .background { taskID.map { NXCommandHold(scope: .task($0)) } }
        .background { taskID.map { NXTaskWindowKeys(taskID: $0) } }
        .background(NX.card)
        .environment(\.nextLibrary, library)
        .environment(\.nextStyle, style)
        .tint(style.controlTint)
    }
}

/// The task window's keys while no text is being written: D opens the date
/// panel from the date chip, ⌫ moves the task to Trash and closes the
/// window, ⌘↩ completes or reopens it; with the panel open, Esc closes it,
/// 1–7 pick the next days and ⌫ clears it.
private struct NXTaskWindowKeys: NSViewRepresentable {
    @Environment(AppEnvironment.self) private var env
    let taskID: UUID

    func makeNSView(context: Context) -> NSView {
        let view = WindowProbe()
        let coordinator = context.coordinator
        view.onWindow = { [weak coordinator] in coordinator?.adopt($0) }
        coordinator.view = view
        coordinator.install()
        return view
    }

    /// Says when the view lands in its window.
    final class WindowProbe: NSView {
        var onWindow: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            onWindow?(window)
        }
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.env = env
        context.coordinator.taskID = taskID
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) { coordinator.uninstall() }

    func makeCoordinator() -> Coordinator { Coordinator(env: env, taskID: taskID) }

    @MainActor
    final class Coordinator {
        var env: AppEnvironment
        var taskID: UUID
        weak var view: NSView?
        private var monitor: Any?

        init(env: AppEnvironment, taskID: UUID) {
            self.env = env
            self.taskID = taskID
        }

        func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return MainActor.assumeIsolated { self.handle(event) } ? nil : event
            }
        }

        func uninstall() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// The window undoes from the app's one Undo (`NXSharedUndo`).
        func adopt(_ window: NSWindow) {
            NXSharedUndo.share(env.workbench.sharedUndo, with: window)
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window = view?.window, event.window === window, window.attachedSheet == nil else { return false }
            let workbench = env.workbench
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let editing = window.firstResponder is NSText
            // Only this window's own panel: another task's window has its own.
            let panelHere = workbench.datePanel.map { NXDatePanelAnchor.shows($0.anchor, inTaskWindowOf: taskID) } ?? false
            if panelHere {
                if event.keyCode == 53 { workbench.closeDatePanel(); return true }
                guard !editing, flags.isEmpty, workbench.datePanel?.byKey == true else { return false }
                if let digit = Int(chars), (1...7).contains(digit) { workbench.pickDatePanelDay(digit); return true }
                if event.keyCode == 51 || event.keyCode == 117 { workbench.clearDatePanel(); return true }
                if chars == "d" { workbench.closeDatePanel(); return true }
                return false
            }
            guard !editing, !event.isARepeat else { return false }
            if flags == .command, event.keyCode == 36 || event.keyCode == 76 {
                workbench.toggleCompletion([taskID])
                return true
            }
            guard flags.isEmpty else { return false }
            if chars == "d" {
                workbench.openDatePanel([taskID], anchor: NXDatePanelAnchor.details(taskID, in: .window), byKey: true,
                                        hangsFromRow: false)
                return true
            }
            if event.keyCode == 51 || event.keyCode == 117 {
                NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
                workbench.trash([taskID])
                window.performClose(nil)
                return true
            }
            return false
        }
    }
}

/// The app's one Undo in every window that shows the library: a window
/// given the workbench's manager returns it as its own, and so do the
/// popovers shown from it. Edit ▸ Undo and ⌘Z then undo from it in any
/// of them, with its titles and state; a field's typing goes onto it too,
/// on top, so it's taken back first while the field is written; and closing
/// a window loses nothing. SwiftUI's windows keep the undo manager AppKit
/// made them, whatever their delegate says, so `undoManager` itself answers.
enum NXSharedUndo {
    nonisolated(unsafe) private static let key = UnsafeRawPointer(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))
    private static var installed = false

    /// `window`, and what's shown over it, undo from `manager`.
    static func share(_ manager: UndoManager, with window: NSWindow) {
        objc_setAssociatedObject(window, key, manager, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        install()
    }

    /// The manager `window` shares, its own or that of the window a popover
    /// or child window is shown from. A sheet or a file panel keeps its own,
    /// so ⌘Z in it never reaches past the modal.
    static func manager(for window: NSWindow) -> UndoManager? {
        var current: NSWindow? = window
        var depth = 0
        while let candidate = current, depth < 8 {
            if let manager = objc_getAssociatedObject(candidate, key) as? UndoManager { return manager }
            current = candidate.parent
            depth += 1
        }
        return nil
    }

    /// `NSWindow.undoManager` answers with the shared manager where there is
    /// one, and as before everywhere else.
    private static func install() {
        guard !installed else { return }
        installed = true
        let selector = #selector(getter: NSWindow.undoManager)
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return }
        typealias Getter = @convention(c) (NSWindow, Selector) -> UndoManager?
        let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        // AppKit asks on the main thread; anywhere else the window answers as before.
        let replacement: @convention(block) (NSWindow) -> UndoManager? = { window in
            guard Thread.isMainThread else { return original(window, selector) }
            return MainActor.assumeIsolated { manager(for: window) } ?? original(window, selector)
        }
        method_setImplementation(method, imp_implementationWithBlock(replacement))
    }
}
