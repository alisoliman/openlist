//
//  FindScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Find (mockup 13), pushed from Lists: words and filters in one field, the
/// Mac's task query language. A word it knows (a #label, a list, today,
/// overdue, starred, done…) becomes a chip in the field once typed; tapping
/// one takes it out. The chips under the field toggle the common filters.
/// Results are open tasks, done ones too with "done", late first, then by
/// when they're due, each with its list.
///
/// 0.5 s (docs/design/ios-taste/C.md): the field, then results grouped by
/// kind (lists whose name holds the words, the tasks, the done ones) with
/// the typed words lit in each title, or a passage of the note they matched.
/// Before anything's typed, the person's labels and lists to start from.
struct FindScreen: View {
    let query: String
    @Environment(\.phoneLibrary) private var library
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]

    /// The common filters' chips, words of the query language. Ahead of them
    /// Open, a chip only, never a word (typing "open" searches for it): on
    /// its own every open task, the iPad's way to all of them as Search's
    /// Open is the phone's. Open and Done each turn the other off
    /// (`setting`).
    static let filters = ["today", "overdue", "starred", "done"]

    /// The chips after one is set on or off: Open and Done can't both be on,
    /// so turning one on turns the other off, however it's turned on (a tap,
    /// the word typed, No results' "Include done tasks").
    static func setting(_ chip: Chip, on: Bool, filters: [String], onlyOpen: Bool) -> (filters: [String], onlyOpen: Bool) {
        var filters = filters, onlyOpen = onlyOpen
        switch chip {
        case .open:
            onlyOpen = on
            if on { filters.removeAll { $0 == "done" } }
        case let .filter(word):
            filters.removeAll { $0 == word }
            if on { filters.append(word) }
            if on, word == "done" { onlyOpen = false }
        }
        return (filters, onlyOpen)
    }

    /// One of Find's chips: Open, or a filter word's.
    enum Chip: Equatable {
        case open
        case filter(String)
    }

    /// A filter's chip: "Today", "Overdue", "Starred", "Done".
    static func filterTitle(_ word: String) -> String { word.prefix(1).uppercased() + word.dropFirst() }

    var body: some View {
        // Ordered here, out of typing's way, so a keystroke filters the tasks
        // without walking every outline again.
        FindPage(query: query, pool: library.tasksInOutlineOrder(blocks: blocks))
    }

    /// Emphasize date and status filters. A label's
    /// colour is its dot's (`dot(of:in:library:)`), not its words'.
    static func tint(of token: String, in language: TaskQuery) -> Color {
        switch language.vocab.first(where: { $0.word == token })?.kind {
        case .date: OL.accentText
        case .status: OL.successText
        case .label, .flag, .list, nil: OL.ink
        }
    }

    /// A label token's own colour, for the dot before its name.
    static func dot(of token: String, in language: TaskQuery, library: NextLibrary) -> Color? {
        language.vocab.first { $0.word == token && $0.kind == .label }?.labelID.flatMap(library.label)?.accent.color
    }

    // MARK: Results

    /// Whether Find ends with the archived lists: Done is its only filter and
    /// nothing else is typed, as Lists' Done chip opens it.
    static func showsArchivedLists(tokens: [String], filters: [String], text: String) -> Bool {
        tokens.isEmpty && filters == [ListsScreen.doneQuery] && text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The list every one of `results` is in, when they share one.
    static func sharedList(of results: [Block], in library: NextLibrary) -> TaskList? {
        guard let id = results.first?.listID ?? nil, results.allSatisfy({ $0.listID == id }) else { return nil }
        return library.list(id)
    }

    /// The results' header: "4 tasks", or "4 tasks in Weekend in Kyoto"
    /// when they're all in one list.
    static func resultsTitle(count: Int, list: String?) -> String {
        let tasks = "\(count) \(count == 1 ? "task" : "tasks")"
        return list.map { "\(tasks) in \($0)" } ?? tasks
    }

    /// Active lists whose name holds every word typed, in the sidebar's
    /// order: Find's Lists group.
    static func lists(matching words: [String], in library: NextLibrary) -> [TaskList] {
        guard !words.isEmpty else { return [] }
        return library.lists.filter { list in
            words.allSatisfy { list.displayTitle.range(of: $0, options: OLMatchHighlight.options) != nil }
        }
    }

    /// The query's tasks, open first: late, then by due date, then undated
    /// in the lists' order; done ones after, most recently done first.
    static func results(for query: String, language: TaskQuery, library: NextLibrary, blocks: [Block], now: Date,
                        calendar: Calendar) -> [Block] {
        results(for: query, language: language, pool: library.tasksInOutlineOrder(blocks: blocks), now: now,
                calendar: calendar)
    }

    /// The same from `pool`, every task already in the lists' order. "done"
    /// beside other words lets done tasks in too; on its own, as Lists' Done
    /// chip asks, it's the done tasks only.
    /// `onlyOpen`, Open's chip: open tasks only, and with nothing else asked
    /// for, every one.
    static func results(for query: String, language: TaskQuery, pool: [Block], now: Date, calendar: Calendar,
                        onlyOpen: Bool = false) -> [Block] {
        let asksNothing = query.trimmingCharacters(in: .whitespaces).isEmpty
        let found = asksNothing && onlyOpen
            ? pool.filter { $0.isTask && !$0.isCompleted && $0.trashID == nil }
            : language.apply(query, to: pool, now: now, calendar: calendar, searchesNotes: true)
                .filter { !onlyOpen || !$0.isCompleted }
        if query.trimmingCharacters(in: .whitespaces).lowercased() == "done" {
            return found.filter(\.isCompleted).sorted(by: Block.byCompletionDate)
        }
        let place = Dictionary(pool.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let open = found.filter { !$0.isCompleted }.sorted { lhs, rhs in
            switch (lhs.dueDate, rhs.dueDate) {
            case let (left?, right?) where left != right: left < right
            case (_?, nil): true
            case (nil, _?): false
            default: (place[lhs.id] ?? 0) < (place[rhs.id] ?? 0)
            }
        }
        return open + found.filter(\.isCompleted).sorted(by: Block.byCompletionDate)
    }
}

/// Find's field, its filters and what they find in `pool`.
private struct FindPage: View {
    let query: String
    /// Every task in the lists' order.
    let pool: [Block]
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// The words the field shows as chips, in the order they came.
    @State private var tokens: [String] = []
    /// The common filters on, which light their chips under the field
    /// rather than joining the field.
    @State private var filters: [String] = []
    /// Open's chip: open tasks only.
    @State private var onlyOpen = false
    /// What's typed after them.
    @State private var text = ""
    @State private var didStart = false
    @FocusState private var isFocused: Bool
    @Environment(\.showsWorkspaceToolbar) private var showsSidebar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.olStyle) private var style

    var body: some View {
        ScrollViewReader { scroll in
            page
                // At the accessibility sizes the title and the way back take
                // most of what the keyboard leaves: typing scrolls the field
                // to the top, so its chips and the start's show above the keys.
                .onChange(of: isFocused) { _, focused in
                    guard focused, dynamicTypeSize.isAccessibilitySize else { return }
                    withAnimation(style.animation(OLStyle.progress)) {
                        scroll.scrollTo(Self.field, anchor: .top)
                    }
                }
        }
    }

    private static let field = "find.field"

    @ViewBuilder private var page: some View {
        let navigator = env.navigator
        let language = library.findQuery
        let full = (tokens + filters + [text]).joined(separator: " ")
        let isEmpty = full.trimmingCharacters(in: .whitespaces).isEmpty && !onlyOpen
        let results = isEmpty ? [] : FindScreen.results(for: full, language: language, pool: pool,
                                                       now: env.now, calendar: env.settings.calendar, onlyOpen: onlyOpen)
        // The words typed, not the chips: what's lit in each title, and what
        // a list's name can hold.
        let words = isEmpty ? [] : language.parse(full).filter.text
        let lists = FindScreen.lists(matching: words, in: library)
        // From an iPad's sidebar, which shows where it is, there's no back
        // button: the title starts the page, where Lists has its own.
        let isSidebarPlace = env.isSidebarPlace(.find(query), showsSidebar: showsSidebar)
        OLScreen(identifier: PhoneRoute.find(query).screenIdentifier) {
            if !isSidebarPlace {
                OLTopBar { OLBackButton(env.backTitle(for: .find(query))) { navigator.pop() } }
            }
        } content: {
            OLHeader("Find", topSpacing: isSidebarPlace ? 6 : 4)
            OLSearchField(text: $text, prompt: tokens.isEmpty ? "Find a task, note or #label" : "Add words or filters",
                          focus: $isFocused, clearTokens: tokens.isEmpty ? nil : { tokens = [] }) {
                ForEach(tokens, id: \.self) { token in
                    OLChipButton(OLChip(token, style: .token, tint: FindScreen.tint(of: token, in: language),
                                        dot: FindScreen.dot(of: token, in: language, library: library))) { remove(token) }
                        .accessibilityLabel("\(token), filter")
                        .accessibilityHint("Removes it")
                }
            }
            .padding(.top, OLMetrics.headerGap)
            .id(Self.field)
            .onChange(of: text) { _, typed in absorb(typed, language: language) }
            .onSubmit { absorb(text + " ", language: language) }
            .accessibilityIdentifier("find.field")
            OLFlowLayout {
                OLChipButton(OLChip("Open", style: onlyOpen ? .on : .plain, small: true)) { set(.open, on: !onlyOpen) }
                    .accessibilityIdentifier("find.filter.open")
                ForEach(FindScreen.filters, id: \.self) { word in
                    // In sentence case, as every other control: the word typed stays lowercase.
                    OLChipButton(OLChip(FindScreen.filterTitle(word), style: filters.contains(word) ? .on : .plain,
                                        small: true)) { toggle(word) }
                        .accessibilityIdentifier("find.filter.\(word)")
                }
            }
            .padding(.top, 12)
            // Done on its own, as Lists' Done chip asks (or the iPad's
            // Search on Done), ends with the archived lists.
            let archived = !onlyOpen && FindScreen.showsArchivedLists(tokens: tokens, filters: filters, text: text)
                ? library.archivedRoots : []
            if isEmpty {
                start(language: language)
                    .padding(.top, OLMetrics.groupGap)
            } else if results.isEmpty && lists.isEmpty && archived.isEmpty {
                noResults(for: full.trimmingCharacters(in: .whitespaces), language: language)
                    .padding(.top, OLMetrics.groupGap)
                    .accessibilityIdentifier("find.noResults")
            } else {
                if !lists.isEmpty {
                    OLGroup("Lists") {
                        VStack(spacing: 0) {
                            ForEach(Array(lists.enumerated()), id: \.element.id) { index, list in
                                FindListRow(list: list, words: words, separator: index == 0 ? .none : .inset(72))
                            }
                        }
                        .olCard()
                    }
                    .accessibilityIdentifier("find.lists")
                }
                if !results.isEmpty {
                    let open = results.filter { !$0.isCompleted }
                    let done = results.filter(\.isCompleted)
                    // Every result in one list: the header names it, once,
                    // and the rows leave out the list they'd all repeat.
                    let shared = FindScreen.sharedList(of: results, in: library)
                    OLGroup(FindScreen.resultsTitle(count: results.count, list: shared?.displayTitle)) {
                        if !open.isEmpty { rows(open, words: words, namesList: shared == nil) }
                        if !done.isEmpty {
                            OLGroupHeader("Done")
                                .padding(.top, open.isEmpty ? 0 : 10)
                            rows(done, words: words, namesList: shared == nil)
                        }
                    }
                    .accessibilityIdentifier("find.results")
                    // The iPad's keys reach rows not drawn yet, the open and
                    // the done in one order.
                    .padRowOrder((open + done).map { PadRowEntry(task: $0.id, scrollID: $0.id) })
                }
            }
            // Under a quiet header, each opening its page (`PhoneLists` has
            // no ⋯ to show them from).
            if !archived.isEmpty {
                OLQuietHeader("Archived lists", symbol: "archivebox")
                    .padding(.top, OLMetrics.groupGap)
                    .accessibilityIdentifier("find.archived")
                VStack(spacing: 0) {
                    ForEach(Array(archived.enumerated()), id: \.element.id) { index, list in
                        FindListRow(list: list, words: [], separator: index == 0 ? .none : .inset(72))
                            .accessibilityIdentifier("find.archived.\(list.displayTitle)")
                    }
                }
                .olCard()
                .padding(.top, 8)
            }
        }
        .onAppear {
            guard !didStart else { return }
            didStart = true
            // Words it doesn't know stay in the field as typed; the rest become chips.
            let opening = query.hasSuffix(" ") || query.isEmpty ? query : query + " "
            text = opening
            absorb(opening, language: language)
            if query.isEmpty { isFocused = true }
        }
    }

    /// The tasks as card rows, each with its list unless the group's
    /// header names the one they share.
    private func rows(_ tasks: [Block], words: [String], namesList: Bool) -> some View {
        OLCardRows(tasks, lazy: true) { task, separator in
            PhoneTaskRow(task: task, context: .list, subtitle: namesList ? library.list(task.listID)?.displayTitle : nil,
                         separator: separator, highlight: words)
        }
    }

    // MARK: Start

    /// Before anything's typed: the person's own labels and lists, each a
    /// chip that becomes the search, rather than words about how to search.
    private func start(language: TaskQuery) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !library.labels.isEmpty {
                OLGroup("Labels", topSpacing: 0) {
                    OLFlowLayout {
                        ForEach(library.labels) { label in
                            let key = language.key(for: label)
                            OLChipButton(OLChip(key, dot: label.accent.color)) { add(key) }
                                .accessibilityValue("\(library.openCount(label: label.id)) open")
                                .accessibilityIdentifier("find.label.\(key)")
                        }
                    }
                }
            }
            let lists = library.lists.filter { !$0.isSystemInbox }
            if !lists.isEmpty {
                OLGroup("Lists", topSpacing: library.labels.isEmpty ? 0 : OLMetrics.groupGap) {
                    OLFlowLayout {
                        ForEach(lists) { list in
                            let key = language.key(for: list)
                            OLChipButton(OLChip(list.displayTitle)) {
                                add(key)
                            }
                            .accessibilityValue("\(library.openCount(in: list.id)) open")
                            .accessibilityHint("Finds its tasks")
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("find.start")
    }

    /// A chip from the start: into the field, as if typed.
    private func add(_ key: String) {
        if !tokens.contains(key) { tokens.append(key) }
        isFocused = false
    }

    // MARK: No results

    /// Nothing found: the ghost of the rows that would be here, and the ways
    /// on: the done tasks it leaves out, when some would match, and an empty
    /// search to start again.
    private func noResults(for query: String, language: TaskQuery) -> some View {
        // Done ones it leaves out, Open's chip or not.
        let done = filters.contains("done") ? 0
            : FindScreen.results(for: query + " done", language: language, pool: pool, now: env.now,
                                 calendar: env.settings.calendar).count
        return VStack(spacing: 6) {
            OLSkeletonState(.rows(2), title: "No results for “\(query)”",
                            message: done == 0 ? "Check the spelling or try a new search."
                                : "\(done) done \(done == 1 ? "task matches" : "tasks match").",
                            actionTitle: done > 0 ? "Include done tasks" : "Clear search") {
                if done > 0 { set(.filter("done"), on: true) } else { clear() }
            }
            if done > 0 {
                Button("Clear search", action: clear).buttonStyle(.olLink())
            }
        }
    }

    /// Starts over: no chips, no filters, nothing typed, and the field ready.
    private func clear() {
        tokens = []
        filters = []
        onlyOpen = false
        text = ""
        isFocused = true
    }

    // MARK: The field

    /// Moves each finished word the language knows (one a space follows) out
    /// of the text and into the chips; the rest stays as typed.
    private func absorb(_ typed: String, language: TaskQuery) {
        guard let lastSpace = typed.lastIndex(where: \.isWhitespace) else { return }
        let tail = String(typed[typed.index(after: lastSpace)...])
        var kept: [String] = []
        var moved = false
        for word in typed[..<lastSpace].split(whereSeparator: \.isWhitespace).map(String.init) {
            let lower = word.lowercased()
            if FindScreen.filters.contains(lower) {
                // A common filter typed lights its chip.
                set(.filter(lower), on: true)
                moved = true
            } else if language.vocab.contains(where: { $0.word == lower }) {
                if !tokens.contains(lower) { tokens.append(lower) }
                moved = true
            } else {
                kept.append(word)
            }
        }
        guard moved else { return }
        text = kept.isEmpty ? tail : kept.joined(separator: " ") + " " + tail
    }

    private func toggle(_ word: String) {
        set(.filter(word), on: !filters.contains(word))
    }

    /// Sets a chip on or off, through Open and Done's rule (`setting`).
    private func set(_ chip: FindScreen.Chip, on: Bool) {
        (filters, onlyOpen) = FindScreen.setting(chip, on: on, filters: filters, onlyOpen: onlyOpen)
    }

    private func remove(_ token: String) {
        tokens.removeAll { $0 == token }
    }
}

/// A list Find's words name: its glyph on its tile, its name with the
/// words lit, its open count in ink. Opens the list. At the accessibility sizes
/// the count goes under the name, which keeps the row's width for its words.
private struct FindListRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let list: TaskList
    let words: [String]
    let separator: OLSeparator
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let hex = list.isSystemInbox ? ListAccent.inboxHex(dark: colorScheme == .dark) : list.accent.hex
        let open = library.openCount(in: list.id)
        let stacks = dynamicTypeSize.isAccessibilitySize
        Button { env.navigator.open(.list(list.id)) } label: {
            HStack(spacing: 14) {
                // The tile that heads its page, smaller.
                OLListTile(icon: list.isSystemInbox ? "tray" : list.icon, hex: hex, size: 40)
                let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 14))
                layout {
                    Text(OLMatchHighlight.attributed(library.hierarchy.path(for: list.id), words: words))
                        .font(OLFont.rowTitle)
                        .foregroundStyle(OL.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        // Ink, as every figure is: in a colour it read as a link.
                        Text(open, format: .number)
                            .font(OLFont.statSmall)
                            .foregroundStyle(OL.ink)
                        Text("open")
                            .font(OLFont.unit)
                            .foregroundStyle(OL.muted)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(OLFont.meta.weight(.semibold))
                    .foregroundStyle(OL.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: OLMetrics.rowHeight + 6)
            .contentShape(.rect)
        }
        .buttonStyle(OLRowPressStyle())
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(library.hierarchy.path(for: list.id))
        .accessibilityValue("\(open) open")
        .accessibilityHint("Opens the list")
    }
}
