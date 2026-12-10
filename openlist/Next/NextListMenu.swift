//
//  NextListMenu.swift
//  openlist
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// A list's commands, the same and in the same order wherever the list is
/// right-clicked, as every task surface shares `NXTaskMenu`: the sidebar, a
/// Lists card, a nested list's row and the list's own "…" menu. A native
/// extra: the design has no list menus. A surface leaves out only what it
/// can't do (Open, on the list's own page) and adds only its own: the
/// sidebar's Rename in place, and the list's own page its options (Sort,
/// Completed Tasks, Icon & Colour, Description, Cover), after the list's
/// presentation and hours. The Inbox, in the sidebar, has those a system
/// list can: its presentation, hours, link, share, copy and export. The
/// menu bar's List menu has the page's, for the list on show; the page
/// draws no toolbar of its own (owner, 2026-12-10).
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
        if surface == .page { NXListPageOptions(list: list) }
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
        Button("Share…") { NXListShare.share(list, store: env.store) }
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
            Menu("Sort") {}
            Menu("Completed Tasks") {}
            Divider()
            Button("Icon & Colour…") {}
            Button("Add Description") {}
            Menu("Cover") {}
            Divider()
            Button("Move List…") {}
            Button("New Child List") {}
            Divider()
            Button("Copy Link") {}
            Button("Share…") {}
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

/// What a list page's List menu asks of the page on show, which only it
/// can do: Icon & Colour beneath its tile, its description in place.
enum NXListPageRequest: Equatable {
    case appearance(UUID)
    case describe(UUID)

    var listID: UUID {
        switch self {
        case let .appearance(id), let .describe(id): id
        }
    }
}

/// The list page's own options: how it sorts and shows what's done, its
/// icon and colour, description and cover.
private struct NXListPageOptions: View {
    @Environment(AppEnvironment.self) private var env
    let list: TaskList

    var body: some View {
        let workbench = env.workbench
        Divider()
        Picker("Sort", selection: Binding(get: { list.sorting }, set: { workbench.setSorting($0, for: list) })) {
            ForEach(ListSorting.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Picker("Completed Tasks", selection: Binding(get: { list.completedVisibility }, set: { visibility in
            // The list's new choice shows on it at once, over the Completed groups' last fold.
            workbench.completedFold?.lapsed.insert(list.id)
            workbench.setCompletedVisibility(visibility, for: list)
        })) {
            ForEach(TaskList.CompletedVisibility.allCases) { Text($0.title).tag($0) }
        }
        // The Inbox keeps its own icon and colour, and its pages draw no
        // description or cover.
        if !list.isSystemInbox {
            Divider()
            Button("Icon & Colour…") { workbench.listPageRequest = .appearance(list.id) }
            Button(list.summary.isEmpty ? "Add Description" : "Edit Description") { workbench.listPageRequest = .describe(list.id) }
            Menu("Cover") { coverItems }
        }
    }

    /// The cover's own choices: a local image, how it shows, and removing it.
    @ViewBuilder
    private var coverItems: some View {
        Button(list.coverFilename == nil ? "Add Cover from File…" : "Replace Cover from File…") {
            Task {
                guard let source = await Self.chooseCoverImage(for: list) else { return }
                perform { try env.workbench.setCover(of: list, from: source) }
            }
        }
        if list.coverFilename != nil {
            Picker("Cover Display", selection: Binding(get: { list.coverPresentation }, set: { presentation in
                perform { try env.workbench.setCoverPresentation(presentation, of: list) }
            })) {
                ForEach(ListCoverPresentation.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Remove Cover", role: .destructive) { perform { try env.workbench.removeCover(of: list) } }
        }
    }

    /// A cover change that fails says why in the window's notice, as its
    /// Undo's failure does.
    private func perform(_ operation: () throws -> Void) {
        do { try operation() } catch { env.store.actionError = "The cover could not be changed. \(error.localizedDescription)" }
    }

    /// Asks for the image a list's cover should show.
    private static func chooseCoverImage(for list: TaskList) async -> URL? {
        let panel = NSOpenPanel()
        panel.title = list.coverFilename == nil ? "Add list cover" : "Replace list cover"
        panel.prompt = "Choose image"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Choose an image up to 20 MB and 40 megapixels. Openlist keeps its own copy."
        guard await panel.nxRun() == .OK else { return nil }
        return panel.url
    }
}

/// Share…: the list as Markdown, to the share sheet's services, from the
/// key window's top right, where its page's toolbar was.
enum NXListShare {
    @MainActor
    static func share(_ list: TaskList, store: Store) {
        guard let markdown = try? MarkdownExporter.markdown(for: list, store: store),
              let view = NSApp.windows.first(where: \.isKeyWindow)?.contentView else { return }
        let top = view.isFlipped ? 0 : view.bounds.height - 1
        let rect = CGRect(x: view.bounds.maxX - 80, y: top, width: 1, height: 1)
        NSSharingServicePicker(items: [markdown]).show(relativeTo: rect, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
    }
}

extension NXListMenu where Options == EmptyView {
    init(list: TaskList, surface: Surface, rename: (() -> Void)? = nil) {
        self.init(list: list, surface: surface, rename: rename) { EmptyView() }
    }
}
