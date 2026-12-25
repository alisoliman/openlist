//
//  SearchScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Search (`PhoneSearch`), pulled down from Today, Lists, a list or
/// Calendar: the field with what's typed and Cancel, All / Open / Done /
/// Notes, then what matches, the words in bold: open tasks with their ring
/// and list · day, notes with the note glyph and their list, done tasks
/// ticked with the day they were done. With nothing typed, Open is every
/// task across the lists, and Done every done one.
struct SearchScreen: View {
    let request: SearchRequest
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]
    @State private var query = ""
    @State private var filter: SearchFilter = .all
    @State private var started = false
    @State private var shown = false
    /// The lists' order of the tasks, kept while the outline is as it was,
    /// not worked out again per keystroke.
    @State private var order = SearchOrder()
    @FocusState private var focused: Bool

    var body: some View {
        let order = order
        let library = library
        let blocks = blocks
        let results = SearchResults(blocks: blocks, query: query, filter: filter, library: library,
                                    now: env.now, calendar: env.settings.calendar,
                                    places: { order.places(library: library, blocks: blocks) })
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let browsing = filter == .all && words.isEmpty
        let lists = filter == .all
            ? (browsing ? library.lists : FindScreen.lists(matching: [words], in: library)) : []
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                field
                Button(action: close) {
                    Text("Cancel")
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(OL.ink)
                    .buttonStyle(OLPressStyle())
                    .accessibilityIdentifier("search.cancel")
            }
            .padding(.horizontal, OLMetrics.gutter)
            .padding(.top, 2)
            filters
                .padding(.top, 18)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if browsing, !library.labels.isEmpty {
                        OLQuietHeader("Labels")
                        OLFlowLayout(spacing: 8, lineSpacing: 2) {
                            ForEach(library.labels) { label in
                                OLChipButton(OLChip("#\(label.name)", style: .plain, small: true)) {
                                    query = "#\(label.name)"
                                    focused = false
                                }
                                .accessibilityHint("Finds tasks with this label")
                            }
                        }
                        .padding(.horizontal, OLMetrics.contentInset)
                        .padding(.vertical, 10)
                    }
                    if !lists.isEmpty {
                        OLQuietHeader("Lists")
                            .padding(.bottom, 6)
                        ForEach(lists) { list in
                            FindListRow(list: list, words: browsing ? [] : [words],
                                        showsSeparator: list.id != lists.first?.id, inCard: false, beforeOpening: close)
                                .accessibilityIdentifier("search.list.\(list.id)")
                        }
                    }
                    if !results.items.isEmpty {
                        OLQuietHeader(results.items.count == 1 ? "1 result" : "\(results.items.count) results")
                            .padding(.top, lists.isEmpty ? 0 : 18)
                            .padding(.bottom, 4)
                    }
                    ForEach(results.items) { item in
                        row(item)
                            .padding(.horizontal, OLMetrics.contentInset)
                            .transition(.opacity)
                    }
                    if results.items.isEmpty, lists.isEmpty, !browsing {
                        empty(words)
                            .padding(.horizontal, OLMetrics.contentInset)
                    }
                }
                .padding(.horizontal, OLMetrics.gutter)
                .padding(.top, 16)
                .padding(.bottom, 40)
                .animation(style.fading(OLStyle.snappy), value: filter)
            }
            .scrollDismissesKeyboard(.interactively)
            .id(filter)
        }
        .frame(maxWidth: OLMetrics.paperWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // A result ticked says so with its Undo here, over the results, not
        // on the page under Search.
        .overlay(alignment: .bottom) { TrayHost(announces: true).padding(.bottom, 8) }
        .background { OLGround().ignoresSafeArea() }
        .opacity(shown ? 1 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .accessibilityIdentifier("screen.search")
        .onAppear {
            guard !started else { return }
            started = true
            query = request.query
            filter = request.filter
            withAnimation(style.fading(OLStyle.smooth)) { shown = true }
            focused = true
        }
    }

    private func empty(_ words: String) -> some View {
        let title = switch filter {
        case .all: "No results"
        case .open: "No open tasks"
        case .done: "No completed tasks"
        case .notes: "No notes"
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text(words.isEmpty ? title : "Nothing matches “\(words)”")
                .font(OLFont.rowTitleStrong)
                .foregroundStyle(OL.ink)
                .lineLimit(3)
                .accessibilityIdentifier("search.none")
            if filter != .all {
                OLChipLink(title: words.isEmpty ? "Show all" : "Search all", symbol: "magnifyingglass") {
                    filter = .all
                }
            } else {
                Button("Clear search") { query = ""; focused = true }
                    .font(OLFont.link)
                    .foregroundStyle(OL.ink)
                    .frame(minHeight: 44)
            }
        }
        .padding(.top, 14)
    }

    /// The field: white, its glass's shadow, the query typed in it.
    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(OL.muted)
                .accessibilityHidden(true)
            TextField("Search", text: $query, prompt: Text("Search").foregroundStyle(OL.muted))
                .font(.body)
                .foregroundStyle(OL.ink)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("search.field")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(OL.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 44)
        .background {
            Capsule(style: .continuous)
                .fill(OL.card)
                .shadow(color: OL.Pair.warmShadow.color.opacity(0.08), radius: 7, y: 4)
        }
        .scaleEffect(shown || style.reduceMotion ? 1 : 0.96, anchor: .top)
        .contentShape(Capsule(style: .continuous))
        .onTapGesture { focused = true }
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SearchFilter.allCases) { choice in
                    let on = filter == choice
                    Button {
                        withAnimation(style.fading(OLStyle.snappy)) { filter = choice }
                    } label: {
                        Text(choice.title)
                            .font(on ? .footnote.weight(.semibold) : .footnote)
                            .foregroundStyle(on ? OL.onAccent : OL.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(on ? OL.accent : OL.sunken, in: Capsule(style: .continuous))
                            .contentShape(.hoverEffect, Capsule(style: .continuous))
                            .padding(.vertical, 6)
                            .contentShape(.rect)
                    }
                    .buttonStyle(OLPressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("search.filter.\(choice.rawValue)")
                }
            }
            .padding(.horizontal, OLMetrics.gutter)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, -6)
        .olHaptic(.selection, trigger: filter)
    }

    @ViewBuilder private func row(_ item: SearchResults.Item) -> some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        HStack(spacing: 12) {
            switch item.kind {
            // No countdown on a result: it's done at once, ticked, and the
            // tray's Undo takes it back. One ticked on the page under Search
            // and still dwelling there shows done, and a tap takes it back.
            case .open:
                let closing = env.actions.isClosing(item.block.id)
                OLCheckbox(closing ? .done : .open, size: 22, title: item.block.displayTitle) {
                    Self.tick(item.block, closing: closing, actions: env.actions)
                }
            case .done:
                OLCheckbox(.done, size: 22, title: item.block.displayTitle) {
                    Self.tick(item.block, closing: false, actions: env.actions)
                }
            case .note:
                Image(systemName: "doc.plaintext")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(OL.icon)
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)
            }
            Button { open(item) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SearchResults.bolded(item.title, words: words))
                        .font(.callout)
                        .foregroundStyle(OL.ink)
                        .lineLimit(item.kind == .note ? 3 : 2)
                    if let snippet = item.snippet {
                        Text(SearchResults.bolded(snippet, words: words))
                            .font(OLFont.note)
                            .foregroundStyle(OL.mutedStrong)
                            .lineLimit(3)
                    }
                    if let meta = item.metadata {
                        Text(meta)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(OL.muted)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(.rect)
            }
            .olTaskRowButton()
            .accessibilityLabel(item.title)
            .accessibilityValue(item.spokenMetadata)
            .accessibilityHint(item.kind == .note ? "Opens its list" : "Opens the task")
        }
        .olTaskHighlight(false)
        .overlay(alignment: .bottom) { Rectangle().fill(OL.line).frame(height: 1) }
        .accessibilityIdentifier("search.result")
    }

    /// A result's ring: an open task is completed now, with no dwell, as
    /// its row has no countdown; one dwelling is taken back; a done one
    /// reopens.
    static func tick(_ task: Block, closing: Bool, actions: PhoneActions) {
        if closing || task.isCompleted { return actions.toggle(task) }
        actions.complete([task], settleNow: true)
    }

    private func open(_ item: SearchResults.Item) {
        let navigator = env.navigator
        close()
        if let route = SearchResults.route(for: item, inboxListID: navigator.inboxListID) { navigator.open(route) }
    }

    private func close() {
        focused = false
        let navigator = env.navigator
        withAnimation(style.fading(OLStyle.snappy)) { navigator.search = nil }
    }
}

/// What search finds in the library for the words and filter.
@MainActor
struct SearchResults {
    enum Kind { case open, done, note }

    struct Item: Identifiable {
        let block: Block
        let kind: Kind
        let title: String
        let meta: String?
        var deadline: String?
        var snippet: String?
        var id: UUID { block.id }

        var spokenMetadata: String { [snippet, deadline, meta].compactMap { $0 }.joined(separator: " · ") }

        var metadata: AttributedString? {
            guard let deadline else { return meta.map { AttributedString($0) } }
            var value = AttributedString(deadline)
            value.foregroundColor = OL.danger
            if let meta, !meta.isEmpty { value += AttributedString(" · \(meta)") }
            return value
        }
    }

    let items: [Item]

    /// - Parameter places: each task's place in the lists' order, asked
    ///   for only when open tasks need ordering (`SearchOrder` keeps it).
    init(blocks: [Block], query: String, filter: SearchFilter, library: NextLibrary,
         now: Date = .now, calendar: Calendar = .current, places: (() -> [UUID: Int])? = nil) {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // All starts with list and label shortcuts. Choosing a filter
        // without typing browses the full set for that filter.
        guard !words.isEmpty || filter != .all else {
            items = []
            return
        }
        let lists = Dictionary(library.lists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func matches(_ text: String) -> Bool { text.range(of: words, options: OLMatchHighlight.options) != nil }
        // The tasks a label finds (`Self.labels(matching:in:)`), each named
        // on a row it alone found, so the row says why it's there.
        let matchedLabels = Self.labels(matching: words, in: library.labels)
        func matchedLabel(_ block: Block) -> TaskLabel? { matchedLabels.first { block.labelIDs.contains($0.id) } }
        func listName(_ block: Block) -> String? { block.listID.flatMap { lists[$0]?.displayTitle } }
        // On a list on show, not archived away.
        let shown = blocks.filter { $0.trashID == nil && ($0.listID.map { lists[$0] != nil } ?? false) }
        // Only the kinds the filter shows are gathered, dated and sorted.
        let showsOpen = filter == .all || filter == .open
        let showsDone = filter == .all || filter == .done
        let showsNotes = filter == .all || filter == .notes
        var open: [Item] = [], done: [Item] = [], notes: [Item] = []
        for block in shown {
            if block.isTask {
                guard block.isCompleted ? showsDone : showsOpen else { continue }
                let titleMatches = words.isEmpty || matches(block.text)
                let snippet = !titleMatches && matches(block.note)
                    ? OLMatchHighlight.snippet(of: block.note, words: [words]) : nil
                let label = titleMatches || snippet != nil ? nil : matchedLabel(block)
                guard titleMatches || snippet != nil || label != nil else { continue }
                if block.isCompleted {
                    let day = block.completedAt.map { Self.doneDay($0, now: now, calendar: calendar) }
                    done.append(Item(block: block, kind: .done, title: block.displayTitle,
                                     meta: ["Done", day, label.map { "#\($0.name)" }].compactMap(\.self).joined(separator: " · "),
                                     snippet: snippet))
                } else {
                    let when = block.when
                    let day = when.hasDay || when.isSomeday
                        ? when.label(now: now, calendar: calendar).replacingOccurrences(of: " · ", with: " ") : nil
                    let deadline = block.deadline.map { TaskDeadline.label($0, now: now, calendar: calendar) }
                    open.append(Item(block: block, kind: .open, title: block.displayTitle,
                                     meta: [listName(block), day, label.map { "#\($0.name)" }].compactMap(\.self)
                                        .joined(separator: " · "), deadline: deadline, snippet: snippet))
                }
            } else if showsNotes, block.kind != .divider, block.kind != .image, words.isEmpty || matches(block.text) {
                let text = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let title = words.isEmpty ? String(text.prefix(120)) : OLMatchHighlight.snippet(of: text, words: [words]) ?? text
                notes.append(Item(block: block, kind: .note, title: title,
                                  meta: listName(block).map { "Note in \($0)" }))
            }
        }
        if done.count > 1 { done.sort { ($0.block.completedAt ?? .distantPast) > ($1.block.completedAt ?? .distantPast) } }
        // Open ones as Find orders them: by day, the undated after, in the
        // lists' order, which is only worked out when it's needed.
        let needsOrder = open.count > 1
        let place = needsOrder ? (places?() ?? SearchOrder.places(library: library, blocks: blocks)) : [:]
        if needsOrder { open.sort { lhs, rhs in
            switch (lhs.block.dueDate, rhs.block.dueDate) {
            case let (left?, right?) where left != right: left < right
            case (_?, nil): true
            case (nil, _?): false
            default: (place[lhs.id] ?? .max) < (place[rhs.id] ?? .max)
            }
        } }
        let all: [Item] = switch filter {
        case .all: open + notes + done
        case .open: open
        case .done: done
        case .notes: notes
        }
        // The view draws this ordered set lazily, including matches beyond
        // the first screenful and across all three kinds of result.
        items = all
    }

    /// The labels typed words name, read as every match is (case, accents
    /// and width aside, so "cafe" is "café"). With "#", any label whose name
    /// holds what follows, spaces, hyphens and underscores aside
    /// ("#deep-work" is "deep work"); bare, only whole words of a label's
    /// name, in a row and joined any of those ways ("deep-work" and "work"
    /// name "deep work"), so "a" or "in" names none.
    static func labels(matching words: String, in labels: [TaskLabel]) -> [TaskLabel] {
        let typed = words.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return [] }
        func folded(_ text: String) -> String { text.folding(options: OLMatchHighlight.options, locale: nil) }
        func isJoin(_ character: Character) -> Bool { character.isWhitespace || character == "-" || character == "_" }
        if typed.hasPrefix("#") {
            func squashed(_ text: String) -> String { folded(text).filter { !isJoin($0) } }
            let wanted = squashed(String(typed.dropFirst()))
            guard !wanted.isEmpty else { return [] }
            return labels.filter { squashed($0.name).contains(wanted) }
        }
        func parts(_ text: String) -> [Substring] { folded(text).split(whereSeparator: isJoin) }
        let wanted = parts(typed)
        guard !wanted.isEmpty else { return [] }
        return labels.filter { label in
            let name = parts(label.name)
            guard name.count >= wanted.count else { return false }
            return (0...(name.count - wanted.count)).contains { Array(name[$0..<($0 + wanted.count)]) == wanted }
        }
    }

    /// Where a result opens: a task's page, or a note's list.
    static func route(for item: Item, inboxListID: UUID?) -> PhoneRoute? {
        switch item.kind {
        case .open, .done: .taskDetail(item.block.id)
        case .note: item.block.listID.map { $0 == inboxListID ? .inbox : .list($0) }
        }
    }

    /// "Today", "Yesterday", "2 Nov".
    static func doneDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        switch TaskWhen.dayOffset(from: now, to: date, calendar: calendar) {
        case 0: "Today"
        case -1: "Yesterday"
        default: date.formatted(Date.FormatStyle(calendar: calendar).day().month(.abbreviated))
        }
    }

    /// The words with each match of what was typed in bold.
    static func bolded(_ text: String, words: String) -> AttributedString {
        var value = AttributedString(text)
        guard !words.isEmpty else { return value }
        var start = value.startIndex
        while start < value.endIndex, let range = value[start...].range(of: words, options: OLMatchHighlight.options) {
            value[range].inlinePresentationIntent = .stronglyEmphasized
            start = range.upperBound
        }
        return value
    }
}

/// The tasks' places in the lists' order, for Search to sort its open
/// results by: worked out when first needed and kept while the outline
/// is as it was (`fingerprint`), so a keystroke only reads where things
/// are rather than ordering them all again. A move, saved, synced or not
/// yet saved, is seen the next time it's asked for.
@MainActor
final class SearchOrder {
    /// Whether `places` holds an order: false until it's first asked for.
    private(set) var isWorkedOut = false
    /// How many times it has ordered the tasks.
    private(set) var workings = 0
    private var fingerprint = 0
    private var cached: [UUID: Int] = [:]

    func places(library: NextLibrary, blocks: [Block]) -> [UUID: Int] {
        let fingerprint = Self.fingerprint(library: library, blocks: blocks)
        if !isWorkedOut || fingerprint != self.fingerprint {
            cached = Self.places(library: library, blocks: blocks)
            self.fingerprint = fingerprint
            isWorkedOut = true
            workings += 1
        }
        return cached
    }

    /// Where everything is, cheaply, and what a sorted list orders by: each
    /// list's id, place and sorting; each block's id, list, parent, place
    /// and kind, its due date, flag and when it was made, as a list's
    /// sorting reads them (`ListSorting.precedes`), and its words only in a
    /// list sorted by them.
    static func fingerprint(library: NextLibrary, blocks: [Block]) -> Int {
        var hasher = Hasher()
        var alphabetical: Set<UUID> = []
        for list in library.lists {
            hasher.combine(list.id)
            hasher.combine(list.sortIndex)
            hasher.combine(list.sortingRaw)
            if list.sorting == .alphabetical { alphabetical.insert(list.id) }
        }
        for block in blocks {
            hasher.combine(block.id)
            hasher.combine(block.listID)
            hasher.combine(block.parentID)
            hasher.combine(block.sortIndex)
            hasher.combine(block.kindRaw)
            hasher.combine(block.dueDate)
            hasher.combine(block.isFlagged)
            hasher.combine(block.createdAt)
            if let listID = block.listID, alphabetical.contains(listID) { hasher.combine(block.text) }
        }
        return hasher.finalize()
    }

    static func places(library: NextLibrary, blocks: [Block]) -> [UUID: Int] {
        Dictionary(library.tasksInOutlineOrder(blocks: blocks).enumerated().map { ($1.id, $0) },
                   uniquingKeysWith: { first, _ in first })
    }
}
