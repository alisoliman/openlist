//
//  OLPoster.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - Entity poster (the Contacts technique)

/// A thing's own colour as the screen behind it (ios-taste: the screen
/// becomes the content): a mesh of three tones of `accent`, full-bleed and
/// behind the navigation area. Put it in a page's `.background` with its own
/// `.ignoresSafeArea()`, or give it a `height` for a band under the top bar.
///
/// The tones are the palette generator's three collection tiers at the
/// colour's hue, scaled by its saturation (a grey list stays grey), each
/// moved until ink reads on it at 4.5:1 (7:1 with Increase Contrast), so
/// words and `OLCard(.material)` cards can sit anywhere on it. `accent` is a
/// person's colour (`ListAccent.hex`); the app's own sets use
/// `OLMeshFill(_:)` instead.
struct OLPosterBackground: View {
    let accent: UInt32
    var height: CGFloat?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(accent: UInt32, height: CGFloat? = nil) {
        self.accent = accent
        self.height = height
    }

    var body: some View {
        let tones = OLPosterBackground.tones(accent).map { $0.resolved(scheme, contrast: contrast) }
        OLMeshFill(light: tones[1], base: tones[2], deep: tones[0])
            .frame(height: height)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    /// The poster's tones for `accent`: deepest, palest, between.
    static func tones(_ accent: UInt32) -> [OLColorPair] {
        (0..<3).map { OLColorPair.posterTone(accent, tier: $0) }
    }
}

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
            .overlay { Circle().strokeBorder(.ultraThinMaterial, lineWidth: max(2, size / 24)) }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var glyph: some View {
        if let symbol {
            Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold))
        } else if text.unicodeScalars.first?.properties.isEmojiPresentation == true {
            Text(text).font(.system(size: size * 0.5))
        } else {
            Text(text)
                .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(size * 0.12)
        }
    }

    @ViewBuilder private var fill: some View {
        if let accent {
            Circle().fill(OLColorPair.posterTone(accent, tier: 1).resolved(scheme, contrast: contrast))
        } else {
            Circle().fill(.regularMaterial)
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
                    .background(.ultraThinMaterial, in: .circle)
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
