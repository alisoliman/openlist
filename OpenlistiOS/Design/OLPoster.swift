//
//  OLPoster.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - List monograms and actions

/// A glass disc for a thing's glyph, emoji or initials (Contacts' avatar):
/// `.ultraThinMaterial` round it as its border, the thing's palest poster
/// tone inside (or a regular material without a colour), the glyph in ink.
/// 120 pt on a poster, 44 in a row. Hidden from VoiceOver: the title beside
/// it says what it is.
struct OLGlassMonogram: View {
    let text: String
    var symbol: String?
    var accent: UInt32?
    var size: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// An emoji or initials.
    init(_ text: String, accent: UInt32? = nil, size: CGFloat = OLMetrics.posterMonogram) {
        self.text = text
        self.accent = accent
        self.size = size
    }

    /// An SF Symbol.
    init(symbol: String, accent: UInt32? = nil, size: CGFloat = OLMetrics.posterMonogram) {
        self.init("", accent: accent, size: size)
        self.symbol = symbol
    }

    var body: some View {
        glyph
            .foregroundStyle(OL.ink)
            .frame(width: size, height: size)
            .background { fill }
            .overlay { Circle().strokeBorder(OL.line, lineWidth: 1) }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var glyph: some View {
        if let symbol {
            Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold))
        } else if text.unicodeScalars.first?.properties.isEmojiPresentation == true {
            Text(text).font(.system(size: size * 0.5))
        } else {
            Text(text)
                .font(.system(size: size * 0.4, weight: .bold))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(size * 0.12)
        }
    }

    @ViewBuilder private var fill: some View {
        if let accent {
            Circle().fill(OLColorPair.posterTone(accent, tier: 1).resolved(scheme, contrast: contrast))
        } else {
            Circle().fill(OL.sunken)
        }
    }
}

/// A poster's round action (Contacts' call and message): a 58 pt glass disc
/// with a glyph, its one-word label under it. On a poster or a gradient.
struct OLGlassAction: View {
    let title: String
    let symbol: String
    var identifier: String?
    let action: () -> Void

    init(_ title: String, symbol: String, identifier: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: OLMetrics.posterAction, height: OLMetrics.posterAction)
                    .background(OL.sunken, in: .circle)
                    .contentShape(.hoverEffect, .circle)
                Text(title).font(OLFont.meta.weight(.medium))
            }
            .foregroundStyle(OL.ink)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle(hover: .lift))
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
    }
}
