//
//  TrashScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI
import UIKit

/// Trash (mockup 16), pushed inside Settings. A module says what's there
/// as data: how many, split by how long ago each went in, and that nothing
/// leaves until Trash is emptied (Openlist never empties it on a timer).
/// Then the items, newest first, where from and when, each with the Mac's
/// two words: Restore (with Undo), and Hold to erase in red, which erases it
/// for good; a swipe to the left shows Erase too. Emptying Trash stands
/// alone at the foot, set apart by place. A tap on Hold to erase or on Empty
/// Trash asks instead, as VoiceOver's activation does: it can't hold. Empty,
/// the rows' skeleton says what will be here.
struct TrashScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
    @ScaledMetric(relativeTo: .largeTitle) private var countSize: CGFloat = 52
    @ScaledMetric(relativeTo: .footnote) private var legendDot: CGFloat = 8
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var entries: [TrashEntry] = []
    /// Trash couldn't be read: it says so, with Try again, rather than look
    /// empty.
    @State private var unreadable = false
    /// The row whose Erase a swipe has shown: one at a time.
    @State private var swiped: UUID?
    /// The rows' width: wide enough, a row's two words sit at its end, as
    /// the Mac's do; else under its words.
    @State private var rowsWidth: CGFloat = 0

    var body: some View {
        let navigator = env.navigator
        let now = env.now
        OLScreen(identifier: PhoneRoute.trash.screenIdentifier) {
            OLTopBar { OLBackButton(env.backTitle(for: .trash)) { navigator.pop() } }
        } content: {
            OLHeader("Trash")
            if unreadable {
                OLLoadFailure("Couldn’t read Trash.", retry: reload)
                    .padding(.top, 40)
                    .accessibilityIdentifier("trash.unreadable")
            } else if entries.isEmpty {
                OLSkeletonState(.rows(3), title: "Trash is empty",
                                message: "Tasks and lists you delete wait here until you empty Trash.")
                    .padding(.top, OLMetrics.headerGap)
                    .accessibilityIdentifier("trash.empty")
            } else {
                summary(now: now)
                    .padding(.top, OLMetrics.headerGap)
                // Built as they scroll in: Trash keeps everything until it's emptied.
                LazyVStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        row(entry, now: now)
                            .overlay(alignment: .top) { OLSeparatorLine(separator: index == 0 ? .none : .plain) }
                            .modifier(TrashRowSwipe(id: entry.id, name: entry.title.isEmpty ? "Untitled" : entry.title,
                                                    open: $swiped) { erase([entry.id], all: false) })
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { rowsWidth = $0 }
                .olCard()
                .padding(.top, OLMetrics.cardGap)
                // What Hold to erase can't take back, and that a tap asks.
                Text("Erasing can’t be undone. A tap on Hold to erase asks first.")
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    // VoiceOver says the button's name, not "times".
                    .accessibilityLabel("Hold an item’s Erase button to erase it for good. Erasing can’t be undone. A tap asks first.")
                    .accessibilityIdentifier("trash.eraseHint")
                Text("Hold to empty Trash")
                    .font(OLFont.button)
                    // Red words on a soft red fill in both appearances, as
                    // the Mac's: the pale red well in light; in dark the
                    // deep red well at half strength over the page, which
                    // reads as red where a wash of the light red went
                    // brown, and stops short of the solid well's shout
                    // (6:1, 8:1 with Increase Contrast).
                    .foregroundStyle(OL.danger)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(OL.dangerSoft.opacity(colorScheme == .dark ? 0.5 : 1), in: .capsule)
                    // Its edge drawn where Increase Contrast draws cards'.
                    .overlay {
                        if contrast == .increased { Capsule().strokeBorder(OL.danger.opacity(0.6), lineWidth: 1) }
                    }
                    // A plain tap asks rather than doing nothing.
                    .olHold(Capsule(), confirmation: "Erase everything in Trash for good?", confirmTitle: "Empty Trash",
                            asksOnTap: true) {
                        erase(entries.map(\.id), all: true)
                    }
                    // Alone at the foot, well apart from Restore (the design
                    // DNA's destructive action: set apart by place).
                    .padding(.top, 28)
                    .accessibilityLabel("Empty Trash")
                    .accessibilityHint("Erases everything in Trash for good")
                    .accessibilityIdentifier("trash.emptyAll")
            }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in reload() }
    }

    // MARK: Summary

    /// Weather's module: what's in Trash as a figure, a bar of how long ago
    /// it went in, and a sentence saying how long it stays.
    private func summary(now: Date) -> some View {
        let ages = TrashAges(entries, now: now)
        let figure = Text("\(entries.count)")
            .font(OLFont.hero(size: min(countSize, 80)))
            .foregroundStyle(OL.ink)
        return OLCard(padding: 16, spacing: 10) {
            OLModuleLabel("In Trash", symbol: "trash")
            Text("\(figure) \(entries.count == 1 ? "item" : "items")")
                .font(OLFont.statSmall)
                .foregroundStyle(OL.muted)
                .contentTransition(.numericText(value: Double(entries.count)))
            OLCompositionBar(ages.segments, label: "In Trash by age", showsLegend: false)
            if !differentiates {
                // Counts, not shares: the bar's own legend says a share,
                // and takes over with shapes under Differentiate Without Color.
                OLFlowLayout(spacing: 14, lineSpacing: 6) {
                    ForEach(ages.segments) { segment in
                        HStack(spacing: 5) {
                            Circle().fill(segment.color).frame(width: legendDot, height: legendDot)
                            Text(segment.label).foregroundStyle(OL.ink)
                        }
                        .font(OLFont.meta)
                    }
                }
                .accessibilityHidden(true)
            }
            // A line each, so neither breaks mid-phrase ("3 / days ago").
            VStack(alignment: .leading, spacing: 2) {
                ForEach(ages.lines, id: \.self) { Text($0) }
            }
            .font(OLFont.meta)
            .foregroundStyle(OL.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Rows

    private func row(_ entry: TrashEntry, now: Date) -> some View {
        let name = entry.title.isEmpty ? "Untitled" : entry.title
        let text = VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(OLFont.rowTitle)
                .foregroundStyle(OL.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            Text(detail(entry, now: now))
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        // The Mac's two words: Restore in the brand's, Hold to erase in red,
        // each in a 44 pt target.
        let restore = Button("Restore") { env.actions.restore([entry.id]) }
            .buttonStyle(.olLink(small: true))
            .accessibilityIdentifier("trash.restore")
        let hold = Text("Hold to erase")
            .font(OLFont.buttonSmall)
            .foregroundStyle(OL.danger)
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(.capsule)
            // A plain tap asks rather than doing nothing.
            .olHold(Capsule(), confirmation: "Erase “\(name)” for good?", confirmTitle: "Erase", asksOnTap: true) {
                erase([entry.id], all: false)
            }
            // VoiceOver activates rather than holds, and then asks.
            .accessibilityLabel("Erase \(name)")
            .accessibilityHint("Erases it for good")
        // Side by side, or one under the other where the words are too
        // large for that, each whole.
        let actions = ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                restore.fixedSize()
                hold.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                restore
                hold
            }
        }
        return Group {
            if dynamicTypeSize.isAccessibilitySize || rowsWidth < 560 {
                // Under the words, their first letters on the words' edge.
                VStack(alignment: .leading, spacing: 2) {
                    text
                    actions.padding(.leading, -10)
                }
                .padding(.top, 11)
                .padding(.bottom, 1)
            } else {
                HStack(spacing: 10) {
                    text
                    actions
                }
                .padding(.vertical, 9)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
    }

    /// "Q3 planning · 3h ago", or "List · 4 items · yesterday".
    private func detail(_ entry: TrashEntry, now: Date) -> String {
        let when = entry.metadata.map { Self.ago($0.deletedAt, now: now) }
        if entry.isList {
            let items = entry.blockCount == 1 ? "1 item" : "\(entry.blockCount) items"
            return ["List", items, when].compactMap(\.self).joined(separator: " · ")
        }
        return [entry.metadata?.formerLocation, entry.nestedSummary, when].compactMap(\.self).joined(separator: " · ")
    }

    /// "12 min ago", "3h ago", "yesterday", "4 days ago".
    static func ago(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "just now"
        case ..<3600: return "\(Int(seconds / 60)) min ago"
        case ..<86_400: return "\(Int(seconds / 3600))h ago"
        default: return CompactText.ago(date, now: now)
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
        reload()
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

/// What's in Trash by how long ago it went in: today, this week, earlier,
/// as the summary's bar draws it, and the lines under it.
struct TrashAges {
    var segments: [OLCompositionBar.Segment] = []
    /// That nothing leaves until Trash is emptied, then when the oldest went in.
    var lines: [String]

    init(_ entries: [TrashEntry], now: Date) {
        let dates = entries.compactMap { $0.metadata?.deletedAt }
        let ages = dates.map { now.timeIntervalSince($0) / 86_400 }
        let today = ages.count { $0 < 1 }
        let week = ages.count { $0 >= 1 && $0 < 7 }
        let earlier = entries.count - today - week
        // Ordered data takes a sequential scale: the brand's ring tone,
        // fading with age. A hue per age lost its hue under Increase
        // Contrast, where the set's word tones all walk to pale.
        for (count, label, strength) in [(today, "today", 1.0), (week, "this week", 0.6), (earlier, "earlier", 0.3)]
        where count > 0 {
            segments.append(.init("\(count) \(label)", value: Double(count), color: OL.accentRing.opacity(strength)))
        }
        let kept = "Kept until you empty Trash."
        if let oldest = dates.min() {
            // "3 days ago" kept whole: at large sizes it wraps as one.
            let ago = TrashScreen.ago(oldest, now: now).replacingOccurrences(of: " ", with: "\u{00A0}")
            lines = [kept, "The oldest went in \(ago)."]
        } else {
            lines = [kept]
        }
    }
}

/// A Trash row's swipe to the left, as Mail's: it slides to show Erase on
/// a red well, which asks before erasing for good, as a full swipe does,
/// since nothing brings it back. One row open at a time; a tap on the
/// row, or another row's swipe, closes it. VoiceOver has the row's own
/// Erase button.
private struct TrashRowSwipe: ViewModifier {
    let id: UUID
    let name: String
    @Binding var open: UUID?
    let erase: () -> Void
    @Environment(\.olStyle) private var style
    @Environment(\.olSurfaceMode) private var surfaceMode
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
                .background(surfaceMode.card)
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
        withAnimation(style.animation(.snappy(duration: 0.22))) { offset = value }
    }

    private func close() {
        settle(at: 0)
        if open == id { open = nil }
    }
}
