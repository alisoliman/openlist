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
                    .overlay { NXDatePanelLayer(inTaskWindow: true) }
                    .background { NXTaskWindowKeys(taskID: task.id) }
                    .navigationTitle(task.displayTitle)
            } else {
                NXCentredEmpty(icon: "checklist", title: "This task is gone",
                               detail: "It was moved to Trash or deleted. Close this window, or open the task again from its list.")
                    .padding(40)
                    .navigationTitle("Task")
            }
        }
        .frame(minWidth: 420, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity, alignment: .top)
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
        let view = NSView()
        context.coordinator.view = view
        context.coordinator.install()
        return view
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

        private func handle(_ event: NSEvent) -> Bool {
            guard let window = view?.window, event.window === window, window.attachedSheet == nil else { return false }
            let workbench = env.workbench
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let editing = window.firstResponder is NSText
            let panelHere = workbench.datePanel.map { NXDatePanelAnchor.isInTaskWindow($0.anchor) } ?? false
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
