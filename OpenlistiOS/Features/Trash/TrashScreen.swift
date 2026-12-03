//
//  TrashScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Trash (mockup 16), pushed inside Settings. A module says what's there
/// as data: how many, split by how long ago each went in, and that nothing
/// leaves until Trash is emptied (Openlist never empties it on a timer).
/// Then the items, newest first, where from and when, each with Restore as
/// its primary action (with Undo) and a × to hold to erase it for good;
/// emptying Trash stands alone at the foot, set apart by place. A tap on
/// either × or Empty Trash asks instead, as VoiceOver's activation does: it
/// can't hold. Empty, the rows' skeleton says what will be here.
struct TrashScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
    @ScaledMetric(relativeTo: .largeTitle) private var countSize: CGFloat = 52
    @ScaledMetric(relativeTo: .footnote) private var legendDot: CGFloat = 8
    /// A row's ×, as large as its words, in a target never under 44 pt.
    @ScaledMetric(relativeTo: .body) private var eraseGlyph: CGFloat = 17
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var entries: [TrashEntry] = []
    /// Trash couldn't be read: it says so, with Try again, rather than look
    /// empty.
    @State private var unreadable = false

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
                    }
                }
                .olCard()
                .padding(.top, OLMetrics.cardGap)
                // How the × works, which nothing else on it says: a hold
                // erases, a tap asks first.
                Text("Hold × to erase one for good. A tap asks first.")
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    // VoiceOver says the button's name, not "times".
                    .accessibilityLabel("Hold an item’s Erase button to erase it for good. A tap asks first.")
                    .accessibilityIdentifier("trash.eraseHint")
                Text("Hold to empty Trash")
                    .font(OLFont.button)
                    // Red words on a red tint in both appearances, as the
                    // Mac's: the pale well in light; in dark a wash of the
                    // light red over the canvas (6:1, 8:1 with Increase
                    // Contrast), where the solid deep red shouted.
                    .foregroundStyle(OL.danger)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(colorScheme == .dark ? OL.danger.opacity(0.16) : OL.dangerSoft, in: .capsule)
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        let actions = HStack(spacing: 2) {
            Button("Restore") { env.actions.restore([entry.id]) }
                .buttonStyle(.ol(.primary, size: .small))
                .accessibilityIdentifier("trash.restore")
            Image(systemName: "xmark")
                .font(.system(size: eraseGlyph, weight: .medium))
                .foregroundStyle(OL.muted)
                .frame(width: max(44, eraseGlyph * 2.6), height: max(44, eraseGlyph * 2.6))
                .contentShape(.circle)
                // A plain tap asks rather than doing nothing.
                .olHold(Circle(), confirmation: "Erase “\(name)” for good?", confirmTitle: "Erase", asksOnTap: true) {
                    erase([entry.id], all: false)
                }
                // VoiceOver activates rather than holds, and then asks.
                .accessibilityLabel("Erase \(name)")
                .accessibilityHint("Erases it for good")
        }
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    text
                    actions
                }
            } else {
                HStack(spacing: 10) {
                    text
                    actions
                }
            }
        }
        .padding(.vertical, 11)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 62)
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
