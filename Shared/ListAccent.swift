//
//  ListAccent.swift
//  openlist
//

import SwiftUI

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

    /// The Inbox's colour where a list's colour goes: neutral ink, as the
    /// Inbox is the system list and has no colour of its own (the 2030
    /// design draws its tray in ink on a faint well). Screens that draw on a
    /// dark ground use their own ink rather than this light-appearance value.
    nonisolated static let inboxHex: UInt32 = 0x111214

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
