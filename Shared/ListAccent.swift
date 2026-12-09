//
//  ListAccent.swift
//  openlist
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The fixed palette for lists and labels: list rings and symbols, tiles and
/// covers, label chips, calendar blocks and the widgets' list colours, in the
/// order List appearance offers them. Each is one sRGB value, the same in
/// light and dark appearance (Openlist 2030's list colours).
enum ListAccent: String, Codable, CaseIterable, Sendable, Identifiable {
    case graphite
    case red
    case orange
    case amber
    case green
    case teal
    case blue
    case indigo
    case violet
    case pink
    case brown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .graphite: "Graphite"
        case .red: "Red"
        case .orange: "Orange"
        case .amber: "Amber"
        case .green: "Green"
        case .teal: "Teal"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .violet: "Violet"
        case .pink: "Pink"
        case .brown: "Brown"
        }
    }

    /// The Inbox's colour where a list's colour goes: ink, as the Inbox is
    /// the system list and has no colour of its own (the 2030 design draws
    /// its tray in ink on a faint well). This is the light appearance's ink,
    /// which data such as the widget snapshot carries; draw it through
    /// `inboxHex(dark:)`, `resolved(_:dark:)` or `inboxColor`, which turn
    /// it light in the dark appearance.
    nonisolated static let inboxHex: UInt32 = 0x111214
    /// The Inbox's ink in the dark appearance.
    nonisolated static let inboxDarkHex: UInt32 = 0xF4F4F6

    /// The Inbox's ink in an appearance.
    nonisolated static func inboxHex(dark: Bool) -> UInt32 { dark ? inboxDarkHex : inboxHex }

    /// A list's colour as `hex` is drawn in an appearance: the Inbox's ink
    /// turns light in the dark one; every list colour is the same in both.
    nonisolated static func resolved(_ hex: UInt32, dark: Bool) -> UInt32 {
        hex == inboxHex ? inboxHex(dark: dark) : hex
    }

    /// The Inbox's ink as a colour that follows the appearance it's drawn in.
    static var inboxColor: Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            let hex = inboxHex(dark: traits.userInterfaceStyle == .dark)
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
        #elseif canImport(AppKit)
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = inboxHex(dark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
        #else
        Color(hex: inboxHex)
        #endif
    }

    /// The accent as 0xRRGGBB, for places that carry colours as data, such as
    /// the widget snapshot. Nonisolated so widget timelines and intents can
    /// read it off the main actor.
    nonisolated var hex: UInt32 {
        switch self {
        case .graphite: 0x6E6A73
        case .red: 0xE5484D
        case .orange: 0xF07A3A
        case .amber: 0xE2A336
        case .green: 0x1FA38A
        case .teal: 0x1BA1B5
        case .blue: 0x2E8BD9
        case .indigo: 0x5B5BF0
        case .violet: 0x8E5BE0
        case .pink: 0xD9488F
        case .brown: 0x8A6E4B
        }
    }

    /// The list's or label's colour.
    var color: Color { Color(hex: hex) }
}

extension Color {
    /// An sRGB colour from 0xRRGGBB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
