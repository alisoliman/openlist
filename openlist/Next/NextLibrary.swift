//
//  NextLibrary.swift
//  openlist
//

import SwiftUI

// The library view itself, `NextLibrary`, and its queries are UI-free and
// shared with the phone (NextLibraryCore.swift); this file holds the Mac's
// colours, environment and glyph views over it.

extension TaskList {
    @MainActor var nxColor: Color { isSystemInbox ? NX.inbox : accent.color }
}

extension TaskLabel {
    @MainActor var nxColor: Color { accent.color }
}

private struct NextLibraryKey: EnvironmentKey {
    static let defaultValue = NextLibrary()
}

extension EnvironmentValues {
    var nextLibrary: NextLibrary {
        get { self[NextLibraryKey.self] }
        set { self[NextLibraryKey.self] = newValue }
    }
}

/// Glyph for list icons that may be an emoji or an SF Symbol name.
struct NXListGlyph: View {
    @Environment(\.nextLibrary) private var library
    let list: TaskList
    var size: CGFloat = 14
    /// A symbol's colour on a fill of its own, as a chosen chip's words; nil
    /// keeps the Inbox's place colour and a list's own.
    var tint: Color?

    /// Whether a list icon names an SF Symbol rather than being an emoji,
    /// by the rule the widgets share (`ListIcon`).
    static func isSymbolName(_ icon: String) -> Bool { ListIcon.isSymbolName(icon) }

    var body: some View {
        let icon = list.glyph
        if list.isSystemInbox || icon == Self.inboxEmoji {
            // Inbox is the sidebar's tray in the secondary ink wherever it
            // shows (PLAN.md), not the 📥 the widgets keep.
            Image(systemName: Self.inboxSymbol)
                .font(.system(size: size * 0.9, weight: .medium))
                .foregroundStyle(tint ?? NX.textSecondary)
        } else if Self.isSymbolName(icon) {
            Image(systemName: icon)
                .font(.system(size: size * 0.9, weight: .medium))
                .foregroundStyle(tint ?? list.nxColor)
        } else {
            // Emoji stay in the data but are no longer drawn: the list's ring.
            NXProgressRing(progress: library.progress(of: list.id), color: tint ?? list.nxColor, size: size)
        }
    }

    /// Inbox's place glyph, the sidebar's, and the emoji the model and the
    /// widgets keep for it, which the Mac draws as that glyph.
    static let inboxSymbol = "tray"
    static let inboxEmoji = "📥"

    /// The emoji's size for a design size, which the widget shares (`EmojiSize`).
    static func emojiPointSize(_ size: CGFloat) -> CGFloat { EmojiSize.points(forDesign: size) }

    /// A list icon to run inline with text at `size`: the SF Symbol, in
    /// `color` if given, or for a list whose icon is an emoji, which is no
    /// longer drawn, a ring in its colour.
    static func text(_ icon: String, size: CGFloat, color: Color? = nil) -> Text {
        if icon == inboxEmoji {
            return Text(Image(systemName: inboxSymbol)).font(.system(size: size * 0.9, weight: .medium))
                .foregroundStyle(NX.textSecondary)
        }
        guard isSymbolName(icon) else {
            return Text(Image(systemName: "circle")).font(.system(size: size * 0.8, weight: .bold))
                .foregroundStyle(color ?? NX.textSecondary)
        }
        let symbol = Text(Image(systemName: icon)).font(.system(size: size * 0.9, weight: .medium))
        return color.map { symbol.foregroundStyle($0) } ?? symbol
    }

    /// A list's glyph inline with text at `size`, a symbol in the list's colour.
    static func text(_ list: TaskList, size: CGFloat) -> Text {
        text(list.glyph, size: size, color: list.nxColor)
    }
}

/// A list as a menu item, as in Move to: its symbol, or a ring for a list
/// whose emoji is no longer drawn, as the item's image.
struct NXListMenuButton: View {
    let list: TaskList
    let action: () -> Void

    var body: some View {
        let icon = list.isSystemInbox ? NXListGlyph.inboxSymbol : list.glyph
        Button(list.displayTitle, systemImage: NXListGlyph.isSymbolName(icon) ? icon : "circle", action: action)
    }
}

// MARK: - Workbench queries

extension NextLibrary {
    /// Inbox tasks waiting for a decision, oldest first, without those the
    /// window's triage kept for later or is still closing.
    @MainActor
    func inboxQueue(_ workbench: Workbench) -> [Block] {
        inboxQueue(kept: workbench.kept, closing: Set(workbench.closing.keys))
    }

    @MainActor
    func keptInbox(_ workbench: Workbench) -> [Block] {
        keptInbox(kept: workbench.kept)
    }
}

extension NextLibrary {
    /// What's done of a list's tasks, 0–1, which its ring fills to in the
    /// sidebar and over Today's rows grouped by list.
    func progress(of listID: UUID) -> Double {
        let tasks = tasks(in: listID)
        guard !tasks.isEmpty else { return 0 }
        return Double(tasks.count(where: \.isCompleted)) / Double(tasks.count)
    }
}
