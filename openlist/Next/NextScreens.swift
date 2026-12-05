//
//  NextScreens.swift
//  openlist
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Renders a screen's groups and returns nothing else; screens compose it
/// under their header.
struct NXGroupsStack: View {
    let groups: [NXGroup]
    var options = NXRowOptions()
    var topPadding: CGFloat = 6

    var body: some View {
        // Rows that all come from one list don't each say so.
        var options = options
        if options.showList, Set(groups.flatMap(\.rows).compactMap(\.listID)).count <= 1 { options.showList = false }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(groups) { group in
                NXGroupView(group: group, options: options)
            }
        }
        .padding(.top, topPadding)
    }

    /// Row IDs in on-screen order, skipping collapsed groups.
    @MainActor
    static func rowIDs(_ groups: [NXGroup], workbench: Workbench) -> [UUID] {
        groups.flatMap { group -> [UUID] in
            group.isOpen(in: workbench) ? group.rows.map(\.id) : []
        }
    }
}

// MARK: - Today

struct NextTodayScreen: View {
    @Environment(\.nextLibrary) private var library
    /// Every document block, for the order the lists show their tasks in.
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]

    var body: some View {
        // Ordered here, where neither the clock nor the workbench is read, so
        // they don't walk every outline again.
        NXTodayPage(outline: library.taskRowsInOutlineOrder(blocks: blocks))
    }
}

/// Today in outline order, with each task's subtasks underneath it.
private struct NXTodayPage: View {
    @Environment(\.nextStyle) private var style
    @Environment(AppEnvironment.self) private var env
    let outline: [BlockRow]

    var body: some View {
        // The design's 20s clock: done-ago chips, the date and the buckets
        // all move on with it, midnight included.
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let now = context.now
            let workbench = env.workbench
            let model = Self.model(outline: outline, workbench: workbench, showsCompleted: env.settings.showsCompletedTasks,
                                   now: now) { !workbench.placedTaskIDs().contains($0) }
            // The page, with the day's meetings and planned sessions beside
            // the tasks, or folded above them on a narrow page.
            NXTodayLayout(rowIDs: NXGroupsStack.rowIDs(model.groups, workbench: workbench), now: now,
                          toPlan: model.toPlan) {
                NXScreenHeader(tile: .icon("sun.max.fill"), place: .gold, title: "Today",
                               subtitle: now.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                    if model.progress.total > 0 {
                        NXDayProgress(done: model.progress.done, total: model.progress.total, overdue: model.overdue)
                    }
                }
            } tasks: {
                if model.clear {
                    todayClear(done: model.progress.done)
                }
                NXGroupsStack(groups: model.groups, options: NXRowOptions(now: now))
                NXAddRow(text: "Add a task for today", forToday: true)
            }
        }
    }

    struct Model {
        var groups: [NXGroup]
        var progress: (done: Int, total: Int)
        /// Open tasks Today holds that are overdue, which its figure names.
        var overdue = 0
        var clear: Bool
        /// Today's open tasks with no time: no slot on the calendar and no
        /// time to be due at, which the schedule offers to fit, as the
        /// phone's timeline does.
        var toPlan: [UUID] = []
    }

    /// Today's groups keep their task order and carry subtasks beneath each
    /// parent. Eligibility, progress and group actions follow TodayAgenda.
    @MainActor
    static func model(outline: [BlockRow], workbench: Workbench, showsCompleted: Bool, now: Date,
                      isUnplaced: @escaping (UUID) -> Bool) -> Model {
        let agenda = TodayAgenda(tasks: outline.map(\.block), closing: Set(workbench.closing.keys), now: now,
                                 isPlanned: workbench.isPlanned)
        let nested = agenda.nestedRows(in: outline)
        let (overdue, due, tonight, planned, starred, doneToday) = (nested.overdue, nested.due, nested.tonight, nested.planned,
                                                                  nested.starred, nested.doneToday)
        func depths(_ rows: [BlockRow]) -> [UUID: Int] {
            Dictionary(rows.map { ($0.id, $0.depth) }, uniquingKeysWith: { first, _ in first })
        }
        // One rule for every count, the sidebar's too: a section counts its
        // open tasks that are Today's in their own right, not the subtasks
        // shown under them or what's done; Completed today counts what's done.
        let openIDs = Set((agenda.overdue + agenda.due + agenda.tonight + agenda.planned + agenda.starred).map(\.id))
        let doneIDs = Set(agenda.doneToday.map(\.id))
        func count(_ rows: [BlockRow]) -> Int { rows.count { openIDs.contains($0.id) } }
        func countDone(_ rows: [BlockRow]) -> Int { rows.count { doneIDs.contains($0.id) } }
        // A subtask done under a task Today holds is that task's progress,
        // which its row's chip shows, not the day's.
        let agendaIDs = openIDs.union(doneIDs)
        let done = agenda.doneToday.count { task in task.parentID.map { !agendaIDs.contains($0) } ?? true }

        var groups: [NXGroup] = []
        if !overdue.isEmpty {
            let eligible = Set(agenda.overdue.map(\.id))
            let ids = overdue.map(\.id).filter(eligible.contains)
            groups.append(NXGroup(id: "overdue", title: "Overdue", icon: "exclamationmark.circle.fill", color: NX.red,
                                  rows: overdue.map(\.block), rowDepths: depths(overdue), taskCount: count(overdue),
                                  actionLabel: "Move All to Today") { workbench.schedule(ids, offset: 0) })
        }
        if !due.isEmpty {
            // The heading says today, so a row's chip only gives its time. Overdue
            // keeps its rows' days, which say how late each is.
            groups.append(NXGroup(id: "due", title: "Due today", icon: "calendar", color: NX.ink(0.45),
                                  rows: due.map(\.block), rowDepths: depths(due), taskCount: count(due),
                                  dayInHeading: true))
        }
        if !planned.isEmpty {
            let eligible = Set(agenda.planned.map(\.id))
            let ids = planned.map(\.id).filter(eligible.contains)
            groups.append(NXGroup(id: "planned", title: "Planned for today", icon: "calendar.badge.clock", color: NX.ink(0.45),
                                  rows: planned.map(\.block), rowDepths: depths(planned), taskCount: count(planned),
                                  actionLabel: "Fit into Calendar") {
                workbench.fit(ids.filter(isUnplaced))
            })
        }
        if !tonight.isEmpty {
            groups.append(NXGroup(id: "tonight", title: "Tonight", icon: "moon", color: NX.ink(0.45),
                                  rows: tonight.map(\.block), rowDepths: depths(tonight), taskCount: count(tonight),
                                  dayInHeading: true))
        }
        if !starred.isEmpty {
            groups.append(NXGroup(id: "starred", title: "Starred", icon: "star.fill", color: NX.ink(0.45),
                                  rows: starred.map(\.block), rowDepths: depths(starred), taskCount: count(starred),
                                  starInHeading: true))
        }
        if !doneToday.isEmpty {
            groups.append(NXGroup(id: "done", title: "Completed today", icon: "checkmark.circle.fill", color: NX.green,
                                  rows: doneToday.map(\.block), rowDepths: depths(doneToday), taskCount: countDone(doneToday), collapsible: true,
                                  defaultOpen: showsCompleted, completed: true))
        }
        let placed = workbench.placedTaskIDs(now: now)
        let working = workbench.workTask?.id
        let toPlan = agenda.scheduled.filter { task in
            !task.isCompleted && !task.includesTime && !placed.contains(task.id) && task.id != working
                && workbench.closing[task.id] == nil
        }.map(\.id)
        return Model(groups: groups, progress: (done, done + agenda.openCount), overdue: count(overdue), clear: agenda.isClear,
                     toPlan: toPlan)
    }

    private func todayClear(done: Int) -> some View {
        HStack(spacing: 18) {
            Image(systemName: "sun.max.fill").font(.system(size: NXGlyph.hero)).foregroundStyle(NX.ink(0.3))
            VStack(alignment: .leading, spacing: 4) {
                Text("Today is clear").font(style.serifTitles ? NX.serif(26) : .system(size: NXType.largeTitle, weight: .medium)).foregroundStyle(NX.ink)
                // The design's 13/1.45: the extra leading between lines and,
                // halved, above the first and below the last.
                let leading = NXType.body * 1.45 - NX.lineHeight(NXType.body)
                Text(done > 0 ? "\(done) finished today. Nothing is overdue, due, planned or starred."
                              : "Nothing is overdue, due, planned or starred.")
                    .font(.system(size: NXType.body))
                    .lineSpacing(leading)
                    .foregroundStyle(NX.textSecondary)
                    .padding(.vertical, leading / 2)
            }
            Spacer(minLength: 8)
            // In Day view, or on the week's last day, the range moves to it.
            // The design's 600 12/1, so the button is its 28pt: 8 + 12 + 8.
            Button { env.workbench.showOnCalendar(NXFormat.day(offset: 1)) } label: {
                Text("Look at Tomorrow")
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
            }
            .buttonStyle(NXHoverButtonStyle(hover: NX.inspector, rest: NX.card, radius: 8,
                                            padding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12),
                                            foreground: NX.textSecondary, border: NX.ink(0.14)))
        }
        .padding(.vertical, 30)
        .padding(.horizontal, 28)
        .background(NX.ink(0.03), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.top, 24)
        .modifier(NXLiftIn())
    }
}

/// The design's liftIn entrance: y 10, scale .985, fade, at its own speed
/// whatever the Motion setting: 320ms on the house ease for Today's and the
/// Inbox's cards, or what the card's own liftIn takes.
struct NXLiftIn: ViewModifier {
    @Environment(\.nextStyle) private var style
    var animation: Animation = NX.ease(320)
    @State private var shown = false

    func body(content: Content) -> some View {
        // With Reduce Motion it only fades, as the overlay cards do.
        let risen = shown || !style.slides
        content
            .offset(y: risen ? 0 : 10)
            .scaleEffect(risen ? 1 : 0.985)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(animation) { shown = true } }
    }
}

// MARK: - List & label

/// A list: its cover and header, its description and nested lists, then the
/// list itself as the design's document, then the tasks done at its top
/// level, which leave the document once settled.
struct NextListScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let list: TaskList
    /// The Tasks presentation: the same document with only its tasks.
    var tasksOnly = false
    /// The document's task rows, which lead the page's J/K order.
    @State private var documentRowIDs: [UUID] = []
    @State private var renaming = false
    /// A list just made is named from an empty field, its placeholder
    /// standing in for "Untitled list".
    @State private var naming = false
    @State private var describing = false
    /// Icon & Colour, open beneath the list's tile.
    @State private var appearanceOpen = false

    var body: some View {
        let workbench = env.workbench
        let tasks = library.tasks(in: list.id)
        let open = tasks.filter { !$0.isCompleted || workbench.closing[$0.id] != nil }
        let groups = Self.completedGroups(tasks, in: list.id, workbench: workbench,
                                          showsCompleted: list.showsCompleted(default: env.settings.showsCompletedTasks),
                                          inDocument: Set(documentRowIDs), tasksOnly: tasksOnly)
        let section = library.sectionTitle(for: list)
        let archived = library.archived.contains { $0.id == list.id }
        NXPage(rowIDs: documentRowIDs + NXGroupsStack.rowIDs(groups, workbench: workbench)) {
            NXListCover(list: list)
            // A nested list's way up, as the details' "Subtask of" leads to the task above.
            if let parent = library.hierarchy.parent(of: list.id) {
                NXParentListLink(parent: parent)
            }
            NXScreenHeader(tile: .list(list), title: list.displayTitle,
                           subtitle: "\(open.count) open" + (section.isEmpty ? "" : " · \(section)")
                               + (archived ? " · Archived" : ""),
                           progress: (tasks.filter(\.isCompleted).count, tasks.count),
                           rename: list.isSystemInbox ? nil : NXTitleRename(isEditing: $renaming,
                                                                           value: naming ? "" : list.title,
                                                                           placeholder: "Untitled list") { name in
                               workbench.renameList(list.id, to: name)
                           },
                           appearance: list.isSystemInbox ? nil : $appearanceOpen) {
                // A list archived through its parent unarchives with the parent.
                if list.isArchived {
                    Button("Unarchive") { workbench.setArchived(false, for: list) }
                        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.07), radius: 7,
                                                        padding: EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8),
                                                        foreground: NX.textTertiary, hoverForeground: NX.ink))
                        .font(.system(size: NXType.callout, weight: .medium))
                        .fixedSize()
                }
                NXListOptions(list: list, rename: { renaming = true }, editAppearance: { appearanceOpen = true }) { describing = true }
            }
            NXListDescription(list: list, editing: $describing)
            NXChildLists(list: list)
            NXDocumentOutline(list: list, tasksOnly: tasksOnly)
                // The Turn into card draws over the Completed group.
                .zIndex(1)
                .onPreferenceChange(NXDocumentRowsKey.self) { documentRowIDs = $0 }
            // The design's 20s clock, so Completed's done-ago chips move on.
            TimelineView(.periodic(from: .now, by: 20)) { context in
                NXGroupsStack(groups: groups, options: NXRowOptions(showList: false, listID: list.id,
                                                                    now: context.now))
            }
        }
        .onAppear {
            env.store.markOpened(list)
            // A list just made opens ready to be named, but not under an
            // open capture, whose card keeps the keys.
            if workbench.namingListID == list.id || list.title.isEmpty, !list.isSystemInbox, !workbench.captureOpen {
                workbench.namingListID = nil
                naming = true
                renaming = true
            }
        }
        .onChange(of: renaming) { _, editing in if !editing { naming = false } }
    }

    /// The Completed group under a list's document: the tasks done at its top
    /// level once they've settled. As the design's list branch, done subtasks
    /// stay struck in place. A done task the document still draws, with a
    /// task under it still open, isn't listed twice. In the Tasks
    /// presentation the top level is the tasks', so a done task a heading,
    /// list item or text line holds, with no task above it, is listed too.
    @MainActor
    static func completedGroups(_ tasks: [Block], in listID: UUID, workbench: Workbench, showsCompleted: Bool,
                                inDocument: Set<UUID> = [], tasksOnly: Bool = false) -> [NXGroup] {
        let byID = tasksOnly ? Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) : [:]
        let done = BlockTree.completedFold(of: tasks, drawn: inDocument, closing: Set(workbench.closing.keys),
                                           tasksOnly: tasksOnly) { byID[$0] ?? workbench.store.block(id: $0) }
        guard !done.isEmpty else { return [] }
        return [NXGroup(id: "ldone", title: "Completed", icon: "checkmark.circle.fill", color: NX.green, rows: done,
                        collapsible: true, defaultOpen: showsCompleted, completed: true, listID: listID)]
    }

    static func groups(open: [Block], done: [Block], showsCompleted: Bool) -> [NXGroup] {
        var groups = [NXGroup(id: "open", rows: open, showHead: false, emptyText: "No open tasks. Press N to capture one.")]
        if !done.isEmpty {
            groups.append(NXGroup(id: "ldone", title: "Completed", icon: "checkmark.circle.fill", color: NX.green,
                                  rows: done, collapsible: true, defaultOpen: showsCompleted, completed: true))
        }
        return groups
    }
}

/// The list's cover above its header, while it has one on show.
private struct NXListCover: View {
    @Environment(\.displayScale) private var displayScale
    let list: TaskList
    @State private var image: NSImage?
    /// Counts the cover's bytes arriving for a file already named, as from
    /// iCloud, so the image is read again.
    @State private var revision = 0

    var body: some View {
        VStack(spacing: 0) {
            // Always there, so the image loads before there's anything to show.
            Color.clear.frame(height: 0)
            if list.coverFilename != nil, list.coverPresentation == .compact, let image {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 14, style: .continuous), NX.border))
                    .padding(.bottom, 22)
                    .accessibilityElement()
                    .accessibilityLabel("List cover: \(list.coverMetadata?.displayName ?? list.displayTitle)")
            }
        }
        .task(id: "\(list.coverFilename ?? "")@\(coverPixels)#\(revision)") { await load() }
        .onChange(of: list.coverData) { _, _ in revision += 1 }
    }

    /// The longest side the cover is drawn, in pixels: filling the widest the
    /// page gets, 140pt tall, in the cover's own shape.
    private var coverPixels: Int {
        let width = NXPageMeasure.reading
        guard let metadata = list.coverMetadata, metadata.pixelWidth > 0, metadata.pixelHeight > 0 else {
            return Int((width * 2 * displayScale).rounded(.up))
        }
        let pixelWidth = CGFloat(metadata.pixelWidth), pixelHeight = CGFloat(metadata.pixelHeight)
        let fill = max(width / pixelWidth, 140 / pixelHeight)
        return Int((max(pixelWidth, pixelHeight) * fill * displayScale).rounded(.up))
    }

    /// Decodes the cover at the size it's drawn, off the main thread, as a
    /// photo of up to 40 megapixels would otherwise hold up opening the list.
    private func load() async {
        guard let filename = list.coverFilename else {
            image = nil
            return
        }
        let pixels = coverPixels
        if let cached = MediaStore.shared.cachedThumbnail(named: filename, maxPixelSize: pixels) {
            image = cached
            return
        }
        let data = list.coverData
        let decoded = await Task.detached(priority: .userInitiated) {
            MediaStore.shared.thumbnail(named: filename, data: data, maxPixelSize: pixels)
        }.value
        guard !Task.isCancelled else { return }
        image = decoded
    }
}

/// The list header's options, the native extras the design has no place
/// for: the list's own commands (`NXListMenu`), with the page's order,
/// completed tasks, appearance, description and cover.
private struct NXListOptions: View {
    @Environment(AppEnvironment.self) private var env
    let list: TaskList
    /// Renames the list in its header, as a click on its title does.
    let rename: () -> Void
    /// Opens Icon & Colour beneath the list's tile.
    let editAppearance: () -> Void
    /// Starts the description under the header, or writes the one there.
    let describe: () -> Void

    var body: some View {
        Menu {
            NXListMenu(list: list, surface: .page, rename: rename) {
                Picker("Sort", selection: Binding(get: { list.sorting }, set: { env.workbench.setSorting($0, for: list) })) {
                    ForEach(ListSorting.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Completed Tasks", selection: Binding(get: { list.completedVisibility }, set: { visibility in
                    // The list's new choice shows on it at once, over the Completed groups' last fold.
                    env.workbench.completedFold?.lapsed.insert(list.id)
                    env.workbench.setCompletedVisibility(visibility, for: list)
                })) {
                    ForEach(TaskList.CompletedVisibility.allCases) { Text($0.title).tag($0) }
                }
                Divider()
                // The Inbox keeps its own icon and colour.
                if !list.isSystemInbox { Button("Icon & Colour…", action: editAppearance) }
                Button(list.summary.isEmpty ? "Add Description" : "Edit Description", action: describe)
                Menu("Cover") { coverItems }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: NXType.headline, weight: .medium))
        }
        .menuStyle(.button)
        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.07), radius: 7,
                                        padding: EdgeInsets(top: 5, leading: 5, bottom: 5, trailing: 5),
                                        foreground: NX.ink(0.45), hoverForeground: NX.ink))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("List Options")
        .accessibilityLabel("List Options")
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

/// The list's description under its header, 13.8, written in
/// place: a click starts, Return or clicking away commits, Esc cancels.
private struct NXListDescription: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let list: TaskList
    @Binding var editing: Bool
    @State private var draft = ""
    @State private var selection: TextSelection?
    /// The reveal whose description is lit, until it fades.
    @State private var litRevealID: UUID?
    @FocusState private var focused: Bool

    private var revealsSummary: Bool { env.navigator.contentReveal?.revealsSummary(for: list.id) == true }

    /// A search hit in the description, once search has stepped aside.
    private var readyRevealID: UUID? {
        guard revealsSummary, !env.navigator.isSearchOpen else { return nil }
        return env.navigator.contentReveal?.id
    }

    var body: some View {
        // The design's 1.45 line box, as the rows' titles have it.
        let leading = max(0, NXEditor.bodyPointSize * 1.45 - NX.lineHeight(NXEditor.bodyPointSize))
        VStack(alignment: .leading, spacing: 0) {
            if editing || !list.summary.isEmpty || revealsSummary {
                Group {
                    if editing {
                        TextField("Add a description…", text: $draft, selection: $selection, axis: .vertical)
                            .textFieldStyle(.plain)
                            .focused($focused)
                            .onSubmit(commit)
                            .onExitCommand { editing = false }
                            .onAppear {
                                draft = list.summary
                                if selection == nil { selection = TextSelection(insertionPoint: draft.endIndex) }
                                // Once the field is on screen, or the focus can miss it.
                                DispatchQueue.main.async { focused = true }
                            }
                            .onChange(of: focused) { _, now in if !now { commit() } }
                            .accessibilityLabel("List description")
                    } else {
                        Text(list.summary.isEmpty ? "Add a description…" : list.summary)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentShape(Rectangle())
                            .onTapGesture { editing = true }
                            .pointerStyle(.horizontalText)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint("Edits the description")
                            .accessibilityAction { editing = true }
                    }
                }
                .font(.system(size: NXEditor.bodyPointSize))
                .lineSpacing(leading)
                .foregroundStyle(list.summary.isEmpty && !editing ? NX.textQuaternary : NX.textSecondary)
                .padding(.vertical, leading / 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    // Where a search hit landed, in the design's fresh tint, as a revealed line has it.
                    if revealsSummary, litRevealID != nil, litRevealID == env.navigator.contentReveal?.id {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(NX.highlightFill)
                            .padding(-5)
                            .transition(.opacity)
                    }
                }
                .id(ContentReveal.Anchor.listSummary(list.id))
                // Under the title, past the header's tile.
                .padding(.leading, 56)
                .padding(.top, 12)
            }
        }
        .task(id: readyRevealID) {
            litRevealID = readyRevealID
            guard readyRevealID != nil else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            // The design's row background transition: 700ms ease.
            withAnimation(NX.ease(700)) { litRevealID = nil }
        }
        .task(id: readyRevealID) {
            guard readyRevealID != nil, let reveal = env.navigator.contentReveal else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            selection = SearchProjection.range(of: reveal.query, in: list.summary).map { TextSelection(range: $0) }
            if editing { focused = true } else { editing = true }
        }
    }

    private func commit() {
        guard editing else { return }
        editing = false
        let summary = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if summary != list.summary { env.workbench.setListDescription(list.id, to: summary) }
        selection = nil
    }
}

/// The list a nested list sits in, over its header, as the details' "Subtask
/// of" sits over a subtask's title. A click opens it.
private struct NXParentListLink: View {
    @Environment(AppEnvironment.self) private var env
    let parent: TaskList
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        Button { workbench.go(workbench.route(for: parent)) } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .frame(width: 14, height: 14)
                Text("In")
                    .font(.system(size: NXType.caption, weight: .medium))
                    .fixedSize()
                Text(parent.displayTitle)
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(hovering ? NX.ink : NX.textTertiary)
            .padding(.top, 5)
            .padding(.bottom, 5)
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .background(NX.ink(hovering ? 0.07 : 0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Its hover shows at once, as the design's style-hover.
        .onHover { hovering = $0 }
        .accessibilityLabel("In \(parent.displayTitle)")
        .padding(.bottom, 12)
    }
}

/// The lists nested in this one, as a compact group above its document.
private struct NXChildLists: View {
    @Environment(\.nextLibrary) private var library
    let list: TaskList

    var body: some View {
        let children = library.children(of: list)
        VStack(alignment: .leading, spacing: 0) {
            if !children.isEmpty {
                HStack(spacing: 7) {
                    Text("Lists")
                        .font(.system(size: NXType.body, weight: .semibold))
                        .foregroundStyle(NX.ink)
                    Text("\(children.count)")
                        .font(.system(size: NXType.caption, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                        .monospacedDigit()
                }
                // One heading to VoiceOver, as a group's head.
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(children, id: \.id) { NXChildListRow(list: $0) }
                }
                .padding(.top, 2)
            }
        }
        .padding(.top, children.isEmpty ? 0 : 16)
    }
}

/// A nested list: its glyph where a row's checkbox sits, its title and its
/// open count. A click opens it; Tab reaches it with Keyboard navigation on.
private struct NXChildListRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let list: TaskList
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        let count = library.openCount(in: list.id)
        Button { workbench.go(workbench.route(for: list)) } label: {
            HStack(spacing: 0) {
                NXListGlyph(list: list, size: 13)
                    .frame(width: 26, alignment: .leading)
                // 13.8 on the rows' 1.45 line box.
                Text(list.displayTitle)
                    .font(.system(size: NXEditor.bodyPointSize))
                    .foregroundStyle(NX.ink)
                    .lineLimit(1)
                    .padding(.vertical, max(0, NXEditor.bodyPointSize * 1.45 - NX.lineHeight(NXEditor.bodyPointSize)) / 2)
                Spacer(minLength: 8)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: NXType.caption, weight: .medium))
                        .foregroundStyle(NX.textTertiary)
                        .monospacedDigit()
                }
            }
            .padding(.vertical, style.rowVerticalPadding)
            .padding(.horizontal, 10)
            .background(hovering ? NX.ink(0.03) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(NXBareButtonStyle(radius: 9))
        .onHover { hovering = $0 }
        .contextMenu { NXListMenu(list: list, surface: .childRow) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(list.displayTitle)
        .accessibilityValue("\(count) open")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { workbench.go(workbench.route(for: list)) }
    }
}

struct NextLabelScreen: View {
    @Environment(\.nextLibrary) private var library
    /// Every document block, for the order the lists show their tasks in.
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]
    let label: TaskLabel

    var body: some View {
        // Ordered here, where the workbench isn't read, so it doesn't walk every outline again.
        NXLabelPage(label: label, tasks: NextTasksScreen.outlineOrder(library: library, blocks: blocks))
    }
}

/// A label's tasks, already in outline order, which its open group keeps,
/// as the design's keeps its tasks' own order.
private struct NXLabelPage: View {
    @Environment(AppEnvironment.self) private var env
    let label: TaskLabel
    let tasks: [Block]

    var body: some View {
        let workbench = env.workbench
        let mine = tasks.filter { $0.labelIDs.contains(label.id) }
        let open = mine.filter { !$0.isCompleted || workbench.closing[$0.id] != nil }
        let done = mine.filter { $0.isCompleted && workbench.closing[$0.id] == nil }.sorted(by: Block.byCompletionDate)
        let groups = NextListScreen.groups(open: open, done: done, showsCompleted: env.settings.showsCompletedTasks)
        NXPage(rowIDs: NXGroupsStack.rowIDs(groups, workbench: workbench)) {
            NXScreenHeader(tile: .icon("tag.fill"), color: label.nxColor, title: "#\(label.name)",
                           subtitle: "\(open.count) open \(open.count == 1 ? "task" : "tasks") with this label",
                           progress: (mine.filter(\.isCompleted).count, mine.count))
            // The design's 20s clock, so Completed's done-ago chips move on.
            TimelineView(.periodic(from: .now, by: 20)) { context in
                NXGroupsStack(groups: groups, options: NXRowOptions(showList: true, now: context.now))
            }
            NXAddRow(text: "Add a task")
        }
    }
}
