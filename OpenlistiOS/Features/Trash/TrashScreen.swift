//
//  TrashScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI
import UIKit

/// Trash (`PhoneTrash`), from Settings: back and ⋯ (Empty Trash) over
/// "Trash" and how long it keeps things, then what's in it, a row each,
/// "Old packing list · List · deleted yesterday", with a round button that
/// puts it back. Putting one back sends its row away and the count rolls;
/// Undo in the tray sends it back to Trash. Swiping a row left offers to
/// erase it for good, which asks first, as Empty Trash does.
struct TrashScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.olStyle) private var style
    @State private var entries: [TrashEntry] = []
    @State private var query = ""
    @State private var unreadable = false
    /// The row slid open to erase, if any.
    @State private var swiped: UUID?
    @State private var confirmsEmpty = false
    /// The row whose Erase for good is being asked about.
    @State private var erasing: TrashEntry?

    var body: some View {
        let navigator = env.navigator
        let now = env.now
        let matches = TrashEntry.matching(query, in: entries)
        OLScreen(identifier: PhoneRoute.trash.screenIdentifier) {
            VStack(alignment: .leading, spacing: 0) {
                OLPageBar {
                    OLRoundBackButton(env.backTitle(for: .trash)) { navigator.pop() }
                } trailing: {
                    Menu {
                        Button("Empty Trash", systemImage: "trash.slash", role: .destructive) { confirmsEmpty = true }
                            .disabled(entries.isEmpty)
                            .accessibilityIdentifier("trash.emptyAll")
                    } label: {
                        OLRoundGlyph(symbol: "ellipsis")
                    }
                    .buttonStyle(OLPressStyle())
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("trash.more")
                }
                OLTitle("Trash")
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 8)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(OL.muted)
                    .contentTransition(.numericText(value: Double(entries.count)))
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 4)
                    .accessibilityIdentifier("trash.summary")
            }
        } content: {
            if unreadable {
                OLLoadFailure("Couldn’t read Trash.", retry: reload)
                    .padding(.top, 40)
                    .accessibilityIdentifier("trash.unreadable")
            } else if entries.isEmpty {
                Text("Nothing in Trash. Tasks and lists you delete wait here until you empty it.")
                    .font(.subheadline)
                    .foregroundStyle(OL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 18)
                    .transition(.opacity)
                    .accessibilityIdentifier("trash.empty")
            } else {
                OLSearchField(text: $query, prompt: "Search by name or list", label: "Search Trash")
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 14)
                    .onChange(of: query) { swiped = nil }
                if matches.isEmpty {
                    OLEmptyState(symbol: "magnifyingglass", tint: OL.muted, title: "No matches in Trash",
                                 message: "Try the task name or its original list.")
                        .padding(.top, 28)
                    Button("Clear search") { query = "" }
                        .buttonStyle(.olLink())
                        .frame(maxWidth: .infinity)
                }
                // Built as they scroll in: Trash keeps everything until it's emptied.
                LazyVStack(spacing: 0) {
                    ForEach(matches) { entry in
                        row(entry, now: now)
                            .modifier(TrashRowSwipe(id: entry.id, name: entry.title.isEmpty ? "Untitled" : entry.title,
                                                    open: $swiped) { erase([entry.id], all: false) })
                            .overlay(alignment: .bottom) { Rectangle().fill(OL.line).frame(height: 1) }
                            // Restored or erased, it collapses as it goes
                            // and the rest close up with it.
                            .transition(.olRow(slide: -80, reduceMotion: style.reduceMotion))
                    }
                }
                .overlay(alignment: .top) {
                    if !matches.isEmpty { Rectangle().fill(OL.line).frame(height: 1) }
                }
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 18)
            }
        }
        .animation(style.fading(OLStyle.snappy), value: entries.map(\.id))
        .confirmationDialog("Erase everything in Trash for good?", isPresented: $confirmsEmpty, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) { erase(entries.map(\.id), all: true) }
        } message: {
            if matches.count < entries.count {
                Text("This erases all \(entries.count) items, including those hidden by your search. This can’t be undone.")
            } else {
                Text("This can’t be undone.")
            }
        }
        .confirmationDialog("Erase “\(erasing?.title ?? "")” for good?",
                            isPresented: Binding(get: { erasing != nil }, set: { if !$0 { erasing = nil } }),
                            titleVisibility: .visible, presenting: erasing) { entry in
            Button("Erase", role: .destructive) { erase([entry.id], all: false) }
        }
        .onChange(of: entries.isEmpty) { _, empty in if empty { query = "" } }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in reload() }
    }

    /// How much is in it, and how long it's kept: until it's emptied (no
    /// timer erases anything).
    private var subtitle: String {
        guard !entries.isEmpty else { return "Kept until you empty it" }
        return "\(entries.count == 1 ? "1 item" : "\(entries.count) items") · kept until you empty it"
    }

    // MARK: Rows

    private func row(_ entry: TrashEntry, now: Date) -> some View {
        let name = entry.title.isEmpty ? "Untitled" : entry.title
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(OLMatchHighlight.attributed(name, words: query.split(whereSeparator: \.isWhitespace).map(String.init)))
                    .font(.callout)
                    .foregroundStyle(OL.ink)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                Text(Self.detail(entry, now: now))
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { restore(entry) } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(OL.ink)
                    .frame(width: 40, height: 40)
                    .background(OL.Tint.wellStrong.color, in: .circle)
                    .contentShape(.hoverEffect, .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel("Put back \(name)")
            .accessibilityIdentifier("trash.restore")
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contextMenu {
            Button("Put back", systemImage: "arrow.counterclockwise") { restore(entry) }
            Button("Erase for good", systemImage: "trash.slash", role: .destructive) { erasing = entry }
        }
    }

    /// "List · deleted yesterday", "Home · 3 days ago", "Note · 2 weeks ago".
    static func detail(_ entry: TrashEntry, now: Date) -> String {
        let when = entry.metadata.map { ago($0.deletedAt, now: now) }
        if entry.isList { return ["List", when.map { "deleted \($0)" }].compactMap(\.self).joined(separator: " · ") }
        return [entry.metadata?.formerLocation, entry.nestedSummary, when].compactMap(\.self).joined(separator: " · ")
    }

    /// "just now", "40 min ago", "3h ago", "yesterday", "3 days ago",
    /// "1 week ago", "2 weeks ago".
    static func ago(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "just now"
        case ..<3600: return "\(Int(seconds / 60)) min ago"
        case ..<86_400: return "\(Int(seconds / 3600))h ago"
        case ..<(7 * 86_400): return CompactText.ago(date, now: now)
        default:
            let weeks = Int(seconds / (7 * 86_400))
            return weeks == 1 ? "1 week ago" : "\(weeks) weeks ago"
        }
    }

    private func restore(_ entry: TrashEntry) {
        withAnimation(style.fading(OLStyle.snappy)) {
            _ = env.actions.restore([entry.id])
            reload()
        }
    }

    private func erase(_ ids: [UUID], all: Bool) {
        guard !ids.isEmpty else { return }
        env.store.trashError = nil
        if env.store.permanentlyEraseTrash(ids: ids) {
            env.haptics.play(.warning)
            env.tray.show(ids.count == 1 ? "Erased for good" : "Erased \(ids.count) items for good", icon: "trash.slash",
                          tone: .danger, seconds: 4)
        } else {
            env.tray.show(env.store.trashError ?? "Couldn’t erase that. Try again.", icon: "exclamationmark.circle",
                          tone: .danger, seconds: 5)
            // Said once, here: the notice would say it again.
            env.store.trashError = nil
        }
        withAnimation(style.fading(OLStyle.snappy)) { reload() }
    }

    private func reload() {
        do {
            entries = try env.store.trashEntries()
            unreadable = false
        } catch {
            unreadable = true
        }
    }
}

/// A Trash row's swipe to the left, as Mail's: it slides to show Erase on
/// a destructive action, which asks before erasing for good, as a full swipe does,
/// since nothing brings it back. One row open at a time; a tap on the
/// row, or another row's swipe, closes it. VoiceOver has the row's own
/// Erase button.
private struct TrashRowSwipe: ViewModifier {
    let id: UUID
    let name: String
    @Binding var open: UUID?
    let erase: () -> Void
    @Environment(\.olStyle) private var style
    @State private var offset: CGFloat = 0
    @State private var origin: CGFloat = 0
    @State private var width: CGFloat = 320
    @State private var confirming = false

    /// How far the row slides to show Erase.
    private static let reveal: CGFloat = 76

    func body(content: Content) -> some View {
        ZStack(alignment: .trailing) {
            if offset < 0 {
                Button { confirming = true } label: {
                    Image(systemName: "trash.slash")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(OL.onDanger)
                        .frame(width: 44, height: 44)
                        .background(OL.danger, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .background(OL.dangerSoft)
                .accessibilityHidden(true)
            }
            content
                // The page's own ground: the row sits straight on the page,
                // covering the erase button under it as it slides.
                .background(OL.ground)
                .offset(x: offset)
                // A tap on the slid row closes it rather than restoring.
                .overlay {
                    if offset != 0 {
                        Color.clear
                            .contentShape(.rect)
                            .onTapGesture { close() }
                            .offset(x: offset)
                            .accessibilityHidden(true)
                    }
                }
        }
        .clipped()
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .gesture(HorizontalTaskPan(changed: drag))
        .onChange(of: open) { _, open in
            if open != id { settle(at: 0) }
        }
        .confirmationDialog("Erase “\(name)” for good?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Erase", role: .destructive) {
                close()
                erase()
            }
        }
        .onChange(of: confirming) { _, asking in
            if !asking, offset != 0 { close() }
        }
    }

    private func drag(_ state: UIGestureRecognizer.State, translation: CGFloat, velocity: CGFloat) {
        switch state {
        case .began:
            origin = offset
            open = id
            fallthrough
        case .changed:
            // Only leftwards, and no further than most of the row.
            offset = min(0, max(-width * 0.7, origin + translation))
        case .ended:
            let reached = origin + translation
            if reached < -width * 0.5 || velocity < -1200 && reached < -Self.reveal / 2 {
                // A full swipe asks, as Erase does.
                settle(at: -Self.reveal)
                confirming = true
            } else if reached < -Self.reveal / 2 || velocity < -300 {
                settle(at: -Self.reveal)
            } else {
                close()
            }
        case .cancelled, .failed:
            close()
        default:
            break
        }
    }

    private func settle(at value: CGFloat) {
        withAnimation(style.animation(OLStyle.press)) { offset = value }
    }

    private func close() {
        settle(at: 0)
        if open == id { open = nil }
    }
}
