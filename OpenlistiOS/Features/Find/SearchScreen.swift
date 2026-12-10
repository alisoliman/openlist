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
    @FocusState private var focused: Bool

    var body: some View {
        let results = SearchResults(blocks: blocks, query: query, filter: filter, library: library,
                                    now: env.now, calendar: env.settings.calendar)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                field
                Button("Cancel") { close() }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(OL.ink)
                    .buttonStyle(OLPressStyle())
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("search.cancel")
            }
            .padding(.horizontal, OLMetrics.gutter)
            .padding(.top, 2)
            filters
                .padding(.top, 18)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(results.items) { item in
                        row(item)
                            .transition(.opacity)
                    }
                    if results.items.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text("Nothing matches “\(query.trimmingCharacters(in: .whitespaces))”")
                            .font(OLFont.note)
                            .foregroundStyle(OL.muted)
                            .padding(.top, 16)
                            .accessibilityIdentifier("search.none")
                    }
                }
                .padding(.horizontal, OLMetrics.gutter + OLMetrics.contentInset)
                .padding(.top, 16)
                .padding(.bottom, 40)
                .animation(style.fading(OLStyle.snappy), value: results.items.map(\.id))
            }
            .scrollDismissesKeyboard(.interactively)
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
                        .foregroundStyle(OL.lineStrong)
                        .frame(width: 32, height: 32)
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
                            .contentShape(Capsule(style: .continuous))
                            .padding(.vertical, 6)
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
                        .lineLimit(2)
                    if let meta = item.meta {
                        Text(meta)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(OL.muted)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(OLRowPressStyle())
            .accessibilityLabel(item.title)
            .accessibilityValue(item.meta ?? "")
            .accessibilityHint(item.kind == .note ? "Opens its list" : "Opens the task")
        }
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
        var id: UUID { block.id }
    }

    let items: [Item]

    /// How many it shows at most.
    static let limit = 60

    init(blocks: [Block], query: String, filter: SearchFilter, library: NextLibrary,
         now: Date = .now, calendar: Calendar = .current) {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lists = Dictionary(library.lists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func matches(_ text: String) -> Bool { text.range(of: words, options: OLMatchHighlight.options) != nil }
        // A label's name, typed bare or as "#travel", finds the tasks that
        // wear it: the iPhone's way to browse a label.
        let labelWords = words.hasPrefix("#") ? String(words.dropFirst()) : words
        let matchedLabels = labelWords.isEmpty ? [] : Set(library.labels.filter {
            $0.name.range(of: labelWords, options: OLMatchHighlight.options) != nil
        }.map(\.id))
        func wearsMatchedLabel(_ block: Block) -> Bool { block.labelIDs.contains(where: matchedLabels.contains) }
        func listName(_ block: Block) -> String? { block.listID.flatMap { lists[$0]?.displayTitle } }
        // On a list on show, not archived away.
        let shown = blocks.filter { $0.listID.map { lists[$0] != nil } ?? false }
        // Nothing typed, Open is every task across the lists and Done every
        // done one; All and Notes wait for words.
        guard !words.isEmpty || filter == .done || filter == .open else {
            items = []
            return
        }
        var open: [Item] = [], done: [Item] = [], notes: [Item] = []
        for block in shown {
            if block.isTask {
                guard words.isEmpty || matches(block.text) || matches(block.note) || wearsMatchedLabel(block) else { continue }
                if block.isCompleted {
                    let day = block.completedAt.map { Self.doneDay($0, now: now, calendar: calendar) }
                    done.append(Item(block: block, kind: .done, title: block.displayTitle,
                                     meta: ["Done", day].compactMap(\.self).joined(separator: " · ")))
                } else {
                    let when = block.when
                    let day = when.hasDay || when.isSomeday
                        ? when.label(now: now, calendar: calendar).replacingOccurrences(of: " · ", with: " ") : nil
                    open.append(Item(block: block, kind: .open, title: block.displayTitle,
                                     meta: [listName(block), day].compactMap(\.self).joined(separator: " · ")))
                }
            } else if block.kind != .divider, block.kind != .image, !words.isEmpty, matches(block.text) {
                let text = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                notes.append(Item(block: block, kind: .note, title: String(text.prefix(120)),
                                  meta: listName(block).map { "Note in \($0)" }))
            }
        }
        done.sort { ($0.block.completedAt ?? .distantPast) > ($1.block.completedAt ?? .distantPast) }
        // Open ones as Find orders them: by day, the undated after, in the
        // lists' order.
        let place = Dictionary(library.tasksInOutlineOrder(blocks: blocks).enumerated().map { ($1.id, $0) },
                               uniquingKeysWith: { first, _ in first })
        open.sort { lhs, rhs in
            switch (lhs.block.dueDate, rhs.block.dueDate) {
            case let (left?, right?) where left != right: left < right
            case (_?, nil): true
            case (nil, _?): false
            default: (place[lhs.id] ?? .max) < (place[rhs.id] ?? .max)
            }
        }
        let all: [Item] = switch filter {
        case .all: open + notes + done
        case .open: open
        case .done: done
        case .notes: notes
        }
        // Words cap what's found; every open task, asked for, is all of them.
        items = words.isEmpty && filter == .open ? all : Array(all.prefix(Self.limit))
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
