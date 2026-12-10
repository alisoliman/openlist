//
//  NextCommand.swift
//  openlist
//
//  Search and commands (MacCommand, ⌘K): a centred panel over the dimmed,
//  blurred window with the search field and esc; Tasks, with a ring to
//  finish each and the matched words in bold; Notes; and what can be done
//  with the selected task (Change date D, Plan for today P, Move to
//  list… L); and Ask Openlist for what's typed, whose answer shows here.
//  ↑↓ move the highlight, which slides; ↵ runs it; esc closes.
//

import SwiftData
import SwiftUI

/// One row of the panel.
enum NXCommandItem: Identifiable, Equatable {
    case task(SearchHit)
    case note(SearchHit)
    case list(SearchHit)
    case action(NXCommandAction)
    /// Move to list…'s choices.
    case moveTo(UUID, String)
    /// The meeting on show, waiting in the Inbox, filed into a list, or
    /// kept as a list of its own (nil).
    case fileMeeting(UUID?, String)
    /// A command of the app's own, such as Record meeting.
    case command(NXAppCommand)
    /// What's typed, asked of Openlist on this Mac (`NXAsk`).
    case ask(String)

    var id: String {
        switch self {
        case let .task(hit), let .note(hit), let .list(hit): "hit:\(hit.id)"
        case let .action(action): "action:\(action.rawValue)"
        case let .moveTo(id, _): "move:\(id)"
        case let .fileMeeting(id, _): "file:\(id?.uuidString ?? "list")"
        case let .command(command): "command:\(command.rawValue)"
        case .ask: "ask"
        }
    }
}

/// The app's own commands ⌘K finds by name: Record meeting, or Stop
/// recording while one records (MacMeeting).
enum NXAppCommand: String, CaseIterable {
    case recordMeeting, stopRecording, changes

    var title: String {
        switch self {
        case .recordMeeting: "Record meeting"
        case .stopRecording: "Stop recording meeting"
        case .changes: "Changes"
        }
    }

    var symbol: String {
        switch self {
        case .recordMeeting: "waveform"
        case .stopRecording: "stop.circle"
        case .changes: "clock.arrow.circlepath"
        }
    }

    /// More words it's found by than its title: Changes by "history" and "undo".
    var searchWords: [String] {
        switch self {
        case .changes: ["history", "undo", "edits"]
        default: []
        }
    }
}

/// What can be done with the selected task from the panel, with the key
/// that does it on the page.
enum NXCommandAction: String, CaseIterable {
    case changeDate, planToday, moveToList

    var title: String {
        switch self {
        case .changeDate: "Change date"
        case .planToday: "Plan for today"
        case .moveToList: "Move to list…"
        }
    }

    var symbol: String {
        switch self {
        case .changeDate: "calendar"
        case .planToday: "clock"
        case .moveToList: "folder"
        }
    }

    var key: String {
        switch self {
        case .changeDate: "D"
        case .planToday: "P"
        case .moveToList: "L"
        }
    }
}

struct NXCommandSection: Identifiable {
    let title: String
    let items: [NXCommandItem]
    var id: String { title }
}

@MainActor
enum NXCommandPanel {
    /// The panel's sections for what's typed: in Move to list…, the lists;
    /// otherwise the matching tasks (open first), notes and lists, then what
    /// can be done with the selected task.
    static func sections(env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) -> [NXCommandSection] {
        let workbench = env.workbench
        let selected = selectedTasks(env)
        // A meeting's notes waiting in the Inbox, on show: where they can be filed.
        var filing: [(id: UUID, title: String)]?
        if case let .list(id) = env.navigator.route, let meeting = env.store.list(id: id), meeting.waitsInInbox,
           meeting.meeting != nil {
            filing = library.lists.filter { !$0.isSystemInbox && $0.id != id && !$0.waitsInInbox }.map { ($0.id, $0.displayTitle) }
        }
        // A done task's date and plan don't change: those actions aren't
        // offered for done tasks alone.
        var unavailable: Set<NXCommandAction> = []
        if !workbench.canSchedule(selected) { unavailable.insert(.changeDate) }
        if !workbench.canPlan(selected) { unavailable.insert(.planToday) }
        return sections(hits: NXSearch.hits(overlays.search, workbench: workbench), query: workbench.searchQuery,
                        picksList: workbench.commandPicksList, selectedCount: selected.count, unavailable: unavailable,
                        lists: library.lists.map { ($0.id, $0.displayTitle) }, currentListIDs: Set(selected.compactMap(\.listID)),
                        commands: [workbench.meeting.isActive ? .stopRecording : .recordMeeting, .changes], meetingFiling: filing,
                        asks: AskOpenlist.isAvailable())
    }

    /// The sections for `hits` found for `query`, with `selectedCount` tasks
    /// selected on the page beneath, or in Move to list… the `lists` that
    /// aren't the one the selected task is already in. Where Openlist
    /// `asks`, what's typed can be asked: first when it reads as a question,
    /// last otherwise.
    static func sections(hits: [SearchHit], query: String, picksList: Bool, selectedCount: Int,
                         unavailable: Set<NXCommandAction> = [], lists: [(id: UUID, title: String)], currentListIDs: Set<UUID>,
                         commands: [NXAppCommand] = [], meetingFiling: [(id: UUID, title: String)]? = nil,
                         asks: Bool = false) -> [NXCommandSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if picksList {
            let choices = lists.filter { !currentListIDs.contains($0.id) || currentListIDs.count > 1 }
                .filter { needle.isEmpty || $0.title.localizedStandardContains(needle) }
            return choices.isEmpty ? [] : [NXCommandSection(title: "Move to", items: choices.map { .moveTo($0.id, $0.title) })]
        }
        var sections: [NXCommandSection] = []
        let tasks = hits.filter { $0.symbol == "circle" } + hits.filter { $0.symbol == "checkmark.circle" }
        let listHits = hits.filter { $0.symbol == "square.2.layers.3d" }
        let notes = hits.filter { !["circle", "checkmark.circle", "square.2.layers.3d"].contains($0.symbol) }
        if !tasks.isEmpty { sections.append(NXCommandSection(title: "Tasks", items: tasks.prefix(6).map { .task($0) })) }
        if !notes.isEmpty { sections.append(NXCommandSection(title: "Notes", items: notes.prefix(4).map { .note($0) })) }
        if !listHits.isEmpty { sections.append(NXCommandSection(title: "Lists", items: listHits.prefix(3).map { .list($0) })) }
        // What can be done with the selected task: all of it under what's
        // found, as MacCommand's "zig" shows it, and with nothing found only
        // what the words name, so a search that finds nothing says so
        // rather than offer an unrelated command.
        let found = !hits.isEmpty
        let offered = NXCommandAction.allCases.filter { !unavailable.contains($0) }
        let named = offered.filter { !needle.isEmpty && $0.title.localizedStandardContains(needle) }
        // The ones the words name come first ("move" finds Move to list…).
        let actions = needle.isEmpty ? offered
            : found ? named + offered.filter { !named.contains($0) } : named
        // The app's commands, found by what's typed.
        let appCommands = commands.filter { command in
            !needle.isEmpty && (command.title.localizedStandardContains(needle)
                                || command.searchWords.contains { $0.localizedStandardContains(needle) })
        }
        if !appCommands.isEmpty { sections.append(NXCommandSection(title: "Commands", items: appCommands.map { .command($0) })) }
        // File Meeting, for the meeting on show that waits in the Inbox: all
        // its places with nothing typed or for the start of "file" or
        // "meeting", else the lists a word of whose name starts as typed. Two
        // letters at least, so a letter or two inside a word floods nothing.
        if let meetingFiling {
            let places: [NXCommandItem] = [.fileMeeting(nil, "Keep as a List")] + meetingFiling.map { .fileMeeting($0.id, $0.title) }
            let words = needle.lowercased()
            let asked = needle.isEmpty || words.count >= 2 && ["file", "meeting", "file meeting"].contains { $0.hasPrefix(words) }
            let shown = asked ? places : words.count < 2 ? [] : places.filter { place in
                guard case let .fileMeeting(_, title) = place else { return false }
                let name = title.lowercased()
                return name.hasPrefix(words) || name.split(separator: " ").contains { $0.hasPrefix(words) }
            }
            if !shown.isEmpty { sections.append(NXCommandSection(title: "File Meeting", items: shown)) }
        }
        if selectedCount > 0, !actions.isEmpty {
            sections.append(NXCommandSection(title: selectedCount == 1 ? "With the selected task" : "With the \(selectedCount) selected tasks",
                                             items: actions.map { .action($0) }))
        }
        if let offer = NXAsk.offer(needle, available: asks) {
            let ask = NXCommandSection(title: "Openlist", items: [.ask(needle)])
            if offer == .first { sections.insert(ask, at: 0) } else { sections.append(ask) }
        }
        return sections
    }

    static func items(env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) -> [NXCommandItem] {
        sections(env: env, library: library, overlays: overlays).flatMap(\.items)
    }

    /// The tasks the page beneath has selected, or focused, or open.
    static func selectedTasks(_ env: AppEnvironment) -> [Block] {
        // Captures being filed by File all aren't there to act on.
        if env.navigator.route == .inbox, env.workbench.isFilingAllCaptures { return [] }
        return env.workbench.targetIDs.compactMap { env.store.block(id: $0) }.filter { $0.isTask && $0.trashID == nil }
    }

    static func run(_ item: NXCommandItem, env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) {
        let workbench = env.workbench
        switch item {
        case let .task(hit), let .note(hit), let .list(hit):
            NXSearch.open(hit, env: env, library: library, overlays: overlays)
        case let .action(action):
            let ids = selectedTasks(env).map(\.id)
            guard let first = ids.first else { return }
            switch action {
            case .changeDate:
                env.navigator.isSearchOpen = false
                // Once the panel has gone, so the date panel grows from the row.
                DispatchQueue.main.async {
                    // On the Inbox it hangs under the open capture's card.
                    workbench.openDatePanel(ids, anchor: NXDatePanelAnchor.row(workbench.focusID.flatMap { ids.contains($0) ? $0 : nil } ?? first),
                                            byKey: true, hangsFromRow: env.navigator.route != .inbox)
                }
            case .planToday:
                env.navigator.isSearchOpen = false
                workbench.plan(ids)
            case .moveToList:
                workbench.commandPicksList = true
                workbench.searchQuery = ""
                workbench.searchIndex = 0
            }
        case let .moveTo(listID, _):
            let ids = selectedTasks(env).map(\.id)
            env.navigator.isSearchOpen = false
            workbench.move(ids, to: listID)
        case let .fileMeeting(parentID, _):
            env.navigator.isSearchOpen = false
            guard case let .list(id) = env.navigator.route, let meeting = env.store.list(id: id) else { return }
            workbench.fileMeeting(meeting, under: parentID.flatMap { env.store.list(id: $0) })
        case let .command(command):
            env.navigator.isSearchOpen = false
            switch command {
            case .recordMeeting: workbench.meeting.start()
            case .stopRecording: workbench.meeting.stop()
            case .changes: workbench.showsChanges = true
            }
        case let .ask(question):
            // The answer takes the results' place, under the field.
            workbench.ask.ask(question, tasks: NXAsk.askable(library))
        }
    }

    /// What VoiceOver hears for the highlighted row.
    static func spoken(_ item: NXCommandItem) -> String {
        switch item {
        case let .task(hit), let .note(hit), let .list(hit): NXSearchRow.spoken(hit)
        case let .action(action): "\(action.title), \(action.key)"
        case let .moveTo(_, title): "Move to \(title)"
        case let .fileMeeting(id, title): id == nil ? title : "File in \(title)"
        case let .command(command): command.title
        case let .ask(question): "Ask Openlist: \(question)"
        }
    }
}

// MARK: - Layer

/// The panel over the whole window, which it dims; the window under it blurs.
struct NXCommandLayer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let overlays: NXOverlayState

    var body: some View {
        let navigator = env.navigator
        ZStack(alignment: .top) {
            if navigator.isSearchOpen {
                NX.commandScrim
                    .contentShape(Rectangle())
                    .onTapGesture { navigator.isSearchOpen = false }
                    .transition(.opacity)
                    .accessibilityHidden(true)
                NXCommandCard(overlays: overlays)
                    .padding(.top, 120)
                    .padding(.horizontal, 20)
                    .transition(NXMotion.transition(.scale(scale: 0.98, anchor: .top).combined(with: .opacity), style))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(style.slides ? .smooth(duration: 0.18) : NXMotion.fade, value: navigator.isSearchOpen)
    }
}

extension NX {
    /// Over the window under ⌘K: the ground at 55%, black at 50% in dark mode.
    static let commandScrim = dynamicAlpha(light: (0xEEECE9, 0.55), dark: (0x000000, 0.5),
                                           increasedLight: (0xEEECE9, 0.75), increasedDark: (0x000000, 0.7))
    /// The panel's drop, `0 30px 80px rgba(30,30,60,.22)`.
    static let commandShadow = dynamicAlpha(light: (0x1E1E3C, 0.22), dark: (0x000000, 0.6))
}

// MARK: - Card

private struct NXCommandCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let overlays: NXOverlayState
    @Namespace private var well
    @State private var pointedID: String?
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var workbench = env.workbench
        let session = overlays.search
        let options = NXSearch.options(workbench)
        let sections = NXCommandPanel.sections(env: env, library: library, overlays: overlays)
        let items = sections.flatMap(\.items)
        let index = min(workbench.searchIndex, max(0, items.count - 1))
        let highlighted = items.indices.contains(index) ? items[index].id : nil
        let needle = session.hitsOptions.needle
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: workbench.commandPicksList ? "folder" : "magnifyingglass")
                    .font(.system(size: NXGlyph.well, weight: .medium))
                    .foregroundStyle(NX.icon)
                    .frame(width: 20)
                TextField(workbench.commandPicksList ? "Move to list…" : "Search or run a command",
                          text: $workbench.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.field))
                    .foregroundStyle(NX.ink)
                    .focused($focused)
                    .onChange(of: workbench.searchQuery) { _, typed in
                        workbench.searchIndex = 0
                        // Typing on moves on from the question: its answer, or the wait, goes.
                        if let asked = workbench.ask.asked, typed.trimmingCharacters(in: .whitespacesAndNewlines) != asked.question {
                            workbench.ask.dismiss()
                        }
                    }
                    .accessibilityLabel(workbench.commandPicksList ? "Move to list" : "Search")
                NXCap("esc", height: 20)
            }
            .frame(height: 56)
            .padding(.horizontal, 16)
            if let asked = workbench.ask.asked {
                Rectangle().fill(NX.border).frame(height: 1)
                NXAnswerCard(asked: asked, addInstead: {
                    // Into a new-task row where you are, to add with ↵.
                    let question = asked.question
                    env.navigator.isSearchOpen = false
                    DispatchQueue.main.async { workbench.newTask(text: question) }
                }, dismiss: { workbench.ask.dismiss() })
                    .padding(.top, 6)
                    .transition(NXMotion.transition(.opacity.combined(with: .offset(y: 6)), style))
            } else if !sections.isEmpty || !options.needle.isEmpty {
                Rectangle().fill(NX.border).frame(height: 1).padding(.horizontal, 0)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(sections.enumerated()), id: \.element.id) { offset, section in
                            Text(section.title)
                                .font(.system(size: NXType.callout, weight: .semibold))
                                .foregroundStyle(NX.textSecondary)
                                .padding(.horizontal, 14)
                                .padding(.top, offset == 0 ? 6 : 10)
                                .padding(.bottom, 6)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(section.items) { item in
                                let position = items.firstIndex(of: item) ?? 0
                                NXCommandRow(item: item, needle: needle, on: item.id == highlighted)
                                    .background {
                                        if item.id == highlighted {
                                            // The well slides between rows; with Reduce Motion it
                                            // fades in place, as the sidebar's does.
                                            if style.slides {
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(NX.ink(0.1))
                                                    .matchedGeometryEffect(id: "well", in: well)
                                            } else {
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .fill(NX.ink(0.1))
                                                    .transition(.opacity)
                                            }
                                        }
                                    }
                                    .id(item.id)
                                    .onHover { inside in
                                        guard inside, position != index else { return }
                                        pointedID = item.id
                                        workbench.searchIndex = position
                                    }
                                    .onTapGesture { NXCommandPanel.run(item, env: env, library: library, overlays: overlays) }
                                    .accessibilityAction { NXCommandPanel.run(item, env: env, library: library, overlays: overlays) }
                                    .transition(.opacity)
                            }
                        }
                        if sections.isEmpty {
                            Text(footer(session: session, typed: options))
                                .font(.system(size: NXType.body))
                                .foregroundStyle(NX.textTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 18)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    // The highlight slides between rows; results come and go without jumping.
                    .animation(NXMotion.state(style), value: index)
                    .animation(NXMotion.state(style), value: items.map(\.id))
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 480)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(NXCommandScroll(id: highlighted))
            }
        }
        .padding(8)
        .frame(width: 640)
        .background {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.panel)
                shape.strokeBorder(NX.panelRim, lineWidth: 1)
            }
            .shadow(color: NX.commandShadow, radius: 40, y: 30)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search and commands")
        .accessibilityAddTraits(.isModal)
        .background { NXSearchCorpus(session: session) }
        .onChange(of: options, initial: true) { _, updated in
            overlays.searchUnavailable = nil
            session.update(options: updated)
        }
        .onChange(of: highlighted) { _, id in
            let byPointer = id != nil && id == pointedID
            pointedID = nil
            guard !byPointer, let id, let item = items.first(where: { $0.id == id }) else { return }
            AccessibilityNotification.Announcement(NXCommandPanel.spoken(item)).post()
        }
        // Return pressed before the answer opens its first result once it
        // arrives, unless the query changed in between.
        .onChange(of: NXSearch.isAnswering(session, workbench: workbench)) { _, answering in
            guard !answering, let pending = overlays.pendingSearchOpen else { return }
            overlays.pendingSearchOpen = nil
            guard pending == NXSearch.options(workbench),
                  let first = NXCommandPanel.items(env: env, library: library, overlays: overlays).first else { return }
            NXCommandPanel.run(first, env: env, library: library, overlays: overlays)
        }
        .animation(NXMotion.state(style), value: workbench.ask.asked)
        .onDisappear {
            session.cancel()
            overlays.pendingSearchOpen = nil
            workbench.commandPicksList = false
            workbench.ask.dismiss()
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: workbench.commandPicksList) { _, _ in focused = true }
    }

    private func footer(session: SearchSession, typed: SearchOptions) -> String {
        if let unavailable = overlays.searchUnavailable { return unavailable }
        if env.workbench.commandPicksList { return "No list called “\(typed.needle)”" }
        if session.isSlow || NXSearch.isAnswering(session, workbench: env.workbench) { return "Searching…" }
        return "Nothing matches “\(typed.needle)”"
    }
}

/// Keeps the highlighted row in view as the arrows move it.
private struct NXCommandScroll: ViewModifier {
    let id: String?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: id) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
    }
}

/// A row: a task's ring, a note's page, a list's ring or a command's
/// symbol; the words with what matched in bold; where it is and when, or
/// the command's key; ↵ on the highlighted row.
private struct NXCommandRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let item: NXCommandItem
    let needle: String
    let on: Bool

    var body: some View {
        HStack(spacing: 12) {
            leading.frame(width: 18, height: 18)
            title
                .font(.system(size: NXType.row))
                .foregroundStyle(isDone ? NX.textSecondary : NX.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let meta {
                Text(meta)
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            if case let .action(action) = item {
                NXCap(action.key, height: 20)
            } else if on {
                NXCap("↵", height: 20).transition(.opacity)
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NXCommandPanel.spoken(item))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        // The ring the row hides from VoiceOver, as an action of its own.
        .accessibilityActions {
            if case .task = item, let block {
                Button(block.isCompleted || env.workbench.closing[block.id] != nil ? "Reopen" : "Mark as done") {
                    env.workbench.toggle(block.id)
                }
            }
        }
    }

    private var isDone: Bool {
        if case let .task(hit) = item { return hit.symbol == "checkmark.circle" }
        return false
    }

    private var block: Block? {
        switch item {
        case let .task(hit), let .note(hit):
            if case let .block(id) = hit.id { return env.store.block(id: id) }
            return nil
        default: return nil
        }
    }

    @ViewBuilder private var leading: some View {
        switch item {
        case .task:
            if let block {
                NXCheckbox(filled: block.isCompleted || env.workbench.closing[block.id] != nil,
                           closing: env.workbench.closing[block.id], priority: .none, title: block.displayTitle, size: 18) {
                    env.workbench.toggle(block.id)
                }
            } else {
                Circle().strokeBorder(NX.openRing, lineWidth: 1.5)
            }
        case .note:
            Image(systemName: "doc.text").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        case let .list(hit):
            if case let .list(id) = hit.id, let list = library.list(id) { NXListIcon(list: list) }
            else { Image(systemName: "square.2.layers.3d").font(.system(size: NXGlyph.row)).foregroundStyle(NX.icon) }
        case let .moveTo(id, _):
            if let list = library.list(id) { NXListIcon(list: list) }
        case let .fileMeeting(id, _):
            if let id, let list = library.list(id) { NXListIcon(list: list) }
            else { Image(systemName: "folder").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon) }
        case let .action(action):
            Image(systemName: action.symbol).font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        case let .command(command):
            Image(systemName: command.symbol).font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        case .ask:
            Image(systemName: "sparkle").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        }
    }

    private var title: Text {
        switch item {
        case let .task(hit), let .note(hit), let .list(hit): Text(Self.bolded(hit.title, needle: needle))
        case let .action(action): Text(action.title)
        case let .moveTo(_, name): Text(Self.bolded(name, needle: env.workbench.searchQuery))
        case let .fileMeeting(id, name): Text(Self.bolded(id == nil ? name : "File in \(name)", needle: needle))
        case let .command(command): Text(Self.bolded(command.title, needle: needle))
        case let .ask(question): Text("Ask Openlist  \(Text("“\(question)”").foregroundStyle(NX.textSecondary))")
        }
    }

    /// "Home · Today 18:00" for a task, its list for a note.
    private var meta: String? {
        switch item {
        case .task:
            guard let block else { return nil }
            let list = library.list(block.listID)?.displayTitle
            let when = block.when
            let day = when.hasDay || when.isSomeday ? when.label() : nil
            let parts = [list, day].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .note:
            return block.flatMap { library.list($0.listID)?.displayTitle }
        case let .list(hit):
            return hit.context.isEmpty ? nil : hit.context
        default:
            return nil
        }
    }

    /// The words with what was typed in bold, folded as the search folds it.
    static func bolded(_ text: String, needle: String) -> AttributedString {
        var value = AttributedString(text)
        let needle = needle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty,
           let range = value.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
            value[range].font = .system(size: NXType.row, weight: .bold)
        }
        return value
    }
}
