import SwiftData
import SwiftUI

/// The Inbox shows captures newest first. Filing still starts with the
/// oldest open capture, so the ones waiting longest get a decision.
struct InboxScreen: View {
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        InboxPage(inboxID: library.inbox?.id)
    }
}

private struct InboxPage: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var type
    @Query private var paragraphs: [Block]
    @State private var expanded: Set<UUID> = []

    private static let selectionScope = PhoneRoute.inbox.screenIdentifier

    // The shell observes tasks. A note can arrive on its own during sync.
    init(inboxID: UUID?) {
        _paragraphs = Query(filter: #Predicate<Block> {
            $0.listID != nil && $0.listID == inboxID && $0.trashID == nil && $0.kindRaw == "paragraph"
        }, sort: \.sortIndex)
    }

    var body: some View {
        let clock = env.clock
        let notes = paragraphs.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let now = clock.now
            let contents = InboxContents(library: library, triage: env.triage, undatedTriage: env.undatedTriage,
                                         closing: env.actions.closing, expanded: expanded, now: now,
                                         calendar: env.settings.calendar)
            page(contents, notes: notes, now: now)
        }
    }

    private func page(_ contents: InboxContents, notes: [Block], now: Date) -> some View {
        let rows = contents.rows
        let selectable = rows.compactMap { row in
            row.task.isCompleted || env.actions.isClosing(row.id) ? nil : row.id
        }
        let selecting = env.selection.isSelecting(in: Self.selectionScope)
        let awaitingImport = env.awaitsFirstImport(library)
        let empty = rows.isEmpty && notes.isEmpty
        return OLScreen(identifier: Self.selectionScope) {
            header(contents, canSelect: !selectable.isEmpty, selecting: selecting)
        } content: {
            VStack(alignment: .leading, spacing: OLMetrics.groupGap) {
                if empty {
                    if awaitingImport {
                        OLLoadingState("Getting your lists from iCloud…")
                    } else {
                        EmptyPage.inbox(compact: contents.undated > 0) {
                            env.navigator.open(.capture(CaptureRequest()))
                        }
                        .accessibilityIdentifier("inbox.empty")
                    }
                }
                ForEach(contents.sections) { section in
                    taskSection(section, now: now, canMove: contents.hasDestinations,
                                canReview: contents.toFile == 0 && !selecting)
                }
                if !notes.isEmpty { noteSection(notes) }
                if contents.undated > 0 && !awaitingImport && !selecting {
                    undatedLink(contents)
                }
            }
            .padding(.top, empty ? 0 : OLMetrics.groupGap)
            .olCenteredOnPage(when: empty && !awaitingImport)
            .environment(\.olRowDensity, .list)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padRowOrder(rows.map { PadRowEntry(task: $0.id, scrollID: $0.id) })
            PhoneOfflineLine()
        }
        .olSelectionScope(Self.selectionScope)
        .olPullToSearch { env.navigator.openSearch() }
        .onChange(of: selectable) { _, ids in
            if selecting { env.selection.keep(Set(ids)) }
        }
    }

    /// Give the button its own line if the full title, count and menu
    /// won't fit together, including on a narrow iPad column.
    private func header(_ contents: InboxContents, canSelect: Bool, selecting: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            if type <= .xLarge && contents.toFile > 0 {
                OLPageBar {
                    HStack(spacing: 8) {
                        OLPageTitle("Inbox")
                        fileButton(contents.toFile, block: false)
                    }
                } trailing: {
                    options(contents, canSelect: canSelect)
                }
            }
            VStack(alignment: .leading, spacing: OLMetrics.headerGap) {
                OLPageHeading {
                    OLPageTitle("Inbox")
                } actions: {
                    options(contents, canSelect: canSelect)
                }
                if contents.toFile > 0 && !selecting {
                    fileButton(contents.toFile, block: true)
                }
            }
        }
    }

    private func options(_ contents: InboxContents, canSelect: Bool) -> some View {
        Menu {
            Button("Select tasks", systemImage: "checkmark.circle") { env.selection.begin(in: Self.selectionScope) }
                .disabled(!canSelect)
                .accessibilityIdentifier("inbox.select")
            Button("Search", systemImage: "magnifyingglass") { env.navigator.openSearch() }
            if contents.undated > 0 {
                Button("\(contents.undated) without a date in your lists", systemImage: "calendar") {
                    reviewUndated(contents)
                }
                .accessibilityIdentifier("inbox.undated")
            }
        } label: {
            OLRoundGlyph(symbol: "ellipsis")
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("More")
        .accessibilityIdentifier("inbox.more")
    }

    private func fileButton(_ count: Int, block: Bool) -> some View {
        let title = count == 1 ? "File 1 task" : "File \(count) tasks"
        return Button {
            env.navigator.open(.triage(.inbox))
        } label: {
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: "square.stack")
                Text(title)
            }
            .rollingCount(count)
        }
        .buttonStyle(.olPill(.ink, block: block))
        .fixedSize(horizontal: !block, vertical: true)
        .accessibilityHint("Review tasks one at a time, oldest first.")
        .accessibilityIdentifier("inbox.triage")
    }

    private func taskSection(_ section: InboxContents.Section, now: Date, canMove: Bool, canReview: Bool) -> some View {
        let textInset = OLRowDensity.list.ring(at: type) + OLRowDensity.list.gap
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            layout {
                heading(section.id.title)
                if section.id == .reviewed && canReview {
                    if !type.isAccessibilitySize { Spacer() }
                    Button("Review again") {
                        env.triage.reviewKept()
                        env.navigator.open(.triage(.inbox))
                    }
                    .buttonStyle(.olPill(.well))
                    .accessibilityIdentifier("inbox.reviewKept")
                }
            }
            OLPageRows(section.rows, lined: false, lazy: section.rows.count > 24) { row, _ in
                let divider = row.id == section.rows.first?.id ? OLSeparator.none : .inset(textInset + OLMetrics.taskIndent(row.depth))
                PhoneTaskDisclosureRow(taskTitle: row.task.displayTitle, separator: divider, progress: row.progress,
                                       isExpanded: row.isExpanded, identifier: "inbox.disclosure.\(row.id)",
                                       toggle: row.progress == nil ? nil : { toggle(row.id) }, labelFont: .caption) {
                    InboxRow(task: row.task, depth: row.depth, now: now, canMove: canMove && row.progress == nil)
                }
                .padding(.vertical, 3)
            }
            .padding(.horizontal, OLMetrics.cardPadding - OLMetrics.contentInset)
            .padding(.vertical, 4)
            .background(OL.Tint.panel.color, in: .rect(cornerRadius: OLMetrics.cardRadius))
            .clipShape(.rect(cornerRadius: OLMetrics.cardRadius))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("inbox.\(section.id.rawValue)")
        }
    }

    private func toggle(_ id: UUID) {
        if !expanded.insert(id).inserted { expanded.remove(id) }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(OLFont.groupHeader)
            .foregroundStyle(OL.mutedStrong)
            .padding(.horizontal, OLMetrics.contentInset)
            .accessibilityAddTraits(.isHeader)
    }

    private func noteSection(_ notes: [Block]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Notes")
            ForEach(notes) { note in
                Text(note.text)
                    .font(OLFont.note)
                    .foregroundStyle(OL.ink)
                    .lineSpacing(4)
                    .padding(OLMetrics.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OL.Tint.panel.color, in: .rect(cornerRadius: OLMetrics.noteRadius))
                    .accessibilityIdentifier("inbox.note")
            }
        }
    }

    private func undatedLink(_ contents: InboxContents) -> some View {
        Button {
            reviewUndated(contents)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("In your lists")
                        .font(OLFont.meta)
                        .foregroundStyle(OL.muted)
                    Text(contents.undated == 1 ? "Review 1 undated task" : "Review \(contents.undated) undated tasks")
                        .font(OLFont.button)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(OL.muted)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(OLMetrics.cardPadding)
            .background(OL.Tint.well.color, in: .rect(cornerRadius: OLMetrics.cardRadius))
            .contentShape(.rect)
            .contentShape(.hoverEffect, .rect(cornerRadius: OLMetrics.cardRadius))
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityHint("Choose a day, snooze or move a task to Trash.")
        .accessibilityIdentifier("inbox.reviewUndated")
    }

    private func reviewUndated(_ contents: InboxContents) {
        if contents.restartUndated { env.undatedTriage.reviewKept() }
        env.navigator.open(.triage(.undated))
    }
}
