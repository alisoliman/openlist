//
//  NextListMenu.swift
//  openlist
//

import SwiftUI

/// A list's commands, the same and in the same order wherever the list is
/// right-clicked, as every task surface shares `NXTaskMenu`: the sidebar, a
/// Lists card, a nested list's row and the list's own "…" menu. A native
/// extra: the design has no list menus. A surface leaves out only what it
/// can't do (Open, on the list's own page) and adds only its own: the
/// sidebar's Rename in place, and the "…" menu's options for the page on
/// show, after the list's presentation and hours. The Inbox, in the
/// sidebar, has those a system list can: its presentation, hours, link,
/// copy and export. The menu bar's List menu has the page's, for the list
/// on show.
struct NXListMenu<Options: View>: View {
    enum Surface { case sidebar, gallery, page, childRow }

    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let list: TaskList
    let surface: Surface
    /// The sidebar's rename in place.
    var rename: (() -> Void)?
    @ViewBuilder var options: Options

    var body: some View {
        let workbench = env.workbench
        let navigator = env.navigator
        // Through its parent too; such a list comes back when the parent does.
        let archived = library.hierarchy.isArchived(list.id)
        if surface != .page {
            Button("Open") { workbench.go(workbench.route(for: list)) }
        }
        // Away from the page, the list opens to show it. The Inbox's tasks
        // presentation is its triage.
        Toggle(list.isSystemInbox ? "Show as Triage" : "Show Tasks Only",
               isOn: Binding(get: { navigator.listViewMode(for: list.id) == .tasks }, set: {
            navigator.setListViewMode($0 ? .tasks : .document, for: list.id)
            if surface != .page { workbench.go(workbench.route(for: list)) }
        }))
        Menu("Hours") { hoursItems }
            .accessibilityLabel("Hours: \(workbench.hours(for: list).title)")
        // A meeting's notes waiting in the Inbox file from here and ⌘K, as
        // MacMeeting's page draws no button for it.
        if list.waitsInInbox, list.meeting != nil {
            Menu("File Meeting") {
                Button("Keep as a List") { workbench.fileMeeting(list, under: nil) }
                Divider()
                ForEach(library.lists.filter { !$0.isSystemInbox && $0.id != list.id && !$0.waitsInInbox }) { parent in
                    Button(parent.displayTitle) { workbench.fileMeeting(list, under: parent) }
                }
            }
        }
        options
        // Over an open capture, beside the sidebar, what would put a name
        // field, sheet, confirmation or save panel over the card stands down,
        // as File ▸'s items do, so the card keeps the keys and its draft.
        let keepsCapture = workbench.captureOpen
        if !list.isSystemInbox {
            Divider()
            if let rename { Button("Rename List…", action: rename).disabled(keepsCapture) }
            Button("Move List…") { env.listPendingMove = list }
                .disabled(keepsCapture)
            // The sidebar section it's filed in, as a drag there files it: a
            // top-level list's, that's still in use.
            if !archived, library.hierarchy.parent(of: list.id) == nil, !library.sections.isEmpty {
                Menu("Section") {
                    ForEach(library.sections, id: \.id) { section in
                        let filed = list.isPinned && list.sectionID == section.id
                        Toggle(section.displayTitle, isOn: Binding(get: { filed }, set: { _ in
                            if !filed { workbench.moveList(list, toSection: section.id, above: nil) }
                        }))
                    }
                }
            }
            Button("New Child List") { workbench.createChildList(in: list) }
                .disabled(archived)
        }
        Divider()
        CopyItemLinkButton(target: .list(list.id))
        // Native extras: the design has neither copy nor export.
        Button("Copy as Markdown", action: copyMarkdown)
        Button("Export as Markdown…") { workbench.exportMarkdown(list) }
            .disabled(keepsCapture)
        if !list.isSystemInbox {
            Divider()
            Button("Duplicate") { workbench.duplicateList(list) }
            Button("Use as Template…") { env.templateCopyRequest = TemplateCopyRequest(source: .list(list.id)) }
                .disabled(keepsCapture)
            Divider()
            // Nested lists show under their parent, so only top-level ones can be pinned.
            if !archived && library.hierarchy.parent(of: list.id) == nil {
                Button(list.isPinned ? "Remove from Sidebar" : "Pin to Sidebar") { workbench.setPinned(!list.isPinned, for: list) }
            }
            if list.isArchived || !archived {
                Button(list.isArchived ? "Unarchive List" : "Archive List") { workbench.setArchived(!list.isArchived, for: list) }
            }
            Divider()
            Button("Delete List", role: .destructive) { env.requestDeleteList(list) }
                .disabled(keepsCapture && env.settings.confirmsBeforeDeletingLists)
        }
    }

    /// Which hours Plan and Start working use for this list, and where they're set.
    @ViewBuilder
    private var hoursItems: some View {
        let workbench = env.workbench
        Picker("Plan and Start working use", selection: Binding(get: { workbench.hours(for: list) },
                                                                set: { workbench.setHours($0, for: list.id) })) {
            ForEach(AvailabilityCategory.allCases) { category in
                let summary = NXHours.summary(env.calendar.preferences.profile(for: category), calendar: env.settings.calendar)
                Text("\(category.title) Hours · \(summary)").tag(category)
            }
        }
        .pickerStyle(.inline)
        Divider()
        // Opens the list's own hours there, in view.
        Button("Edit Hours in Settings…") { workbench.editHours(workbench.hours(for: list)) }
    }

    /// The list's document on the clipboard, as Export writes it, said in the tray.
    private func copyMarkdown() {
        guard MarkdownExporter.copyToPasteboard(list: list, store: env.store) else { return }
        env.workbench.showTray("Copied \(NXFormat.quoted(list.displayTitle)) as Markdown", icon: "doc.on.clipboard")
    }
}

/// The List menu's commands with no list on show, dimmed, as a list's own
/// page would have them: the menu stays to say what it holds (Menus ›
/// Labels: "If all of a menu's items are unavailable, the menu itself needs
/// to remain available").
struct NXListMenuUnavailable: View {
    var body: some View {
        Group {
            Toggle("Show Tasks Only", isOn: .constant(false))
            Menu("Hours") {}
            Divider()
            Button("Move List…") {}
            Button("New Child List") {}
            Divider()
            Button("Copy Link") {}
            Button("Copy as Markdown") {}
            Button("Export as Markdown…") {}
            Divider()
            Button("Duplicate") {}
            Button("Use as Template…") {}
            Divider()
            Button("Pin to Sidebar") {}
            Button("Archive List") {}
            Divider()
            Button("Delete List") {}
        }
        .disabled(true)
    }
}

extension NXListMenu where Options == EmptyView {
    init(list: TaskList, surface: Surface, rename: (() -> Void)? = nil) {
        self.init(list: list, surface: surface, rename: rename) { EmptyView() }
    }
}
