//
//  OLListsParts.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - A person's colour, readable

/// A list's colour (`ListAccent.hex`, kept as chosen) moved until it reads
/// at 4.5:1 (7:1 with Increase Contrast) on every surface, for figures,
/// bars and glyphs; worked out once per colour.
enum OLAccentTone {
    private static var pairs: [UInt32: OLColorPair] = [:]

    static func readablePair(_ hex: UInt32) -> OLColorPair {
        if let pair = pairs[hex] { return pair }
        let pair = OLColorPair.readable(hex)
        pairs[hex] = pair
        return pair
    }

    static func readable(_ hex: UInt32) -> Color { readablePair(hex).color }
}

/// The same mark in search, the sidebar and every destination picker.
/// A task can move to the Inbox, which has no list colour or progress.
struct OLListRowMark: View {
    let list: TaskList
    var size: CGFloat = 22
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        if list.isSystemInbox {
            Image(systemName: "tray")
                .font(.system(size: size * 0.86, weight: .medium))
                .foregroundStyle(OL.icon)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            OLListMark(list: list, progress: library.progress(of: list.id), size: size)
        }
    }
}
