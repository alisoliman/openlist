//
//  ListIcon.swift
//  Shared between the app and the widget extension.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A list's icon: the name of one of its symbols, drawn in the list's
/// colour, or an emoji from older data or a new list, which isn't drawn: the
/// list is its ring.
nonisolated enum ListIcon {
    /// The ten symbols a list can wear in place of its ring (PLAN.md, "List
    /// icons"), as the iPhone's PhoneListStyle offers them, by SF Symbol name.
    static let symbols = ["folder", "note.text", "bolt", "cloud", "paintpalette", "key",
                          "chevron.left.forwardslash.chevron.right", "hand.raised", "bell", "flag"]

    /// What a list's icon stores to be drawn as its ring: an emoji, which is
    /// no longer drawn, the one a new list is given.
    static let ring = "📋"

    /// Whether a list icon names an SF Symbol rather than being an emoji.
    static func isSymbolName(_ icon: String) -> Bool {
        icon.allSatisfy { $0.isASCII } && (icon.contains(".") || icon.count > 2)
            && symbolExists(icon)
    }

    private static func symbolExists(_ name: String) -> Bool {
        #if os(macOS)
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #else
        UIImage(systemName: name) != nil
        #endif
    }
}
